# Pilot colour study

This optional Pilot Bay comparison uses the [unhelmeted pilot](../../tools/blender/hub/PILOT.md) and the same swatches as the game's character creator. It covers the standing avatar and the seated derivative at [link pod 05](../../tools/blender/hub/POD.md). It does not read a saved look, write the profile or change the playable avatar.

| ID | Jacket | Skin | Hair |
| --- | --- | --- | --- |
| `original` | Authored orange | Authored complexion | Authored chestnut |
| `navy` | Navy | Tone 6 | Black |
| `moss` | Moss | Tone 2 | Auburn |
| `bone` | Bone | Tone 4 | Grey |

## Use in a review viewer

Load the current `pilot.glb`, `pilot_lod1.glb` and `pilot_lod2.glb` with Godot 4.8's `GLTFDocument`. After sharing the imported resources, pass the generated pilot roots to the helper. Hidden levels can remain hidden. Pass only roots that belong to this pilot.

For the seated pilot, pass the corresponding `seated_pilot`, `seated_pilot_lod1` and `seated_pilot_lod2` roots instead. When only the near level is loaded, use `[pod.tech]`. Keep the chair on its own player. The helper rejects mixed standing and seated sets, unrelated visitors and link hardware before committing changes.

```gdscript
const Appearance := preload("res://tests/visual/pilot_appearance.gd")

func change_look(roots: Array, id: String) -> Error:
    return Appearance.apply(roots, id)
```

Select an ID from `Appearance.LOOKS` when the user changes a swatch. The helper makes a local mesh copy on each selection, so avoid calling it every frame. The source mesh remains available on the same instance. Selecting `original` restores the exact original mesh and releases the copy. The helper leaves the skeleton and animation player in place. It accepts a subset of the levels and rejects an incompatible set before swapping any meshes.

The close model keeps its original albedo maps. A mask based on the imported joint weights isolates the sleeves, waist and chest from the orange trim on the headset and leg pockets. This keeps pocket trim intact even where the seated thighs rise above the jacket hem. The same skin pigment covers the face and the finger pressing the link key. The original skin shading and shadow mesh stay in use. The distance models use the corresponding vertex pigments. The pilot's trousers, protective gear, eyes, headset electronics and link pack retain their original finishes.

## Verify and capture

Use an isolated startup data directory. The headless test runs baseline checks without any model files. With `--models` it checks all three levels, texture sharing, shape and skinning, blink and walk poses, filter compatibility and restoration.

```sh
export XDG_DATA_HOME="$(mktemp -d)"
models=/absolute/path/to/pilot/exports
out=/absolute/path/to/review/captures
godot --headless --path . --import
godot --headless --path . res://tests/pilot_appearance_test.tscn -- --models="$models"
xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --audio-driver Dummy --windowed --resolution 1280x720 res://tests/pilot_appearance_test.tscn -- --models="$models" --dir="$out" --views=medium,portrait --gfx=high
```

The offscreen run captures each swatch at the same instant of `Preflight`. The default views are `medium` and `portrait`. Add `full`, `profile` or `back` to the comma-separated list to inspect the rest of the outfit.

## Check the seated pilot

Use a folder containing all three `pilot` and `seated_pilot` levels, `link_chair.glb` and `shift_tech_lod1.glb`. The headless check loads the actual models directly without assembling another bay. It seeks the finger and button to frame 41 of `Pod_Link`, checks all three swatches on the three levels, rejects the chair and technician as appearance targets, restores the originals and resumes docking. The animation clocks stay at the held press through every colour change.

```sh
godot --headless --path . res://tests/pilot_appearance_test.tscn -- --models="$models" --pod
```
