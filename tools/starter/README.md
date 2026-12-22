# LF-07 starter robot

The six game models and four shared 2048 × 2048 textures live in
[`art/robots/starter`](../../art/robots/starter/). The game loads the GLBs
directly. Blender is needed only to change the source models. See the
[catalog guide](../catalog/README.md) for the other 234 parts and the Parts Lab.

## Run the playtest

Import the project with standard Godot 4.8. For a normal game, start the
project as usual. The normal launcher, loadout data and save format are
unchanged.

For the inspection and range entry point, run
[`starter_playtest.tscn`](../../scenes/starter_playtest.tscn).
Drag and scroll to inspect, choose **Test Drive** to drive the starter, use
**V** to change cameras and **Backspace** to return. **Full Game** goes to
the standard profile selection. The range uses the starter loadout without
equipping, granting or consuming parts. It leaves the range report alone.

The source scene shares the project's user directory. The following helper
stages a temporary copy with the separate user folder
`Scrapline Foundry - Phase 1` and makes self-contained x86-64 executables.
Install the matching 4.8 export templates first. Run from the repository root.

```sh
python3 tools/starter/export_playtest.py --godot godot --target both
```

The target can also be `windows` or `linux`. Outputs go under
`build/phase1/` unless `--output` is provided. The standard export preset
still opens the regular launcher.

## Regenerate the art

The generators use Blender's Python API, NumPy and the repository's
[Barlow Condensed Black](../../art/barlow/OFL.txt) font. Tested with Blender
4.3.2. Lettering is converted to geometry. Offline generation needs no
external art downloads.

```sh
blender -b -t 4 --factory-startup --python-exit-code 1 -P tools/starter/generate.py
godot --headless --path . --import
```

To rebuild only some assets, append `--` and one or more part IDs or
`maps` to the Blender command. For example, `-- scrap_rifle buzz_saw`
regenerates both arms. `-- light_frame --draft` skips ambient occlusion
for rapid iteration. Run the final bake again before shipping a draft.
Keep the adjacent `.import` files so Godot generates mesh LODs, shadow
meshes, tangents and texture mipmaps.

## Model contract

Use metres with Blender +Y facing forward and Z up. After glTF conversion
Godot forward is −Z and up is +Y. Each root sits at the original slot pivot.
The builder owns the hitboxes, gameplay dimensions and loadout layout.
The Coolant Logic chip has no exterior mount.

| Part ID | Slot | Model details used by the game |
| --- | --- | --- |
| `light_frame` | Chassis | `FactoryTag` hides when the player picks a hull number. The builder supplies the separate neck joint. |
| `scrap_visor` | Head | The existing head pivot supplies the 1.3 scale. The bearing is included in the visor. |
| `scout_wheels` | Legs | `Subframe` adapts to the chassis. Each `AxleFR`, `AxleFL`, `AxleRR` and `AxleRL` steers and parents its matching `Wheel` pivot. |
| `scrap_rifle` | Either arm | `Muzzle` retains the firing point. The `Bolt` moves on local Z. |
| `buzz_saw` | Either arm | `Muzzle` retains the hit origin. The `Blade` spins on local X and speeds up during cuts. |
| `battery_core` | Core | The `Fan` spins on local Z. The cell lights pulse and respect damage. |

[`workshop.py`](workshop.py) bakes occlusion into vertex colors, joins
pieces by finish within each moving assembly, and links the four wheel
meshes. The highest-detail rig has 110,108 triangles across 83 mesh
instances and 56 unique meshes. Smaller versions are selected by Godot.

[`RobotModels`](../../scripts/robot/robot_models.gd) selects parts by
ID for the player and individual part previews. Enemy builds retain their
procedural variants. Each mesh has one surface with a shared mesh resource
and a local material override. Helmet optics, fixed metal, stencils, rubber
and paint must remain separate so changing a color or damaging a weapon
doesn't change another instance.

- `Primary`, `Secondary` and `Trim` receive paint. `Glow` and `Emitter`
  use the lighting color. `Metal`, `Rubber`, `Ink` and `Glass` stay fixed.
- `enamel_wear` multiplies the coat color. `alloy` shades machined metal.
  `enamel_rm` packs roughness into green and metalness into blue.
  `enamel_normal` supplies surface relief. The Low preset skips all four.
- The garage viewport follows the window's render scale, FXAA and custom
  MSAA settings. The upper presets use 4× MSAA in the bay for fine details.

## Verification

These headless scenes check the real loadout, refits, pivots, paint,
highlighting, weapon events, range and camera behavior.

```sh
godot --headless --path . res://tests/starter_models_test.tscn
godot --headless --path . res://tests/starter_models_test.tscn -- --gfx=low
godot --headless --path . res://tests/dash_feel_test.tscn
godot --headless --path . res://tests/camera_walls_test.tscn
```

To capture five factory angles, a repaint and a mixed refit in an
offscreen Linux display, use a graphics driver that supports Forward+.

```sh
xvfb-run -a -s "-screen 0 3840x2160x24" godot --path . --resolution 3840x2160 \
  res://tests/visual/starter_shots.tscn -- --gfx=high --dir=/tmp/lf07
```
