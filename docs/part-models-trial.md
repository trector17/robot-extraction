# GLB part models: how they plug in, and the trial results

Trial of the 240 ChatGPT-made part models (`art/robots/`, PR 259) inside the game.
**Update 12/23: the models are on by default** (Tyler approved them for the next release).
The code-built parts stay as the fallback: run with the user argument `--code-parts` (after `--`),
set `SCRAPLINE_CODE_PARTS=1`, or set the project setting `scrapline/glb_parts` to false.
(`--glb-parts` is still accepted and means "on". Older sections below say "off by default": that was the trial.) Code: `scripts/robot/part_models.gd`
(loading, rig, tread belts, merging), `scripts/robot/part_lod.gd` (distance switching),
`scripts/robot/belt_track.gdshader`, hooks in `RobotBuilder.build()` and `Robot._build_body()`.
Tools: `tests/model_trial/`. Test: `tests/part_models_test.tscn`.

All numbers come from a cloud container with a software renderer (no GPU), so frame times are only
good for comparing before and after. Triangle, draw-call, node and memory counts are real.

## Round 2 (lighter models, PR 259 at 3cdb72f)

Every part now has `<id>.glb` (close), `<id>_lod1.glb` (distance) and `<id>_lod2.glb` (100 m and
beyond), single-mesh tread belts per side, and rig data in the glTF node `extras` (`rig_role`).

What the game does with them:

* **Distance switching** (`PartLod`): raid enemies and drones start on the distance models, and every
  part swaps to the close model under 35 m and to the far model past 100 m (5 m hysteresis, the
  camera distance is scaled by fov / 75 so the optic zoom brings detail back). The pilot's robot,
  the bay and previews always stay close-up.
* **Rig from the data**: hips / knees / feet, spider and quad legs, wheels (radius and direction from
  the model), hover, thrusters and spinners are bound from `rig_role`, for every slot.
* **Tread belts**: each side is one mesh; a vertex shader slides every shoe round the loop it was
  modelled on, driven by the robot's speed (`RobotAnim.belts`). Verified by eye at three belt
  positions (`round2/treads_belt_positions.jpg`). Distance models keep the animated belt, far
  models are a still band.
* **Fewer draw calls**: far models merge into one vertex-coloured mesh (glow and glass stay apart),
  distance models merge their still meshes per material. Far models show no paint-shop colours or
  damage tint (enemies are never repainted, and 100 m+ is too far to see damage).
* Weapon moving parts (`stroke`, `jaw`, `steering`, chain links) are still not animated.

### Found in Tyler's test recordings (12/23)

* Robot "disappears" after wearing a looted part: the third-person camera slid about 30 m sideways
  (base-game bug, also with the models off). Fixed in PR 265 against `main`, merged into this branch.
* Wreck hanging in the sky: the lost-bot wreck kept its old height on a freshly generated map (base
  game bug, same PR).
* Overlapping wreck labels: tags of neighbouring wrecks now use three heights (same PR).
* Wheels looked raised: the models' wheels stand exactly on the ground line, the code-built ones sink
  3 to 12 cm. The legs model is now sunk by the same amount (`PartModels.GROUND_SINK`, from
  `tests/model_trial/ground_probe`). Hover and jet legs sit 8 to 25 cm higher than the code-built
  ones, on purpose left alone.
* The test build shows "MODELS TEST" on the title screen and in the window title.
* FPS and the long pilot bay load are the same with the models off (hub build 10.5 s without, 12.1 s
  with models in this container, 3 percent more triangles); tracked by the raid-lag thread.

### Weight, now

| | Code-built today | Round 1 | Round 2 close | Round 2 distance | Round 2 far |
|---|---:|---:|---:|---:|---:|
| Triangles per part (average) | 6.4k | 15k | 8.0k | 1.5k | 0.4k |
| Largest part | 26k | 37k | 15k | 2.8k | 0.8k |
| Triangles per robot (shipped enemy loadouts, average) | 28k | 80k | 42k | 17k | 12k |
| Mesh nodes per robot after merge | 53 (baked) | 68 to 128 | 78 | 77 | 20 |

120 robots in view, spread 8 to 150 m (the usual worst case), same seed:

| | Code-built today | Round 2, with distance switching | Round 2, switching off |
|---|---:|---:|---:|
| Draw calls | 11.7k | 14.7k (1.26x) | 18.9k |
| Triangles drawn (incl. shadows) | 6.3M | 4.6M (0.73x) | 8.4M |
| Scene nodes | 8.8k | 11.8k | 13.6k |
| Frame time, software renderer | 0.98 s | 1.12 s (1.15x) | 1.65 s |

The same 120 robots all within 6 to 40 m (a big fight, the hard case):

| | Code-built today | Round 2, with distance switching | Round 2, switching off |
|---|---:|---:|---:|
| Draw calls | 13.9k | 20.5k (1.47x) | 20.5k |
| Triangles drawn | 7.2M | 8.9M (1.22x) | 10.6M |
| Frame time, software renderer | 1.09 s | 1.73 s (1.59x) | 1.94 s |

Round 1 for comparison: 22.2k draw calls and 14.1M triangles in the spread crowd, 17.4M in the fight.

So the triangle problem is solved (a spread crowd is cheaper than today) and a big fight is about
1.2x. Draw calls are what is left: every part is 8 to 15 meshes (one per material per joint) at
every detail level, and the PR 256 bake cannot merge them. Close-up bots keep that cost.

Download: imported close models 62 MB, distance 14 MB, far 5 MB, shared textures 14 MB. The model
test zip is 146 MB against 52.8 MB for the latest playtest zip (about 93 MB more).

Build time per robot: 6 to 12 ms (code-built 7 to 16 ms).

### Checks that pass with the switch on

`part_models_test` (34 checks: coverage of all three files per id, muzzles, rig, wheels, belts, detail
swaps, chassis included), and `anim_polish`, `c54_anim`, `c66_damage_look`, `faction_marks`,
`raid_wrecks`, `chassis_salvage`, `more_parts`, `companion`. All of those also pass with the switch
off. With it on, `mesh_bake_test` fails as expected (GLB meshes are not merged by the bake), as do
`paint_test` and `builder_test` (they assume code-built meshes). The full suite has not been run.

### Open items after round 2

Some of these were finished later (see Round 3 below). The checks above, the weights and the "off by default" wording describe the trial; the models have since shipped on by default.

* ~~Pickups, shop shelves and inventory icons: `build_part_preview` still draws the code-built part.~~ Done in round 3.
* Cut draw calls further: fewer materials per part in the close models (a shared atlas), so a bot is
  3 to 4 meshes instead of 8 to 15.
* ~~Weapon `stroke` / `jaw` animation, steering.~~ Done in round 3.
* Eyeball that no two same-slot, same-rarity parts look alike (`part_looks_test` only checks the
  code looks). Near-identical size and triangle count: `comp_hound_legs` and `lynx_runners`, and a few
  chips (`red_mist`, `forge_mind`, `sprinter_daemon`). Five of the worst look-alikes (`comp_hound_legs`, `forge_mind`, `harrier_burst`, `stonewall_logic`, `flare_pistol`) were redesigned in the Dec 23 build; the rest of this check is still open.
* Robots with no head part get a small sensor puck (the models have no head, per the rules).

## Round 1 (heavy models, for the record)

Fit was already very good: 240 of 240 IDs match, scale and facing match, 89 of 89 weapon muzzles
match the code-built ones, hitboxes unchanged, damage tint, paint shop, faction marks, wreck and
salvage tests worked. The weight was the problem: about 80k triangles per robot against 30k, no mesh
merge, +115 MB download, 22.2k draw calls and 14.1M triangles for 120 robots. The lighter set above
came from the fix list sent back to ChatGPT.


## Round 3: loose parts and weapon animation

- Every loose-part view (pickups, inventory icons, codex, repair dock, recycler, trophies, shop shelves) now builds the GLB model when the switch is on. `RobotBuilder.build_part_preview` and `scripts/hub/vendors/part_models.gd` use the distance-1 model, which is plenty at icon size. `tests/part_models_test` checks all 240 parts in both views.
- `RobotAnim` now runs the weapon rig roles: `stroke` (bolt, slide, punch: kicks back `travel_m` along `travel_axis`, returns at `return_speed`), `jaw` (bends `bend_rad` about `bend_axis`, opens again), `chain` (shoes run round their loop, faster while swinging), `steering` (front axles follow the turn rate up to `steer_limit`). `WeaponSystem` already called `weapon_kick`; it now also kicks the rig, even when the robot is far from the camera.

## Enemy heads (12/24)

Raid enemies carry no head part, so they wore the code-built sensor puck while everything else
was a model. Now a regular enemy or boss wears a head model, **looks only**: no health, no
hitbox (the chassis box keeps its old head room), no loot, no part record. Which head comes
from `data/mechanics/enemy_heads.json` (by enemy type, bosses by loot table key; picked by bot
name so it is stable). `EnemyHeads` reads it, `EnemyDirector._make_enemy` sets
`Robot.cosmetic_head` before `setup`, `RobotBuilder.build(..., cosmetic_head)` builds it on a
`head_part` pivot. The pivot carries meta `min_lod = 1`, so `PartLod` never gives the head the
close model (cheap to draw); far away it still drops to the far model. Models off
(`--code-parts`) keeps the puck. Rivals keep their real head parts. Enemy drones keep the puck.
Test: `tests/enemy_heads_test.tscn`; picture: `tests/model_trial/enemy_heads_shot.tscn`.
