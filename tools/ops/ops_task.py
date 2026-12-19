#!/usr/bin/env python3
"""Agents: keep the swarm task board current (ROOT/ops/tasks.json).

  python tools/ops/ops_task.py add   --agent ui-hud --title "Heat bar tooltip" [--id hud-heat]
  python tools/ops/ops_task.py start --id hud-heat
  python tools/ops/ops_task.py block --id hud-heat --note "waiting on gfx palette"
  python tools/ops/ops_task.py done  --id hud-heat --note "commit abc123"
  python tools/ops/ops_task.py list  [--agent ui-hud]

start/done/block with an unknown --id create it when --title is given.
--agent defaults to the worktree folder name of the current directory.
"""
import argparse
import sys

from ops_common import detect_root, guess_agent
from ops_tasks import board, update_task


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("action", choices=["add", "start", "done", "block", "todo", "remove", "list"])
    ap.add_argument("--agent", default=None)
    ap.add_argument("--title", default=None)
    ap.add_argument("--id", dest="task_id", default=None)
    ap.add_argument("--note", default=None)
    ap.add_argument("--root", default=None)
    a = ap.parse_args(argv)
    root = a.root or detect_root()
    if a.action == "list":
        b = board(root)
        for status, tasks in b["columns"].items():
            for t in tasks:
                if a.agent and t.get("agent") != a.agent:
                    continue
                print("%-8s %-20s %-14s %s" % (status, t["id"], t.get("agent", ""), t.get("title", "")))
        return 0
    if a.action != "add" and not a.task_id:
        ap.error("--id is required for " + a.action)
    agent = a.agent or (guess_agent() if a.action == "add" or a.title else None)
    try:
        t = update_task(root, a.action, task_id=a.task_id, agent=agent, title=a.title, note=a.note)
    except (KeyError, ValueError) as e:
        print("error: %s" % (e.args[0] if e.args else e), file=sys.stderr)
        return 2
    print("%s %s [%s] %s" % (a.action, t["id"], t.get("status"), t.get("title", "")))
    return 0


if __name__ == "__main__":
    sys.exit(main())
