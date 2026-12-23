# Pilot Bay traffic study

This optional scene extends the [bay walk](BAY_WALK.md) outside gameplay. The five model files, station positions, pilot walk timing, technician's radio and mechanic's inspection are shared with that study.

The scene samples the Pilot Bay module's own three waypoint walkers and sweeper at 60 Hz. The builder supplies their initial positions, outfits, waits and seeded decisions. The preview records joint transforms, brush rotation and beacon brightness, then interpolates between samples for deterministic seeks. Waiting pilots breathe at the usual rate with stable phases. The scene omits timed speech bubbles and leaves pod swaps, announcements, input, scoring and saves disabled.

## Capture

Use Godot 4.8 and a clean external output directory. The inherited capture refuses to overwrite existing frames. Set `models` to the directory of the five external GLBs.

```sh
export XDG_DATA_HOME="$(mktemp -d)"
models=/absolute/path/to/models
out="$(mktemp -d)"
godot --headless --path . --import
godot --headless --path . res://tests/moving_bay_review_test.tscn -- --models="$models"
xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --audio-driver Dummy --windowed --resolution 1280x720 \
  res://tests/visual/moving_bay_review.tscn -- --models="$models" --dir="$out/pass" --gfx=high --traffic=pass --view=follow --time=0 --frames=96 --fps=24
```

* `--traffic=frozen` leaves background actors on their original marks.
* `--traffic=moving` starts the room clock at zero on the original curve. This is the default.
* `--traffic=pass` starts the same room clock 14 seconds later. The pilot takes the west side of the aisle to pass the sweeper and rejoins the original route near the relay bench.

Choose `follow`, `grid`, `aisle` or `relay` for `--view`. In `pass` the fixed `grid` camera moves west to frame the pilot and the sweeper together. The wider `aisle` camera opens at 6.88 s with space below the pilot’s boots, the sweeper behind the pilot and a walker coming from the right. The performer comparison `--variant=before|after` is independent of the traffic setting. When embedded, call `stage(models)`, `set_traffic(mode)`, `set_view(view)` and `seek_route(seconds)`. Supply `false` as the second seek argument to retain a custom camera.

## What the test covers

The headless test registers only the room's static bodies and checks that the assembly frame actually blocks a probe. It sweeps the existing pilot capsule against its collision mask along the walk. Separate ground-plane estimates use a 0.45 m personal radius for people, a 0.82 m circle around the sweeper including its brushes, and projected boxes for the existing solids and new equipment. These are conservative allowances for this study. The visitor's capsule is the game's actual collision shape. The bystanders are visual actors.

Without `--models`, the test still checks the room, route and camera. With models, it also follows the moving operators' hip joints, checks the equipment footprints and verifies repeatable clip times. The demonstration covers a fixed timeline. It introduces no runtime avoidance or navigation rules.

## Recorded clearances

With the five review models, Godot 4.8 sampled 841 poses per take. The pilot capsule cleared the current static collision bodies on every segment. The following distances are minimum horizontal gaps in metres after subtracting the allowances above.

| Room and path | Path length | Pedestrian | Sweeper | Station operator | Equipment | Static boxes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Frozen, original path | 16.40 | 0.49 | 9.49 | 0.69 | 1.67 | 2.64 |
| Moving, original path | 16.40 | 0.76 | 8.01 | 0.69 | 1.67 | 2.64 |
| 14 s later, original path, test only | 16.40 | 0.49 | −1.13 | 0.69 | 1.67 | 2.64 |
| 14 s later, west pass | 17.51 | 0.52 | 0.32 | 0.69 | 1.67 | 2.73 |

Starting 14 seconds later puts the sweeper just 0.14 m from the pilot's centre at 1.85 s on the original curve. The west pass adds 1.11 m, keeps the same endpoints and uses the inherited distance-based foot timing. The closest passing pedestrian occurs at 3.02 s. Background traffic also clears the station equipment and operators by at least 2.72 m over these takes.

For the short shot, use the first four seconds of `pass`. The sweeper is in frame at 1 s and a moving pedestrian first enters the follow camera at 2.40 s. Across the full 14 seconds, a moving walker's head lies inside the camera frustum for 6.52 s in `pass` and 2.57 s in `moving`. Frustum membership measures framing only. It cannot detect occlusion by rendered props.
