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
| 22 tiling texture pairs | `art/surfaces/<name>_c.webp` (colour) and `_n.webp` (normal, roughness, cavity) |
| Script that makes them | `tools/textures/bake_surfaces.py` (numpy, scipy, Pillow) |
| Ground cracks | `tools/textures/bake_cracks.py` → `art/surfaces/crack_a.webp`, `crack_b.webp` |
| Smoke and steam sprites | `tools/textures/bake_smoke.py` → `art/fx/` |
| Settings per material | `SURFACES` and `FAMILIES` in `scripts/visual/surface_mats.gd` |
| Map and hub shader | `scripts/visual/surface_family.gdshaderinc`, built twice: `surface_family.gdshader` (High, Ultra) and `surface_family_lean.gdshader` (Medium) |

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

## What each quality runs

`SurfaceMats.tier_shader(...)` picks the shader and `PostFX.refresh` swaps it when
the player (or the quality governor) changes the preset. Dirt roads work the same way
(`dirt_road.gdshaderinc`). Texture reads per pixel of the map shader, dry weather:

| | High, Ultra | Medium |
| --- | --- | --- |
| Flat open ground (concrete, asphalt, rock, dirt, sand) | 6, of which 4 anisotropic | 4, none anisotropic |
| The same on a slope facing two sides | 10, of which 8 anisotropic | 4 to 6, none anisotropic |
| Boxes and cylinders with their own frame | 3, of which 2 anisotropic | 3, none anisotropic |
| Dirt road | 7, of which 4 anisotropic | 5, none anisotropic |

Worn edges add 2 reads, only on the thin strip where wear can show. These are
counts from the code, not frame rates: nobody has timed them on a graphics card yet.
Put anything new and costly behind `#ifndef LEAN`.

## Brightness on robots, crates and props

Their `StandardMaterial3D` multiplies the texture straight onto the colour, with no
gain to make up for a dark texture. So an object texture must be bright (mean 0.65
or more); a darker one makes everything that uses it darker. Rust is the exception:
`oxide` brings its own orange-brown at its final brightness, because these materials
cannot pull the colour toward oxide the way the map shader does with `rust`.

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
