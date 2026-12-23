# Blender to Godot asset review

For the six new Rustfield machines and ten pieces of hub equipment see the [district workshop](districts/README.md). It builds editable sources, rigs and three detail levels from the location catalogues.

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

### Render the crew together

Place the packed `shift_tech.blend`, `pilot.blend` and `grid_mechanic.blend`
in one folder. The following command appends their close models and rigs
into an independent studio scene. Use fresh output names.

```sh
blender -b --factory-startup -t 2 --disable-autoexec --python-exit-code 1 \
  -P tools/blender/crew_studio.py -- --assets /tmp/art \
  --output /tmp/review/crew.blend --render /tmp/review/crew.png --width 2400 --samples 30
```

The technician holds the radio on the left. The pilot wears a headset
in the centre and the mechanic stands on the right. The camera frames the
evaluated meshes at frame 56. Omit `--render` to save only the scene.
On builds with OpenImageDenoise, add `--denoise` for the final image.

### Render the lifting and pod sequences

Use the [location guide](locations/README.md) for the matching Godot scenes.
Build the rigged versions from the Rustfield and Pilot Bay checkouts. Place
`yard_lift_rig.blend`, `salvage_pallet_rig.blend`, `link_chair.blend` and
`seated_pilot.blend` in the same asset folder.

```sh
for pair in lift pod
do
  blender -b --factory-startup -t 2 --disable-autoexec --python-exit-code 1 \
    -P tools/blender/paired_studio.py -- --assets /tmp/art --set "$pair" \
    --output "/tmp/review/$pair.blend" --render "/tmp/review/$pair.png"
done
```

Each scene preserves two independent actions and uses the authored floor
marks. The lift holds its load at frame 190 at 40 fps. The pod defaults to
frame 42 at 24 fps, during the first press. Choose an integer `--frame` to
inspect another pose. The ten-second loops omit their duplicate final frame
during playback. The studio checks that each rig moves and that the clips
cover the expected interval. Omit `--render` to save just the editable scene.

## Validation and rollout

```sh
python3 tools/blender/test_review.py -v
```

The tests create temporary Blender files and run real exports, renders and Godot imports. They exercise framing across detail levels, a path with spaces, static batching, bad hierarchies, a missing clip and a failed export with a previous good copy.

Each GLB is standalone for inspection. Its embedded textures can repeat across files. Before using the art in play, review the renders, share repeated materials, set distance thresholds, check placement, collisions and navigation, and profile the target GPU at representative scene density. A successful import does not measure frame time or install the assets.

## Optional smaller review folder

After validating the original exports, select the GLBs you want to distribute together. Run from the repository root with a new or empty destination outside a Godot project.

```sh
python3 tools/blender/pack_review.py --out /tmp/review-pack /tmp/review/*.glb
```

Python callers can import `pack` from `tools.blender.pack_review` and call `pack(inputs, destination)` with a list of `Path` objects and a destination `Path`. The function returns model and texture counts and total input and output bytes. It accepts files from different folders as long as their filenames are unique, including on case-insensitive systems.

The source GLBs stay untouched. The copies retain their filenames and refer to `Textures/<sha256>.png` or `.jpg` beside them. **Keep the folder together**, including the capital T. The packer copies the encoded images without resizing or recompressing them. It supports this pipeline's single-buffer Blender exports with embedded PNG or JPEG images. Keep the originals for individual inspection and further exports.

Blender omits the optional byte stride for tightly packed vertex arrays. Godot 4.8 reports each inferred stride in verbose mode. The review copies declare the existing stride explicitly when one attribute fills a complete, aligned vertex buffer view. This also applies to untextured levels. The packer leaves the vertex bytes, existing strides, shared views, indices, sparse data and animation tracks alone.

Godot 4.8 loads these files directly with `GLTFDocument.append_from_file`. Compare both copies in a temporary project to check mesh arrays, transforms, materials, decoded image bytes, skeletons, skins and animation tracks.

```sh
sandbox="$(mktemp -d)"
printf 'config_version=5\n' > "$sandbox/project.godot"
XDG_DATA_HOME="$sandbox/data" godot --headless --path "$sandbox" \
  --script "$PWD/tools/blender/compare_packed.gd" -- /tmp/review-pack /tmp/review/*.glb
python3 tools/blender/test_pack_review.py -v
```

The freight container, relay bench, salvage pallet, shift technician and yard lift shared 44 distinct images. The five close models went from 52,691,868 to 42,792,199 bytes. All 15 GLBs including both distance levels went from 131,602,048 to 45,455,323 bytes. These figures include the external images and measure file sizes before archive compression. Runtime texture reuse still needs the [separate resource check](../../docs/art-review.md#check-shared-resources-and-distance-changes).

For Khronos validation, have the validator's `externalResourceFunction` read each relative image URI from the packed directory. The 15-file check resolved 144 image references with zero warnings or errors. The informational `URI_GLB` notices flag the intentional external references.

## Check UVs and inspect the game locations

The import report records `constant_uv_triangles` per model. It counts
base-colour textured triangles with no UV layer or one coordinate shared by
all three corners. Those coordinates caused bright speckles on the pilot's
hands and neck under anisotropic filtering. Add `--require-filterable-uvs`
to reject such exports before copying them to the review folder. Flat-colour
materials without a map are unaffected. The count alone cannot detect
stretched islands or other texture issues.

Use the [location guide](locations/README.md) to compare models inside the
generated Rustfield map and the Pilot Bay module. The separate viewer
includes the graphics controls without changing the source game. The art
remains external to the game project.
