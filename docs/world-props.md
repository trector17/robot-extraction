# Hand-modelled raid props

Car wrecks (saloon and estate), their wheels, loose tyres, drums and the cardboard box are real models with baked textures. They replaced shapes that were put together from boxes and 8 to 10 sided cylinders.

## What is where

| Piece | File |
| --- | --- |
| Models and textures | `art/props/<stem>.glb`, `_lod1.glb`, `_lod2.glb`, `_albedo.webp`, `_orm.webp`, `_normal.png` |
| Source scripts | `tools/blender/build_car.py`, `build_tyre.py`, `build_barrel.py`, `build_carton.py`, shared kit `prop_kit.py` |
| Placement in batches | `scripts/deploy/world_props.gd` (`WorldProps`), shader `scripts/visual/world_prop.gdshader` |
| Who places them | `_car`, `_barrel`, `_beside`, `_loose_tyre` and the `barrels` / `tires` cover pieces in `scripts/deploy/world_gen.gd`; `_cardboard` in `scripts/loot/container_models.gd` |
| Test and close-ups | `tests/world_props_test.tscn`, `tests/visual/world_prop_shots.tscn` |

Stems: `car_sedan`, `car_hatch`, `wheel`, `tyre`, `drum`, `carton`, `carton_flap`. If any file of a stem is missing, the game draws the old code-built shape instead.

## Rules

- **Batches, not nodes.** `WorldProps.add(stem, pose, tint)` collects, `commit()` draws one MultiMesh per 16 m square and detail level straight through the RenderingServer. A big map holds about 440 cars and 6,000 tyres and drums, so one node each is not an option.
- **Paint and rust are separate.** The alpha of the colour map marks paint. The instance colour only recolours that, so rust, rubber, glass and lettering keep their own colour. Pass a normal (sRGB) colour.
- **Car numbers.** `CAR_WHEELS`, `CAR_WHEEL_R` and `CAR_HULL` in `world_gen.gd` are measured on the models and decide how a wreck lies on the wheels it has left. Change them together with the model. Origin on the ground at the middle, front +X.
- **Nothing merges.** `_beside()` moves a drum or tyre stack to the nearest free spot of its group.
- **Same layouts.** The models draw exactly as many random numbers as the old shapes did. Keep it that way, or every seeded map changes.

## Rebuild a model

Blender does not have to be installed. The `bpy` Python package is enough, also in a cloud box:

```sh
pip install bpy numpy pillow
python3 tools/blender/build_barrel.py --draft /tmp/look.png      # quick look, no files
python3 tools/blender/build_barrel.py art/props /tmp/look.png    # bake and export
godot --headless --path . --import
```

`build_car.py`, `build_tyre.py` and `build_carton.py` take the stem first (`build_car.py car_hatch --draft ...`). A bake takes 30 seconds to 7 minutes. Keep the `.import` files: they switch on VRAM compression and mipmaps and turn off the automatic detail levels.
