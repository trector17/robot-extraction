# Modular robot parts

The game loads 240 GLBs by part ID. The six [starter models](../starter/README.md)
share their materials and Blender tooling with the 234 models in
[the rest of the catalog](../../art/robots/catalog/). Playing the game requires
neither Blender nor the generators.

| Slot | Player parts | Helper parts |
| --- | ---: | ---: |
| Hull | 28 | 4 |
| Head | 21 | 0 |
| Drive | 33 | 4 |
| Arm, usable on either side | 85 | 4 |
| Core | 28 | 1 |
| Internal chip | 32 | 0 |

## Run the Parts Lab

Use standard Godot 4.8. Run commands from the repository root. Import the
project once after checkout. Keep test saves separate from normal play.

```sh
export XDG_DATA_HOME="$(mktemp -d)"
godot --headless --path . --import
godot --headless --path . res://tests/catalog_models_test.tscn
godot --headless --path . res://tests/catalog_playtest_test.tscn
```

The first scene checks the real imported models, including independent
materials, paint, joint motion, arm positions and firing points. The second
checks the lab's presets, part picker, camera and range transitions. See
[playtesting](../../docs/PLAYTESTING.md) for controls.

The optional entry scene is [catalog_playtest.tscn](../../scenes/catalog_playtest.tscn).
Running it from source uses the project's normal user directory unless you
override it. For isolated x86-64 builds, install the matching export templates
and run the following command.

```sh
python3 tools/starter/export_playtest.py --godot godot --catalog --target both
```

The export helper stages a temporary project, selects the lab and sets the
user folder to `Scrapline Foundry - Catalog`. Executables go under
`build/catalog/windows` and `build/catalog/linux`. Use `--target windows`,
`--target linux` or `--output DIRECTORY` for other arrangements. Normal
exports still start at the launcher.

## Regenerate models

Use Blender 4.3.2 with NumPy and the included [Barlow font](../../art/barlow/OFL.txt).
[The generator](generate.py) reads the ordered part definitions and patches in
`data`. Choose IDs, a slot (`chassis`, `head`, `legs`, `core`, `weapon` or
`chip`), or omit the selection for all 234 non-starter models.

```sh
blender -b -t 4 --factory-startup --python-exit-code 1 \
  -P tools/catalog/generate.py -- brawler_hull walker_legs
godot --headless --path . --import
```

Use `--missing` to skip existing GLBs. Use `--output DIRECTORY` to experiment
outside the project. The `--draft` option skips the contact shadow bake, so
regenerate without it before shipping. The starter generator owns the four
shared 2048 × 2048 textures. Preserve the Godot `.import` files for the model
and texture import settings.

## Mounts and motion

- Use metres. Blender +Y is forward and +Z is up. The corresponding Godot
  axes are −Z and +Y. Keep the root at the slot pivot.
- [RobotBuilder](../../scripts/robot/robot_builder.gd) owns the mount
  positions, head scale and hitboxes. [RobotModels](../../scripts/robot/robot_models.gd)
  attaches the detailed part and its joints. It loads models on demand,
  shares meshes and gives each instance its own material overrides. Enemy
  crowds retain their lightweight procedural shapes and faction markings.
- Keep the material roles `Primary`, `Secondary`, `Trim`, `Metal`, `Rubber`,
  `Glow` and `Emitter`. Preserve the vertex colors for surface detail and
  occlusion. Chips appear in previews and the inventory. They have no exterior mount.
- [Weapon outlets](outlets.json) are the existing gameplay firing locations
  in Blender coordinates. Every arm needs a `Muzzle`. The two rotary weapons
  parent it to the moving barrel assembly. Set the outlet for a new weapon
  and check both sides against the original combat rig.
- `Slide`, `Punch`, `Jaw*` and `Chain*` bind the arm actions. `RotorX*`,
  `RotorY*`, `RotorZ*` and the corresponding `Drive` names carry an axis in
  the source coordinate system. `Reverse` reverses a driven weapon joint.
- Fit the crossmember to the hull. Move the axles, bogies, hips and feet
  without stretching the wheels. `Tyre` and `Roll` names encode the radius
  in millimetres before the location suffix. See [RobotAnim](../../scripts/robot/robot_anim.gd)
  for gait, steering, belts, recoil and damage behavior.

## Update the part picker

Render one PNG per ID in a private offscreen display with a Forward+ driver.
The portrait scene also produces a 12-column WebP sheet and a JSON rectangle
index. Keep the two outputs together.

```sh
out="$(mktemp -d)"
xvfb-run -a -s "-screen 0 1450x1000x24" godot --path . \
  --resolution 1450x1000 --audio-driver Dummy \
  res://tests/visual/catalog_portraits.tscn -- --dir="$out"
cp "$out/portraits.webp" art/robots/catalog/portraits.webp
cp "$out/catalog_portraits.json" data/catalog_portraits.json
godot --headless --path . --import
```

If all 240 PNGs already exist, rebuild just the sheet and index with
`godot --headless --path . res://tests/visual/catalog_portraits.tscn -- --dir="$out" --pack-only`. [The capture scene](../../tests/visual/catalog_shots.gd)
can also render lab screens and complete rigs. Its `--builds` argument
takes zero-based preset indices or `all`.
