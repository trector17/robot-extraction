#!/usr/bin/env python3
"""Scrapline ops dashboard: live production dashboard + swarm command center.

  python tools/ops/ops_server.py [--port 8765] [--root ROOT] [--godot PATH] [--user-dir DIR]

Serves http://127.0.0.1:<port>/ (localhost only). Stdlib only.
"""
import argparse
import json
import os
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from ops_common import HERE  # noqa: E402
from ops_config import load_config  # noqa: E402
from ops_jobs import JOB_KINDS, JobError, JobManager  # noqa: E402
from ops_live import LiveBridge, LiveError  # noqa: E402
from ops_monitor import Monitor  # noqa: E402
from ops_scan import list_test_scenes  # noqa: E402
from ops_tasks import LOG_KINDS, log_activity, update_task  # noqa: E402

MAX_BODY = 64 * 1024
MAX_SSE = 8


class App:
    def __init__(self, cfg):
        self.cfg = cfg
        self.monitor = Monitor(cfg)
        self.jobs = JobManager(cfg, self.monitor.checkouts, self._job_event)
        self.live = LiveBridge(cfg["user_dir"])
        self.sse_clients = 0
        self.sse_lock = threading.Lock()

    def _job_event(self, type_, msg, source="", level="info", **extra):
        self.monitor.add_event(type_, msg, source=source, level=level, **extra)

    def state(self):
        m = self.monitor
        return {
            "header": m.header(self.jobs.running_count()),
            "lanes": m.lanes(),
            "gh_lanes": m.github_lanes(),
            "gh_main": m.github.main_log() if m.github else [],
            "main_commits": m.git_data.get("main_commits", []),
            "activity": m.activity(250),
            "tasks": m.tasks(),
            "assets": m.assets_view(),
            "jobs": self.jobs.list(40),
            "tests": self.jobs.test_results(),
            "job_kinds": {k: v["label"] for k, v in JOB_KINDS.items()},
            "checkouts": sorted(m.checkouts()),
        }


class Handler(BaseHTTPRequestHandler):
    server_version = "ScraplineOps/1.0"
    app = None  # set by make_server

    def log_message(self, fmt, *args):  # quiet
        pass

    # ------------------------------------------------------------ helpers
    def _host_ok(self):
        host = (self.headers.get("Host") or "").rsplit(":", 1)[0].strip("[]").lower()
        return host in ("127.0.0.1", "localhost", "::1", "")

    def _origin_ok(self):
        origin = self.headers.get("Origin")
        if not origin:
            return True
        try:
            host = urlparse(origin).hostname or ""
        except ValueError:
            return False
        return host in ("127.0.0.1", "localhost", "::1")

    def _send(self, code, body, ctype="application/json; charset=utf-8"):
        if not isinstance(body, (bytes, bytearray)):
            body = json.dumps(body, default=str).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("X-Frame-Options", "DENY")
        self.end_headers()
        self.wfile.write(body)

    def _err(self, code, msg):
        self._send(code, {"ok": False, "error": msg})

    def _body(self):
        n = int(self.headers.get("Content-Length") or 0)
        if n > MAX_BODY:
            raise ValueError("body too large")
        raw = self.rfile.read(n) if n else b"{}"
        data = json.loads(raw.decode("utf-8") or "{}")
        if not isinstance(data, (dict, list)):
            raise ValueError("JSON object expected")
        return data

    # ------------------------------------------------------------- routes
    def do_GET(self):
        if not self._host_ok():
            return self._err(403, "bad host")
        u = urlparse(self.path)
        q = {k: v[-1] for k, v in parse_qs(u.query).items()}
        p = u.path.rstrip("/") or "/"
        app = self.app
        try:
            if p in ("/", "/index.html"):
                with open(os.path.join(HERE, "static", "index.html"), "rb") as f:
                    return self._send(200, f.read(), "text/html; charset=utf-8")
            if p == "/api/health":
                return self._send(200, {"ok": True, "root": app.cfg["root"], "pid": os.getpid(),
                                        "uptime": round(time.time() - app.monitor.started, 1)})
            if p == "/api/config":
                c = {k: app.cfg[k] for k in ("root", "godot", "user_dir", "main_dir", "main_branch", "port")}
                c["godot_found"] = os.path.isfile(app.cfg["godot"])
                return self._send(200, c)
            if p == "/api/state":
                return self._send(200, app.state())
            if p == "/api/github":
                m = app.monitor
                return self._send(200, {"status": m.github.status() if m.github else None,
                                        "lanes": m.github_lanes(),
                                        "main_commits": m.github.main_log() if m.github else []})
            if p == "/api/lanes":
                return self._send(200, {"lanes": app.monitor.lanes(),
                                        "main_commits": app.monitor.git_data.get("main_commits", [])})
            if p == "/api/activity":
                types = set(q["type"].split(",")) if q.get("type") else None
                return self._send(200, {"events": app.monitor.activity(min(int(q.get("limit", 200)), 2000), types)})
            if p == "/api/tasks":
                return self._send(200, app.monitor.tasks())
            if p == "/api/assets":
                return self._send(200, app.monitor.assets_view())
            if p == "/api/jobs":
                return self._send(200, {"jobs": app.jobs.list(100), "kinds": list(JOB_KINDS)})
            if p == "/api/tests":
                return self._send(200, {"results": app.jobs.test_results()})
            if p == "/api/tests/scenes":
                cos = app.monitor.checkouts()
                t = q.get("target", "main")
                if t not in cos:
                    return self._err(404, "unknown target")
                return self._send(200, {"target": t, "scenes": list_test_scenes(cos[t])})
            if p == "/api/live":
                return self._send(200, app.live.state())
            if p.startswith("/api/jobs/") and p.endswith("/log"):
                jid = p[len("/api/jobs/"):-len("/log")]
                return self._send(200, app.jobs.log_tail(jid, int(q.get("offset", -1))))
            if p == "/api/stream":
                return self._stream()
            return self._err(404, "not found")
        except JobError as e:
            return self._err(e.status, str(e))
        except (BrokenPipeError, ConnectionResetError, ConnectionAbortedError):
            return
        except Exception as e:
            return self._err(500, "%s: %s" % (type(e).__name__, e))

    def do_POST(self):
        if not self._host_ok() or not self._origin_ok():
            return self._err(403, "forbidden origin")
        ctype = (self.headers.get("Content-Type") or "").split(";")[0].strip().lower()
        if ctype != "application/json":
            return self._err(415, "Content-Type must be application/json")
        p = urlparse(self.path).path.rstrip("/")
        app = self.app
        try:
            body = self._body()
            if p == "/api/jobs":
                job = app.jobs.submit(str(body.get("kind", "")), str(body.get("target", "")), body.get("scene"))
                return self._send(200, {"ok": True, "job": job})
            if p.startswith("/api/jobs/") and p.endswith("/cancel"):
                job = app.jobs.cancel(p[len("/api/jobs/"):-len("/cancel")])
                return self._send(200, {"ok": True, "job": job})
            if p == "/api/live/command":
                cmds = body.get("commands", body) if isinstance(body, dict) else body
                sent = app.live.send(cmds)
                return self._send(200, {"ok": True, "commands": sent})
            if p == "/api/tasks":
                t = update_task(app.cfg["root"], str(body.get("action", "")), task_id=body.get("id") or None,
                                agent=body.get("agent") or None, title=body.get("title") or None,
                                note=body.get("note"))
                return self._send(200, {"ok": True, "task": t})
            if p == "/api/log":
                kind = body.get("kind", "note")
                if kind not in LOG_KINDS:
                    return self._err(400, "bad kind")
                rec = log_activity(app.cfg["root"], body.get("agent") or "tyler", kind, str(body.get("msg", ""))[:2000])
                app.monitor.read_agent_log()
                return self._send(200, {"ok": True, "record": rec})
            return self._err(404, "not found")
        except JobError as e:
            return self._err(e.status, str(e))
        except LiveError as e:
            return self._err(400, str(e))
        except (KeyError, ValueError, TypeError) as e:
            return self._err(400, str(e.args[0] if e.args else e))
        except Exception as e:
            return self._err(500, "%s: %s" % (type(e).__name__, e))

    def _stream(self):
        app = self.app
        with app.sse_lock:
            if app.sse_clients >= MAX_SSE:
                return self._err(503, "too many streams")
            app.sse_clients += 1
        try:
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            last_state = 0.0
            while True:
                now = time.time()
                if now - last_state >= 2.0:
                    self._event("state", app.state())
                    last_state = now
                self._event("live", app.live.state())
                time.sleep(1.0)
        except (BrokenPipeError, ConnectionResetError, ConnectionAbortedError, OSError):
            pass
        finally:
            with app.sse_lock:
                app.sse_clients -= 1

    def _event(self, name, data):
        payload = "event: %s\ndata: %s\n\n" % (name, json.dumps(data, default=str))
        self.wfile.write(payload.encode("utf-8"))
        self.wfile.flush()


class Server(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = False


def make_server(cfg, start_monitor=True):
    app = App(cfg)
    handler = type("BoundHandler", (Handler,), {"app": app})
    srv = Server((cfg["host"], cfg["port"]), handler)
    srv.app = app
    if start_monitor:
        app.monitor.start()
    return srv


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--port", type=int)
    ap.add_argument("--root")
    ap.add_argument("--godot")
    ap.add_argument("--user-dir", dest="user_dir")
    ap.add_argument("--config", help="path to ops_config.json")
    ap.add_argument("--open", action="store_true", help="open the dashboard in the default browser")
    a = ap.parse_args(argv)
    cfg = load_config({"port": a.port, "root": a.root, "godot": a.godot, "user_dir": a.user_dir}, a.config)
    if cfg["host"] not in ("127.0.0.1", "localhost", "::1"):
        print("refusing to bind to non-loopback host %s" % cfg["host"], file=sys.stderr)
        return 2
    url = "http://127.0.0.1:%d/" % cfg["port"]
    try:
        srv = make_server(cfg)
    except OSError as e:
        print("could not listen on %s:%s (%s) - already running?" % (cfg["host"], cfg["port"], e), file=sys.stderr)
        if a.open:
            import webbrowser
            webbrowser.open(url)
        return 1
    if a.open:
        import webbrowser
        threading.Timer(0.8, webbrowser.open, args=(url,)).start()
    print("Scrapline ops dashboard on http://%s:%d/" % (cfg["host"], srv.server_address[1]))
    print("  root    : %s" % cfg["root"])
    print("  godot   : %s%s" % (cfg["godot"], "" if os.path.isfile(cfg["godot"]) else "  (NOT FOUND)"))
    print("  user dir: %s" % cfg["user_dir"])
    print("Ctrl+C to stop.")
    try:
        srv.serve_forever(poll_interval=0.5)
    except KeyboardInterrupt:
        pass
    finally:
        srv.app.jobs.shutdown()
        srv.app.monitor.stop()
        srv.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
