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
