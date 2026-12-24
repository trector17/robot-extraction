# Blender district workshop

This kit builds a source file for each new district prop. The Rustfield and hub branches own the model recipes and mounting dimensions. This branch owns the common machining tools, procedural finishes, rigging and source audit. Keep the generated art outside the game checkout.

## Build all 31 models

Run [produce.py](produce.py) from the rendering checkout. Use the Blender and Godot versions below. The output directory must be new and outside the checkouts. In an integrated checkout, omit both location arguments.

```bash
work="$(mktemp -d)"
export XDG_DATA_HOME="$work/godot"
python3 tools/blender/districts/produce.py \
  --rustfield ../phase-3-rustfield --hub ../phase-4-hub \
  --out "$work/production" --pack
```

Add `--dry-run` to check recipe paths and list the commands without starting either application. Use `--blender` and `--godot` for custom executable paths or set `BLENDER` and `GODOT`. Steps run sequentially with two Blender threads by default. Adjust with `--threads`.

The build creates the earlier props and crew in dependency order, then checks both new catalogues over their full motion cycles. [review.py](../review.py) exports every source and imports its three distance levels in an isolated Godot project. It checks each required clip, including both halves of the pod animation. The original batching settings are preserved.

- `sources/` contains 31 editable Blender files. The two `Audit-*.log` files beside this folder record the workshop checks.
- `glb/` contains 93 self-contained GLBs and 31 inspection reports. Use this directory as `--models` for [viewer exports](../locations/DISTRICTS.md).
- Optional `--pack` creates `Models/rustfield` and `Models/hub` with shared textures for the playable preview. Both sites must finish before this folder appears.

A failed step names the affected recipe or export and leaves completed work for inspection. Choose a fresh output path to retry. To test the command sequence without running Blender or Godot, run `python3 -m unittest test_produce.py` in this directory.

## Rebuild a catalogue

Use Blender 4.3 with NumPy and Pillow available to its Python interpreter, the bundled Barlow Condensed font in the rendering checkout, Python 3.10+ for the export tool and Godot 4.8 standard. The scripts were exercised on Blender 4.3.2. On systems where Blender has its own Python installation, check `import PIL, numpy` **in Blender** first. A catalogue is executable Python. Use a trusted checkout.

Start in the rendering checkout with the two location branches in sibling directories, or adjust the catalogue paths.

```bash
kit="$PWD/tools/blender/districts"
yard=../phase-3-rustfield/tools/blender/rustfield/district_art/catalog.py
hub=../phase-4-hub/tools/blender/hub/district_art/catalog.py
work="$(mktemp -d)"
export XDG_DATA_HOME="$work/godot"

for catalogue in "$yard" "$hub"; do
  blender -b --factory-startup -t 2 --python-exit-code 1 -P "$kit/build.py" -- \
    --catalog "$catalogue" --out "$work/sources"
  blender -b --factory-startup -t 2 --python-exit-code 1 -P "$kit/audit.py" -- \
    --catalog "$catalogue" --sources "$work/sources"
done

for source in "$work"/sources/*.blend; do
  python3 tools/blender/review.py "$source" --out "$work/models" \
    --require-filterable-uvs --threads 2
done
```

The build accepts `--models town_substation vault_lock` or any subset of one catalogue. Existing sources are protected unless you explicitly use `--replace`. A complete catalogue is required for the audit. It reopens the packed files with script execution disabled, evaluates all three detail levels through each 24 fps loop, checks the joint transforms, motion, UVs, material slots and bounds, and checks that every loop closes. For a quicker check during editing, use `--stride 4`.

To make a studio image, use the [review exporter](../README.md) with `--render`. For example, use a negative azimuth to see the truck cab. Add `--denoise` on builds with OpenImageDenoise.

```bash
python3 tools/blender/review.py "$work/sources/food_truck.blend" \
  --out "$work/inspection" --threads 2 --require-filterable-uvs --require-clip Food_Service \
  --render --angle -28 --elevation 11 --width 1920 --height 1440 --samples 24
```

## Edit a machine

- One Blender unit is a metre. Facing the controls, the user looks along +Y. The exported model faces Godot +Z. Blender (x, y, z) maps to Godot (x, z, −y).
- `ASSET`, `LOD1` and `LOD2` are separately built geometry with one mesh and two material slots each. Reveal only one collection in the viewport. The source keeps named `Part_*` vertex groups so a wheel, cabinet, or drum is selectable after the join.
- Use `Workshop.group` to return to the rigid body and `Workshop.joint` to start a moving section. Joint coordinates are rest pivots. Movement is sampled in seconds, with rotations in radians. The same action drives all three armatures. Continuous shafts may turn a whole number of revolutions.
- Tall hanging and wall pieces deliberately have different origins from floor-mounted equipment. The bounds in the location catalogue are in Blender coordinates. A pose that leaves the specified mount fails the audit.
- Enamel, bare metal and glass share an albedo and roughness/metalness atlas. Graphic panels, indicators and gauges share another pair of maps. The extension of the PNG data beyond the sampled area protects the lettering as mipmaps change. Keep the ordered palette and plates stable between exports or regenerate the full affected set.
- If a stage should use a new size, update its actual clearance checks and review poses together with the mounting bounds. Never rely on a label or a loose collision approximation to establish an interaction.

The district viewers need the earlier location models as well as these sixteen. Run the [inventory and stage commands](../locations/DISTRICTS.md) against the self-contained GLBs. The packer stores identical texture bytes once in a sibling `Textures` folder. When checking the packed GLBs with `compare_packed.gd`, use a Godot project directory with a `project.godot` file and a fresh user directory.

## Rustfield finishes

The six worksite machines use a separate palette in [finishes.py](finishes.py). Exposed steel still responds to light. Rust and windblown powder are rougher and less metallic. Horizontal ledges use a second region within each paint swatch. Vertical faces use the larger, streaked region. Both have filtering margins and share the same two material slots at every distance. The separate instrument sheet keeps warning lamps visible while muting enamel labels. City props retain their own paint, UV extents and light levels.

Run `python3 -m unittest test_finishes.py` here with NumPy and Pillow to check the UV margins, roughness, metal response, luminance range and backlit labels. After exporting, compare the same shot in daylight and at night in the Rustfield viewer. Start with the default game lighting. Check the optional work lights with **V**.
