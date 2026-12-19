"""Scanners: git worktrees (swarm lanes), file mtimes/assets, pck + lock.

Everything here is pure-ish and cheap; the Monitor in ops_monitor.py calls
these on timers and caches the results.
"""
import glob
import os
import re
import time

from ops_common import run

SKIP_DIRS = {".godot", ".git", ".import", "__pycache__", "node_modules",
             "build", ".vs", ".vscode", ".idea", ".testlogs"}
SKIP_EXT = {".uid", ".import", ".tmp", ".pyc"}
US = "\x1f"

IMAGE_EXT = {".png", ".jpg", ".jpeg", ".webp", ".svg", ".bmp", ".tga", ".exr",
             ".hdr", ".glb", ".gltf", ".obj", ".fbx", ".blend", ".aseprite"}
AUDIO_EXT = {".wav", ".ogg", ".mp3", ".flac"}
FONT_EXT = {".ttf", ".otf", ".woff", ".woff2"}


# --------------------------------------------------------------------- git
def git(path, *args, timeout=30):
    return run(["git", "-C", path] + list(args), timeout=timeout)


def list_checkouts(root, main_dir="Source"):
    """[{name, path, branch, head, is_main}] from `git worktree list`.

    Falls back to Source + worktrees/* folders if git is unavailable.
    """
    main_path = os.path.join(root, main_dir)
    rc, out = git(main_path, "worktree", "list", "--porcelain")
    result = []
    if rc == 0:
        cur = {}
        for line in out.splitlines() + [""]:
            if not line.strip():
                if cur.get("path"):
                    result.append(cur)
                cur = {}
                continue
            key, _, val = line.partition(" ")
            if key == "worktree":
                cur["path"] = os.path.normpath(val)
            elif key == "HEAD":
                cur["head"] = val
            elif key == "branch":
                cur["branch"] = val.replace("refs/heads/", "", 1)
            elif key == "detached":
                cur["branch"] = "(detached)"
            elif key == "prunable":
                cur["prunable"] = True
    else:
        if os.path.isdir(main_path):
            result.append({"path": main_path})
        wt = os.path.join(root, "worktrees")
        if os.path.isdir(wt):
            for n in sorted(os.listdir(wt)):
                p = os.path.join(wt, n)
                if os.path.isdir(p):
                    result.append({"path": p})
    out_list = []
    main_norm = os.path.normcase(os.path.normpath(main_path))
    for i, c in enumerate(result):
        if c.get("prunable") or not os.path.isdir(c["path"]):
            continue
        is_main = os.path.normcase(c["path"]) == main_norm or (i == 0 and rc == 0)
        c["is_main"] = bool(is_main)
        c["name"] = "main" if is_main else os.path.basename(c["path"])
        c.setdefault("branch", "?")
        c.setdefault("head", "")
        out_list.append(c)
    return out_list


def parse_status(out):
    dirty, added = [], set()
    for line in out.splitlines():
        if len(line) < 4:
            continue
        code, path = line[:2], line[3:]
        if " -> " in path:
            path = path.split(" -> ", 1)[1]
        path = path.strip('"').replace("\\", "/")
        dirty.append(path)
        if code in ("??", "A ", "AM"):
            added.add(path)
    return dirty, added


class GitScanner:
    """Collects per-checkout git info with a small cache for rev-list."""

    def __init__(self, root, main_dir="Source", main_branch="main"):
        self.root = root
        self.main_dir = main_dir
        self.main_branch = main_branch
        self._ab_cache = {}

    def lane(self, c, main_head):
        p = c["path"]
        info = {"name": c["name"], "path": p, "branch": c["branch"],
                "is_main": c["is_main"], "head": c.get("head", "")}
        rc, out = git(p, "log", "-1", "--format=%H" + US + "%ct" + US + "%s")
        if rc == 0 and out.strip():
            h, ct, subj = (out.strip().split(US) + ["", "", ""])[:3]
            info.update(head=h, last_commit_ts=int(ct or 0), last_commit_msg=subj)
        rc, out = git(p, "status", "--porcelain", "-uall")
        dirty, added = parse_status(out) if rc == 0 else ([], set())
        info["dirty"] = len(dirty)
        info["dirty_files"] = dirty[:20]
        info["_added"] = added
        if c["is_main"]:
            info.update(ahead=0, behind=0, merged=False)
        else:
            key = (info["head"], main_head)
            ab = self._ab_cache.get(key)
            if ab is None:
                rc, out = git(p, "rev-list", "--left-right", "--count",
                              self.main_branch + "...HEAD")
                parts = out.split()
                ab = (int(parts[0]), int(parts[1])) if rc == 0 and len(parts) == 2 else (None, None)
                self._ab_cache[key] = ab
            info["behind"], info["ahead"] = ab
            info["merged"] = ab[1] == 0
        return info

    def scan(self):
        main_path = os.path.join(self.root, self.main_dir)
        checkouts = list_checkouts(self.root, self.main_dir)
        rc, out = git(main_path, "rev-parse", self.main_branch)
        main_head = out.strip() if rc == 0 else ""
        lanes = [self.lane(c, main_head) for c in checkouts]
        main_log = self.log(main_path, [self.main_branch, "-n", "10"])
        timeline = self.log(main_path, ["--all", "--source", "--since=4.days",
                                        "-n", "300", "--date-order"])
        return {"lanes": lanes, "main_commits": main_log,
                "commits": timeline, "main_head": main_head}

    @staticmethod
    def log(path, args):
        fmt = US.join(["%H", "%ct", "%an", "%S", "%s"])
        rc, out = git(path, "log", "--format=" + fmt, *args)
        res = []
        if rc != 0:
            return res
        for line in out.splitlines():
            p = line.split(US)
            if len(p) < 5:
                continue
            src = p[3]
            if src.startswith("refs/stash"):
                continue
            for pre in ("refs/heads/", "refs/remotes/", "refs/tags/"):
                if src.startswith(pre):
                    src = src[len(pre):]
            res.append({"sha": p[0], "ts": int(p[1] or 0), "author": p[2],
                        "branch": src, "msg": p[4]})
        return res


# ------------------------------------------------------------------- files
def classify(rel):
    r = rel.replace("\\", "/")
    ext = os.path.splitext(r)[1].lower()
    if r.startswith("tests/"):
        return "tests" if r.endswith("_test.tscn") else "test_support"
    if ext in (".gd", ".cs"):
        return "scripts"
    if ext in (".tscn", ".scn"):
        return "scenes"
    if ext in (".gdshader", ".shader"):
        return "shaders"
    if ext == ".json" and r.startswith("data/"):
        return "data"
    if ext in IMAGE_EXT:
        return "art"
    if ext in AUDIO_EXT:
        return "audio"
    if ext in FONT_EXT:
        return "fonts"
    if ext in (".tres", ".res"):
        return "resources"
    if r.startswith("docs/") or ext == ".md":
        return "docs"
    return "other"


def walk_files(base, max_files=60000):
    """{relpath: (mtime, size)} skipping heavy/irrelevant dirs."""
    out = {}
    stack = [""]
    while stack and len(out) < max_files:
        rel_dir = stack.pop()
        try:
            it = os.scandir(os.path.join(base, rel_dir) if rel_dir else base)
        except OSError:
            continue
        with it:
            for e in it:
                name = e.name
                rel = rel_dir + "/" + name if rel_dir else name
                try:
                    if e.is_dir(follow_symlinks=False):
                        if name not in SKIP_DIRS and not (rel_dir == "" and name == "worktrees"):
                            stack.append(rel)
                        continue
                    if os.path.splitext(name)[1].lower() in SKIP_EXT:
                        continue
                    st = e.stat(follow_symlinks=False)
                    out[rel] = (st.st_mtime, st.st_size)
                except OSError:
                    continue
    return out


def diff_snapshots(old, new):
    added = [k for k in new if k not in old]
    changed = [k for k in new if k in old and new[k] != old[k]]
    removed = [k for k in old if k not in new]
    return added, changed, removed


def asset_summary(files, now=None, added_set=None, recent_hours=24):
    now = now or time.time()
    counts = {}
    recent = []
    newest = 0.0
    cutoff = now - recent_hours * 3600
    for rel, (mt, size) in files.items():
        cat = classify(rel)
        counts[cat] = counts.get(cat, 0) + 1
        if mt > newest:
            newest = mt
        if mt >= cutoff:
            recent.append({"path": rel, "ts": mt, "size": size, "type": cat,
                           "change": "added" if added_set and rel in added_set else "changed"})
    recent.sort(key=lambda r: -r["ts"])
    return {"counts": counts, "recent": recent[:150], "recent_total": len(recent),
            "newest_mtime": newest, "total": len(files)}


# --------------------------------------------------------- pck / lock / bak
def pck_state(root, pck_name="Scrapline.pck"):
    p = os.path.join(root, pck_name)
    try:
        st = os.stat(p)
        pck = {"mtime": st.st_mtime, "size": st.st_size}
    except OSError:
        pck = None
    backups = []
    for b in glob.glob(os.path.join(glob.escape(root), glob.escape(pck_name) + ".bak*")):
        try:
            st = os.stat(b)
        except OSError:
            continue
        backups.append({"name": os.path.basename(b), "mtime": st.st_mtime, "size": st.st_size})
    backups.sort(key=lambda b: b["mtime"])
    lock_path = os.path.join(root, "export.lock")
    lock = None
    if os.path.exists(lock_path):
        holder = ""
        try:
            with open(lock_path, "r", encoding="utf-8", errors="replace") as f:
                holder = f.read(300).strip()
        except OSError:
            pass
        try:
            since = os.path.getmtime(lock_path)
        except OSError:
            since = time.time()
        lock = {"holder": holder, "since": since}
    return {"pck": pck, "backups": backups, "lock": lock}


SCENE_RE = re.compile(r"^[A-Za-z0-9_\-]+_test\.tscn$")


def list_test_scenes(checkout):
    d = os.path.join(checkout, "tests")
    try:
        return sorted(n for n in os.listdir(d) if SCENE_RE.match(n))
    except OSError:
        return []
