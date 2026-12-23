# Far shadow study

This optional [comparison scene](../tests/visual/far_shadow_study.tscn) asks whether the forklift, pallet and bench can cast the same shadow with one surface each. It reads external Blender exports. Nothing enables it in the game, location viewer or export pipeline.

## Run the comparison

Use Godot 4.8 from an imported checkout. The first command generates test surfaces in memory. The second checks real far models without a display. The third saves matching PNGs and prints visible and shadow draw counts. Use a fresh output directory outside the project.

```sh
models=/tmp/scrapline-models
study=res://tests/visual/far_shadow_study.tscn
godot --headless --path . res://tests/far_shadow_test.tscn
godot --headless --path . "$study" -- --models="$models" --group=rig
xvfb-run -a godot --path . --rendering-method forward_plus --resolution 960x540 \
  "$study" -- --models="$models" --group=yard --out=/tmp/far-shadow
```

Choose `yard` for `yard_lift` with `salvage_pallet`, `bench` for `relay_bench`, or `rig` for the two `_rig` versions at 4.5 seconds in `Pallet_Lift`. Each input filename ends in `_lod2.glb`. Keep any external textures beside the models in their original relative paths.

Both views use the far mesh. The camera moves from 7.7 m (4.5 m for the bench) to 36 m. Inspect the four `<group>_<near|far>_<original|proxy>.png` files and the byte comparison printed for each distance. A mismatch is reported for inspection. Renderer differences, temporal effects and changing lights can affect pixel equality.

## Observations

These measurements used the staged exports on Godot 4.8 Forward+ with software Vulkan at 960 × 540. One directional light casts a single shadow map. A second light provides fill. The ground contributes one visible draw and casts no shadow. The separate viewport counters gave the same numbers at both distances.

| Subject | Visible draws before and after | Shadow draws before → after | Shadow triangles |
|---|---:|---:|---:|
| Static lift and pallet | 25 | 24 → 2 | 5,848 |
| Bench | 15 | 14 → 1 | 2,714 |
| Moving lift and load | 26 | 25 → 2 | 8,104 |

All six matched views produced identical pixels in the controlled study. Other scenes can use cascades, cached shadows and different culling. Check the target GPU before drawing conclusions about frame rate. A proxy adds geometry storage, a scene instance and potentially skinning work. It brings no shadow draw benefit where shadows are disabled or the object lies beyond shadow range.

## Scope

Use one [helper](../tests/visual/far_shadow.gd) per freshly loaded far MeshInstance3D. Call `attach(part)` after adding it to the tree and before applying per-instance overrides. Keep the handle and call `detach()` to restore the original caster. Attach once during loading. Leave an unsupported mesh unchanged.

The helper requires indexed opaque two-sided StandardMaterial3D triangles with normals and UVs. It supports static props and the lift's rigid one-joint-per-vertex skinning. It keeps the original color mesh, shared materials, skin and animation clock intact. It welds positions only within the same joint. Keep it away from alpha cutouts, deformable skins, custom shaders, morph targets, built-in mesh LODs or materials and visibility policies that change after attachment.
