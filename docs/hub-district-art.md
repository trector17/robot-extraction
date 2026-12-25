# District art in the hub

For in-game street, lighting and interior comparisons, see [Phase 7 hub environments](hub-environments.md).

See the [Blender catalogue](../tools/blender/hub/district_art/README.md) for the source models, mounting dimensions and assembly notes.

The game keeps its regular hub by default. To try the external Blender set in
an ordinary game build, append `-- --hub-art="/absolute/path/to/models"` to the
launcher command. Use a local directory containing only trusted review exports.
An ordinary game still runs its normal progression and save systems. For a
camera comparison without entering a game, use the separate stage below.

Each district uses the existing room builders. The layer adds no colliders,
interactive prompts, cameras, lights, AI routes or profile settings. The player
is the same `pilot` skeleton and animations as the bystanders, but is dressed
from separate pieces (`scripts/hub/visual/pilot_pieces.gd`): base body,
trousers, boots, gloves, an outfit (jacket or hoodie), swept hair and the visor
headset. Each piece is one skinned mesh with the same 26 joints, in three
detail levels, in `art/hub/pilot_pieces_v2/`. The pieces follow the player
everywhere in the hub: walking, running, sitting on a plaza bench
(`HubPilot.seat_target`, knees bent and hands on the thighs), reclined in the
link rig (the rig's stand-in clone is dressed through `dress_follower()` and
drives the sit amount and the head hide) and standing in conversations. The
built-in figure stays built under it, hidden, and carries the timing and poses.
Body width (Slim, Average, Broad) is the `Body_Slim` / `Body_Broad` blend
shapes on the body pieces. Skin, jacket (or hoodie) colour, hair colour and
width come from the saved profile (`PilotAppearance.apply_pieces`). Creator
choices with no piece yet (other outfits, hair styles, headsets, facial hair,
accessories, trousers, visor colour) stay saved and show as "not yet" in the
creator and the fitting room; the creator only offers choices that have a piece
(`PilotPieces.supports`). If a piece file is missing the old single pilot body
is used. The creator preview, the fitting-room mannequin and the player in the
Pilot Bay pod use the same assembled pilot (`PilotPieces.make_figure`; the pod
seats it with the solved chair pose, `chair_leg_drop` lays the legs on the
reclined rest). The fitting-room jacket busts are `PilotPieces.make_bust`
(lowest-cost head-and-torso: no trousers, boots or gloves, level 1, still pose,
legs shrunk away); headset and visor busts keep the old figure until those
pieces exist, as do the NPC pod occupants. Files the game loads:
`stage1/{base,outfit_jacket,trousers_cargo,boots_laced,gloves_fingerless}`,
`stage2/outfit_hoodie`, `hair_swept`, `headset_visor`, each with `_lod1` and
`_lod2`. Other pilot bystanders keep the single `pilot` model and follow
existing controllers with a 1.16 m stride and retain the owners' visibility
changes during camera focus. The player's pilot uses a 2 m stride and plays
the walk clip up to 9 m/s. `tests/player_pilot_model_test.tscn` and `tests/pilot_pieces_test.tscn` cover it.

| Location | New art | Placement |
| --- | --- | --- |
| Plaza | `station_clock` | East and west lamp poles overlooking the square |
| Base | `parts_case` | South wall between the workbench and bunk, clear of the Wanted board |
| Hangar | `bridge_hoist` | Suspended from the original crane rails |
| Pilot Bay | `relay_bench`, `shift_tech`, `charge_post`, `grid_mechanic`, `link_chair`, `seated_pilot`, `pilot` | Service stations, occupied pod 05 and three walkers |
| Everywhere | `pilot` | The player's own pilot in the hub (walking, running, idle) |
| Ring Road | `speaker_stack`, `skewer_stand` | Live-screen stage corners and north grill |
| The Ring | `ring_emblem`, `speaker_stack` | Gate wall and bracket-mounted PA boxes |
| Neon Strip | `skewer_stand`, `pilot` | Spark Skewers, a second cook and a moss-suited pedestrian on the plaza approach |
| Lucky Bolt | `casino_portal` | Exterior around the 4 m entrance |
| Market Street | `food_truck` | Existing Grease Truck space, hatch facing the street |
| Vendor Row | `vendor_rack` | Quartermaster display windows |
| Arcade | `arcade_cabinet` | Two decorative cabinets, leaving all playable machines intact |

Each stem needs `.glb`, `_lod1.glb` and `_lod2.glb`. The loader accepts the
joined mesh exports from the Blender review pipeline, either self-contained or
with packed `Textures/<sha256>.png` or `.jpg` images. It checks only the 17
listed stems, with a 24 MiB per-file limit and a 640 MiB total input budget.
A missing tier keeps its prop in the original style. Pod and seated pilot must
both be available. Each gets its own pose cursor, sharing a ten-second clock.
The game gives a free pod back to its original chair animation immediately.
The meter inspection uses the planted segment of `Grid_Rounds` blended into
`Off_Duty`. The technician keeps the radio. The two Pilot Bay workstations
fade clear of the player capsule and spring arm in the live game.

## Isolated headless checks

Use Godot 4.8. The game autoloads run before any scene, so keep their entire
data directory isolated. The review suppresses deferred settlement, the run
log, daily job rolls, creator, arena ladder and active gameplay. It uses
the same art component and placement anchors as the running game.

The review sets the same daylight or nighttime exposure and glow for both
sides of a comparison. The camera position determines indoor lighting,
so exterior views of a venue retain sunlight. The full static map gets its
draw ranges before the first frame, and frozen arcade screens render their
real games once on approach. These adjustments apply only to the review.

```sh
export XDG_DATA_HOME="$(mktemp -d)"
godot --headless --path . --import
godot --headless --path . res://tests/hub_district_review_test.tscn
godot --headless --path . res://tests/hub_district_review_test.tscn -- --models="$MODELS"
godot --headless --path . res://tests/pilot_appearance_test.tscn -- --models="$MODELS"
```

The first district check runs without GLBs. It sweeps the real pilot capsule
along one approach per area, retaining a positive blocker check for each.
The second expects all 51 files. It also checks the installations against
those paths, both cooks and arcade players against their moving controls,
and reuse of the two city atlas materials across all ten new models. The
test builds the Wanted board alongside the workshop to check the case and
camera path against it and the station footprints. It checks door neon,
shop lettering and restoration of the original marquee and stock tags.
Add `--bench` to measure the visual update script on its own. This excludes
rendering, physics and other game logic.
For a partial pack, run the standalone study directly. Select `--zone=plaza`
or another ID from `Hub.ZONES`, `--view=0` or `1`, and a time in seconds.
Add `--before` for the matched original or `--day` for a daylight check.
In an offscreen graphics session, pass `--dir=/absolute/output` to save a frame.

```sh
godot --headless --path . res://tests/visual/hub_district_review.tscn -- \
    --models="$MODELS" --zone=pilot_bay --view=2 --time=0
```

## Embedded review

Add `res://tests/visual/hub_district_review.tscn` to a host and call
`setup(models)`. It exposes `camera`, `hub`, `proposal`, `areas`,
`asset_stems()`, `set_view(id, index)`, `set_proposed(bool)`, `set_night(bool)`
and `seek(seconds)`. Only a standalone launch captures or quits. The first two
views are endpoints of a camera move. Pilot Bay adds views 2 through 5 for
meter, chair, visor and the orange pilot. Ring Road adds the grill as view 2.
Each area and view includes a global focus point and global camera transforms.
The `DistrictAssets` child of the hub stores `district_id` and `review_asset`
on each placement root, and `review_lod` on each imported mesh. Manual seeks
sample every level. In the live hub distant mechanisms sleep and only levels
near the current distance band update. The stage exposes `shares_textures()`
so viewers can skip their own texture pooling step. The loader reuses
identical sets of images, samplers and material declarations on import.
