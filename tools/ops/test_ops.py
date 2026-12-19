#!/usr/bin/env python3
"""Tests for the ops dashboard. Run: python3 tools/ops/test_ops.py"""
import json
import multiprocessing
import os
import shutil
import subprocess
import sys
import tempfile
import textwrap
import time
import unittest
import urllib.error
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import ops_common  # noqa: E402
from ops_config import load_config  # noqa: E402
from ops_jobs import JobError, JobManager  # noqa: E402
from ops_github import GitHubScanner, repo_from_url  # noqa: E402
from ops_live import LiveBridge, LiveError  # noqa: E402
from ops_monitor import Monitor  # noqa: E402
from ops_scan import GitScanner, asset_summary, list_checkouts, pck_state, walk_files  # noqa: E402
from ops_tasks import activity_path, board, load_tasks  # noqa: E402

FAKE_GODOT = textwrap.dedent('''\
    #!%s
    import os, sys, time
    args = sys.argv[1:]
    assert "--headless" in args, "dashboard must always pass --headless"
    print("fake godot", args, flush=True)
    if "--export-pack" in args:
        out = args[args.index("--export-pack") + 2]
        with open(out, "wb") as f:
            f.write(b"NEWPCK" * 100)
        sys.exit(0)
    scene = next((a for a in args if a.startswith("res://")), "")
    if "slow_test" in scene:
        time.sleep(30)
    sys.exit(1 if "b_test" in scene else 0)
''') % sys.executable


def sh(cmd, cwd):
    subprocess.run(cmd, cwd=cwd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def _append_worker(args):
    path, n, who = args
    for i in range(n):
        ops_common.append_jsonl(path, {"who": who, "i": i, "pad": "x" * 300})
    return n


class FakeRoot:
    def __init__(self):
        self.root = os.path.realpath(tempfile.mkdtemp(prefix="opsroot-"))
        src = self.src = os.path.join(self.root, "Source")
        for rel, body in {"project.godot": "x", "scripts/player.gd": "extends Node",
                          "scenes/main.tscn": "[gd_scene]", "data/items.json": "{}",
                          "art/icon.png": "PNG", "tests/a_test.tscn": "t", "tests/b_test.tscn": "t",
                          "tests/slow_test.tscn": "t", "tests/a_test.gd": "x", ".godot/cache.bin": "c",
                          "docs/readme.md": "d"}.items():
            p = os.path.join(src, rel)
            os.makedirs(os.path.dirname(p), exist_ok=True)
            with open(p, "w") as f:
                f.write(body)
        with open(os.path.join(src, ".gitignore"), "w") as f:
            f.write(".godot/\n")
        sh(["git", "init", "-q", "-b", "main"], src)
        sh(["git", "config", "user.email", "t@t"], src)
        sh(["git", "config", "user.name", "tester"], src)
        sh(["git", "add", "-A"], src)
        sh(["git", "commit", "-q", "-m", "initial"], src)
        self.wt = os.path.join(self.root, "worktrees", "ui-hud")
        sh(["git", "worktree", "add", "-q", "-b", "ui-hud", self.wt], src)
        with open(os.path.join(self.wt, "scripts", "hud.gd"), "w") as f:
            f.write("extends Control")
        sh(["git", "add", "-A"], self.wt)
        sh(["git", "commit", "-q", "-m", "hud: heat bar"], self.wt)
        with open(os.path.join(self.wt, "scripts", "dirty.gd"), "w") as f:
            f.write("x")
        for name, data in (("Scrapline.pck", b"OLD" * 50), ("Scrapline.pck.bak-1", b"A" * 10),
                           ("Scrapline.pck.bak-before-x", b"B" * 20)):
            with open(os.path.join(self.root, name), "wb") as f:
                f.write(data)
        self.godot = os.path.join(self.root, "fake_godot.py")
        with open(self.godot, "w") as f:
            f.write(FAKE_GODOT)
        os.chmod(self.godot, 0o755)
        if os.name == "nt":  # .py is not directly executable on Windows: wrap it
            wrapper = os.path.join(self.root, "fake_godot.cmd")
            with open(wrapper, "w") as f:
                f.write('@"%s" "%%~dp0fake_godot.py" %%*\r\n' % sys.executable)
            self.godot = wrapper
        self.user = os.path.join(self.root, "userdir")
        os.makedirs(os.path.join(self.user, "dev"))
        self.schema = {"version": 1, "presets": ["Night", "Day"], "controls": [
            {"key": "gfx.bloom", "label": "Bloom", "group": "Graphics", "type": "float", "min": 0, "max": 2, "step": 0.1, "default": 1},
            {"key": "gfx.fog", "label": "Fog", "group": "Graphics", "type": "bool", "default": True},
            {"key": "gfx.quality", "label": "Quality", "group": "Graphics", "type": "enum", "options": ["low", "high"], "default": "high"},
            {"key": "action.heal", "label": "Heal", "group": "Cheats", "type": "action"}]}
        self.write_dev("schema.json", self.schema)
        self.touch_live()

    def write_dev(self, name, data):
        with open(os.path.join(self.user, "dev", name), "w") as f:
            json.dump(data, f)

    def touch_live(self, ts=None):
        self.write_dev("live.json", {"version": 1, "ts": ts or time.time(), "pid": 42, "fps": 59.5, "frame_ms": 16.8,
                                     "scene": "res://scenes/main.tscn", "values": {"gfx.bloom": 1.2},
                                     "stats": {"draw_calls": 120, "nodes": 900, "memory_mb": 300, "enemies": 4,
                                               "player_hp": 70, "player_hp_max": 100}})

    def cfg(self, **kw):
        over = {"root": self.root, "godot": self.godot, "user_dir": self.user, "port": 0}
        over.update(kw)
        return load_config(over, config_path=os.path.join(self.root, "none.json"))

    def cleanup(self):
        shutil.rmtree(self.root, ignore_errors=True)


def wait_job(jm, jid, timeout=20):
    t0 = time.time()
    while time.time() - t0 < timeout:
        j = next(j for j in jm.list(100) if j["id"] == jid)
        if j["status"] not in ("queued", "running"):
            return j
        time.sleep(0.1)
    raise AssertionError("job did not finish")


class OpsTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.F = FakeRoot()

    @classmethod
    def tearDownClass(cls):
        cls.F.cleanup()

    # ------------------------------------------------------------ scanners
    def test_root_detection(self):
        co = os.path.join(self.F.root, "worktrees", "ui-hud")
        self.assertEqual(ops_common.detect_root(co), self.F.root)
        self.assertEqual(ops_common.detect_root(self.F.src), self.F.root)
        self.assertEqual(ops_common.guess_agent(os.path.join(co, "scripts")), "ui-hud")

    def test_git_lanes(self):
        cs = list_checkouts(self.F.root)
        names = {c["name"]: c for c in cs}
        self.assertIn("main", names)
        self.assertIn("ui-hud", names)
        self.assertTrue(names["main"]["is_main"])
        data = GitScanner(self.F.root).scan()
        lane = next(l for l in data["lanes"] if l["name"] == "ui-hud")
        self.assertEqual(lane["branch"], "ui-hud")
        self.assertEqual(lane["ahead"], 1)
        self.assertEqual(lane["behind"], 0)
        self.assertFalse(lane["merged"])
        self.assertEqual(lane["dirty"], 1)
        self.assertEqual(lane["last_commit_msg"], "hud: heat bar")
        self.assertIn("scripts/dirty.gd", lane["_added"])
        self.assertEqual(data["main_commits"][0]["msg"], "initial")
        self.assertTrue(any(c["branch"] == "ui-hud" for c in data["commits"]))

    def test_walk_and_assets(self):
        files = walk_files(self.F.src)
        self.assertIn("scripts/player.gd", files)
        self.assertFalse(any(k.startswith(".godot") or k.startswith(".git/") for k in files))
        a = asset_summary(files)
        c = a["counts"]
        self.assertEqual(c["tests"], 3)
        self.assertEqual(c["scripts"], 1)
        self.assertEqual(c["data"], 1)
        self.assertEqual(c["art"], 1)
        self.assertEqual(c["scenes"], 1)
        self.assertGreaterEqual(a["recent_total"], 5)

    def test_pck_state_and_lock(self):
        st = pck_state(self.F.root)
        names = {b["name"] for b in st["backups"]}
        self.assertTrue({"Scrapline.pck.bak-1", "Scrapline.pck.bak-before-x"} <= names)
        self.assertGreater(st["pck"]["size"], 0)
        self.assertIsNone(st["lock"])
        lock = os.path.join(self.F.root, "export.lock")
        with open(lock, "w") as f:
            f.write("agent gfx")
        try:
            self.assertEqual(pck_state(self.F.root)["lock"]["holder"], "agent gfx")
        finally:
            os.remove(lock)

    def test_monitor_events_and_lanes(self):
        m = Monitor(self.F.cfg())
        m.refresh_all()
        lanes = {l["name"]: l for l in m.lanes()}
        self.assertEqual(lanes["ui-hud"]["status"], "ACTIVE")
        lock = os.path.join(self.F.root, "export.lock")
        with open(lock, "w") as f:
            f.write("someone")
        with open(os.path.join(self.F.wt, "scripts", "new_thing.gd"), "w") as f:
            f.write("x")
        try:
            m.poll_fast()
            m.poll_files()
        finally:
            os.remove(lock)
        m.poll_fast()
        feed = m.activity(500)
        types = [e["type"] for e in feed]
        self.assertIn("commit", types)
        self.assertTrue(any(e["type"] == "lock" and "acquired" in e["msg"] for e in feed))
        self.assertTrue(any(e["type"] == "lock" and "released" in e["msg"] for e in feed))
        self.assertTrue(any(e["type"] == "file" and "new_thing.gd" in e["msg"] for e in feed))
        os.remove(os.path.join(self.F.wt, "scripts", "new_thing.gd"))
        av = m.assets_view()
        self.assertEqual(av["pck_history"][-1]["name"], "Scrapline.pck")

    # ---------------------------------------------------- activity + tasks
    def test_activity_log_concurrency(self):
        path = os.path.join(self.F.root, "ops", "conc.jsonl")
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with multiprocessing.Pool(6) as pool:
            pool.map(_append_worker, [(path, 60, w) for w in range(6)])
        with open(path) as f:
            lines = f.read().splitlines()
        self.assertEqual(len(lines), 360)
        recs = [json.loads(l) for l in lines]  # every line must be intact JSON
        self.assertEqual(len({(r["who"], r["i"]) for r in recs}), 360)

    def test_log_cli(self):
        r = subprocess.run([sys.executable, os.path.join(HERE, "ops_log.py"), "--root", self.F.root,
                            "--agent", "ui-hud", "--kind", "asset", "made", "icon.png"],
                           capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        recs = ops_common.read_jsonl_tail(activity_path(self.F.root))
        self.assertTrue(any(x["agent"] == "ui-hud" and x["kind"] == "asset" and x["msg"] == "made icon.png" for x in recs))
        r = subprocess.run([sys.executable, os.path.join(HERE, "ops_log.py"), "--root", self.F.root,
                            "--kind", "bogus", "x"], capture_output=True, text=True)
        self.assertNotEqual(r.returncode, 0)

    def test_task_cli(self):
        cli = [sys.executable, os.path.join(HERE, "ops_task.py"), "--root", self.F.root]

        def run(*a):
            return subprocess.run(cli[:2] + list(a) + cli[2:], capture_output=True, text=True)
        self.assertEqual(run("add", "--agent", "gfx", "--title", "Bloom pass", "--id", "gfx-bloom").returncode, 0)
        self.assertEqual(run("start", "--id", "gfx-bloom").returncode, 0)
        self.assertEqual(run("block", "--id", "gfx-bloom", "--note", "need palette").returncode, 0)
        b = board(self.F.root)
        self.assertEqual(b["columns"]["blocked"][0]["id"], "gfx-bloom")
        self.assertEqual(b["columns"]["blocked"][0]["note"], "need palette")
        self.assertEqual(run("done", "--id", "gfx-bloom").returncode, 0)
        self.assertEqual(board(self.F.root)["columns"]["done"][0]["id"], "gfx-bloom")
        self.assertEqual(run("done", "--id", "nope").returncode, 2)
        self.assertEqual(run("start", "--id", "ui-2", "--agent", "ui", "--title", "auto create").returncode, 0)
        t = next(t for t in load_tasks(self.F.root)["tasks"] if t["id"] == "ui-2")
        self.assertEqual(t["status"], "doing")
        recs = ops_common.read_jsonl_tail(activity_path(self.F.root))
        self.assertTrue(any(r["kind"] == "task" and "gfx-bloom" in r["msg"] for r in recs))

    # ---------------------------------------------------------------- jobs
    def _jm(self):
        m = Monitor(self.F.cfg())
        return JobManager(self.F.cfg(), m.checkouts, m.add_event), m

    def test_job_whitelist(self):
        jm, _ = self._jm()
        for kind, target, scene in (("shell", "main", None), ("rm -rf", "main", None),
                                    ("test", "nowhere", "a_test.tscn"), ("test", "main", "../../x_test.tscn"),
                                    ("test", "main", "a_test.tscn; calc"), ("test", "main", "zzz_test.tscn"),
                                    ("test", "main", None)):
            with self.assertRaises(JobError, msg=(kind, target, scene)):
                jm.submit(kind, target, scene)

    def test_test_jobs_and_results(self):
        jm, _ = self._jm()
        j = wait_job(jm, jm.submit("test", "ui-hud", "a_test.tscn")["id"])
        self.assertEqual(j["status"], "passed")
        j = wait_job(jm, jm.submit("test", "main", "b_test.tscn")["id"])
        self.assertEqual(j["status"], "failed")
        res = jm.test_results()
        self.assertTrue(res["ui-hud"]["a_test.tscn"]["ok"])
        self.assertFalse(res["main"]["b_test.tscn"]["ok"])
        self.assertIn("--headless", jm.log_tail(j["id"])["text"])
        self.assertTrue(os.path.isfile(os.path.join(self.F.root, "ops", "jobs.json")))

    def test_cancel_and_concurrency(self):
        jm, _ = self._jm()
        a = jm.submit("test", "main", "slow_test.tscn")
        b = jm.submit("test", "main", "a_test.tscn")  # same checkout -> waits
        time.sleep(0.5)
        st = {j["id"]: j["status"] for j in jm.list()}
        self.assertEqual(st[a["id"]], "running")
        self.assertEqual(st[b["id"]], "queued")
        jm.cancel(a["id"])
        self.assertEqual(wait_job(jm, a["id"])["status"], "cancelled")
        self.assertEqual(wait_job(jm, b["id"])["status"], "passed")

    def test_export_lock_refusal_and_export(self):
        jm, _ = self._jm()
        lock = os.path.join(self.F.root, "export.lock")
        with open(lock, "w") as f:
            f.write("gfx agent exporting")
        try:
            with self.assertRaises(JobError) as cm:
                jm.submit("export", "main")
            self.assertEqual(cm.exception.status, 409)
        finally:
            os.remove(lock)
        before = set(os.listdir(self.F.root))
        j = wait_job(jm, jm.submit("export", "ui-hud")["id"])
        self.assertEqual(j["status"], "passed", j.get("error"))
        with open(os.path.join(self.F.root, "Scrapline.pck"), "rb") as f:
            self.assertTrue(f.read().startswith(b"NEWPCK"))
        new = set(os.listdir(self.F.root)) - before
        self.assertTrue(any(n.startswith("Scrapline.pck.bak-ops-") for n in new), new)
        self.assertFalse(os.path.exists(lock))

    def test_export_lock_taken_at_runtime(self):
        jm, _ = self._jm()
        lock = os.path.join(self.F.root, "export.lock")
        orig = jm._schedule
        jm._schedule = lambda: None  # hold the job in the queue
        job = jm.submit("export", "main")
        with open(lock, "w") as f:
            f.write("other agent")
        try:
            jm._schedule = orig
            jm._schedule()
            j = wait_job(jm, job["id"])
            self.assertEqual(j["status"], "refused")
            with open(lock) as f:
                self.assertEqual(f.read(), "other agent")  # never deletes someone else's lock
        finally:
            os.remove(lock)

    # ---------------------------------------------------------------- live
    def test_live_state(self):
        lb = LiveBridge(self.F.user)
        self.F.touch_live()
        s = lb.state()
        self.assertTrue(s["running"])
        self.assertEqual(s["live"]["fps"], 59.5)
        self.assertEqual(len(s["schema"]["controls"]), 4)
        self.F.touch_live(time.time() - 10)
        s = lb.state()
        self.assertFalse(s["running"])
        self.assertIn("--dev", s["message"])
        self.F.touch_live()

    def test_inbox_merge_and_validation(self):
        lb = LiveBridge(self.F.user)
        inbox = os.path.join(self.F.user, "dev", "inbox.json")
        with open(inbox, "w") as f:
            json.dump({"commands": [{"id": "game-old", "key": "gfx.bloom", "value": 0.5},
                                    {"id": "keep", "action": "action.heal"}]}, f)
        lb.send({"key": "gfx.bloom", "value": 5})  # clamped to max 2, supersedes pending bloom
        lb.send([{"key": "gfx.fog", "value": False}, {"preset": "Night"}, {"action": "action.heal"},
                 {"key": "gfx.quality", "value": "low"}])
        with open(inbox) as f:
            cmds = json.load(f)["commands"]
        ids = [c["id"] for c in cmds]
        self.assertIn("keep", ids)
        self.assertNotIn("game-old", ids)
        bloom = [c for c in cmds if c.get("key") == "gfx.bloom"]
        self.assertEqual(len(bloom), 1)
        self.assertEqual(bloom[0]["value"], 2.0)
        self.assertEqual(len(set(ids)), len(ids))
        self.assertIn({"preset": "Night"}, [{k: v for k, v in c.items() if k != "id"} for c in cmds])
        for bad in ({"key": "nope", "value": 1}, {"action": "gfx.bloom"}, {"preset": "Nope"},
                    {"key": "gfx.quality", "value": "ultra"}, {"key": "gfx.bloom", "value": "abc"}, {"foo": 1}):
            with self.assertRaises(LiveError, msg=bad):
                lb.send(bad)
        os.remove(inbox)
        with open(os.path.join(self.F.user, "dev", "outbox.jsonl"), "w") as f:
            f.write(json.dumps({"id": "x", "ok": False, "error": "boom", "ts": 1}) + "\n")
        self.assertEqual(lb.state()["outbox"][0]["error"], "boom")

    # ---------------------------------------------------------------- http
    def test_http_smoke(self):
        from ops_server import make_server
        import threading
        srv = make_server(self.F.cfg(), start_monitor=False)
        srv.app.monitor.refresh_all()
        port = srv.server_address[1]
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        base = "http://127.0.0.1:%d" % port

        def get(path, headers=None):
            req = urllib.request.Request(base + path, headers=headers or {})
            with urllib.request.urlopen(req, timeout=10) as r:
                return r.status, r.read()

        def post(path, body, ctype="application/json", headers=None):
            h = {"Content-Type": ctype}
            h.update(headers or {})
            req = urllib.request.Request(base + path, data=json.dumps(body).encode(), headers=h, method="POST")
            try:
                with urllib.request.urlopen(req, timeout=10) as r:
                    return r.status, json.loads(r.read())
            except urllib.error.HTTPError as e:
                return e.code, json.loads(e.read())
        try:
            st, html = get("/")
            self.assertEqual(st, 200)
            self.assertIn(b"SCRAPLINE", html)
            for p in ("/api/health", "/api/config", "/api/lanes", "/api/activity", "/api/tasks", "/api/assets",
                      "/api/jobs", "/api/tests", "/api/live", "/api/tests/scenes?target=main"):
                st, body = get(p)
                self.assertEqual(st, 200, p)
                json.loads(body)
            st, body = get("/api/state")
            state = json.loads(body)
            for k in ("header", "lanes", "activity", "tasks", "assets", "jobs", "tests", "checkouts"):
                self.assertIn(k, state)
            self.assertIn("ui-hud", state["checkouts"])
            self.assertEqual(post("/api/jobs", {"kind": "powershell", "target": "main"})[0], 400)
            self.assertEqual(post("/api/jobs", {"kind": "test", "target": "main"}, ctype="text/plain")[0], 415)
            self.assertEqual(post("/api/jobs", {"kind": "import", "target": "main"},
                                  headers={"Origin": "http://evil.example"})[0], 403)
            with self.assertRaises(urllib.error.HTTPError) as cm:
                get("/api/health", headers={"Host": "evil.example"})
            self.assertEqual(cm.exception.code, 403)
            st, r = post("/api/jobs", {"kind": "test", "target": "main", "scene": "a_test.tscn"})
            self.assertEqual(st, 200)
            wait_job(srv.app.jobs, r["job"]["id"])
            st, body = get("/api/jobs/%s/log?offset=0" % r["job"]["id"])
            self.assertIn("exit code 0", json.loads(body)["text"])
            st, r = post("/api/live/command", {"key": "gfx.fog", "value": True})
            self.assertEqual(st, 200)
            self.assertEqual(post("/api/live/command", {"key": "bad"})[0], 400)
            st, r = post("/api/tasks", {"action": "add", "agent": "tyler", "title": "from ui"})
            self.assertEqual(st, 200)
            self.assertEqual(post("/api/log", {"agent": "tyler", "kind": "note", "msg": "hi"})[0], 200)
            self.assertTrue(any(e.get("msg") == "hi" for e in srv.app.monitor.activity(500)))
            # SSE delivers a state event
            req = urllib.request.Request(base + "/api/stream")
            with urllib.request.urlopen(req, timeout=10) as r:
                first = r.readline()
            self.assertTrue(first.startswith(b"event: "))
        finally:
            srv.shutdown()
            srv.server_close()



def _iso(ts):
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(ts))


class GitHubTests(unittest.TestCase):
    def fake(self, now):
        prs = [
            {"number": 300, "title": "Open active PR", "state": "open", "draft": True,
             "head": {"ref": "claude/active"}, "user": {"login": "bot"}, "html_url": "u300",
             "updated_at": _iso(now - 60), "merged_at": None},
            {"number": 301, "title": "Idle PR", "state": "open", "draft": False,
             "head": {"ref": "claude/idle"}, "user": {"login": "bot"}, "html_url": "u301",
             "updated_at": _iso(now - 7200), "merged_at": None},
            {"number": 302, "title": "Merged today", "state": "closed",
             "head": {"ref": "claude/merged"}, "user": {"login": "bot"}, "html_url": "u302",
             "updated_at": _iso(now - 3000), "merged_at": _iso(now - 3000)},
            {"number": 299, "title": "Old merged", "state": "closed",
             "head": {"ref": "claude/old"}, "user": {"login": "bot"}, "html_url": "u299",
             "updated_at": _iso(now - 90000), "merged_at": _iso(now - 90000)},
        ]
        events = [
            {"id": "e1", "type": "PushEvent", "created_at": _iso(now - 30), "actor": {"login": "bot"},
             "payload": {"ref": "refs/heads/claude/idle", "size": 2,
                         "commits": [{"message": "a"}, {"message": "Fix the thing\nbody"}]}},
            {"id": "e2", "type": "PushEvent", "created_at": _iso(now - 40), "actor": {"login": "bot"},
             "payload": {"ref": "refs/heads/claude/no-pr", "size": 1, "commits": [{"message": "WIP"}]}},
            {"id": "e3", "type": "PullRequestEvent", "created_at": _iso(now - 3000), "actor": {"login": "rv"},
             "payload": {"action": "closed", "pull_request": {"number": 302, "title": "Merged today",
                                                                "merged": True, "head": {"ref": "claude/merged"}}}},
        ]
        commits = [{"sha": "abcdef1234567", "commit": {"message": "Merge 302\n", "committer": {"date": _iso(now - 3000)}}}]
        calls = []

        def fetch(url, etag=None):
            calls.append((url, etag))
            if etag:
                return 304, None, etag, {"remaining": 59, "limit": 60, "reset": int(now) + 3600}
            body = prs if "/pulls" in url else events if "/events" in url else commits
            return 200, body, '"tag-%d"' % len(calls), {"remaining": 58, "limit": 60, "reset": int(now) + 3600}
        return fetch, calls

    def test_repo_from_url(self):
        self.assertEqual(repo_from_url("https://github.com/o/r.git"), "o/r")
        self.assertEqual(repo_from_url("git@github.com:o/r.git"), "o/r")
        self.assertEqual(repo_from_url("https://github.com/o/r"), "o/r")
        self.assertIsNone(repo_from_url("/local/path"))

    def test_lanes_feed_and_etags(self):
        now = time.time()
        fetch, calls = self.fake(now)
        g = GitHubScanner("o/r", fetch=fetch)
        self.assertEqual(g.poll(), [])  # first poll seeds without flooding the feed
        lanes = {l["branch"]: l for l in g.lanes(now=now)}
        self.assertEqual(lanes["claude/active"]["status"], "ACTIVE")
        self.assertEqual(lanes["claude/idle"]["status"], "ACTIVE")  # pushed 30 s ago
        self.assertEqual(lanes["claude/idle"]["last_push_msg"], "Fix the thing")
        self.assertEqual(lanes["claude/merged"]["status"], "MERGED")
        self.assertNotIn("claude/old", lanes)
        self.assertEqual(lanes["claude/no-pr"]["kind"], "branch")
        feed = g.feed()
        self.assertTrue(any("merged" in e["msg"] and e["level"] == "ok" for e in feed))
        self.assertTrue(any(e["source"] == "claude/idle" and "2 commits" in e["msg"] for e in feed))
        self.assertEqual(g.main_log()[0]["msg"], "Merge 302")
        g.poll()  # second poll sends ETags and serves from cache on 304
        self.assertTrue(all(etag for _, etag in calls[3:]))
        self.assertEqual(len(g.lanes(now=now)), len(lanes))
        self.assertEqual(g.status()["rate"]["remaining"], 59)

    def test_errors_are_reported_not_raised(self):
        g = GitHubScanner("o/r", fetch=lambda url, etag=None: (404, None, None, {}))
        self.assertEqual(g.poll(), [])
        self.assertIn("404", g.status()["error"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
