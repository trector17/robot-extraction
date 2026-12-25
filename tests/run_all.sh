#!/usr/bin/env bash
# Runs every test scene in tests/ headless.
#   tests/run_all.sh /path/to/godot            all suites
#   tests/run_all.sh /path/to/godot 2/3        shard 2 of 3 (see AGENTS.md section 4)
# Shards are balanced by run time: the slow suites below are dealt out first,
# one to each shard in turn, then every other suite in turn. Each shard prints
# the same "=== scene" and "!!! scene FAILED" lines as a full run.
set -u
GODOT="${1:-godot}"
SHARD="${2:-}"
cd "$(dirname "$0")/.."
# Suites that take more than about a minute alone (update when that changes).
SLOW="garage raid_container_reach deploy_test hub_test world_gen c84_loadout_bag hud_layering raid_water_shot companion_test pilot_cam_refit director_test"
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
scenes=()
slow=()
rest=()
for scene in tests/*_test.tscn; do
  name="$(basename "$scene" .tscn)"; name="${name%_test}"
  [[ " $SLOW " == *" $name "* || " $SLOW " == *" ${name}_test "* ]] && slow+=("$scene") || rest+=("$scene")
done
i=0
for scene in "${slow[@]}" "${rest[@]}"; do
  if [[ -z "$SHARD" ]]; then
    scenes+=("$scene")
  else
    n="${SHARD#*/}"; k="${SHARD%/*}"
    [[ $(( i % n + 1 )) -eq $k ]] && scenes+=("$scene")
  fi
  i=$(( i + 1 ))
done
fail=0
for scene in "${scenes[@]}"; do
  echo "=== $scene"
  if ! timeout 180 "$GODOT" --headless --path . "res://$scene"; then
    echo "!!! $scene FAILED"
    fail=1
  fi
done
exit $fail
