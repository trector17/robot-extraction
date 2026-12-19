"""Shared helpers for the Scrapline ops dashboard (stdlib only).

Root detection, file locking, atomic JSON writes and JSONL appends used by
both the server and the agent CLIs (ops_log.py, ops_task.py).
"""
import contextlib
import json
import os
import subprocess
import sys
import time

IS_WINDOWS = os.name == "nt"
HERE = os.path.dirname(os.path.abspath(__file__))

if IS_WINDOWS:
    import msvcrt
else:
    import fcntl

# Hide console windows for every child process on Windows (Tyler plays the
# game on the same machine; no flashing terminals).
NO_WINDOW = 0x08000000 if IS_WINDOWS else 0


def checkout_of_script():
    """The git checkout that contains tools/ops/ (two levels up)."""
    return os.path.dirname(os.path.dirname(HERE))


def detect_root(start=None):
    """ROOT = parent of the checkout; for worktrees/<name> it is worktrees/.. .

    Override with the OPS_ROOT environment variable.
    """
    env = os.environ.get("OPS_ROOT")
    if env:
        return os.path.abspath(env)
    checkout = os.path.abspath(start or checkout_of_script())
    parent = os.path.dirname(checkout)
    if os.path.basename(parent).lower() == "worktrees":
        return os.path.dirname(parent)
    return parent


def ops_dir(root):
    d = os.path.join(root, "ops")
    os.makedirs(d, exist_ok=True)
    return d


@contextlib.contextmanager
def file_lock(path, timeout=10.0):
    """Cross-process exclusive lock using a sidecar ``<path>.lock`` file."""
    lock_path = path + ".lock"
    os.makedirs(os.path.dirname(lock_path) or ".", exist_ok=True)
    fd = os.open(lock_path, os.O_RDWR | os.O_CREAT, 0o644)
    deadline = time.time() + timeout
    try:
        while True:
            try:
                if IS_WINDOWS:
                    os.lseek(fd, 0, os.SEEK_SET)
                    msvcrt.locking(fd, msvcrt.LK_NBLCK, 1)
                else:
                    fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except OSError:
                if time.time() > deadline:
                    raise TimeoutError("could not lock " + lock_path)
                time.sleep(0.02)
        yield
    finally:
        try:
            if IS_WINDOWS:
                os.lseek(fd, 0, os.SEEK_SET)
                msvcrt.locking(fd, msvcrt.LK_UNLCK, 1)
            else:
                fcntl.flock(fd, fcntl.LOCK_UN)
        except OSError:
            pass
        os.close(fd)


def append_jsonl(path, record):
    """Append one JSON object as a line, safe for concurrent writers."""
    line = json.dumps(record, ensure_ascii=False) + "\n"
    with file_lock(path):
        with open(path, "a", encoding="utf-8", newline="\n") as f:
            f.write(line)
            f.flush()


def read_json(path, default=None):
    try:
        with open(path, "r", encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def write_json_atomic(path, data):
    tmp = "%s.tmp-%d" % (path, os.getpid())
    with open(tmp, "w", encoding="utf-8", newline="\n") as f:
        json.dump(data, f, indent=1, ensure_ascii=False)
    for attempt in range(20):
        try:
            os.replace(tmp, path)
            return
        except PermissionError:  # Windows: reader has it open; retry briefly
            time.sleep(0.05)
    os.replace(tmp, path)


def read_jsonl_tail(path, max_lines=500, max_bytes=512 * 1024):
    """Last ``max_lines`` parsed records of a JSONL file (bad lines skipped)."""
    try:
        with open(path, "rb") as f:
            f.seek(0, os.SEEK_END)
            size = f.tell()
            f.seek(max(0, size - max_bytes))
            data = f.read()
    except OSError:
        return []
    lines = data.decode("utf-8", "replace").splitlines()
    if size > max_bytes and lines:
        lines = lines[1:]  # first line probably partial
    out = []
    for ln in lines[-max_lines:]:
        ln = ln.strip()
        if not ln:
            continue
        try:
            rec = json.loads(ln)
        except ValueError:
            continue
        if isinstance(rec, dict):
            out.append(rec)
    return out


def run(cmd, cwd=None, timeout=30):
    """Run a short command, return (rc, stdout). Never raises for rc != 0."""
    try:
        p = subprocess.run(cmd, cwd=cwd, stdout=subprocess.PIPE,
                           stderr=subprocess.PIPE, timeout=timeout,
                           creationflags=NO_WINDOW, stdin=subprocess.DEVNULL)
        return p.returncode, p.stdout.decode("utf-8", "replace")
    except (OSError, subprocess.TimeoutExpired) as e:
        return -1, str(e)


def guess_agent(cwd=None):
    """Agent name from a cwd inside worktrees/<name>/ (else 'main' / 'unknown')."""
    p = os.path.abspath(cwd or os.getcwd())
    parts = p.replace("\\", "/").split("/")
    for i, part in enumerate(parts[:-1]):
        if part.lower() == "worktrees":
            return parts[i + 1]
    if "Source" in parts:
        return "main"
    return os.environ.get("OPS_AGENT", "unknown")


def eprint(*a):
    print(*a, file=sys.stderr)
