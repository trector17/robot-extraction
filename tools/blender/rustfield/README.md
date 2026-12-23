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
