# Rustfield yard salvage

Generate the RF-17 forklift, P-044 steel stillage and RFYU 205117 freight
container from the repository root. These scripts use Blender 4.3.2 with
NumPy and Pillow available in Blender's Python environment. The lift and
stillage use DejaVu Sans Condensed Bold when available on Debian. They
fall back to the bundled Barlow Condensed Black in `art/barlow`, which
the freight container uses for its stencils.

Each output includes its own packed UV textures. Save generated files
outside the project to keep the artwork separate from game imports.

```sh
blender -b --factory-startup -t 1 --python-exit-code 1 -P tools/blender/rustfield/build.py -- --output /tmp/yard_lift.blend
blender -b --factory-startup -t 1 --python-exit-code 1 -P tools/blender/rustfield/build.py -- --pallet --output /tmp/salvage_pallet.blend
blender -b --factory-startup -t 1 --python-exit-code 1 -P tools/blender/rustfield/freight.py -- --output /tmp/freight.blend
blender -b --factory-startup -t 1 --python-exit-code 1 -P tools/blender/rustfield/test_props.py -- /tmp
```

The last command checks the three files, including packed textures, mesh
counts, ground pivots and freight dimensions. It tests the fit of each
stillage level on the corresponding forklift, then offsets the load by
105 mm to verify that the pocket walls stop misaligned blades.

Append `--preview /tmp/preview.png` to a `build.py` command for a quick
Cycles inspection. Add `--rear` to check the back. The camera, lights
and temporary floor are created after the model is saved.

## Placing the load

All models use metres, +Z up, front facing −Y. Use the `ASSET` collection
for close views, or unhide and export `LOD1` or `LOD2` individually for
distance. All three collections share the same origin at floor level.

Position the stillage at (0, −1.80, 0) relative to the forklift, with no
additional rotation. The blades are 182 mm wide on 818 mm centres. The
fork pockets leave clearance on each side of the blades, with the load
resting on the ground.

The freight box matches the short Container Port slot, 6.10 m long,
2.44 m wide and 2.60 m high. Its doors face −Y. All steelwork, paint,
rust runoff and identification marks share one material using a pair
of 2048 × 2048 base colour and packed occlusion, roughness and metallic maps.

## Compare in Godot

`tests/visual/rustfield_field_review.tscn` generates Rustfield with seed
20417 and holds the normal raid sky and sun at 15:15. It adds the three
external GLBs in one clear loading area under the first Container Port
gantry. Each pair uses the same camera and toggles only those models.
The pilot view shows the starter robot with the game's drone field of
view, pivot height and spring length. For a clear view of the load, this
shot fixes the pitch at 13° down and the sideways offset at 2.47 m.
During play the camera adjusts that offset to the robot and nearby walls.
The other two views show the operation and the load up close. This
still-image scene starts no raid, AI, HUD or save. The models are visual
only and do not change walkability or collision.

Put the exported `yard_lift.glb`, `salvage_pallet.glb` and `freight.glb` in
an external directory. These example commands use isolated test data and
an off-screen Vulkan display. Run them from the game project root.

```sh
export XDG_DATA_HOME=/tmp/rustfield-review-data
godot --headless --path . --import
godot --headless --path . res://tests/rustfield_field_test.tscn -- --models=/tmp/rustfield-glb
xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --audio-driver Dummy --resolution 1280x720 res://tests/visual/rustfield_field_review.tscn -- --gfx=high --models=/tmp/rustfield-glb --dir=/tmp/rustfield-pairs --view=all --variant=both --hour=15.25
```

Choose `--view=pilot`, `hero` or `detail` for one view, or
`--variant=before` or `after` for one pass. `--hour` takes a decimal hour
from 0 up to 24, excluding 24. Outputs are `rustfield_<view>_<variant>.png`.
The headless test also runs without `--models` using disposable GLB fixtures
of matching dimensions.
