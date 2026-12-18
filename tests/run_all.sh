#!/usr/bin/env bash
# Runs every test scene in tests/ headless. Usage: tests/run_all.sh /path/to/godot
set -u
GODOT="${1:-godot}"
cd "$(dirname "$0")/.."
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
fail=0
for scene in tests/*_test.tscn; do
  echo "=== $scene"
  if ! timeout 180 "$GODOT" --headless --path . "res://$scene"; then
    echo "!!! $scene FAILED"
    fail=1
  fi
done
exit $fail
