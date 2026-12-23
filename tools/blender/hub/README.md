# Shift technician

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

## Technician checks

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
