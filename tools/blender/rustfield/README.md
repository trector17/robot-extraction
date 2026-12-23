# Rustfield yard salvage

Generate the RF-17 forklift and P-044 steel stillage from the repository root.
The source uses Blender 4.3.2 with NumPy, Pillow and the DejaVu Sans Condensed
Bold font from the Debian `fonts-dejavu-extra` package. Each output is
self-contained and includes its own packed UV textures. Save generated files
outside the game project so that Godot does not import them automatically.

```sh
blender -b --factory-startup -t 2 --python-exit-code 1 -P tools/blender/rustfield/build.py -- --output /tmp/yard_lift.blend
blender -b --factory-startup -t 2 --python-exit-code 1 -P tools/blender/rustfield/build.py -- --pallet --output /tmp/salvage_pallet.blend
```

Append `--preview /tmp/preview.png` to either command for a quick Cycles
inspection. Add `--rear` to check the back. The camera, lights and temporary
floor are created after the model is saved.

## Placing the load

Both models use metres, +Z up, front facing −Y. Use the `ASSET` collection
for close views, or unhide and export `LOD1` or `LOD2` individually for distance.
All three collections share the same origin at floor level. Position the
stillage at (0, −1.80, 0) relative to the forklift, with no additional rotation.
The blades are 182 mm wide on 818 mm centres. The fork pockets leave clearance
on each side of the blades, with the load resting on the ground.
