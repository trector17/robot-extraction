# Blender to Godot asset review

This folder builds review copies of individual assets. It never places them in a level. Use Python 3.10 or later, Blender 4.3.2 with its glTF exporter enabled and Godot 4.8 Standard. The model generators in the Rustfield and hub work use NumPy, and some use Pillow. These packages need to be available to **Blender's Python** only when regenerating source art. A packed source file can be exported without Pillow.

Keep sources, renders and GLBs outside the game checkout. A `.gdignore` keeps these tools out of the editor. Use a fresh folder for each revision so earlier files remain available for comparison.

## Export a source model

Run these commands from the repository root. Each command accepts `--blender` and `--godot` executable paths, or the environment variables `BLENDER` and `GODOT`. The defaults use the programs on the shell path.

```sh
python3 tools/blender/review.py /tmp/art/yard_lift.blend \
  --out /tmp/review --batch-static --render-lods \
  --width 1200 --height 880 --angle 52 --elevation 13

python3 tools/blender/review.py /tmp/art/shift_tech.blend \
  --out /tmp/review --require-clip Shift_Idle --require-clip Radio_Check \
  --render --frame 55 --width 864 --height 1152 --angle 24 --elevation 6
```

On Windows, an equivalent PowerShell command for a static asset is

```powershell
py -3 tools/blender/review.py "$env:TEMP\art\yard_lift.blend" --out "$env:TEMP\review" --batch-static --render
```

- `--batch-static` joins independent meshes in memory per detail level. Apply modifiers first. Rigs, parents, constraints and animation are excluded from this mode. A mesh can still have several material surfaces.
- `--require-clip NAME` checks a named clip at every level. Repeat it for multiple clips.
- `--render` produces a Cycles PNG of the close model. `--render-lods` produces a PNG for each level, keeping the first model's camera, floor and lights fixed. The camera uses a 60 mm lens, a 36 mm horizontal sensor and 84% framing. The default is 24 samples on two CPU threads. Use `--samples` and `--threads` to change this. Add `--denoise` only on builds with OpenImageDenoise.
- `--frame` sets the frame of the source's active action for the still. By default the scene starts at its first frame. All exported actions remain in the GLB.

The tool starts Blender in the background with automatic script execution disabled. It writes each collection to a temporary self-contained binary glTF, reads the GLB structure, then runs the normal Godot editor importer in a new headless project. It verifies geometry, materials, axis conversion, scale, static ground height, skin bindings, animation targets and decreasing triangle counts. Only after validation and any requested rendering does it move files to the output folder. Existing files with matching names will be replaced after success. Source art remains unchanged.

Read `<model>.review.json` for the source and GLB hashes, tool versions, world dimensions in metres, triangles, surfaces, skeleton and animation names. Use [the Godot review studio](../../docs/art-review.md) to inspect the exported GLB under neutral, Rustfield or hub lights with the game renderer.

## Authoring requirements

- Use one Blender unit per metre. Z is up and the front faces −Y. The exporter converts this to +Y up and +Z forward in Godot. Place floor-standing assets at Z = 0. Use the same pivot for all levels.
- Put the visible model, rig and parents in an `ASSET` collection. Optional `LOD1`, `LOD2` and subsequent collections are independent siblings. Keep objects unique to a level. They can share materials and actions. Keep cameras, light rigs and background sets outside these collections.
- Supply mesh faces, a material in every slot, and UVs for textures. Use glTF-compatible Principled materials. Bake procedural maps and pack them into the source. Convert text, curves and collection instances before exporting. This workflow rejects shape keys because applying modifiers would lose them.
- Give every animated level its own armature and matching actions. Store additional clips as actions on muted NLA tracks. Compare the animated pose as well as the rest pose after import.

## Create a scale study

With the separate Rustfield and hub sources available as `yard_lift.blend`, `salvage_pallet.blend`, `shift_tech.blend` and `relay_bench.blend` in one folder, assemble just their close models into a lit loading bay. The scene uses the Barlow font in `art/barlow`.

```sh
blender -b --factory-startup -t 2 --python-exit-code 1 -P tools/blender/loading_bay.py -- \
  --assets /tmp/art --output /tmp/review/loading_bay.blend
blender -b -t 2 /tmp/review/loading_bay.blend -o /tmp/review/bay_#### -f 56
```

The bay exists for visual comparison and is never exported. For a separate editable studio scene, run `studio.py` on an individual source with `--output /tmp/review/shot.png --save-scene /tmp/review/studio.blend` after Blender's `--` separator.

## Validation and rollout

```sh
python3 tools/blender/test_review.py -v
```

The tests create temporary Blender files and run real exports, renders and Godot imports. They exercise framing across detail levels, a path with spaces, static batching, bad hierarchies, a missing clip and a failed export with a previous good copy.

Each GLB is standalone for inspection. Its embedded textures can repeat across files. Before using the art in play, review the renders, share repeated materials, set distance thresholds, check placement, collisions and navigation, and profile the target GPU at representative scene density. A successful import does not measure frame time or install the assets.
