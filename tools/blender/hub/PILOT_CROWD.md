# Pilot Bay pedestrian study

This optional extension of the [moving bay](MOVING_BAY.md) replaces the three background walkers with pilots in moss, navy and bone. Their positions, turns and waits come from the same recorded controllers. The orange pilot, radio technician, mechanic, equipment, camera and all station clocks use the parent scene unchanged.

The three pilots share one middle-detail mesh, its skin and the imported animation tracks. Each has an independent skeleton and clock. The shared mesh has 13,016 triangles and three surfaces. Drawing all three submits 39,048 triangles across nine surface instances before additional passes such as shadows. The count describes geometry only. Frame time depends on the renderer.

The [appearance helper](../../../tests/visual/pilot_appearance.md) supplies the game swatches and jacket mask. One 8 × 1 nearest-filtered colour strip per pilot multiplies the cloth material's vertex colours. White leaves existing gear paint intact. The other samples cover skin, brows, lip seam, two hair shades and jacket. Headset lights and hardware reuse their original materials. The scene creates no copies of the near pilot's large textures.

## Timing

Each walker has a slightly different stature, stride phase and idle clock. The walk phase follows travelled distance at 1.16 m per cycle scaled by stature. A 0.30 s speed window blends the empty-handed `At_Rest` and `Pilot_Walk` poses across arrivals and departures. Both clips are sampled by local time. Seeking backwards resets channels that could retain facial animation from the preceding pose.

## Verify and capture

Use the five [walk](BAY_WALK.md) models plus `pilot_lod1.glb` from the same export. Keep the models and frames outside the project. This example shows the sweeper crossing and the passing pilot in the first four seconds.

```sh
export XDG_DATA_HOME="$(mktemp -d)"
models=/absolute/path/to/models
out="$(mktemp -d)"
godot --headless --path . --import
godot --headless --path . res://tests/pilot_crowd_review_test.tscn -- --models="$models"
xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --audio-driver Dummy --windowed --resolution 1280x720 \
  res://tests/visual/pilot_crowd_review.tscn -- --models="$models" --dir="$out/crowd" --gfx=high --traffic=pass --view=follow --time=0 --frames=96 --fps=24
```

Use the identical command with `moving_bay_review.tscn` and a fresh output directory to see the original bystanders with the same three leads. Both scenes accept `--traffic=frozen|moving|pass` and `--view=follow|grid|aisle|relay`.

For an embedded comparison, add `res://tests/visual/pilot_crowd_review.tscn` under a host. Call `stage(models)`, check for `OK`, then call `set_traffic(mode)`, `set_view(view)` and `seek_route(seconds)`. Pass `false` as the second seek argument for a custom camera. Call `set_crowd(false)` to see only the original walkers alongside the new main cast. Use `set_crowd(true)` to restore the replacements. The wider `set_proposed(false)` toggle still restores the original cast. Pedestrian roots have no `review_asset` tag, leaving the main pilot's appearance and detail controls independent.

The test checks each turn and position at 24 Hz, idle transitions, stride distance, seek repeatability, resource sharing, absence of hand radios and colour agreement with the standing model. Omitting `--models` exercises the fallback with the existing walkers. Neither mode changes a saved profile.

The [timed departure study](TIMED_BAY.md) adds two lanes to the relay and tests when the pilot can leave while the room stays in motion.
