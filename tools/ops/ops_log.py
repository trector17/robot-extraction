#!/usr/bin/env python3
"""Agents: report what you are doing to the ops dashboard.

  python tools/ops/ops_log.py --agent ui-hud --kind start "Reworking the HUD heat bar"
  python tools/ops/ops_log.py --kind progress "heat bar done, wiring tooltip" --task ui-hud-2
  python tools/ops/ops_log.py --kind asset "art/ui/heat_icon.png (64x64 icon)"
  python tools/ops/ops_log.py --kind done "HUD heat bar merged-ready"

--agent defaults to the worktree folder name of the current directory.
Appends one JSON line to ROOT/ops/activity.jsonl (locked, safe to run in parallel).
"""
import argparse
import sys

from ops_common import detect_root, guess_agent
from ops_tasks import LOG_KINDS, log_activity


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("message", nargs="+")
    ap.add_argument("--agent", default=None)
    ap.add_argument("--kind", default="progress", choices=LOG_KINDS)
    ap.add_argument("--task", default=None)
    ap.add_argument("--root", default=None, help="ROOT folder (default: auto)")
    a = ap.parse_args(argv)
    root = a.root or detect_root()
    rec = log_activity(root, a.agent or guess_agent(), a.kind, " ".join(a.message), task=a.task)
    print("logged [%s] %s: %s" % (rec["kind"], rec["agent"], rec["msg"]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
