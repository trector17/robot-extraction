# Surface textures

How floors, walls, props and robots get their materials, and how to change one.

## Why it works this way

Until December 2026 most surfaces were a flat colour with the same soft, dark
noise cloud multiplied over it. Up close everything looked flat and dirty.
Now each material has its own drawn texture: chips in asphalt, joints between
pavers, growth rings in boards, seams in cladding. **Do not add soft dark cloud
textures again.** Wear belongs where real wear happens: edges, joints, screws.

## The pieces

| What | Where |
| --- | --- |
| 21 tiling texture pairs | `art/surfaces/<name>_c.webp` (colour) and `_n.webp` (normal, roughness, cavity) |
| Script that makes them | `tools/textures/bake_surfaces.py` (numpy, scipy, Pillow) |
| Ground cracks | `tools/textures/bake_cracks.py` → `art/surfaces/crack_a.webp`, `crack_b.webp` |
| Smoke and steam sprites | `tools/textures/bake_smoke.py` → `art/fx/` |
| Settings per material | `SURFACES` and `FAMILIES` in `scripts/visual/surface_mats.gd` |
| Map and hub shader | `scripts/visual/surface_family.gdshader` |

The colour texture is a multiplier on the mesh's own colour, so existing
palettes still apply. Its alpha marks texels with a colour of their own (rust,
mortar, primer).

## Which call to use

- Map geometry: `g.fam = "steel"` (or `geo.use("steel")`) before the shape. Boxes
  and cylinders carry their own frame, so grain runs along the part.
- One plain mesh in one colour: `SurfaceMats.solid("concrete", colour)`. In the hub
  and the home base use `BayKit.skin("concrete", colour, roughness)`, which also
  covers Low quality.
- Robots and props: `RobotBuilder.make_mat(...)` or `SurfaceMats.detail_family(...)`.
- Windows: `WindowRoom.material(...)` draws a lit room behind a single flat pane.
- Steam: `VfxKit.steam(...)`. Smoke bursts: `VfxKit.smoke_puff()` as the sprite.

On **Low** quality all of these fall back to plain colours, no textures, and half
as many steam wisps.

## Rustfield ground

- Ground colours sit on tile corners and blend. Never colour whole tiles.
- `scripts/deploy/dirt_road.gd` builds every dirt track as one ribbon. Its shader
  draws the wandering edge, the ruts and the dirt spilled over asphalt.
- `scripts/visual/yard_grass.gd` puts tufts on open earth. On concrete, asphalt and
  paving a plant only grows out of a crack.

## Changing or adding a surface

1. Edit or add its function in `tools/textures/bake_surfaces.py`, then run
   `python3 tools/textures/bake_surfaces.py --only=rust --preview=/tmp/sheet.jpg`.
2. Copy the printed size and gain into `SURFACES`.
3. Run `godot --headless --path . --import` and commit the `.webp` and `.import` files.
4. Run `tests/surface_mats_test.tscn`. It fails on a missing texture or one with
   large dark areas.
5. Look at it in the game off screen: `tests/visual/texture_shots.tscn` with
   `--place=hub` or `--place=raid --map=rustfield`. Cameras are in
   `tests/visual/texture_views.json`.
