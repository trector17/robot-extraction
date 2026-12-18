#!/usr/bin/env bash
# Renders every showcase view to <out_dir> for a visual check.
# Usage: tests/visual/shoot_all.sh <godot-binary> [out_dir] [scene...]
set -u
GODOT="${1:?godot binary}"
OUT="${2:-/tmp/shots}"
shift 2 2>/dev/null || shift $#
SCENES=("$@")
[ ${#SCENES[@]} -eq 0 ] && SCENES=(robots legs weapons fx deploy hub)
mkdir -p "$OUT"
cd "$(dirname "$0")/../.."
if [ -f /opt/lavapipe/lvp_icd.json ] && [ -z "${VK_ICD_FILENAMES:-}" ]; then
	export VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json
fi
for s in "${SCENES[@]}"; do
	timeout 400 xvfb-run -a -s "-screen 0 1600x900x24" "$GODOT" --path . --resolution 1280x720 \
		res://tests/visual/showcase.tscn -- --scene="$s" --out="$OUT/$s.png" 2>&1 | grep -E "saved|SCRIPT ERROR|ERROR: .*res://" | head -5
done
