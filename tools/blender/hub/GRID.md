# Charging post 04

The north Pilot Bay study pairs a live-line mechanic with an insulated test loop. It runs only in the review scenes. There are no deployment, gameplay or save-system changes. The two models use metres, face −Y in Blender and point along +Z after glTF import.

## Build outside the checkout

Use Blender 4.3.2 with NumPy and Pillow. The [technician generator](README.md) supplies the starting workwear and skeleton. The mechanic generator opens that model, reuses the sewn panels and UVs, fits a different sleeve, glove, helmet and service kit, and saves a separate file. Both outputs have a packed hero mesh and two independent distance levels.

```sh
out=/absolute/path/to/review
blender -b --factory-startup -t 1 --python-exit-code 1 -P tools/blender/hub/build.py -- --output "$out/shift_tech.blend"
blender -b -t 1 --disable-autoexec "$out/shift_tech.blend" --python-exit-code 1 -P tools/blender/hub/grid_mechanic.py -- --output "$out/grid_mechanic.blend"
blender -b --factory-startup -t 1 --python-exit-code 1 -P tools/blender/hub/charge_post.py -- --output "$out/charge_post.blend"
blender -b -t 1 --disable-autoexec "$out/grid_mechanic.blend" --python-exit-code 1 -P tools/blender/hub/test_grid.py -- --post "$out/charge_post.blend"
```

| Geometry | ASSET | LOD1 | LOD2 |
| --- | ---: | ---: | ---: |
| Mechanic triangles | 26,198 | 5,742 | 2,770 |
| Mechanic surfaces | 13 | 3 | 2 |
| Post triangles | 11,376 | 3,202 | 1,260 |
| Post surfaces | 12 | 3 | 2 |

## Motion and contact

The 20-joint rigs use baked local transforms sampled at 24 fps. In Blender, place the post at (−1.22, −0.055, 0) relative to the mechanic's origin. The expected sensor centre is (−0.556, −0.35, 1.32). Scrub to frame 102 to see the fork on the cable.

- `Grid_Rounds` is a single 9.25 s crossing. The mechanic brakes into a two-foot stance, grasps the belt meter, raises the fork around the wire, reads the display, returns the tool and walks on. The hand holds the cable position from frames 98 through 130. Replay returns to the start.
- `Line_Walk` loops in place over 26 frames. Advance the character 0.99 m per loop for a planted stride in the world.
- `Off_Duty` loops over 6 s with a weight shift, breathing, head scan and relaxed hands. The meter stays in its cradle in both loops.

The Blender checks sample all three takes on every rig. They check tread contact, horizontal foot slip, knee travel, arm swing, grip, stowage, pouch movement, loop seams, cable clearance, skin weights and geometry budgets.

## Godot comparison

With the shared Blender review tools available, export all six GLBs to the same external directory. The test scene uses the full Pilot Bay builder with the pilot, original lights, frozen actors and assembly frame. Use an isolated data directory for the game's startup profiles.

```sh
python3 tools/blender/review.py "$out/grid_mechanic.blend" --out "$out/godot" --threads 1 --require-clip Grid_Rounds --require-clip Line_Walk --require-clip Off_Duty
python3 tools/blender/review.py "$out/charge_post.blend" --out "$out/godot" --threads 1
export XDG_DATA_HOME="$(mktemp -d)"
godot --headless --path . --import
godot --headless --path . res://tests/grid_field_review_test.tscn -- --models="$out/godot" --gfx=high
xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --audio-driver Dummy --resolution 1280x720 --windowed res://tests/visual/grid_field_review.tscn -- --models="$out/godot" --dir="$out/field" --view=all --variant=both --gfx=high
```

The baseline test also runs without `--models`. Views are `player`, `hero`, `meter` and `walk`. Set `--lighting=bay` to disable the proposed task lights. Replace the view and variant flags with `--view=walk --variant=after --clip=Grid_Rounds --time=0 --frames=222 --fps=24` to sample the entire crossing as numbered PNGs.
