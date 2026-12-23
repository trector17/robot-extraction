# Shift technician

This close-up hub character wears a sealed respirator, service pack 07 and a radio on the right hand. The model is staged for visual review. It has no dependency on a game scene.

From the repository root, run Blender 4.3.2 with its bundled Python and NumPy. Choose a destination outside the checkout. The optional preview adds a temporary Cycles studio after saving the asset.

```sh
blender -b -t 2 --factory-startup --python-exit-code 1 \
  -P tools/blender/hub/build.py -- \
  --output /tmp/shift_tech.blend --preview /tmp/shift_tech.png
```

The `ASSET` collection contains one skinned mesh and a 16-bone armature. The technician faces −Y with Z up, stands 1.88 m tall and has both boots on Z = 0. Four generated albedo maps are packed in the blend file. The model has 29,452 triangles and 13 materials. It needs a separate distance model and performance testing before use in a crowd.

Both stationary actions loop over frames 1–145 at 24 fps. The active `Radio_Check` raises the handset while the operator nods. `Shift_Idle` lowers the radio and scans the floor. It lives on a muted NLA track so the poses stay independent. Use the glTF exporter's Actions mode with skinning and animation enabled to include both clips.
