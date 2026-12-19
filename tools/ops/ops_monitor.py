"""Background monitor: polls git, files, pck/lock and the agent log on timers
and keeps a cached snapshot + activity event stream for the HTTP layer."""
import collections
import os
import threading
import time
import traceback

from ops_common import append_jsonl, ops_dir, read_jsonl_tail
from ops_scan import (GitScanner, asset_summary, diff_snapshots, list_checkouts,
                      pck_state, walk_files)
from ops_tasks import activity_path, board
from ops_github import GitHubScanner, repo_from_url
from ops_scan import git


class Monitor:
    def __init__(self, cfg):
        self.cfg = cfg
        self.root = cfg["root"]
        self.lock = threading.RLock()
        self.git = GitScanner(self.root, cfg["main_dir"], cfg["main_branch"])
        self.events = collections.deque(maxlen=3000)      # detected events
        self.agent_log = collections.deque(maxlen=3000)   # activity.jsonl records
        self.events_path = os.path.join(ops_dir(self.root), "events.jsonl")
        for e in read_jsonl_tail(self.events_path, 1000):
            self.events.append(e)
        self._log_offset = None
        self.git_data = {"lanes": [], "main_commits": [], "commits": [], "main_head": ""}
        self.git_ts = 0.0
        self.files = {}      # name -> {relpath: (mtime,size)}
        self.assets = {}     # name -> asset summary
        self.files_ts = 0.0
        self.pck = None
        self._checkouts = {}
        self._stop = threading.Event()
        self._thread = None
        self.scan_errors = collections.deque(maxlen=20)
        self.started = time.time()
        self.github = None
        if cfg.get("github", True):
            repo = cfg.get("github_repo")
            if not repo:
                rc, out = git(os.path.join(self.root, cfg["main_dir"]), "remote", "get-url", "origin")
                repo = repo_from_url(out) if rc == 0 else None
            if repo:
                self.github = GitHubScanner(repo, cfg.get("github_token"), cfg["main_branch"])

    # -------------------------------------------------------------- events
    def add_event(self, type_, msg, source="", level="info", persist=True, **extra):
        ev = {"ts": round(time.time(), 3), "type": type_, "source": source, "msg": msg, "level": level}
        ev.update({k: v for k, v in extra.items() if v is not None})
        with self.lock:
            self.events.append(ev)
        if persist:
            try:
                append_jsonl(self.events_path, ev)
            except (OSError, TimeoutError):
                pass
        return ev

    # ------------------------------------------------------------- polling
    def checkouts(self):
        """{name: path} for job targeting (refreshes if never scanned)."""
        with self.lock:
            if self._checkouts:
                return dict(self._checkouts)
        cs = list_checkouts(self.root, self.cfg["main_dir"])
        with self.lock:
            self._checkouts = {c["name"]: c["path"] for c in cs}
            return dict(self._checkouts)

    def poll_fast(self):
        st = pck_state(self.root, self.cfg["game_pck"])
        old = self.pck
        self.pck = st
        if old is not None:
            if st["pck"] and (not old["pck"] or (st["pck"]["mtime"], st["pck"]["size"]) !=
                              (old["pck"]["mtime"], old["pck"]["size"])):
                self.add_event("export", "Scrapline.pck re-exported (%.1f MB)" % (st["pck"]["size"] / 1e6),
                               source="pck", level="ok", size=st["pck"]["size"])
            old_b = {b["name"] for b in old["backups"]}
            for b in st["backups"]:
                if b["name"] not in old_b:
                    self.add_event("backup", "new pck backup " + b["name"], source="pck")
            if bool(st["lock"]) != bool(old["lock"]):
                if st["lock"]:
                    self.add_event("lock", "export.lock acquired: " + (st["lock"]["holder"] or "?"),
                                   source="export.lock", level="warn")
                else:
                    self.add_event("lock", "export.lock released", source="export.lock")
        self.read_agent_log()

    def read_agent_log(self):
        path = activity_path(self.root)
        try:
            size = os.path.getsize(path)
        except OSError:
            return
        if self._log_offset is None or size < self._log_offset:
            recs = read_jsonl_tail(path, 2000, 2 * 1024 * 1024)
            with self.lock:
                self.agent_log.clear()
                self.agent_log.extend(recs)
            self._log_offset = size
            return
        if size == self._log_offset:
            return
        with open(path, "rb") as f:
            f.seek(self._log_offset)
            data = f.read(size - self._log_offset)
        end = data.rfind(b"\n")
        if end < 0:
            return
        self._log_offset += end + 1
        import json
        new = []
        for ln in data[:end].decode("utf-8", "replace").splitlines():
            try:
                rec = json.loads(ln)
                if isinstance(rec, dict):
                    new.append(rec)
            except ValueError:
                pass
        with self.lock:
            self.agent_log.extend(new)

    def poll_git(self):
        data = self.git.scan()
        with self.lock:
            known = set(self._checkouts)
            self._checkouts = {l["name"]: l["path"] for l in data["lanes"]}
            if known:
                for n in set(self._checkouts) - known:
                    self.add_event("worktree", "new worktree " + n, source=n, level="ok")
                for n in known - set(self._checkouts):
                    self.add_event("worktree", "worktree removed " + n, source=n)
            self.git_data = data
            self.git_ts = time.time()

    def poll_github(self):
        if self.github:
            self.github.poll()

    def github_lanes(self):
        if not self.github:
            return []
        return self.github.lanes(active_minutes=self.cfg["active_minutes"])

    def poll_files(self):
        now = time.time()
        added_sets = {l["name"]: l.get("_added") for l in self.git_data.get("lanes", [])}
        for name, path in self.checkouts().items():
            snap = walk_files(path)
            old = self.files.get(name)
            if old is not None:
                added, changed, removed = diff_snapshots(old, snap)
                touched = added + changed
                if touched or removed:
                    parts = []
                    if added:
                        parts.append("+%d" % len(added))
                    if changed:
                        parts.append("~%d" % len(changed))
                    if removed:
                        parts.append("-%d" % len(removed))
                    sample = sorted(touched, key=lambda r: -snap[r][0])[:4] or removed[:4]
                    self.add_event("file", "%s files: %s" % (" ".join(parts), ", ".join(sample)),
                                   source=name, persist=False,
                                   files=(touched + removed)[:30], count=len(touched) + len(removed))
            self.files[name] = snap
            self.assets[name] = asset_summary(snap, now, added_sets.get(name))
        for gone in set(self.files) - set(self._checkouts):
            self.files.pop(gone, None)
            self.assets.pop(gone, None)
        self.files_ts = time.time()

    def _loop(self):
        nxt = {"fast": 0.0, "git": 0.0, "files": 0.0, "github": 0.0}
        while not self._stop.is_set():
            now = time.time()
            for key, fn, iv in (("fast", self.poll_fast, self.cfg["fast_interval"]),
                                ("git", self.poll_git, self.cfg["git_interval"]),
                                ("files", self.poll_files, self.cfg["files_interval"]),
                                ("github", self.poll_github, self.cfg.get("github_interval", 90.0))):
                if now >= nxt[key]:
                    try:
                        fn()
                    except Exception:
                        self.scan_errors.append({"ts": time.time(), "where": key,
                                                 "error": traceback.format_exc()[-800:]})
                    nxt[key] = time.time() + iv
            self._stop.wait(0.5)

    def start(self):
        self._thread = threading.Thread(target=self._loop, daemon=True, name="ops-monitor")
        self._thread.start()

    def stop(self):
        self._stop.set()

    def refresh_all(self):
        """Synchronous full scan (tests / first request)."""
        self.poll_fast()
        self.poll_git()
        self.poll_files()

    # ---------------------------------------------------------- snapshots
    def lanes(self, now=None):
        now = now or time.time()
        act_s = self.cfg["active_minutes"] * 60
        stale_s = self.cfg["stale_hours"] * 3600
        with self.lock:
            lanes = [dict(l) for l in self.git_data.get("lanes", [])]
            last_log = {}
            for r in self.agent_log:
                last_log[r.get("agent")] = r
        out = []
        for l in lanes:
            l.pop("_added", None)
            a = self.assets.get(l["name"]) or {}
            recent = (a.get("recent") or [])[:6]
            l["recent_files"] = [{"path": r["path"], "ts": r["ts"]} for r in recent]
            l["last_file_ts"] = a.get("newest_mtime") or 0
            last = max(l.get("last_commit_ts") or 0, l["last_file_ts"])
            l["last_activity"] = last
            if now - last <= act_s:
                status = "ACTIVE"
            elif not l["is_main"] and l.get("merged") and not l.get("dirty"):
                status = "MERGED"
            elif now - last > stale_s:
                status = "STALE"
            else:
                status = "IDLE"
            l["status"] = status
            lg = last_log.get(l["name"]) or last_log.get(l.get("branch"))
            if lg:
                l["last_log"] = {"ts": lg.get("ts"), "kind": lg.get("kind"), "msg": lg.get("msg")}
            out.append(l)
        order = {"ACTIVE": 0, "IDLE": 1, "STALE": 2, "MERGED": 3}
        out.sort(key=lambda l: (not l["is_main"], order.get(l["status"], 9), -l["last_activity"]))
        return out

    def activity(self, limit=200, types=None):
        with self.lock:
            evs = list(self.events)
            logs = list(self.agent_log)
            commits = list(self.git_data.get("commits", []))
        feed = list(evs)
        for r in logs:
            try:
                ts = float(r.get("ts") or 0)
            except (TypeError, ValueError):
                continue
            kind = str(r.get("kind", "progress"))
            feed.append({"ts": ts, "type": "agent", "kind": kind, "source": r.get("agent", "?"),
                         "msg": r.get("msg", ""), "task": r.get("task"),
                         "level": "err" if kind == "error" else ("ok" if kind == "done" else "info")})
        for c in commits:
            feed.append({"ts": c["ts"], "type": "commit", "source": c["branch"], "msg": c["msg"],
                         "sha": c["sha"][:9], "author": c["author"], "level": "info"})
        if self.github:
            feed.extend(self.github.feed())
        if types:
            feed = [e for e in feed if e.get("type") in types]
        feed.sort(key=lambda e: -(e.get("ts") or 0))
        return feed[:limit]

    def assets_view(self):
        totals = {}
        recent = []
        per = {}
        for name, a in list(self.assets.items()):
            per[name] = {"counts": a["counts"], "total": a["total"], "recent_total": a["recent_total"]}
            for r in a["recent"]:
                recent.append(dict(r, checkout=name))
        main = self.assets.get("main")
        if main:
            totals = main["counts"]
        recent.sort(key=lambda r: -r["ts"])
        pck = self.pck or {"pck": None, "backups": []}
        history = [{"name": b["name"], "ts": b["mtime"], "size": b["size"]} for b in pck["backups"]]
        if pck["pck"]:
            history.append({"name": self.cfg["game_pck"], "ts": pck["pck"]["mtime"],
                            "size": pck["pck"]["size"], "current": True})
        history.sort(key=lambda h: h["ts"])
        return {"main_counts": totals, "per_checkout": per, "recent": recent[:200],
                "pck_history": history}

    def header(self, jobs_running=0):
        lanes = self.lanes()
        pck = self.pck or {}
        return {
            "now": time.time(),
            "root": self.root,
            "agents_total": sum(1 for l in lanes if not l["is_main"]),
            "agents_active": sum(1 for l in lanes if l["status"] == "ACTIVE" and not l["is_main"]),
            "jobs_running": jobs_running,
            "last_export": (pck.get("pck") or {}).get("mtime"),
            "pck_size": (pck.get("pck") or {}).get("size"),
            "lock": pck.get("lock"),
            "git_ts": self.git_ts,
            "files_ts": self.files_ts,
            "scan_errors": list(self.scan_errors)[-3:],
            "github": self.github.status() if self.github else None,
            "gh_active": sum(1 for l in self.github_lanes() if l["status"] == "ACTIVE"),
        }

    def tasks(self):
        return board(self.root)
