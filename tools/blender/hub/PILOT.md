# Pilot avatar study

The unhelmeted pilot wears orange coveralls, a link harness, fingerless gloves and a headset. The studio asset and optional Pilot Bay comparison live outside the shipped game. This study covers one adult appearance. It does not replace character creation, locomotion or saved profiles.

## Build the asset

Use Blender 4.3.2 with NumPy and Pillow. The [shift technician source](README.md) supplies a base pattern for the jacket, gloves, trousers and boots. The pilot generator reads that file, re-cuts and dyes the suit, builds a different head and rig and writes a separate packed file. Keep all generated art outside the checkout.

```sh
out=/absolute/path/to/review
blender -b --factory-startup -t 1 --python-exit-code 1 -P tools/blender/hub/build.py -- --output "$out/shift_tech.blend"
blender -b -t 1 --disable-autoexec "$out/shift_tech.blend" --python-exit-code 1 -P tools/blender/hub/pilot.py -- --output "$out/pilot.blend"
blender -b -t 1 --disable-autoexec "$out/pilot.blend" --python-exit-code 1 -P tools/blender/hub/test_pilot.py
```

The model faces −Y in Blender and +Z in Godot. The feet rest on the origin plane. All three detail levels have one skinned mesh, 26 joints and the same three looping clips at 24 fps.

| Collection | Triangles | Surfaces | Material source |
| --- | ---: | ---: | --- |
| ASSET | 47,266 | 22 | Packed skin, iris, hair and fabric maps plus solid colours |
| LOD1 | 13,016 | 3 | Vertex colours |
| LOD2 | 5,510 | 2 | Vertex colours |

| Clip | Duration | Motion |
| --- | ---: | --- |
| `Preflight` | 8 s | Glance in both directions, nod, blink and return to the initial pose. Start at frame 0 for a clear portrait. |
| `At_Rest` | 6 s | Quiet breathing, weight transfer and blinks with both hands empty. |
| `Pilot_Walk` | 1 s | In-place stride. Advance the parent along local +Z at 1.16 m/s at normal playback speed. The right heel strikes at 0 s and the left at 0.5 s. |

The face uses a continuous, shaped jaw, lips, cheeks and nose with painted skin, swept locks and eyes with independently skinned gaze, lids and brows. The Blender test samples 1,089 poses, measuring the eye opening during blinks, boot contact, support-foot slip, counter-swing, knee flexion and loop seams. It also checks mesh budgets, packed images, skin UV area, materials and weights.

## Compare in the Pilot Bay

With the shared Blender review tools available, export the three levels to an external directory. In the optional review scene, the original procedural player and the imported pilot stand on the same mark in front of the public link pods. Both variants share the camera, frozen bystanders and queue lighting. Use a separate data directory for the game's startup profile.

```sh
python3 tools/blender/review.py "$out/pilot.blend" --out "$out/godot" --threads 1 --require-clip Preflight --require-clip At_Rest --require-clip Pilot_Walk
export XDG_DATA_HOME="$(mktemp -d)"
godot --headless --path . --import
godot --headless --path . res://tests/pilot_field_review_test.tscn -- --models="$out/godot" --gfx=high
xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --audio-driver Dummy --windowed --resolution 1280x720 res://tests/visual/pilot_field_review.tscn -- --models="$out/godot" --dir="$out/field" --view=all --variant=both --gfx=high
```

The baseline test runs without `--models`. Choose `full`, `medium`, `portrait`, `profile` or `back` for an individual view. Use `--lighting=bay` to turn off the queue lights for both variants. Use `--view=portrait --variant=after --clip=Preflight --time=0 --frames=192 --fps=24` for a numbered sequence of the face animation.

See the [Pilot Bay walk](BAY_WALK.md) for a moving view with all three people and both workstations.
