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
