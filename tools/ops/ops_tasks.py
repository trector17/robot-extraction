"""Task board + agent activity log storage (ROOT/ops/tasks.json, activity.jsonl)."""
import os
import re
import time

from ops_common import append_jsonl, file_lock, ops_dir, read_json, write_json_atomic

STATUSES = ("todo", "doing", "blocked", "done")
LOG_KINDS = ("start", "progress", "done", "error", "asset", "note", "task")
ID_RE = re.compile(r"^[A-Za-z0-9_.\-]{1,64}$")


def activity_path(root):
    return os.path.join(ops_dir(root), "activity.jsonl")


def tasks_path(root):
    return os.path.join(ops_dir(root), "tasks.json")


def log_activity(root, agent, kind, msg, task=None, **extra):
    if kind not in LOG_KINDS:
        raise ValueError("kind must be one of " + ", ".join(LOG_KINDS))
    rec = {"ts": round(time.time(), 3), "agent": str(agent)[:64],
           "kind": kind, "msg": str(msg)[:2000]}
    if task:
        rec["task"] = str(task)[:64]
    for k, v in extra.items():
        if v is not None:
            rec[k] = v
    append_jsonl(activity_path(root), rec)
    return rec


def load_tasks(root):
    data = read_json(tasks_path(root), None)
    if not isinstance(data, dict) or not isinstance(data.get("tasks"), list):
        data = {"version": 1, "tasks": []}
    return data


def _next_id(tasks, agent):
    n = 1
    ids = {t.get("id") for t in tasks}
    base = re.sub(r"[^A-Za-z0-9_.\-]", "-", agent or "task")[:40]
    while "%s-%d" % (base, n) in ids:
        n += 1
    return "%s-%d" % (base, n)


def update_task(root, action, task_id=None, agent=None, title=None, note=None, log=True):
    """add | start | done | block | todo | remove. Returns the task dict.

    start/done/block on an unknown id create the task if a title is given.
    """
    if action not in ("add", "start", "done", "block", "todo", "remove"):
        raise ValueError("unknown action " + str(action))
    if task_id is not None and not ID_RE.match(str(task_id)):
        raise ValueError("bad task id (letters, digits, . _ - ; max 64)")
    path = tasks_path(root)
    now = round(time.time(), 3)
    with file_lock(path):
        data = load_tasks(root)
        tasks = data["tasks"]
        task = next((t for t in tasks if t.get("id") == task_id), None) if task_id else None
        if action == "remove":
            if not task:
                raise KeyError("no task " + str(task_id))
            tasks.remove(task)
        elif task is None:
            if action != "add" and not title:
                raise KeyError("no task %s (give --title to create it)" % task_id)
            if not title:
                raise ValueError("--title is required")
            task = {"id": task_id or _next_id(tasks, agent), "agent": agent or "unknown",
                    "title": str(title)[:300], "status": "todo", "created": now,
                    "updated": now, "note": ""}
            tasks.append(task)
        status = {"add": "todo", "todo": "todo", "start": "doing", "done": "done",
                  "block": "blocked"}.get(action)
        if action != "remove":
            if status and not (action == "add" and task.get("status") not in (None, "todo")):
                task["status"] = status
            if title:
                task["title"] = str(title)[:300]
            if agent:
                task["agent"] = agent
            if note is not None:
                task["note"] = str(note)[:1000]
            task["updated"] = now
            if status == "done":
                task["done_at"] = now
        write_json_atomic(path, data)
    if log:
        msg = "%s %s: %s" % ({"add": "added", "start": "started", "done": "finished",
                              "block": "BLOCKED", "todo": "reopened",
                              "remove": "removed"}[action], task["id"], task.get("title", ""))
        if note:
            msg += " (" + note + ")"
        log_activity(root, task.get("agent") or agent or "unknown", "task", msg,
                     task=task["id"], status=task.get("status"))
    return task


def board(root):
    """{"columns": {status: [tasks]}, "agents": [...]} newest first."""
    tasks = load_tasks(root)["tasks"]
    cols = {s: [] for s in STATUSES}
    for t in sorted(tasks, key=lambda t: -(t.get("updated") or 0)):
        cols.setdefault(t.get("status", "todo"), []).append(t)
    agents = sorted({t.get("agent", "?") for t in tasks})
    return {"columns": cols, "agents": agents, "total": len(tasks)}
