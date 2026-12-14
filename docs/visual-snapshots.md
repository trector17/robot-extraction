# Visual regression snapshots (C108)

A local check that renders a fixed set of scenes and compares them pixel by
pixel with committed baseline images. Use it before and after a change to
models, materials, lighting, VFX or the hub to see exactly what moved, and to
catch looks you did not mean to change.

It is **local only**. Nothing runs on GitHub Actions (no workflow is added),
so it costs nothing to keep.

## Quick start

```bash
# 1. Render every case and compare with tests/visual/baseline/
GODOT=/path/to/godot tests/visual/snapshot.sh compare

# 2. Open the report
xdg-open /tmp/scrapline-snapshots/report.html      # macOS: open, Windows: start

# 3. If a change is intended, accept the new render as the baseline and commit it
tests/visual/snapshot.sh accept robots hub
git add tests/visual/baseline/ && git commit -m "Re-baseline robots and hub snapshots"
```

Pass case names to work on a subset: `tests/visual/snapshot.sh compare robots fx`.
`tests/visual/snapshot.sh list` prints the cases. A full run of 13 cases takes
about 9 minutes on a shared 4-core cloud box with software rendering (the hub
alone is about 2 minutes), much less on a real GPU. The `diff` step itself
takes a few seconds.

## Commands

| Command | What it does |
|---|---|
| `compare [case...]` | Renders to `$SNAP_OUT/current/`, compares with the baseline, writes the report and diff images. Exit code 1 if any case is FAIL or MISSING. |
| `baseline [case...]` | Renders straight into `tests/visual/baseline/` (full re-baseline, for example on a new machine). |
| `accept [case...]` | Copies the last `compare` render of those cases into the baseline. |
| `diff <baseline_dir> <current_dir> [out_dir]` | Compares two folders of PNGs without rendering (for example two `shoot` runs from different branches). |
| `shoot <out_dir> [case...]` | Renders only. |
| `list` | Prints the case names. |

## What makes a snapshot repeatable

Each case is one line in `tests/visual/snapshots.cfg`: a name plus arguments
for the existing showcase harness (`tests/visual/showcase.tscn`, the same one
`tests/visual/shoot_all.sh` uses). The script adds:

- **Fixed camera**: `--cam` / `--look` in the case line (hub, garage and
  deploy use their own in-game camera, which is fixed for a given seed).
- **Fixed seeds**: `--seed` fixes a deploy map layout; `--rng` (from
  `SNAP_RNG`, default 1337) seeds Godot's global RNG, so particles, scatter and
  idle animation that use `randf()` repeat.
- **Fixed time**: `--fixed-fps 30` makes every frame step exactly 1/30 s, and
  each shot is taken after `SNAP_FRAMES` (40) frames. Lighting is the showcase
  default (15:00, clear) unless the case sets `--hour` / `--weather`.
- **Fixed output**: `--resolution 800x450`, `--rendering-driver opengl3`
  (the Compatibility renderer: low memory, and it runs under xvfb with Mesa).
- **Clean saves**: each render runs with its own freshly wiped
  `XDG_DATA_HOME` (`<out_dir>/.xdg-data`, deleted afterwards), so your real
  hub progress, settings and customisation never leak into a snapshot.

With these, two runs on the same machine give identical pixels (checked for
the robots case: 0 changed pixels). A few effects still read the wall clock
(`Time.get_ticks_msec()`, for example pickup spin and extract beacons), so a
case that shows them can drift by a few pixels; the threshold absorbs that.

## Reading the report

`$SNAP_OUT` defaults to `/tmp/scrapline-snapshots/`:

- `report.html`: summary table, then one card per case (failures first) with
  the diff image.
- `report.md`, `report.json`: the same numbers for pasting into a PR or for
  scripts.
- `diff/<case>.png`: three panels, **baseline | current | changed pixels**.
  The third panel is the current frame in dim grey with changed pixels painted
  red (small change) to yellow (big change). A magenta box marks the area that
  changed on all three panels.

Per case it reports:

| Column | Meaning |
|---|---|
| Changed px | Share of pixels where any colour channel moved by more than the tolerance. This is what PASS/FAIL uses. |
| Mean delta | Average per-pixel difference (0-255) over the whole image. Catches a global shift (exposure, fog, colour grade) that stays under the tolerance. |
| Max delta | The biggest single-pixel change. |
| Changed area | Bounding box (x,y width x height) of the changed pixels. |

Statuses: **PASS**, **FAIL** (over threshold, or the image size changed),
**NEW** (no baseline yet: run `accept`), **MISSING** (the render crashed; the
Godot log is left at `$SNAP_OUT/current/<case>.log`).

## Settings

| Variable | Default | Meaning |
|---|---|---|
| `GODOT` | `godot` | Godot 4.8 binary. |
| `SNAP_THRESHOLD` | `0.5` | Percent of pixels allowed to change before a case FAILs. |
| `SNAP_TOLERANCE` | `16` | Per-channel difference (0-255) below which a pixel counts as unchanged. Absorbs dithering and driver rounding. |
| `SNAP_RES` | `800x450` | Render size. Changing it means re-baselining. |
| `SNAP_DRIVER` | `opengl3` | Rendering driver. `vulkan` matches Forward+ looks (SSR, volumetric fog) but uses far more memory under software rendering; baselines must come from the same driver. |
| `SNAP_FPS`, `SNAP_FRAMES`, `SNAP_RNG` | `30`, `40`, `1337` | Fixed frame step, frames before capture, global RNG seed. |
| `SNAP_OUT` | `/tmp/scrapline-snapshots` | Where renders, diffs and reports go. |

## Baselines are per machine type

Different GPUs and drivers round differently, so a baseline only matches the
same kind of machine. The committed baseline in `tests/visual/baseline/` was
rendered in the cloud dev container (Mesa llvmpipe through xvfb, OpenGL 3,
800x450). On a desktop GPU, render your own once with
`tests/visual/snapshot.sh baseline` before the change you want to check, then
`compare` after it; or keep a local baseline folder and use the `diff` command.

## Adding a case

Add a line to `tests/visual/snapshots.cfg` with any `showcase.gd` arguments
(see the header of `tests/visual/showcase.gd` for the list: `--scene`,
`--cam`, `--look`, `--seed`, `--hour`, `--weather`, `--only`, `--open`, ...),
then `tests/visual/snapshot.sh compare <name>` (it shows NEW) and
`tests/visual/snapshot.sh accept <name>`. Commit the PNG with the line.
`tests/snapshot_diff_test.tscn` checks that every case has a baseline.

## Files

- `tests/visual/snapshot.sh`: the command line.
- `tests/visual/snapshots.cfg`: the cases.
- `tests/visual/baseline/`: committed baseline PNGs.
- `tests/visual/snapshot_diff.gd`: pixel comparison and diff image.
- `tests/visual/snapshot_compare.gd`: headless report writer
  (`godot --headless --script`).
- `tests/visual/showcase.gd`: renders each case (`--rng` added for C108).
- `tests/snapshot_diff_test.tscn`: headless test of the comparison and report.
