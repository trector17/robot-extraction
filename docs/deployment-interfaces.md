# Deployment module: interfaces

The deployment (one run in a map) lives in `scripts/deploy/`. Its data lives in
`data/maps.json`. The old `scripts/yard/yard.gd` stays as-is so the core smoke
test keeps passing; the new run scene is `scripts/deploy/deploy_world.gd`.

Godot 4.8, GDScript, everything built from code (no .tscn except tests).
Tuning numbers go in `data/maps.json`, never hard-coded when avoidable.

## Coordinates and zones

- Ground plane is XZ, y up. North is -Z. The player spawns in the south.
- Rustfield is 480 x 480 m (`half_size` 240).
- The Red Yard (PvP zone) is the rectangle `zones.red.bounds` (north third).
  It is walled off; the wall runs along `z = bounds.z[1]` with gate gaps of
  `gate_width` metres centred on each entry in `zones.red.gates`.
- `MapDB.zone_at(map_id, pos)` returns `"outer"` or `"red"`.

## Groups (every system may read these)

| Group | Members |
|---|---|
| `yard` | the DeployWorld node (also the old Yard) |
| `robots` | every robot in a run (player, enemies, rivals) |
| `enemies` | AI rogue bots (EnemyRobot) |
| `rivals` | AI rival pilots (RivalRobot, Red Yard PvP stand-ins) |
| `wrecks` | destroyed robots (set by Robot.die) |
| `pickups` | loose parts on the ground |
| `extracts` | ExtractPoint nodes |
| `loot_containers` | searchable containers (owned by the Loot thread) |
| `buildings` | Building root nodes from WorldGen |

## DeployWorld (scripts/deploy/deploy_world.gd), owned by the deployment lead

Node3D, joins `yard`. Builds the run in this order:

1. `Weather.new()` added as child, `weather.setup(map_id, rng)`.
2. `WorldGen.build(self, map_id, rng, keep_clear)` returns `world_info`.
3. Extract points, the player, `EnemyDirector`, `Minimap`, `Hud`.

Public API used by robots and other systems:

- `player: PlayerRobot`, `map_id: String`, `run_over: bool`, `world_info: Dictionary`
- `weather: Weather`, `director: EnemyDirector`
- `log_msg(text)`, `spawn_part_pickup(id, pos)`, `end_run(extracted)`
- `add_alert(amount: float, reason: String)` forwards to the director.
- `zone_of(pos) -> String`
- `signal zone_changed(robot, from_zone, to_zone)` for the player only.

## WorldGen (scripts/deploy/world_gen.gd)

`class_name WorldGen extends RefCounted`

`static func build(parent: Node3D, map_id: String, rng: RandomNumberGenerator, keep_clear: Array) -> Dictionary`

`keep_clear` is an Array of `{"pos": Vector3, "radius": float}` (spawn, extracts)
that must stay free of obstacles. It builds ground, perimeter, the Red Yard
wall with gates, roads, districts, buildings and cover as children of
`parent`, and returns:

```
{
  "buildings": [ {"node": Node3D, "name": String, "center": Vector3, "size": Vector3,
                   "rot": float, "zone": String, "district": String,
                   "doors": [Vector3], "roof": Node3D} ],
  "container_spots": [ {"pos": Vector3, "kind": String, "zone": String, "indoor": bool} ],
  "crate_spots": [ {"pos": Vector3, "zone": String} ],
  "spawn_spots": [ {"pos": Vector3, "zone": String, "district": String} ],
  "patrol_points": [ {"pos": Vector3, "zone": String} ],
  "landmarks": [ {"name": String, "pos": Vector3, "zone": String} ],
  "roads": [ {"from": Vector3, "to": Vector3, "width": float} ],
  "obstacles": [ {"pos": Vector3, "radius": float} ],
  # freeform maps (maps.json "terrain"), see TerrainFeatures:
  "outline": {"half": float, "step": float, "edges": [PackedFloat32Array x4], "style": String},
  "water": [ {"name": String, "style": "river"|"slag", "width": float, "points": [Vector3]} ],
  "bridges": [ {"pos": Vector3, "dir": Vector3, "length": float, "width": float, "name": String, "water": int} ],
  "hills": [ {"pos": Vector3, "radius": float, "height": float, "name": String} ],
  "nav": {"grid": PackedByteArray, "nc": int, "cell": float, "half": float}   # occupancy grid, SOLID = 1
}
```

Freeform terrain (scripts/deploy/terrain_features.gd, data `maps.<id>.terrain`):
an irregular cliff outline instead of a square edge, rivers or slag canals that
block movement except at bridges (placed where roads cross, topped up to
`bridges_min` and `max_gap`), climbable hills with real ground collision, set
pieces (`fallen_titan`, `slag_falls`, `cooling_towers`), and winding roads
(`road_wind`). Every WorldGen spot (containers, crates, spawns, patrols) is taken
from the occupancy grid, so it is never in water, on a hill or past the cliffs.
Anything placed at an arbitrary point should check
`WorldGen.is_walkable(world_info, pos)`; AI routes use
`TerrainFeatures.crosses_water(world_info, a, b)`.

Container kinds (Loot thread's `LootContainer.create(kind, map_id, zone, seed)`):
indoor `locker`, `safe`, `server_rack`, `toolbox`, `box`; outdoor `crate`,
`bag`, `duffel`, `box`. WorldGen only returns spots; DeployWorld spawns them.

## Weather (scripts/deploy/weather.gd)

`class_name Weather extends Node`. Owns the WorldEnvironment, the sun, sky,
fog, day/night, and precipitation particles that follow the active camera.

- `setup(map_id: String, rng: RandomNumberGenerator)` reads `maps.<id>.weather`.
- `current: String` (pattern id), `display_name: String`
- `visibility_mult: float` (1.0 clear, lower in fog/dust/rain) for AI detection
- `cooling_mult: float` (rain cools robots faster, dust slower)
- `scanner_mult: float` (minimap scanner range; storms interfere)
- `hour: float` (0..24)
- `signal weather_changed(id: String, display_name: String, description: String)`
- `signal lightning_strike(pos: Vector3)`
- `force(id: String)` for tests.

## Minimap (scripts/deploy/minimap.gd)

`class_name Minimap extends Control`. `bind(world: Node3D)` where world is the
DeployWorld (reads `player`, `map_id`, `world_info`, `weather`). Draws a corner
minimap and a full map toggled with M (action `toggle_map`, added by the
minimap if missing).

## EnemyDirector and RivalRobot

`class_name EnemyDirector extends Node`. `setup(world: Node3D, map_id: String, rng)`.
Spawns zone rosters from maps.json at `world_info.spawn_spots`, squads,
patrols between `patrol_points`, the boss, rival arrivals, alert level and
reinforcement waves, and AI sleep for robots far from the player.

- `alert: float` (0..max), `add_alert(amount, reason)`, `signal alert_changed(value)`
- `signal wave_spawned(index: int)`
- `alive_enemies() -> int`, `alive_rivals() -> int`
- `on_extract_called(point: ExtractPoint, caller: Robot)`
- `reveal_player(seconds: float)` (crate pings; gate scan only when `zones.red.one_way` is false)
- Live cap (optional, per map in `data/mechanics/enemy_cap.json`, see `docs/raid-performance.md`): `live_cap` (-1 = off),
  `cap_live_count()`, `reserve_left()`, `respawned_total`, `recycled_total`, `cap_recyclable(robot)`.
  With a cap on, only `live_cap` roster bots exist at once and the rest are respawned after kills, out of sight. Bots
  from roster entries that can be respawned carry meta `pool`. Systems that tag a roster bot as a target must set a
  meta (`bounty`, `mission`, `event`, ...) or `always_tagged`, which keeps it from being moved. `setup()` reads
  `cap_override` (a Dictionary set before it) over the JSON, for tests.

`class_name RivalRobot extends EnemyRobot` (scripts/deploy/rival_robot.gd):
AI pilot that roams the Red Yard, strips wrecks, searches containers, calls
extracts, fights the player. Has `cargo_parts: Array`, `personality: String`.
On death its wreck also holds its cargo.

## Run results

`GameState.finish_run(extracted, cargo_parts, cargo_scrap, junk, lost_equipped := [], zone_name := "")`
`lost_equipped` is an Array of `{"slot", "id"}` that leave the stash. The
deployment decides it from `MapDB.death_rules(map_id, zone)` and
`MapDB.equipped_losses(...)`.
