"""Whitelisted Godot job runner: test / test_all / import / export.

No arbitrary commands: a job is (kind, target checkout name, [test scene]).
Every Godot invocation includes --headless. Child processes get no console
window on Windows. Concurrency: max_export_jobs exports, max_godot_jobs
test/import jobs, and never two jobs on the same checkout at once.
"""
import itertools
import os
import shutil
import signal
import subprocess
import tempfile
import threading
import time

from ops_common import IS_WINDOWS, NO_WINDOW, ops_dir, read_json, run, write_json_atomic
from ops_scan import SCENE_RE, list_test_scenes

JOB_KINDS = {
    "test": {"category": "godot", "label": "Run test scene"},
    "test_all": {"category": "godot", "label": "Run all tests"},
    "import": {"category": "godot", "label": "Import project"},
    "export": {"category": "export", "label": "Export pck"},
}
FINAL = ("passed", "failed", "error", "cancelled", "refused", "interrupted")
LOCK_HOLDER = "ops-dashboard"


class JobError(Exception):
    def __init__(self, msg, status=400):
        super().__init__(msg)
        self.status = status


class JobManager:
    def __init__(self, cfg, checkouts_fn, on_event=None):
        self.cfg = cfg
        self.root = cfg["root"]
        self.checkouts_fn = checkouts_fn  # () -> {name: path}
        self.on_event = on_event or (lambda *a, **k: None)
        self.dir = ops_dir(self.root)
        self.log_dir = os.path.join(self.dir, "jobs")
        os.makedirs(self.log_dir, exist_ok=True)
        self.jobs_path = os.path.join(self.dir, "jobs.json")
        self.results_path = os.path.join(self.dir, "test_results.json")
        self.lock = threading.RLock()
        self.jobs = []
        self.procs = {}
        self._seq = itertools.count(1)
        saved = read_json(self.jobs_path, {}) or {}
        for j in saved.get("jobs", [])[-100:]:
            if j.get("status") not in FINAL:
                j["status"] = "interrupted"
                j["error"] = "server restarted"
            self.jobs.append(j)
        self.results = read_json(self.results_path, {}) or {}

    # ------------------------------------------------------------ public
    def submit(self, kind, target, scene=None):
        if kind not in JOB_KINDS:
            raise JobError("unknown job kind %r (allowed: %s)" % (kind, ", ".join(JOB_KINDS)))
        checkouts = self.checkouts_fn()
        if target not in checkouts:
            raise JobError("unknown target checkout %r" % (target,))
        path = checkouts[target]
        if kind == "test":
            if not scene or not SCENE_RE.match(str(scene)):
                raise JobError("scene must look like name_test.tscn")
            if scene not in list_test_scenes(path):
                raise JobError("no tests/%s in %s" % (scene, target))
        else:
            scene = None
        if kind == "export":
            lock = os.path.join(self.root, "export.lock")
            if os.path.exists(lock):
                raise JobError("export.lock exists (%s) - another export is running"
                               % _read_head(lock), status=409)
            with self.lock:
                if any(j["kind"] == "export" and j["status"] in ("queued", "running") for j in self.jobs):
                    raise JobError("an export job is already queued/running", status=409)
        now = time.time()
        jid = "%s-%d" % (time.strftime("%Y%m%d-%H%M%S", time.localtime(now)), next(self._seq))
        job = {"id": jid, "kind": kind, "label": JOB_KINDS[kind]["label"], "target": target,
               "target_path": path, "scene": scene, "status": "queued", "created": now,
               "started": None, "ended": None, "duration": None, "rc": None, "error": None,
               "progress": "", "results": [], "log": os.path.join(self.log_dir, jid + ".log"),
               "cancel": False}
        with self.lock:
            self.jobs.append(job)
            self._save()
        self.on_event("job", "queued %s on %s%s" % (kind, target, " (" + scene + ")" if scene else ""),
                      source=target, job=jid)
        self._schedule()
        return self.public(job)

    def cancel(self, jid):
        with self.lock:
            job = self._get(jid)
            if job["status"] == "queued":
                job["status"] = "cancelled"
                job["ended"] = time.time()
                self._save()
                return self.public(job)
            if job["status"] != "running":
                raise JobError("job is already " + job["status"], status=409)
            job["cancel"] = True
            proc = self.procs.get(jid)
        if proc:
            kill_tree(proc)
        return self.public(job)

    def list(self, limit=50):
        with self.lock:
            return [self.public(j) for j in reversed(self.jobs[-limit:])]

    def running_count(self):
        with self.lock:
            return sum(1 for j in self.jobs if j["status"] == "running")

    def log_tail(self, jid, offset=-1, max_bytes=65536):
        with self.lock:
            job = self._get(jid)
            path, status = job["log"], job["status"]
        try:
            size = os.path.getsize(path)
        except OSError:
            return {"offset": 0, "text": "", "status": status}
        if offset is None or offset < 0 or offset > size:
            offset = max(0, size - 16384)
        with open(path, "rb") as f:
            f.seek(offset)
            data = f.read(max_bytes)
        return {"offset": offset + len(data), "text": data.decode("utf-8", "replace"),
                "status": status, "size": size}

    def test_results(self):
        with self.lock:
            return dict(self.results)

    def public(self, job):
        return {k: v for k, v in job.items() if k not in ("cancel", "target_path")}

    def shutdown(self):
        with self.lock:
            for j in self.jobs:
                if j["status"] == "running":
                    j["cancel"] = True
            procs = list(self.procs.values())
        for p in procs:
            kill_tree(p)

    # ---------------------------------------------------------- internals
    def _get(self, jid):
        for j in self.jobs:
            if j["id"] == jid:
                return j
        raise JobError("no such job " + str(jid), status=404)

    def _save(self):
        data = {"version": 1, "jobs": [self.public(j) for j in self.jobs[-100:]]}
        try:
            write_json_atomic(self.jobs_path, data)
        except OSError:
            pass

    def _schedule(self):
        with self.lock:
            running = [j for j in self.jobs if j["status"] == "running"]
            for job in self.jobs:
                if job["status"] != "queued":
                    continue
                cat = JOB_KINDS[job["kind"]]["category"]
                n_cat = sum(1 for r in running if JOB_KINDS[r["kind"]]["category"] == cat)
                limit = self.cfg["max_export_jobs"] if cat == "export" else self.cfg["max_godot_jobs"]
                if n_cat >= limit or any(r["target"] == job["target"] for r in running):
                    continue
                job["status"] = "running"
                job["started"] = time.time()
                running.append(job)
                threading.Thread(target=self._run, args=(job,), daemon=True,
                                 name="job-" + job["id"]).start()
            self._save()

    def _run(self, job):
        self.on_event("job", "started %s on %s" % (job["kind"], job["target"]), source=job["target"], job=job["id"])
        try:
            with open(job["log"], "ab") as logf:
                self._log(logf, "== %s on %s (%s)" % (job["kind"], job["target"], job["target_path"]))
                if not os.path.isfile(self.cfg["godot"]):
                    raise JobError("Godot not found at " + self.cfg["godot"])
                fn = getattr(self, "_job_" + job["kind"])
                status = fn(job, logf)
        except JobError as e:
            status = "refused" if e.status == 409 else "error"
            job["error"] = str(e)
        except Exception as e:  # keep the runner alive no matter what
            status = "error"
            job["error"] = "%s: %s" % (type(e).__name__, e)
        if job.get("cancel") and status not in ("refused",):
            status = "cancelled"
        with self.lock:
            job["status"] = status
            job["ended"] = time.time()
            job["duration"] = round(job["ended"] - (job["started"] or job["ended"]), 1)
            self.procs.pop(job["id"], None)
            self._save()
        level = "ok" if status == "passed" else "err"
        msg = "%s %s on %s in %ss%s" % (job["kind"], status.upper(), job["target"], job["duration"],
                                        (" - " + job["error"]) if job.get("error") else "")
        self.on_event("job", msg, source=job["target"], job=job["id"], level=level)
        self._schedule()

    @staticmethod
    def _log(logf, text):
        logf.write((time.strftime("[%H:%M:%S] ") + text + "\n").encode("utf-8"))
        logf.flush()

    def _godot(self, job, logf, args, timeout):
        """Run Godot headless; returns rc (or None on timeout/cancel)."""
        cmd = [self.cfg["godot"], "--headless"] + list(args)
        assert "--headless" in cmd
        self._log(logf, "$ " + " ".join('"%s"' % c if " " in c else c for c in cmd))
        kw = {}
        if IS_WINDOWS:
            kw["creationflags"] = NO_WINDOW | subprocess.CREATE_NEW_PROCESS_GROUP
        else:
            kw["start_new_session"] = True
        proc = subprocess.Popen(cmd, cwd=job["target_path"], stdout=logf, stderr=subprocess.STDOUT,
                                stdin=subprocess.DEVNULL, **kw)
        with self.lock:
            self.procs[job["id"]] = proc
        t0 = time.time()
        rc = None
        while True:
            rc = proc.poll()
            if rc is not None:
                break
            if job.get("cancel"):
                kill_tree(proc)
                self._log(logf, "!! cancelled")
                proc.wait(10)
                return None
            if time.time() - t0 > timeout:
                kill_tree(proc)
                self._log(logf, "!! timeout after %ss" % timeout)
                proc.wait(10)
                return None
            time.sleep(0.25)
        with self.lock:
            self.procs.pop(job["id"], None)
        self._log(logf, "exit code %s after %.1fs" % (rc, time.time() - t0))
        return rc

    def _record(self, job, suite, ok, rc, dur):
        rec = {"suite": suite, "ok": ok, "rc": rc, "duration": round(dur, 1)}
        job["results"].append(rec)
        with self.lock:
            self.results.setdefault(job["target"], {})[suite] = dict(
                rec, ts=time.time(), job=job["id"])
            try:
                write_json_atomic(self.results_path, self.results)
            except OSError:
                pass

    def _job_test(self, job, logf):
        t0 = time.time()
        rc = self._godot(job, logf, ["--path", job["target_path"], "res://tests/" + job["scene"]],
                         self.cfg["test_timeout"])
        if job.get("cancel"):
            return "cancelled"
        job["rc"] = rc
        ok = rc == 0
        self._record(job, job["scene"], ok, rc, time.time() - t0)
        if rc is None:
            job["error"] = "timeout"
        return "passed" if ok else "failed"

    def _job_import(self, job, logf):
        rc = self._godot(job, logf, ["--path", job["target_path"], "--import"], 600)
        job["rc"] = rc
        return "passed" if rc == 0 else "failed"

    def _job_test_all(self, job, logf):
        scenes = list_test_scenes(job["target_path"])
        self._log(logf, "importing first, then %d suites" % len(scenes))
        self._godot(job, logf, ["--path", job["target_path"], "--import"], 600)
        failed = 0
        for i, scene in enumerate(scenes):
            if job.get("cancel"):
                return "cancelled"
            job["progress"] = "%d/%d %s" % (i + 1, len(scenes), scene)
            self._log(logf, "=== " + scene)
            t0 = time.time()
            rc = self._godot(job, logf, ["--path", job["target_path"], "res://tests/" + scene],
                             self.cfg["test_timeout"])
            if job.get("cancel"):
                return "cancelled"
            ok = rc == 0
            if not ok:
                failed += 1
                self._log(logf, "!!! %s FAILED (rc=%s)" % (scene, rc))
            self._record(job, scene, ok, rc, time.time() - t0)
        job["progress"] = "%d/%d done, %d failed" % (len(scenes), len(scenes), failed)
        job["rc"] = 1 if failed else 0
        return "failed" if failed else "passed"

    def _job_export(self, job, logf):
        root = self.root
        lock_path = os.path.join(root, "export.lock")
        try:
            fd = os.open(lock_path, os.O_CREAT | os.O_EXCL | os.O_WRONLY)
        except FileExistsError:
            raise JobError("export.lock exists (%s)" % _read_head(lock_path), status=409)
        holder = "%s pid=%d job=%s target=%s since=%s" % (
            LOCK_HOLDER, os.getpid(), job["id"], job["target"], time.strftime("%Y-%m-%d %H:%M:%S"))
        os.write(fd, holder.encode("utf-8"))
        os.close(fd)
        self._log(logf, "acquired export.lock: " + holder)
        self.on_event("lock", "export.lock acquired by ops-dashboard (%s)" % job["target"], source="ops-dashboard")
        tmpdir = tempfile.mkdtemp(prefix="ops-export-")
        try:
            out = os.path.join(tmpdir, self.cfg["game_pck"])
            rc = self._godot(job, logf, ["--path", job["target_path"], "--export-pack",
                                         self.cfg["export_preset"], out], 900)
            job["rc"] = rc
            if job.get("cancel"):
                return "cancelled"
            if rc != 0 or not os.path.isfile(out) or os.path.getsize(out) == 0:
                job["error"] = "export failed (rc=%s, output %s)" % (
                    rc, "missing" if not os.path.isfile(out) else "empty")
                return "failed"
            pck = os.path.join(root, self.cfg["game_pck"])
            if os.path.isfile(pck):
                bak = pck + ".bak-ops-" + time.strftime("%Y%m%d-%H%M%S")
                shutil.copy2(pck, bak)
                self._log(logf, "backed up current pck -> " + os.path.basename(bak))
            staged = pck + ".ops-new"
            shutil.copyfile(out, staged)
            try:
                os.replace(staged, pck)
            except PermissionError:
                os.remove(staged)
                raise JobError("Scrapline.pck is in use (is the game running?) - not replaced")
            self._log(logf, "installed new pck (%d bytes)" % os.path.getsize(pck))
            job["results"].append({"suite": "export", "ok": True, "size": os.path.getsize(pck)})
            return "passed"
        finally:
            shutil.rmtree(tmpdir, ignore_errors=True)
            if _read_head(lock_path).startswith(LOCK_HOLDER + " pid=%d job=%s" % (os.getpid(), job["id"])):
                try:
                    os.remove(lock_path)
                    self._log(logf, "released export.lock")
                    self.on_event("lock", "export.lock released by ops-dashboard", source="ops-dashboard")
                except OSError as e:
                    self._log(logf, "!! could not remove export.lock: %s" % e)


def _read_head(path, n=200):
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            return f.read(n).strip()
    except OSError:
        return ""


def kill_tree(proc):
    if proc.poll() is not None:
        return
    if IS_WINDOWS:
        run(["taskkill", "/PID", str(proc.pid), "/T", "/F"], timeout=15)
    else:
        try:
            os.killpg(os.getpgid(proc.pid), signal.SIGKILL)
        except (OSError, ProcessLookupError):
            try:
                proc.kill()
            except OSError:
                pass
