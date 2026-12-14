#!/usr/bin/env bash
# Visual regression snapshots (C108). Local only: nothing here runs on GitHub.
# Renders the cases in tests/visual/snapshots.cfg with fixed seeds and cameras,
# then compares them pixel by pixel with tests/visual/baseline/.
#
# Usage: tests/visual/snapshot.sh <command> [case...]
#   shoot <out_dir> [case...]   render cases to <out_dir>
#   baseline [case...]          render cases straight into tests/visual/baseline/
#   compare [case...]           render to $SNAP_OUT/current, diff against the
#                               baseline, write $SNAP_OUT/report.{md,html} and
#                               $SNAP_OUT/diff/<case>.png; exit 1 on any FAIL
#   diff <baseline_dir> <current_dir> [out_dir]
#                               compare two folders of PNGs without rendering
#   accept [case...]            copy $SNAP_OUT/current/<case>.png into the
#                               baseline (after you checked the diff is intended)
#   list                        print the case names
# No case names = every case.
#
# Environment (defaults in brackets):
#   GODOT [godot]  SNAP_OUT [/tmp/scrapline-snapshots]  SNAP_RES [800x450]
#   SNAP_DRIVER [opengl3]  SNAP_FPS [30]  SNAP_RNG [1337]  SNAP_FRAMES [40]
#   SNAP_THRESHOLD [0.5]  percent of pixels allowed to change before FAIL
#   SNAP_TOLERANCE [16]   per-pixel channel difference (0-255) that counts as a change
# See docs/visual-snapshots.md.
set -u
cd "$(dirname "$0")/../.."
ROOT="$(pwd)"
GODOT="${GODOT:-godot}"
SNAP_OUT="${SNAP_OUT:-/tmp/scrapline-snapshots}"
SNAP_RES="${SNAP_RES:-800x450}"
SNAP_DRIVER="${SNAP_DRIVER:-opengl3}"
SNAP_FPS="${SNAP_FPS:-30}"
SNAP_RNG="${SNAP_RNG:-1337}"
SNAP_FRAMES="${SNAP_FRAMES:-40}"
SNAP_THRESHOLD="${SNAP_THRESHOLD:-0.5}"
SNAP_TOLERANCE="${SNAP_TOLERANCE:-16}"
CASES_FILE="$ROOT/tests/visual/snapshots.cfg"
BASELINE="$ROOT/tests/visual/baseline"

# All case names, or the ones asked for. pick_cases runs inside $(...), where
# an exit only leaves the subshell, so callers run check_cases first: it exits
# the script itself (status 2) on an unknown name, before anything renders.
case_args() { awk -v n="$1" '$1 == n { $1 = ""; sub(/^ +/, ""); print; exit }' "$CASES_FILE"; }
all_cases() { grep -vE '^[[:space:]]*(#|$)' "$CASES_FILE" | awk '{print $1}'; }
check_cases() {
	local c bad=0
	for c in "$@"; do
		if ! all_cases | grep -Fxq -- "$c"; then
			echo "unknown case: $c (see tests/visual/snapshots.cfg)" >&2; bad=1
		fi
	done
	[ $bad -eq 0 ] || exit 2
}
pick_cases() {
	if [ $# -eq 0 ]; then all_cases; return; fi
	printf '%s\n' "$@"
}

# Renders one case to <out_dir>/<case>.png. Returns non-zero if no PNG appeared.
shoot_one() {
	local name="$1" out="$2" args
	args="$(case_args "$name")"
	rm -f "$out/$name.png"
	# Run under xvfb when there is no display (cloud, SSH); use the real one otherwise.
	local wrap=()
	if [ -z "${DISPLAY:-}" ] && command -v xvfb-run >/dev/null; then
		wrap=(xvfb-run -a -s "-screen 0 1600x900x24")
	fi
	# Isolated, freshly wiped user data (Linux user:// lives under
	# $XDG_DATA_HOME): the developer's real HubState, Settings and Customize
	# saves must not leak into the render.
	local xdg; xdg="$(realpath -m "$out/.xdg-data")"
	rm -rf "$xdg"; mkdir -p "$xdg"
	# shellcheck disable=SC2086
	XDG_DATA_HOME="$xdg" timeout 400 "${wrap[@]}" "$GODOT" --path . --rendering-driver "$SNAP_DRIVER" --audio-driver Dummy \
		--fixed-fps "$SNAP_FPS" --disable-vsync --resolution "$SNAP_RES" \
		res://tests/visual/showcase.tscn -- $args --rng="$SNAP_RNG" --frames="$SNAP_FRAMES" \
		--out="$out/$name.png" >"$out/$name.log" 2>&1
	rm -rf "$xdg"
	if [ -f "$out/$name.png" ]; then
		echo "  shot  $name"
		rm -f "$out/$name.log"
	else
		echo "  FAILED to render $name (log: $out/$name.log)" >&2
		grep -E "SCRIPT ERROR|ERROR: .*res://" "$out/$name.log" | head -5 >&2
		return 1
	fi
}

shoot() {
	local out="$1"; shift
	mkdir -p "$out"
	local rc=0
	for c in $(pick_cases "$@"); do shoot_one "$c" "$out" || rc=1; done
	return $rc
}

run_diff() {
	local base="$1" cur="$2" out="$3"; shift 3
	local only
	only="$(echo "$@" | tr ' ' ',')"
	"$GODOT" --headless --path . --script res://tests/visual/snapshot_compare.gd -- \
		--baseline="$base" --current="$cur" --out="$out" \
		--threshold="$SNAP_THRESHOLD" --tolerance="$SNAP_TOLERANCE" --only="$only" 2>&1 \
		| grep -vE "^(Godot Engine|$)"
	return "${PIPESTATUS[0]}"
}

cmd="${1:-}"; shift || true
case "$cmd" in
	shoot)
		[ $# -ge 1 ] || { echo "usage: $0 shoot <out_dir> [case...]" >&2; exit 2; }
		check_cases "${@:2}"
		shoot "$@" ;;
	baseline)
		check_cases "$@"
		echo "Rendering baseline into tests/visual/baseline/ ($SNAP_RES, $SNAP_DRIVER)"
		shoot "$BASELINE" "$@" ;;
	compare)
		check_cases "$@"
		cur="$SNAP_OUT/current"
		rm -rf "$SNAP_OUT/diff"
		echo "Rendering current snapshots into $cur ($SNAP_RES, $SNAP_DRIVER)"
		shoot "$cur" "$@"
		run_diff "$BASELINE" "$cur" "$SNAP_OUT" $(pick_cases "$@") ;;
	diff)
		[ $# -ge 2 ] || { echo "usage: $0 diff <baseline_dir> <current_dir> [out_dir]" >&2; exit 2; }
		run_diff "$(realpath "$1")" "$(realpath "$2")" "$(realpath -m "${3:-$SNAP_OUT}")" ;;
	accept)
		check_cases "$@"
		for c in $(pick_cases "$@"); do
			if [ -f "$SNAP_OUT/current/$c.png" ]; then
				cp "$SNAP_OUT/current/$c.png" "$BASELINE/$c.png" && echo "  accepted $c"
			else
				echo "  no current shot for $c (run compare first)" >&2
			fi
		done ;;
	list) all_cases ;;
	*) sed -n '2,26p' "$0"; exit 2 ;;
esac
