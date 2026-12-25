# Shopkeepers

Every Vendor Row keeper and two clerks are modelled people: their own face,
hair and clothes, built on the pilot's body and skeleton.

| Look key (`figure`) | Who | Where |
| --- | --- | --- |
| `gearhead` | Grey beard, loupe goggles, leather apron, tool roll | Gearhead's Salvage |
| `tally` | Dark bun, mustard shop coat, red scarf, tablet | Scrap Exchange |
| `bobbin` | Silver hair, waxed moustache, wire glasses, pinstripe waistcoat, tape measure | Threadbare Tailor |
| `kenji` | Goatee, twisted headband, indigo wrap jacket, half apron | Rust Ramen |
| `sarge` | Heavy build, beret, moustache, load vest, radio, clipboard | Quartermaster |
| `hatch` | Knit beanie, copper plait, quilted vest, ear defenders | Mech bay crate counter |
| `pip` | Green visor, candy-striped shirt, waistcoat, ticket roll | Arcade prize counter |

## Files

`art/hub/vendors/<name>.glb`, `_lod1.glb`, `_lod2.glb` (about 26k, 7.5k and 2k
triangles, one surface each) and `_albedo.webp`, `_orm.webp`, `_normal.webp`.
Keep the `.import` files with them: named skins on, no generated detail levels,
no shadow meshes, pictures compressed for video memory with mipmaps.

If any of the six files is missing, that keeper is a dressed pilot
(`KEEPER_LOOKS` in `scripts/hub/modules/vendors.gd` gives their build and
height), and if the pilot art is missing too, the primitive figure.

## Using one

`PilotModel.build(root, {"figure": "gearhead", "body": 1, "height": 1.0})`
returns the usual joints. `NpcPilot` swaps the meshes on the shared skeleton and
binds them to its rest pose. `body` must match the width the model was built at
(0 slim, 1 regular, 2 broad): it sets how far the arms hang out.

`scripts/hub/vendors/keeper_moves.gd` holds the habits (`wipe`, `count`,
`fuss`, `stir`, `tap`) and actions (`wave`, `reach`, `inspect`, `nod`, `ladle`,
`pull`). The numbers assume a keeper 0.42 m behind the counter's near edge with
its top at 1.11 m. `KeeperMoves.hold()` hangs a prop in a hand.

## Changing or adding a person

Needs Python 3.13 with `bpy` 5.x, numpy and Pillow. No Blender window opens.

    python3 tools/blender/build_vendors.py --draft tally out.png        # three quick views
    python3 tools/blender/build_vendors.py --draft tally out.png head   # the head
    python3 tools/blender/build_vendors.py tally art/hub/vendors        # bake and export, about a minute

`build_vendors.py` has one function per person. `vendor_kit.py` has the parts:
cloth grown off the body with cut hems (`grow`), panels and belts that follow
the clothes under them (`Shell`), straps, cuffs, collars, hair and beards made
of locks, face shapes, materials, and the bake. `prop_kit.py` underneath is
shared with the other prop scripts.

After a bake run `godot --headless --path . --import`, check that the
`.import` settings above survived, then run `tests/hub_vendors_test.tscn`.
`tests/visual/vendor_shots.tscn -- --only=broker --views=front,greet,close`
draws one stall without loading the whole hub.
