# Raid performance: sleeping and merged meshes

Why: a big raid map (Rustfield, 120 bots, 20 drones, 646 containers) held about 51k nodes and 39.7k mesh instances, and every bot or container was ~20 to 170 separate meshes. This keeps a raid cheap without changing how it looks or plays. The measurements are in the PR that added it; the probe scenes are in `tests/lag_probes/`.

## Merged meshes (`scripts/robot/mesh_bake.gd`)

`MeshBake.bake(root, protect)` folds the static meshes of a finished model into a few meshes per joint.

- **Who bakes:** raid enemies and drones (`Robot._should_bake()`, true for `EnemyRobot` and `EnemyDrone`) and every `LootContainer`. The pilot's robot, the companion and previews do not (the paint shop edits them live).
- **What is merged:** visible meshes with one `StandardMaterial3D` and CPU-side arrays (primitive meshes and `MeshKit` meshes, which keep a copy in meta `cpu_arrays`). Meshes under the same joint with the same surface family and material settings become one mesh. Opaque, non-glowing meshes that differ only in colour merge too: the colour goes into vertex colours and the shared material is white, so `RobotBuilder.tint_pivot` (damage darkening) still works, because it darkens white.
- **What is kept as is:** everything `RobotAnim` poses (`rig_nodes()`), a container's lid and blinkers, glowing parts, faction marks (meta `faction_mark`), hidden meshes, anything with a script or a non-3D child, and any node with meta `no_bake`. Joints, pivots, muzzles, hitboxes and part hiding are untouched, so shooting, salvage and breaking parts off work as before.
- **Adding bot or container visuals:** nothing to do. If a new look must stay a separate node (it is animated, or other code finds it), add it to the protect list or set meta `no_bake`. New `MeshKit` helpers must commit through `MeshKit._commit` so their meshes can merge.
- **A/B switch:** run the game or a probe with the user argument `--no-bake` (after `--`) or set `MeshBake.enabled = false`.

## Far sleep

- **Containers** (`LootContainer.SLEEP_M` = 150 m): every mesh and the label stop drawing at 150 m, fading over the last 14 m (visibility ranges, via `DrawDistance.CAP_META`, so a lower draw-distance setting still wins). A container without blinking lights runs no per-frame script at all; ones with blinkers sleep through `FarSleep` (`scripts/deploy/far_sleep.gd`, 0.5 s tick, wakes at 140 m).
- **Bots and drones:** `EnemyDirector` already puts bots beyond 140 m to sleep (no AI, no physics step). Now `Robot.sync_extras()` also switches off their walk animation and damage-look scripts while asleep; a bot that dies asleep turns them back on so it still topples. Sleeping bots stay drawn, keep their hitboxes and are still visible through the optics, hit by long shots and shown by Echo Ping. Their name tags and role icons stay hidden unless pinged (PR 244; `EnemyRobot._process` is kept on for sleepers).

Tests: `tests/mesh_bake_test.tscn`.

## Live bot cap (`EnemyDirector`, `data/mechanics/enemy_cap.json`)

Why: the big maps spawn ~120 roster bots (plus drones) and each one costs nodes, memory and a per-frame `EnemyRobot._process` even asleep. Measured with `tests/lag_probes/fight.tscn` (headless, slow shared box): in a dense fight only ~21 of the 120 bots are awake, and the big per-bot cost (`move_and_slide` in `AIBrain._motor`, ~0.2 ms per awake bot per physics tick) is paid by awake bots only. So a cap of 50 mostly saves **nodes and memory** (about 28.3k to 21.8k nodes on Rustfield) and a little frame time in a fight; it does not change idle frame time. See "Numbers" below.

How it plays (all knobs are in the JSON; a map is opt-in with `maps.<id>.enabled`, and a map without it spawns its full roster exactly as before):

- **Cap:** only `live_cap` (50) roster bots exist at once. Bosses, bots at fixed `at` spots, near-extract guards and legacy `squad` entries are *fixed*: they always spawn (and count against the cap). The rest of the roster is picked at random in whole squads until the cap is full; what is left becomes the per-zone **reserve**. Red Yard and outer reserves stay in their own zone.
- **Budget:** the reserve (times `budget_mult`, default 1.0) is all a raid can ever respawn, so a raid never spawns more bots (loot, XP) than the roster it always had. When the reserve of a zone is empty, kills there are not replaced.
- **Respawns:** killing a roster bot books a replacement `respawn_delay` (40 to 80 s) later, and not before `first_respawn_after`. The replacement spawns at a data spawn spot 90 to 170 m from the pilot, out of the pilot's line of sight (`need_cover`), outside the drop-zone safe ring, not within `cleared_radius` of a kill from the last `cleared_hold` seconds, not crowded, and only while the live count is under the cap. If no spot qualifies it tries again on the next tick (`tick`, 2 s).
- **Recycling (map does not empty out):** every `recycle.interval` seconds, if fewer than `near_fraction` of the cap are within `near_radius` of the pilot, one idle bot that is asleep and farther than `min_distance` is moved to a fresh out-of-sight spot in the same zone. Moving costs no budget and adds no loot. A bot is **never** moved if it is a boss, bounty / mission / event / nemesis target, `always_tagged` (hauler), a wave unit or boss add, a rival, awake, not on patrol, aware, damaged, or has a squad mate that is busy or damaged. Any bot meta outside `EnemyDirector.CAP_BENIGN_METAS` also protects it, so new tags are safe by default.
- Reinforcement waves, boss adds and rivals do not count against the cap and are never respawned.

Tests: `tests/enemy_cap_test.tscn`.

### Numbers (fight probe, headless, slow shared 4-core box; trimmed mean ms per frame, two runs each, 8 s)

`tests/lag_probes/fight.tscn --scene=<map> --secs=8` (fight: pilot dropped into the densest bot cluster, god mode, firing; idle: `--at=spawn --fire=0`).

| Rustfield | process ms | physics ms | nodes | awake bots | bots within 60 m (fight) |
|---|---|---|---|---|---|
| fight, 120 bots (before) | 12.7 / 14.2 | 17.6 / 17.5 | 28.3k | 21 | 9 |
| fight, probe thinned to 50 | 10.2 / 13.0 | 15.6 / 18.0 | 21.8k | 12 | 5 |
| fight, live cap 50 (this change) | 11.9 / 10.2 | 9.6 / 8.0 | 21.2k | 6 | 4 |
| idle at spawn, 120 (before) | 6.6 / 4.9 | 7.6 / 6.7 | 28.3k | 5 | |
| idle at spawn, live cap 50 | 6.3 / 6.0 | 4.4 / 4.0 | 21.1k | 0 | |

Static Docks, fight: 121 bots 10.0 ms process / 12.4 ms physics, 28.7k nodes, 9 awake (one run); live cap 50: 9.4 / 9.5 process, 7.8 / 8.3 physics, 20.2k nodes, 5 awake.

Read it honestly: the cap's sure wins are about 25% fewer nodes (and the memory behind them) and no sleeping-bot upkeep; idle frame time barely moves (within the box's noise of about 1 to 2 ms), because sleeping bots are already cheap. In a fight, frame time only drops as far as the cap thins the dense cluster you happen to stand in (which random clusters did here, 9 to 4 bots, 21 to 6 awake, so physics roughly halved); a pilot who walks into one of the (smaller) clusters still fights its bots, and recycling keeps up to `near_fraction` of the cap (15 bots) within 150 m, about 1.5 times today's typical local density. The process ms rows are noisy; trust the node, awake and physics columns more.



## Robot foot collider (cheaper `move_and_slide`)
Every awake bot calls `move_and_slide` each physics tick, and it was the biggest single bot cost in fights (about 70% of a bot's per-tick time). The foot under the robot's body box (added so robots follow hills) was a tapered convex hull; against the map's triangle ground, convex-vs-face tests cost about twice a capsule-vs-face test. The foot is now a vertical capsule (radius `FOOT_RADIUS`, bottom at the ground), which rests on slopes the same way (`tests/slope_tilt_test`). Measured per `move_and_slide` call on the slow headless box (Rustfield fight probe, `tests/lag_probes/fight.tscn`): about 0.67 to 0.86 ms with the hull, 0.41 ms with the capsule; a sphere, cylinder or no foot at all measured 0.31 to 0.36 ms (the rest is the terrain query itself).
## Rustfield Container Port

WorldGen adds the gantry braces, operator cabs and hoists to the existing static
chunks. Each freight box in the port gets one set of door fittings. These share
a mesh across 48 m MultiMesh patches, cast no shadows and fade out at 85 m.
The container shells remain visible at the normal map distance. The visuals in
`scripts/deploy/rustfield_port.gd` use the original stack transforms and trolley
positions, so they consume no layout randomness and add no collision shapes.

Run `tests/rustfield_port_test.tscn` headless to compare seeded placement and
collision with the original generator. For off-screen views of the crane and
locking gear, use `tests/rustfield_port_shots.tscn` with `-- --dir=/tmp/port`.

## Fight CPU pass (Dec 24, "Speed up slow raid fights")

Why: Tyler's laptop recording showed the Scrap King fight at 11 to 15 FPS and other fights at 15 to 24. A render census of the boss fight (`tests/lag_probes/boss_census.tscn`, `boss_render.tscn`) showed the renderer is not the main cost: about 2,100 draw calls and 800k triangles in view at night with the flashlight on, and only about 5 ms of render-thread CPU. The cost is game scripts, and it grows with every awake bot because the physics tick runs 60 times a second and repeats when frames run long. A function-level profile of a fight (headless, `tests/lag_probes/fight.tscn --at=spawn --pull=8`, which is the laptop test recipe) found the items below. All five keep the look and the play as they were.

| What | Before | After | How |
|---|---|---|---|
| `LootInteract._nearest_target` (every physics tick) | ~1.6 ms | ~0.13 ms | Scanned all ~650 containers each tick. It now scans the ones within 45 m of where its list was built, and rebuilds the list when the pilot has walked 20 m, the group changed size, or 0.5 s passed. Reach is at most ~10 m, so the answer (and tie order) is the same. |
| `RaidLabel._process` (every frame, ~830 labels) | ~1.4 ms | ~0.07 ms | A label more than 24 m past the distance where it starts to shrink cannot change for seconds, so it parks (its `_process` is switched off). A shared `RaidLabelWaker` node looks at parked labels 5 times a second (at once after a camera cut) and wakes those within 12 m of that distance. |
| `ScanCard.refresh` (every frame while aiming at a bot) | ~0.4 ms | near 0 when nothing changed | It rewrote about 40 label texts and colours each frame. It now hashes what the card shows and returns when it is the same. |
| Sleeping drone tick | ~18 us each, ~20 drones | skipped | `EnemyDrone._physics_process` checks "asleep with my leader" before `robot_tick`. |
| `PartLod` swaps | all 6 parts of a bot in one frame (~10 ms) | at most 2 parts per frame over all bots | `_swap_some()` (budget `MAX_SWAPS_PER_FRAME`). `set_level()` still swaps everything at once for the death swap and tests. |

Together: the 8-bot fight probe went from about 11.2 ms process and 8.9 ms physics per tick to 9.6 and 6.8 on the same box, and the first two seconds of a fight (bots arriving, parts swapping) from about 41 to 47 ms a frame to about 20 to 26 ms. At 30 FPS the physics tick runs twice a frame, so the per-tick saving counts double.

What is still heavy (not changed here): `move_and_slide` for each awake bot (~0.25 ms per bot per tick, `AIBrain._motor`), the player's own physics step, building a bot (about 8 ms each for a reinforcement wave or boss adds, mostly `PartModels.instance` and `_dress`), and about 650 sleeping `EnemyRobot._process` calls (~0.2 ms). `PartModels._dress` could share one material per source material inside a part to cut a bot build by about a quarter; not done because the paint shop and damage tint write to those materials.

How to measure: `tests/lag_probes/fight.tscn` takes `--at=boss` (22 m from the first map boss) and `--pull=N` (N bots pulled to 10 to 22 m, like the laptop test). `boss_hitch.tscn` times the one-off events of a boss fight (slam, adds, reinforcement wave, shield break). `boss_census.tscn` counts draw calls per scene part and `boss_render.tscn` times render CPU with slices switched off (both need `VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run`; counts are exact, times are only relative on the software renderer).
