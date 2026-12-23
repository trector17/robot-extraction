# Two lanes to the relay

This optional [Pilot Bay crowd study](PILOT_CROWD.md) starts the pilot at different times while the room stays in motion. Watch for the navy pilot at the assembly frame, then follow the orange pilot around the turn to the technician with the raised radio. Each crossing takes 14 seconds and uses the same start and finish.

| Room time at departure | Route | Length | Mean speed |
| --- | --- | ---: | ---: |
| Ticks 0 through 389 | West aisle | 17.51 m | 1.25 m/s |
| Ticks 390 through 840 | East aisle beside the assembly frame | 16.02 m | 1.14 m/s |

The room recording spans 28 seconds at 60 Hz. The change at 6.50 s keeps both the pilot and the camera's line to the pilot clear of passing walkers in this recording. The brush and pedestrians run on room time. Stride and framing use time since departure. The camera eases around the turn on the east and shifts outside the waiting walker's path on the west. No route is assigned to the playable pilot or to NPCs.

## Watch the change

Use the five [walk](BAY_WALK.md) models plus `pilot_lod1.glb` from the same export. Keep both the models and output outside the checkout. These two takes leave one physics tick apart.

```sh
export XDG_DATA_HOME="$(mktemp -d)"
models=/absolute/path/to/models
out="$(mktemp -d)"
godot --headless --path . --import
for start in 6.4833333333 6.5; do
  xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --audio-driver Dummy --windowed --resolution 1280x720 \
    res://tests/visual/timed_bay_review.tscn -- --models="$models" --dir="$out/$start" --gfx=high \
    --departure="$start" --view=follow --time=0 --frames=336 --fps=24
done
```

The capture accepts a finite `--departure` from 0 to 14 s inclusive and rounds it to the nearest tick. The default is 10 s. Use only the follow camera and omit `--traffic`. The earlier [moving bay](MOVING_BAY.md) keeps its original three traffic modes and four shots.

For a host scene call `stage(models)` and check for `OK`, then call `set_departure(seconds)` and check again. A valid change resets the follow shot to the start. An invalid value keeps the current take. Scrub with `seek_route(seconds)` or use `seek_route(seconds, false)` to keep a custom camera. The crowd and main cast toggles are inherited.

## Check clearance

```sh
godot --headless --path . res://tests/timed_bay_review_test.tscn
godot --headless --path . res://tests/timed_bay_review_test.tscn -- --models="$models" --all-starts
```

The quick test uses nine starts, including both sides of the switch. The longer run checks all 841 possible starting ticks. Both check the pilot capsule against the room along each step, sample offsets from fixtures and check stride, camera steps, headroom and rewind behaviour. With the models present they also check the two crew members and imported equipment.

The traffic check measures closest approach over each 1/60 s segment of relative motion on the floor. It subtracts 0.45 m per person and 0.82 m for the brush. At each tick it also measures the distance of each walker from the camera-to-pilot segment, less 0.45 m. Across all starts in the recorded room the smallest remaining gaps were 0.56 m to the brush, 0.37 m to a walker and 0.43 m along the sightline. At a 10 s departure the west route alone would overlap a pedestrian.

These measurements describe one set of recorded movements. They do not test dynamic pathfinding, every animated limb, occlusion by every object, or unrecorded traffic patterns.
