# Pilot Bay walk

The 14-second review starts at the charge post, follows the orange pilot around
the assembly frame and ends by the technician in teal. The technician keeps
the handheld radio. The mechanic in the white helmet measures the current at
the post. This is a camera study of those three people in the real Pilot Bay
module. It runs outside the hub scene and has no interaction, live movement
controller, navigation, saved avatar selection or progression.

## Inputs

Use the [pilot](PILOT.md), [relay bench and technician](README.md) and
[charger and mechanic](GRID.md) instructions to generate the five external
models. Each set in the external directory should include the base GLB and
its `_lod1` and `_lod2` siblings. This scene itself displays the base level.
The separate location viewer can switch all five models together.

The skinned pilot faces +Z in Godot. The procedural avatar faces −Z. Both
use the same point and direction along the 16.40 m curve. Foot timing follows
distance at 1.16 m per cycle. The mechanic makes a single pass and stays at
the end of the clip. The radio check repeats on its own loop. For a still
with both the pilot and the radio in frame choose `relay`. The `grid` and
`aisle` cameras are fixed. The `follow` camera travels with the pilot.

## Verification and capture

Use an external working directory and separate user data. Run from the
repository root with Godot 4.8.

```sh
export XDG_DATA_HOME="$(mktemp -d)"
out=/tmp/bay-study
godot --headless --path . --import
godot --headless --path . res://tests/bay_route_review_test.tscn -- --models="$out/godot"
xvfb-run -a -s "-screen 0 1920x1080x24" godot --path . --windowed --resolution 1920x1080 --audio-driver Dummy \
  res://tests/visual/bay_route_review.tscn -- --gfx=high --models="$out/godot" --dir="$out/walk" --view=follow --frames=336 --fps=24
```

Without `--models` the test checks the camera, position, spacing and avatar
visibility using the baseline environment. With models supplied it also
checks clip assignment, repeatable seeking, station placement and handoff to
a manual camera. It measures distance to the stationary walkers and the
technician. This does not validate runtime collision or walker traffic.

The capture accepts `--variant=before` for the procedural pilot on the same
path with the review group hidden. The default is `--variant=after`. For a
single frame leave off the frame count and optionally pass `--time` in
seconds. Each named view has its own default time. Keep output folders
outside the project.
