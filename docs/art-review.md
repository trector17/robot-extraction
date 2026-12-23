# Inspect a Blender export in Godot

Use this studio to check an asset's silhouette, materials and pose in the game's renderer before adding it to the project. The studio lives under `tests/visual/` and runs only when invoked. It loads one external GLB at runtime and writes one PNG. There are no changes to game scenes, loot tables or production asset imports.

Use the [Blender export and validation tools](../tools/blender/README.md) to create a self-contained GLB in metres, with +Y up and the front facing +Z. Keep the model and output outside the project directory. Use a separate user-data folder so normal settings, saves and overlays stay out of the review.

## Render a still

From the project root, run Godot 4.8 with Forward+ on an off-screen display. This Linux example needs Xvfb and a working Vulkan driver.

```bash
XDG_DATA_HOME="$(mktemp -d)" xvfb-run -a -s "-screen 0 1920x1080x24" \
  godot --path . --audio-driver Dummy --rendering-driver vulkan --resolution 1600x900 \
  res://tests/visual/asset_review.tscn -- \
  --model=/tmp/review/component.glb --out=/tmp/review/neutral.png \
  --studio=neutral --gfx=high
```

The output directory is created if needed. A successful run prints the animation names, PNG dimensions, quality and model bounds. A missing model, invalid angle or unknown clip exits with an error. Use a fresh output name when comparing poses.

| Argument after `--` | Effect |
|---|---|
| `--model=/path/model.glb` | Required input. Embedded lights and cameras do not determine the shot. |
| `--out=/path/shot.png` | Required output. An existing PNG at this path is replaced. |
| `--studio=neutral` | Default. An uncluttered studio sweep for checking materials and silhouette. |
| `--studio=yard` | Warm industrial daylight, weathered concrete and amber work lights. Ultra adds a light volumetric haze. |
| `--studio=hub` | A cooler service bay with a reflective deck and blue guide lights. |
| `--gfx=high` | Use the game's Low, Medium, High or Ultra preset for this run. Reflections start at High. Indirect screen-space light starts at Ultra. |
| `--camera=three-quarter` | Default. Also accepts `front`, `side`, `back` and `top`. |
| `--angle=32 --elevation=13` | Override either camera angle in degrees. Azimuth turns from +Z toward +X. Elevation runs from 0 to 90. |
| `--lens=60` | Match a 60 mm lens on a horizontal 36 mm sensor. Without this flag the camera uses a 32° vertical field of view. |
| `--aa=final` | For a still, sample at twice the output width and height with SMAA. This costs extra GPU time and memory. Omit the flag to inspect the preset's usual anti-aliasing. |
| `--animation=Extend --time=0.5` | Sample the named clip at a time in seconds. Without a time, use the first frame. Omit both for the exported rest pose. |

The camera fits the posed mesh into 84% of the frame. To match the Blender studio, use the same output size, pose and angles with `--lens=60`. The floor rests at the lowest visible vertex, so compare the printed bounds for actual scale. The studio is for stills. It reframes every pose independently and does not test root motion, gameplay collisions or frame rate.

## Test without a graphics device

```bash
XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . res://tests/asset_review_test.tscn
```

The test builds and removes a temporary animated GLB. It checks material preservation, animation sampling, framing, ground contact and quality settings. Headless mode cannot capture PNGs.

## Check shared resources and distance changes

Use a separate external directory containing exactly three GLBs per model. Each `name.glb` must have `name_lod1.glb` and `name_lod2.glb` siblings with the same pivot and progressively fewer triangles. Use self-contained exports from the [Blender review tools](../tools/blender/README.md). Run from the Godot project root.

```bash
XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . res://tests/visual/lod_review.tscn -- \
  --dir=/tmp/review --out=/tmp/distance-report.json --mips
```

The scene prints a JSON report and optionally saves it to `--out`. The directory must already exist. It uses fresh runtime imports, protects the authored surfaces against automatic material assignment and rewires the actual mesh references. The GLBs stay untouched.

- The resource pool compares image dimensions, format, mip state and every decoded byte. A hash narrows the search. All stored material properties must match, including names, UV transforms, channel selectors, normal strength and emission. Matching images can still be shared by different materials.
- `--mips` builds missing mipmaps after sharing. Normal maps get separate chains with renormalized vectors. Use `shared_with_mips` to see the additional image payload. `before`, `shared` and `visible_levels` describe resources before this optional step.
- The test sequence moves from 0 to 12 to 32 metres, then back to 31 and 11. Exactly one level stays visible and able to process. For each clip, the test samples 38% of the duration and checks every named bone's transform after each handoff. The 12 m and 32 m cutoffs are test inputs. Actual gameplay thresholds still need camera and density testing.
- This proof of concept is for read-only GLB materials, static props and rigs with one animation player and unique bone names. All three levels stay loaded. A future gameplay integration would need to separate any materials that players can tint, damage or animate independently.

### Five-model reference measurement

Godot 4.8 headless loaded 15 GLBs for the freight container, relay bench, salvage pallet, shift technician and yard lift. The three levels totalled 131,602,048 bytes on disk, 231,251 vertex records, 177,658 triangles and 145 mesh surfaces. Those quantities stayed unchanged after sharing.

| Loaded resources | Unique materials | Unique textures | Decoded image bytes |
|---|---:|---:|---:|
| Independent imports | 145 | 144 | 278,581,248 |
| Shared | 53 | 44 | 80,277,504 |
| Shared with mipmaps | 53 | 44 | 107,036,310 |

The image totals sum the payloads of unique active texture resources. Sharing reduced these by 71.2%, or 61.6% with mipmaps included. The tool first decodes all inputs to measure the baseline. It does not measure peak load memory, GPU allocations, frame rate or download savings.

| One instance of each model | Surfaces | Vertex records | Triangles |
|---|---:|---:|---:|
| Near | 58 | 169,983 | 137,410 |
| Middle | 46 | 42,856 | 28,590 |
| Far | 41 | 18,412 | 11,658 |

Both `Radio_Check` and `Shift_Idle` preserved the 16-bone technician pose in this sequence. The distant technician variants use simplified untextured materials. Pose agreement alone cannot establish visual continuity. Check the clothing and equipment transitions in context before rollout.

For a regression check without external files, run `godot --headless --path . res://tests/lod_review_test.tscn`. It generates textured surfaces and a moving rig in memory.

## Compare lighting in a field review

The optional [field lighting script](../tests/visual/field_lighting.gd) works with a frozen Container Port or Pilot Bay review in Forward+. Keep the props, camera, hour and pose fixed while comparing the light. No game scene loads this script.

Call `attach` after the review stage has built its world, lamps and GLBs. Keep the study instance for the lifetime of the comparison. For example, a viewer can use the following code.

```gdscript
var study := preload("res://tests/visual/field_lighting.gd").new()

func prepare_review(stage: Node3D, site: String) -> Error:
    return study.attach(stage, site)  # "rustfield" or "hub"

func show_lighting(active: bool) -> void:
    study.set_enabled(active)
```

Attachment requires one descendant `WorldEnvironment` with an environment resource. It starts with the original lighting. Enabling the study applies a separate environment and adjusts the existing lights. Disabling it restores the original environment, light properties and per-surface material overrides. Turn it off before showing the unmodified game location, changing the hour or quality, or rebuilding a stage. The stage still controls prop visibility and animation.

| Site | What to inspect |
|---|---|
| `rustfield` | The existing `Sun` still follows the chosen hour. Cooler fill brings out the forklift mast and pallet under the warm sun. Distance haze starts at 8 m so nearby stencils stay clear. |
| `hub` | The existing lamps under `TaskLighting` balance warm overhead light with cool spill from the rack. Lower bloom keeps the inspection lamp from obscuring the panel and the helmet from glowing at the edges. |

The study adds no lights or shadow maps. It uses the active preset's effects and tightens ambient occlusion where enabled. High and Ultra widen the existing shadow filters and use anisotropic sampling on eligible textured materials under `ReviewAssets` or `RelayStation`. The stage loader should supply mipmaps. The study reuses the textures and creates one temporary material per distinct source with linear mipmap filtering. This can cost extra texture samples, particularly at grazing angles. Ultra also gives the bay spotlight a finite size for softer shadows. Measure GPU timings on target hardware before adopting those settings in gameplay.

Run the regression test without external scenes or models.

```bash
XDG_DATA_HOME="$(mktemp -d)" godot --headless --path . res://tests/field_lighting_test.tscn
```
