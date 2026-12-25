# Shipping containers

Every container on the raid maps is one of two models (6.1 m and 12.2 m) in one
of ten company liveries. The Container Port, the gantry yards, the lone cover
boxes and the port's district box (`freight`) all use them.

| Piece | File |
| --- | --- |
| Models, three detail levels each | `art/containers/container_20*.glb`, `container_40*.glb` |
| Rust, chips, dirt, shading (one bake per length) | `container_NN_base/_fields/_orm.webp`, `_normal.png` |
| Lettering, ten tiles stacked top to bottom | `art/containers/liveries.webp` (imports as a 2D texture array) |
| Placing and batching | `scripts/deploy/shipping_containers.gd` |
| Paint, rust and wear | `scripts/visual/shipping_container.gdshader` |

Paint is applied in the shader, not baked. Each box carries four numbers:
livery, rust, wear and fade. So all ten designs share one draw batch, and two
boxes of the same company still rust differently.

## Rules

- `WorldGen._container` still makes every random draw the old boxes made. Keep
  it that way, or every map layout changes.
- The livery comes from the box's position and its neighbours in
  `pick_livery()`. Boxes with centres closer than 7 m never match.
- Outer size stays 2.44 x 2.6 m by 6.1 or 12.2 m. Colliders, stacks and loot
  depend on it.
- Company names are invented. Owner codes end in X; real ones end in U,
  J or Z. Check digits are correct.
- If a file in `art/containers/` is missing, WorldGen draws the old code-built
  boxes, with their add-on doors, and the port keeps `freight.glb`.

## Changing the art

Needs Python 3 with `bpy`, `numpy` and `Pillow`.

```
python tools/blender/build_containers.py 20 art/containers      # about 1 minute
python tools/blender/build_containers.py 40 art/containers
python tools/blender/paint_containers.py art/containers/liveries.webp /tmp/sheet.png
```

The second path of the last command is a contact sheet to look at. To add a
livery: add it to `LIVERIES` in both `paint_containers.py` and
`shipping_containers.gd` in the same order, then raise the slice count in
`liveries.webp.import`, the `10` in the shader (array and clamp) and the counts
in the test. Run Godot with `--import` after any change.

## Checking it

- `tests/container_variants_test.tscn`: files, sizes, triangle budget, no
  matching neighbours, same layout and collision as the old boxes on three
  seeds, and the fallback.
- `tests/container_shots.tscn`: all ten designs, doors and ends. Add
  `--raid=5` for the port of a real raid and `--old` for the old boxes.
