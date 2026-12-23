# Hub asset studies

## Shift technician

This close-up hub character wears a sealed respirator, service pack 07 and a radio on the right hand. The model is staged for visual review. It has no dependency on a game scene.

From the repository root, run Blender 4.3.2 with its bundled Python and NumPy. Choose a destination outside the checkout. The optional preview adds a temporary Cycles studio after saving the asset.

```sh
blender -b -t 2 --factory-startup --python-exit-code 1 \
  -P tools/blender/hub/build.py -- \
  --output /tmp/shift_tech.blend --preview /tmp/shift_tech.png
```

The `ASSET` collection contains one skinned mesh and a 16-bone armature. The technician faces −Y with Z up, stands 1.88 m tall and has both boots on Z = 0. Four generated albedo maps are packed in the blend file. The sibling collections `LOD1` and `LOD2` start hidden. Each has an independent mesh and armature using the same two actions. Hide `ASSET` before enabling another collection to inspect it.

| Collection | Triangles | Surfaces | Appearance |
| --- | ---: | ---: | --- |
| ASSET | 29,452 | 13 | Textured suit, radio, full tool kit and helmet |
| LOD1 | 5,812 | 3 | Vertex colours, separate metal finish and lit displays |
| LOD2 | 2,584 | 2 | Simplified silhouettes, vertex colours and lit displays |

The distance meshes preserve the shoulder, elbow and knee skin weights at selected sections. They combine fingers into a glove, simplify boot treads and omit small hardware. In-game distances still need profiling with a crowd.

Both stationary actions loop over frames 1–145 at 24 fps. The active `Radio_Check` raises the handset while the operator nods. `Shift_Idle` lowers the radio and scans the floor. It lives on a muted NLA track so the poses stay independent. Use the glTF exporter's Actions mode with skinning and animation enabled to include both clips.

### Technician checks

The Blender test checks geometry budgets, binding, bounds, planted feet and loop closure. To compare an earlier close-up model, append `-- --reference /absolute/path/to/previous.blend` to the test command. It reads the reference without saving over it.

```sh
blender -b -t 1 --disable-autoexec /tmp/shift_tech.blend --python-exit-code 1 \
  -P tools/blender/hub/test_technician.py
```

With the shared Blender review tools in the checkout, export all three collections and verify the imports in an isolated Godot project.

```sh
python3 tools/blender/review.py /tmp/shift_tech.blend --out /tmp/tech-review \
  --threads 1 --require-clip Radio_Check --require-clip Shift_Idle
```

## Relay service bench 07

The service bench is a separate static prop. The 2.44 m wide station has a tool wall, a powered display, a vise, a partially stripped motor, a sprung lamp, batteries and service leads. The feet sit on Z = 0 and the operator faces the bench from the −Y side. The geometry includes 36,302 triangles for close views, 7,526 for medium distance and 2,714 for far views.

The generator uses Blender 4.3.2 with NumPy and Pillow, plus the Barlow typefaces already under `art/barlow`. It packs the colour, roughness, metal, label and display textures. The three levels share 14 materials in the source. The separate GLBs each embed their own copies for independent review.

```sh
blender -b --factory-startup -t 2 --python-exit-code 1 \
  -P tools/blender/hub/bench.py -- --output /tmp/relay_bench.blend
blender -b -t 1 --disable-autoexec /tmp/relay_bench.blend --python-exit-code 1 \
  -P tools/blender/hub/test_bench.py
```

The checks cover floor contact, size, geometry budgets, packed textures, the emissive display and reuse of materials. With the shared export tools, use static batching to combine each level for review. This reduces the mesh count to one per level. The material surfaces still have separate draw costs.

```sh
python3 tools/blender/review.py /tmp/relay_bench.blend --out /tmp/bench-review \
  --batch-static --render-lods --angle 24 --elevation 10 --width 1152 --height 960
```
