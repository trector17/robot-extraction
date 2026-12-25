class_name EnemyDirector
extends Node
## Runs everything hostile in a deployment:
##   - spawns each zone's roster from data/maps.json (squads, near-extract
##     guards, fixed spots, the boss) with homes and patrol routes
##   - AI level of detail: robots far from the player (and from any rival
##     pilot) sleep, so 60+ robots stay cheap
##   - optional live-bot cap (data/mechanics/enemy_cap.json): only `live_cap`
##     roster bots exist at once, the rest of the roster is a reserve that is
##     respawned out of sight after kills, and far idle bots are moved near
##     the player as they travel (see "live cap" below)
##   - the alert level (gunshots, kills, extract flares) and the
##     reinforcement waves it triggers
##   - AI rival pilots arriving in the Red Yard over time
##   - reactions to extract call-ins and reveals (reveal_player: crate pings,
##     and gate scans on maps with zones.red.one_way false)
##
## Usage (DeployWorld): director = EnemyDirector.new(); add_child(director);
## director.setup(self, map_id, rng). The director connects to every
## ExtractPoint's `called` signal itself.

signal alert_changed(value: float)
signal wave_spawned(index: int)
signal rival_arrived(rival: RivalRobot)
signal hot_zone_changed(on: bool)   # C62: high alert turns the yard into a HOT ZONE

const EnemyRobotScript := preload("res://scripts/robot/enemy_robot.gd")
const RivalRobotScript := preload("res://scripts/deploy/rival_robot.gd")
const CAP_PATH := "res://data/mechanics/enemy_cap.json"

## Bot metas that never block recycling a bot. Anything else (boss, bounty,
## mission, event, nemesis_id, wave, boss_add, a future tag...) protects it.
const CAP_BENIGN_METAS := ["zone", "type", "base_detect", "role_swap_of", "asleep", "pool", "_ai_watched", "base_cooling", EnemyScaling.META_CLASS, EnemyDrone.META_DRONES]

const DEFAULT_ALERT := {
	"max": 100.0,
	"decay_per_second": 0.6,
	"decay_delay": 6.0,
	"gunshot": 0.25,
	"kill": 4.0,
	"boss_kill": 20.0,
	"rival_kill": 10.0,
	"extract_call": 15.0,
	"rearm_drop": 20.0,
	"wave_distance": [50, 80],
	"waves": [
		{"threshold": 55, "count": 2, "types": ["scav", "patrol"]},
		{"threshold": 80, "count": 2, "types": ["patrol", "brute"]},
		{"threshold": 98, "count": 3, "types": ["patrol", "brute", "sentinel"]},
	],
}

const DEFAULT_RIVALS := {
	"arrive_seconds": [45, 150, 270],
	"then_every": 180,
	"max_alive": 3,
	"extract_after": [200, 320],
	"gate_clearance": 40.0,  # C64: rivals never link in this close to a Red Yard gate mouth
	"health_mult": 2.5,   # C33: on top of each profile; rank-1 rivals outlast the starter rifle
	"damage_mult": 1.25,
	"jackpot": {"chance": 0.3, "tiers": [3, 5], "condition": [1.0, 1.0], "scrap": 60},
	"profiles": [
		{"name": "Kestrel", "personality": "hunter", "health_mult": 1.0, "damage_mult": 0.6, "aim_error": 2.5, "detect": 50,
			"loadout": {"chassis": "brawler_hull", "legs": "walker_legs", "weapon_l": "scrap_rifle", "weapon_r": "ion_laser", "core": "reactor_core"}},
		{"name": "Magpie", "personality": "looter", "health_mult": 1.0, "damage_mult": 0.55, "aim_error": 3.5, "detect": 44,
			"loadout": {"chassis": "light_frame", "legs": "scout_wheels", "weapon_l": "scrap_rifle", "weapon_r": "buzz_saw", "core": "battery_core"}},
		{"name": "Rustbucket", "personality": "scavenger", "health_mult": 1.0, "damage_mult": 0.6, "aim_error": 4.0, "detect": 40,
			"loadout": "junkyard"},
		{"name": "Vex", "personality": "hunter", "health_mult": 1.1, "damage_mult": 0.6, "aim_error": 2.0, "detect": 52,
			"loadout": {"chassis": "brawler_hull", "legs": "heavy_treads", "weapon_l": "buzz_saw", "weapon_r": "power_fist", "core": "reactor_core"}},
	],
}

# --------------------------------------------------------------- tunables
## Tests that count the whole roster set this to turn the live cap off for every
## director (an explicit `enabled` in cap_override still wins).
static var cap_force_off: bool = false
var time_scale: float = 1.0          # speeds up alert decay and rival arrivals
var sleep_distance: float = 140.0     # robots farther than this from the player sleep
var wake_margin: float = 10.0         # hysteresis: wake again at sleep_distance - margin
var rival_wake_radius: float = 60.0   # robots near a rival stay awake (rival fights)
var lod_interval: float = 0.5
var condition: Dictionary = {}       # C61: the run's yard condition (set before setup)
var spawn_clearance: float = 35.0     # roster robots never spawn this close to the player
var rivals_enabled: bool = true
var cap_override: Dictionary = {}     # tests / dev: merged over data/mechanics/enemy_cap.json (set before setup)

# ------------------------------------------------------------------ state
var world: Node3D
var map_id: String = ""
var rng: RandomNumberGenerator
var alert: float = 0.0
var alert_cfg: Dictionary = {}
var rival_cfg: Dictionary = {}
var elapsed: float = 0.0
var squads: Array = []                # Array of Array[EnemyRobot]
var wave_armed: Array = []
var waves_spawned: int = 0
var rivals_spawned: int = 0
var spawned_by_zone: Dictionary = {}  # zone -> roster robots spawned
var _robots: Array = []               # every robot the director spawned
var _wave_units: Array = []           # {robot, until}
var _last_alert_add: float = -100.0
var _lod_timer: float = 0.0
var _squad_of: Dictionary = {}        # robot -> squad index
var _last_attacker: Dictionary = {}   # robot -> Robot that last hit it
var _prev_cooldowns: Dictionary = {}
var _next_arrival_idx: int = 0
var _next_arrival_time: float = INF
var _connected_extracts: Dictionary = {}
var _extract_handled: Dictionary = {} # point -> caller id handled for this call
var _ext_scan_timer: float = 0.0
var _wave_steer_timer: float = 0.0

# live cap (see "live cap" section); live_cap < 0 means off
var cap_cfg: Dictionary = {}
var live_cap: int = -1
var respawned_total: int = 0           # bots the reserve has spawned so far
var recycled_total: int = 0            # idle bots moved near the player so far
var _reserve: Dictionary = {}          # zone -> roster bots still unspawned (the raid budget)
var _pool_entries: Dictionary = {}     # zone -> roster entry per poolable bot (respawn type mix)
var _skip_groups: Dictionary = {}      # "zone:entry:group" -> true, groups held back at setup
var _tickets: Array = []               # elapsed times at which a kill's replacement is due
var _cleared: Array = []               # {pos, until}: kill sites that stay clear for a while
var _cap_timer: float = 0.0
var _recycle_timer: float = 0.0


func setup(p_world: Node3D, p_map_id: String, p_rng: RandomNumberGenerator) -> void:
	world = p_world
	map_id = p_map_id
	rng = p_rng if p_rng else RandomNumberGenerator.new()
	var m := MapDB.get_map(map_id)
	alert_cfg = DEFAULT_ALERT.duplicate(true)
	var a: Variant = m.get("alert", MapDB.data().get("alert", {}))
	if a is Dictionary:
		alert_cfg.merge(a, true)
	rival_cfg = DEFAULT_RIVALS.duplicate(true)
	var rc: Variant = MapDB.zone(map_id, "red").get("rivals", null)
	if rc is Dictionary:
		rival_cfg.merge(rc, true)
	if MapDB.zone(map_id, "red").is_empty():
		rivals_enabled = false
	if condition.has("rival_max_bonus"):  # C61: Bounty Season
		rival_cfg["max_alive"] = int(rival_cfg.get("max_alive", 3)) + int(condition["rival_max_bonus"])
	wave_armed.clear()
	for w in alert_cfg["waves"]:
		wave_armed.append(true)
	var arr: Array = rival_cfg.get("arrive_seconds", [])
	_next_arrival_time = float(arr[0]) if arr.size() > 0 else INF
	_load_cap_cfg()
	_spawn_rosters()
	_connect_extracts()
	_update_lod(true)


# ============================================================== spawning
func _world_dict() -> Dictionary:
	if world == null:
		return {}
	var wi: Variant = world.get("world_info")
	return wi if wi is Dictionary else {}


func _info(key: String) -> Array:
	if world == null:
		return []
	var wi: Variant = world.get("world_info")
	if wi is Dictionary:
		return (wi as Dictionary).get(key, [])
	return []


func _player() -> Robot:
	if world == null:
		return null
	var p: Variant = world.get("player")
	return p if p is Robot and is_instance_valid(p) else null


func _player_pos() -> Vector3:
	var p := _player()
	return p.global_position if p else Vector3(0, 0, 1e6)


func _spawn_rosters() -> void:
	var zones: Dictionary = MapDB.get_map(map_id).get("zones", {})
	if live_cap >= 0:
		_plan_cap(zones)
	for zid in zones:
		spawned_by_zone[zid] = 0
		var roster: Array = (zones[zid] as Dictionary).get("roster", [])
		# Legacy "squad": [x, z] entries that share a spot form one squad.
		var legacy_squads: Dictionary = {}
		for ei in roster.size():
			_spawn_entry(String(zid), roster[ei], legacy_squads, ei)


## Roster bots an entry spawns (C61: Heavy Patrols scale everything but
## fixed-spot bosses).
func _entry_count(entry: Dictionary) -> int:
	var count := int(entry.get("count", 1))
	if not entry.has("at"):
		count = YardConditions.roster_count(condition, count)
	return count


func _spawn_entry(zone_id: String, entry: Dictionary, legacy_squads: Dictionary, entry_index: int = -1) -> void:
	var type_id := String(entry.get("type", "scav"))
	if not PartDB.enemy_types.has(type_id):
		push_warning("EnemyDirector: unknown enemy type '%s'" % type_id)
		return
	var count := _entry_count(entry)
	var squad_size := int(entry.get("squad_size", 1))
	var poolable := live_cap >= 0 and _entry_poolable(entry)
	var spots := _zone_spots(zone_id)
	var anchor := Vector3.INF          # current squad_size anchor
	var legacy_anchor := Vector3.INF   # fixed "squad": [x, z] spot
	var squad: Array = []
	if entry.has("squad") and entry["squad"] is Array:
		var key := str(entry["squad"])
		legacy_anchor = MapDB.v3(entry["squad"])
		if not legacy_squads.has(key):
			legacy_squads[key] = squads.size()
			squads.append([])
		squad = squads[legacy_squads[key]]
	var extracts: Array = []
	for ex in MapDB.extracts(map_id):
		if String(ex.get("zone", "outer")) == zone_id:
			extracts.append(MapDB.v3(ex["pos"]))
	for i in count:
		if poolable and _skip_groups.has(_group_key(zone_id, entry_index, i, squad_size)):
			continue   # held back in the reserve (live cap)
		var pos: Vector3
		if entry.has("at") and entry["at"] is Array:
			pos = MapDB.v3(entry["at"]) + (_ring(i, 3.5) if i > 0 else Vector3.ZERO)
		elif legacy_anchor != Vector3.INF:
			pos = legacy_anchor + _ring(squad.size(), 3.5)
		elif bool(entry.get("near_extract", false)) and extracts.size() > 0:
			var ex: Vector3 = extracts[i % extracts.size()]
			var toward := (Vector3.ZERO - ex)
			toward.y = 0.0
			toward = toward.normalized() if toward.length() > 0.1 else Vector3.FORWARD
			pos = ex + toward * rng.randf_range(8.0, 13.0) + Vector3(rng.randf_range(-3, 3), 0, rng.randf_range(-3, 3))
		elif squad_size > 1:
			if i % squad_size == 0:
				anchor = _pick_spot(spots, zone_id)
				squad = []
				squads.append(squad)
			pos = anchor + _ring(i % squad_size, 3.5)
			if i % squad_size == squad_size - 1:
				anchor = Vector3.INF
		else:
			pos = _pick_spot(spots, zone_id)
		# C70: some squads trade their last member for a support role (one
		# for one, so density is unchanged). See ai.json role_swaps.
		var spawn_type := type_id
		if squad_size > 1 and not entry.has("loadout") and not bool(entry.get("boss", false)):
			spawn_type = EnemyRoles.swap_type(type_id, i / squad_size, squad_size, i % squad_size == squad_size - 1)
		var e: EnemyRobot
		if spawn_type != type_id:
			var sub := entry.duplicate()
			for k in ["name", "role", "loot"]:
				sub.erase(k)
			e = _make_enemy(spawn_type, sub, zone_id, pos)
			e.set_meta("role_swap_of", type_id)
		else:
			e = _make_enemy(type_id, entry, zone_id, pos)
		if bool(entry.get("near_extract", false)) or bool(entry.get("boss", false)):
			e.patrol_route = _guard_route(pos)
		else:
			e.patrol_route = _make_route(pos, zone_id)
		spawned_by_zone[zone_id] = int(spawned_by_zone.get(zone_id, 0)) + 1
		if poolable:
			e.set_meta("pool", true)
		if squad_size > 1 or entry.has("squad"):
			squad.append(e)
			_squad_of[e] = squads.find(squad)
	_squad_of.clear()
	for si in squads.size():
		for r in squads[si]:
			_squad_of[r] = si


func _ring(i: int, r: float) -> Vector3:
	if i == 0:
		return Vector3.ZERO
	var a := TAU * float(i) / 5.0 + 0.3
	return Vector3(cos(a), 0, sin(a)) * r


func _zone_spots(zone_id: String) -> Array:
	var out: Array = []
	for s in _info("spawn_spots"):
		if s is Dictionary and String(s.get("zone", "outer")) == zone_id:
			out.append(s["pos"])
	return out


func _zone_points(zone_id: String) -> Array:
	var out: Array = []
	for s in _info("patrol_points"):
		if s is Dictionary and String(s.get("zone", "outer")) == zone_id:
			out.append(s["pos"])
	return out


func _pick_spot(spots: Array, zone_id: String) -> Vector3:
	var pp := _player_pos()
	var good: Array = []
	for s in spots:
		var v: Vector3 = s
		if v.distance_to(pp) < spawn_clearance:
			continue
		var crowded := false
		for r in _robots:
			if is_instance_valid(r) and (r as Node3D).position.distance_to(v) < 5.0:
				crowded = true
				break
		if not crowded:
			good.append(v)
	if good.is_empty():
		good = spots.filter(func(v: Vector3) -> bool: return v.distance_to(pp) >= spawn_clearance)
	if good.size() > 0:
		var v: Vector3 = good[rng.randi() % good.size()]
		if absf(v.y) > 1.5:
			return v   # 12-18: storey / hangar / deck spot: no jitter off the edge
		return v + Vector3(rng.randf_range(-2, 2), 0, rng.randf_range(-2, 2))
	return _random_in_zone(zone_id)


func _random_in_zone(zone_id: String) -> Vector3:
	var half := float(MapDB.get_map(map_id).get("half_size", 90)) - 8.0
	var pp := _player_pos()
	for attempt in 40:
		var p := Vector3(rng.randf_range(-half, half), 0, rng.randf_range(-half, half))
		if MapDB.zone_at(map_id, p) == zone_id and p.distance_to(pp) >= spawn_clearance \
				and TerrainFeatures.is_walkable(_world_dict(), p, 4.0) and not _hits_safe_zone(p, p):
			return p
	# never an unchecked random point (it could be inside a cliff): fall back
	# to a known spawn spot or patrol point in the zone
	var known := _zone_spots(zone_id)
	if known.is_empty():
		known = _zone_points(zone_id)
	if not known.is_empty():
		return known[rng.randi() % known.size()]
	return Vector3(rng.randf_range(-half, half), 0, rng.randf_range(-half, half))


## Is p (or the straight walk a->p) inside the drop-zone safe zone?
func _hits_safe_zone(a: Vector3, p: Vector3) -> bool:
	if world == null or not world.has_method("in_safe_zone"):
		return false
	var c: Vector3 = world.get("drop_pos")
	var r := float(world.get("safe_radius"))
	var q := Geometry2D.get_closest_point_to_segment(Vector2(c.x, c.z), Vector2(a.x, a.z), Vector2(p.x, p.z))
	return q.distance_to(Vector2(c.x, c.z)) < r


func _make_route(home: Vector3, zone_id: String) -> Array:
	var pts := _zone_points(zone_id)
	var wd := _world_dict()
	var near: Array = []
	for p in pts:
		var d := (p as Vector3).distance_to(home)
		# freeform maps: don't send a patrol straight across a river
		if d > 6.0 and d < 70.0 and not TerrainFeatures.crosses_water(wd, home, p) and not _hits_safe_zone(home, p):
			near.append(p)
	near.shuffle()
	var route: Array = [home]
	if near.size() >= 2:
		# Patrols walk point -> point and loop back home, so every leg (not
		# just home -> point) must stay out of the drop-zone safe area.
		var want := rng.randi_range(2, 4)
		for p in near:
			if route.size() > want:
				break
			if not _hits_safe_zone(route[route.size() - 1], p) and not TerrainFeatures.crosses_water(wd, route[route.size() - 1], p):
				route.append(p)
		_close_route(route, home)
		if route.size() >= 3:
			return route
		route = [home]
	# No patrol points nearby: wander around home, staying in the zone. Near a
	# zone edge many random points fall outside, so try a few more times and
	# fall back to a tight guard loop.
	for attempt in 16:
		if route.size() >= 4:
			break
		var a := rng.randf_range(0, TAU)
		var p := home + Vector3(cos(a), 0, sin(a)) * rng.randf_range(12.0, 28.0)
		var last: Vector3 = route[route.size() - 1]
		if (map_id == "" or MapDB.zone_at(map_id, p) == zone_id) and TerrainFeatures.is_walkable(wd, p) \
				and not TerrainFeatures.crosses_water(wd, home, p) and not _hits_safe_zone(home, p) \
				and not _hits_safe_zone(last, p):
			route.append(p)
	_close_route(route, home)
	if route.size() < 2:
		return _guard_route(home)
	return route


## Drop trailing waypoints until the closing leg back to home clears the
## drop-zone safe area.
func _close_route(route: Array, home: Vector3) -> void:
	while route.size() > 1 and _hits_safe_zone(route[route.size() - 1], home):
		route.pop_back()


func _guard_route(home: Vector3) -> Array:
	var route: Array = [home]
	for i in 3:
		var a := TAU * i / 3.0 + rng.randf_range(-0.4, 0.4)
		route.append(home + Vector3(cos(a), 0, sin(a)) * rng.randf_range(5.0, 9.0))
	return route


func _make_enemy(type_id: String, entry: Dictionary, zone_id: String, pos: Vector3) -> EnemyRobot:
	var t: Dictionary = PartDB.enemy_types[type_id]
	var e: EnemyRobot = EnemyRobotScript.new()
	var nm := String(entry.get("name", t.get("name", type_id)))
	e.display_name = nm
	e.health_mult = float(entry.get("health_mult", t.get("health_mult", 1.0)))
	e.damage_mult = float(entry.get("damage_mult", t.get("damage_mult", 1.0)))
	e.aim_error_deg = float(entry.get("aim_error", t.get("aim_error", 4.0)))
	e.detect_range = float(entry.get("detect", t.get("detect", 30.0)))
	var lo: Variant = entry.get("loadout", t["loadout"])
	var insts: Dictionary = {}
	if lo is Dictionary:  # enemy gear + difficulty scaling (data/mechanics/enemy_scaling.json)
		var g := EnemyScaling.apply(e, type_id, entry, lo, map_id, zone_id, rng)
		lo = g["loadout"]
		insts = g["instances"]
	var boss := bool(entry.get("boss", false))
	e.cosmetic_head = EnemyHeads.pick(type_id, String(entry.get("loot", "boss")) if boss else "", nm)   # looks only, see EnemyHeads
	e.setup(lo, "enemy", false, insts)
	if boss:
		_make_big(e, float(entry.get("scale", 1.35)))
	pos = clear_spot(pos)  # Tyler 12/18: never inside a wall (phantom scanner dots)
	e.position = Vector3(pos.x, WorldGen.surface_y(_world_dict(), pos) + 0.3, pos.z)  # 12-18: hills, hangars, storeys (pos.y = level hint)
	e.rotation.y = rng.randf_range(-PI, PI)
	e.use_steering = true
	# Pocket loot table key (Loot.enemy_table): bosses roll the boss table.
	# A boss entry may name its own table ("loot": "b_vault_warden").
	e.enemy_type = String(entry.get("loot", "boss")) if boss else type_id
	var role := String(entry.get("role", t.get("role", "")))
	if role != "":
		e.role = role
	e.set_meta("zone", zone_id)
	e.set_meta("type", type_id)
	e.set_meta("base_detect", e.detect_range)
	if boss:
		e.set_meta("boss", true)
		BossFight.attach(e, String(entry.get("signature", EnemyScaling.section("boss").get("default_signature", ""))))  # C32: boss bar, phases, signature move
	world.add_child(e)
	e.add_to_group("robots")
	e.target = _player()
	e.player_target = e.target
	EnemyDrone.maybe_deploy(e, type_id, zone_id, rng)  # enemy companions (EnemyScaling "companions")
	if boss and e.name_tag:
		e.name_tag.text = "BOSS: %s" % nm
		e.name_tag.modulate = Color(1.0, 0.75, 0.15)
		e.name_tag.font_size = 56
	_track(e)
	return e


## Bosses are drawn and hit bigger. Visuals, hitboxes and the body collider
## all scale from the robot origin, so they stay lined up.
func _make_big(r: Robot, s: float) -> void:
	for c in r.get_children():
		if c is Node3D and not (c is Label3D):
			(c as Node3D).scale = Vector3.ONE * s
	r.chest_height *= s


func _track(r: Robot) -> void:
	_robots.append(r)
	r.damaged.connect(_on_robot_damaged.bind(r))
	r.died.connect(_on_robot_died)
	if r is EnemyRobot and not (r is RivalRobot):
		(r as EnemyRobot).alerted.connect(_on_enemy_alerted)


# ============================================================ main loop
func _physics_process(delta: float) -> void:
	if world == null:
		return
	var sd := delta * time_scale
	elapsed += sd
	_poll_gunshots()
	# Alert decay
	if alert > 0.0 and elapsed - _last_alert_add > float(alert_cfg["decay_delay"]):
		_set_alert(alert - float(alert_cfg["decay_per_second"]) * sd)
	# Rivals
	if rivals_enabled and elapsed >= _next_arrival_time:
		_schedule_next_arrival()
		if alive_rivals() < int(rival_cfg.get("max_alive", 3)):
			spawn_rival()
	# LOD
	_lod_timer -= delta
	if _lod_timer <= 0.0:
		_lod_timer = lod_interval
		_update_lod(false)
		_apply_weather()
	# Wave units keep homing on the player.
	_wave_steer_timer -= delta
	if _wave_steer_timer <= 0.0:
		_wave_steer_timer = 2.0
		_steer_waves()
	_ext_scan_timer -= delta
	if _ext_scan_timer <= 0.0:
		_ext_scan_timer = 2.0
		_connect_extracts()
	if live_cap >= 0:
		_cap_process(delta)


func _schedule_next_arrival() -> void:
	_next_arrival_idx += 1
	var arr: Array = rival_cfg.get("arrive_seconds", [])
	if _next_arrival_idx < arr.size():
		_next_arrival_time = float(arr[_next_arrival_idx])
	else:
		var every := float(rival_cfg.get("then_every", 0))
		_next_arrival_time = elapsed + every if every > 0.0 else INF


# ================================================================== LOD
func _update_lod(force: bool) -> void:
	var pp := _player_pos()
	var rival_pos: Array = []
	for r in get_tree().get_nodes_in_group("rivals"):
		if is_instance_valid(r) and not (r as Robot).dead:
			rival_pos.append((r as Node3D).global_position)
	for r in _robots:
		if not is_instance_valid(r):
			continue
		var robot := r as Robot
		if robot is RivalRobot:
			_set_awake(robot, true, force)  # few, and they drive the PvP story
			continue
		var p := robot.global_position
		var d := p.distance_to(pp)
		var awake := robot.is_physics_processing()
		var want: bool
		if d < sleep_distance - wake_margin:
			want = true
		elif d > sleep_distance:
			want = false
		else:
			want = awake
		if not want:
			for rp in rival_pos:
				if p.distance_to(rp) < rival_wake_radius:
					want = true
					break
		_set_awake(robot, want, force)


func _set_awake(r: Robot, on: bool, force: bool) -> void:
	if not force and r.is_physics_processing() == on:
		return
	r.set_physics_process(on)
	# Sleeping bots keep their (cheap) idle _process: EnemyRobot.refresh_overhead_marks
	# hides their tag and role glyph until an Echo Ping. Without it, every
	# far-away bot (the ones you see across the map) kept its icon (Tyler 12/22).
	r.set_process(on or r.dead or r is EnemyRobot)
	# far-sleep: no walk animation or limp scripts out of range, just one pose
	# that sits on the slope
	r.sync_extras(on, Vector3.ZERO if on else WorldGen.slope_normal(_world_dict(), r.global_position))
	r.set_meta("asleep", not on)


func is_asleep(r: Robot) -> bool:
	return not r.is_physics_processing()


func _apply_weather() -> void:
	var vis := 1.0
	var w: Variant = world.get("weather")
	if w is Object and is_instance_valid(w):
		var v: Variant = (w as Object).get("visibility_mult")
		if v != null:
			vis = clampf(float(v), 0.3, 1.5)
	for r in _robots:
		if is_instance_valid(r) and r.has_meta("base_detect"):
			(r as EnemyRobot).detect_range = float(r.get_meta("base_detect")) * vis


# ================================================================ alert
func add_alert(amount: float, reason: String = "", at: Vector3 = Vector3.INF) -> void:
	if amount > 0.0:
		_last_alert_add = elapsed
	_set_alert(alert + amount)
	_note_alert_source(amount, at)  # Tyler 12/18: the hot zone has a place on the map
	if reason != "" and amount >= 10.0:
		_log("Alert +%d: %s" % [int(amount), reason])


func _set_alert(v: float) -> void:
	var mx := float(alert_cfg["max"])
	var old := alert
	alert = clampf(v, 0.0, mx)
	if is_equal_approx(old, alert):
		return
	alert_changed.emit(alert)
	_update_hot_zone()  # C62
	var waves: Array = alert_cfg["waves"]
	var pct := alert / mx * 100.0
	for i in waves.size():
		var th := float(waves[i].get("threshold", 50))
		if wave_armed[i] and pct >= th:
			wave_armed[i] = false
			_spawn_wave(i, waves[i])
		elif not wave_armed[i] and pct < th - float(alert_cfg["rearm_drop"]):
			wave_armed[i] = true


func alert_percent() -> float:
	return alert / float(alert_cfg["max"]) * 100.0


# ============================================================== live cap
## Data-driven (data/mechanics/enemy_cap.json, per map). Off by default.
##   - setup keeps the fixed roster members (bosses, "at" spots, near-extract
##     guards, legacy squads) and a random set of roster groups up to
##     `live_cap`; the rest of the roster is a per-zone reserve (the raid
##     budget: reserve x budget_mult, so a raid never spawns more than the
##     roster it always had)
##   - a kill of a roster bot books a replacement for `respawn_delay` later
##     (never before `first_respawn_after`); it spawns from the reserve at a
##     spawn spot `respawn_distance` from the player, out of sight, away from
##     recent kill sites, never in the drop-zone safe ring
##   - idle far bots (past `recycle.min_distance`, asleep, unhurt, untagged)
##     are moved near the player when too few bots are close, so the map does
##     not empty out as the player travels. Moving a bot costs no budget.
func _load_cap_cfg() -> void:
	live_cap = -1
	cap_cfg = {}
	var data: Dictionary = {}
	if FileAccess.file_exists(CAP_PATH):
		var f := FileAccess.open(CAP_PATH, FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				data = parsed
	var cfg: Dictionary = {}
	for layer in [data.get("default", {}), (data.get("maps", {}) as Dictionary).get(map_id, {}), cap_override]:
		if not (layer is Dictionary):
			continue
		for k in layer:
			if k == "recycle" and layer[k] is Dictionary:
				var rc: Dictionary = cfg.get("recycle", {})
				rc.merge(layer[k], true)
				cfg["recycle"] = rc
			else:
				cfg[k] = layer[k]
	if cap_force_off and not cap_override.has("enabled"):
		cfg["enabled"] = false
	cap_cfg = cfg
	if bool(cfg.get("enabled", false)) and int(cfg.get("live_cap", 0)) > 0:
		# C61 Heavy Patrols scales the roster, so it scales the cap with it
		live_cap = maxi(1, roundi(float(cfg["live_cap"]) * float(condition.get("roster_mult", 1.0))))
		_cap_timer = _cap_num("tick", 2.0)
		_recycle_timer = _rc_num("interval", 4.0)


func _cap_num(key: String, fallback: float) -> float:
	return float(cap_cfg.get(key, fallback))


func _cap_range(key: String, fallback: Array) -> Array:
	var v: Variant = cap_cfg.get(key, fallback)
	if v is Array and (v as Array).size() >= 2:
		return [float(v[0]), float(v[1])]
	return fallback


func _rc_num(key: String, fallback: float) -> float:
	var rc: Variant = cap_cfg.get("recycle", {})
	return float((rc as Dictionary).get(key, fallback)) if rc is Dictionary else fallback


## Fixed members stay: bosses, fixed spots, near-extract guards and legacy
## "squad": [x, z] entries are never held back, respawned or recycled.
func _entry_poolable(entry: Dictionary) -> bool:
	return not entry.has("at") and not entry.has("squad") \
		and not bool(entry.get("boss", false)) and not bool(entry.get("near_extract", false))


func _group_key(zone_id: String, entry_index: int, i: int, squad_size: int) -> String:
	return "%s:%d:%d" % [zone_id, entry_index, i / maxi(1, squad_size)]


## Decide which roster groups spawn now and which wait in the reserve.
func _plan_cap(zones: Dictionary) -> void:
	_skip_groups.clear()
	_reserve.clear()
	_pool_entries.clear()
	var groups: Array = []
	var fixed := 0
	for zid in zones:
		_reserve[zid] = 0
		_pool_entries[zid] = []
		var roster: Array = (zones[zid] as Dictionary).get("roster", [])
		for ei in roster.size():
			var entry: Dictionary = roster[ei]
			if not PartDB.enemy_types.has(String(entry.get("type", "scav"))):
				continue
			var count := _entry_count(entry)
			if not _entry_poolable(entry):
				fixed += count
				continue
			var ss := maxi(1, int(entry.get("squad_size", 1)))
			var i := 0
			while i < count:
				groups.append({"key": _group_key(String(zid), ei, i, ss), "zone": String(zid), "size": mini(ss, count - i)})
				for k in mini(ss, count - i):
					(_pool_entries[zid] as Array).append(entry)
				i += ss
	for i in range(groups.size() - 1, 0, -1):   # shuffle with the run's rng
		var j := rng.randi_range(0, i)
		var t: Variant = groups[i]
		groups[i] = groups[j]
		groups[j] = t
	var slots := maxi(0, live_cap - fixed)
	var used := 0
	for g in groups:
		if used + int(g["size"]) <= slots:
			used += int(g["size"])
		else:
			_skip_groups[g["key"]] = true
			_reserve[g["zone"]] = int(_reserve[g["zone"]]) + int(g["size"])
	var mult := _cap_num("budget_mult", 1.0)
	for z in _reserve:
		_reserve[z] = roundi(float(_reserve[z]) * mult)


## Roster bots that count against the cap (reinforcement waves, boss adds
## and rivals have their own rules and do not).
func cap_live_count() -> int:
	var n := 0
	for r in _robots:
		if is_instance_valid(r) and r is EnemyRobot and not (r is RivalRobot) and not (r as Robot).dead \
				and not r.is_queued_for_deletion() and not r.has_meta("wave") and not r.has_meta("boss_add"):
			n += 1
	return n


## Roster bots still waiting in the reserve (the raid budget left).
func reserve_left() -> int:
	var n := 0
	for z in _reserve:
		n += int(_reserve[z])
	return n


func _cap_process(delta: float) -> void:
	_cap_timer -= delta
	if _cap_timer <= 0.0:
		_cap_timer = _cap_num("tick", 2.0)
		cap_tick()
	_recycle_timer -= delta
	if _recycle_timer <= 0.0:
		_recycle_timer = _rc_num("interval", 4.0)
		recycle_tick()


func _note_pool_death(r: Robot) -> void:
	var dly := _cap_range("respawn_delay", [40.0, 80.0])
	_tickets.append(maxf(elapsed + rng.randf_range(float(dly[0]), float(dly[1])), _cap_num("first_respawn_after", 45.0)))
	_cleared.append({"pos": r.global_position, "until": elapsed + _cap_num("cleared_hold", 150.0)})


## One respawn step: if a kill's replacement is due, the cap has room and the
## reserve is not empty, spawn one bot out of sight. Returns the new bot.
func cap_tick() -> EnemyRobot:
	var p := _player()
	if p == null or p.dead:
		return null
	_cleared = _cleared.filter(func(c: Dictionary) -> bool: return float(c["until"]) > elapsed)
	if _tickets.is_empty():
		return null
	if reserve_left() <= 0:
		_tickets.clear()
		return null
	_tickets.sort()
	if float(_tickets[0]) > elapsed or cap_live_count() >= live_cap:
		return null
	var spot := _cap_spot("", true)
	if spot.is_empty():
		return null
	_tickets.remove_at(0)
	var zone_id := String(spot["zone"])
	var entries: Array = _pool_entries.get(zone_id, [])
	if entries.is_empty():
		_reserve[zone_id] = 0
		return null
	var entry: Dictionary = entries[rng.randi() % entries.size()]
	var type_id := String(entry.get("type", "scav"))
	var e := _make_enemy(type_id, entry, zone_id, spot["pos"])
	e.patrol_route = _make_route(e.global_position, zone_id)
	e.set_meta("pool", true)
	if world.has_method("_tag_robot"):
		world.call("_tag_robot", e)   # groups + cooling, as for every roster bot at setup
	_reserve[zone_id] = int(_reserve[zone_id]) - 1
	spawned_by_zone[zone_id] = int(spawned_by_zone.get(zone_id, 0)) + 1
	respawned_total += 1
	_set_awake(e, e.global_position.distance_to(p.global_position) < sleep_distance - wake_margin, true)
	return e


## A spawn spot for a respawn or a moved bot: a data spawn spot inside the
## respawn ring around the player, clear of walls, not crowded, outside the
## safe ring and recent kill sites, and (need_cover) not in the player's line
## of sight. `zone_id` "" accepts any zone with budget left (need_budget).
func _cap_spot(zone_id: String, need_budget: bool) -> Dictionary:
	var p := _player()
	if p == null:
		return {}
	var pp := p.global_position
	var dr := _cap_range("respawn_distance", [90.0, 170.0])
	var ring: Array = []
	for s in _info("spawn_spots"):
		if not (s is Dictionary):
			continue
		var z := String(s.get("zone", "outer"))
		if zone_id != "" and z != zone_id:
			continue
		if need_budget and int(_reserve.get(z, 0)) <= 0:
			continue
		var v: Vector3 = s["pos"]
		var d := Vector2(v.x - pp.x, v.z - pp.z).length()
		if d >= float(dr[0]) and d <= float(dr[1]):
			ring.append(s)
	if ring.is_empty():
		return {}
	var space: PhysicsDirectSpaceState3D = null
	if bool(cap_cfg.get("need_cover", true)) and world != null and world.is_inside_tree():
		space = p.get_world_3d().direct_space_state
	var crowd := _cap_num("crowd_radius", 8.0)
	var cleared_r := _cap_num("cleared_radius", 70.0)
	for attempt in mini(14, ring.size()):
		var k := rng.randi() % ring.size()
		var s: Dictionary = ring[k]
		ring.remove_at(k)
		var v: Vector3 = s["pos"]
		if absf(v.y) <= 1.5:
			v += Vector3(rng.randf_range(-2, 2), 0, rng.randf_range(-2, 2))
		if _hits_safe_zone(v, v):
			continue
		var fresh := false
		for c in _cleared:
			if Vector2(v.x - (c["pos"] as Vector3).x, v.z - (c["pos"] as Vector3).z).length() < cleared_r:
				fresh = true
				break
		if fresh:
			continue
		var crowded := false
		for r in _robots:
			if is_instance_valid(r) and (r as Node3D).global_position.distance_to(v) < crowd:
				crowded = true
				break
		if crowded or not spot_clear(v):
			continue
		if space != null:
			var q := PhysicsRayQueryParameters3D.create(p.chest_point(), v + Vector3(0, 1.2, 0), 1, p.exclude_rids)
			if space.intersect_ray(q).is_empty():
				continue   # the pilot could see it appear
		return {"pos": v, "zone": String(s.get("zone", "outer"))}
	return {}


## May this bot be moved? Never a fighter, a hurt bot, a tagged or event bot
## (boss, bounty, mission, nemesis, hauler, wave unit, boss add...: any meta
## outside CAP_BENIGN_METAS protects it), a rival, or a squad with a busy mate.
func cap_recyclable(r: Robot) -> bool:
	if not is_instance_valid(r) or not (r is EnemyRobot) or r is RivalRobot or r.dead or r.is_queued_for_deletion():
		return false
	var e := r as EnemyRobot
	if not e.has_meta("pool"):
		return false  # fixed posts (extract guards, bosses, "at" spots) never move
	if e.always_tagged or e.state != "patrol" or not is_asleep(e):
		return false
	if _last_attacker.has(e) or e.last_attacker != null or not _is_pristine(e):
		return false
	if e.brain != null and e.brain.is_aware():
		return false
	for m in e.get_meta_list():
		if not CAP_BENIGN_METAS.has(String(m)):
			return false
	if _squad_of.has(e):
		for mate in squads[_squad_of[e]]:
			var o := mate as EnemyRobot
			if o == null or o == e or not is_instance_valid(o) or o.dead:
				continue
			if o.state != "patrol" or _last_attacker.has(o) or not _is_pristine(o):
				return false
	return true


func _is_pristine(r: Robot) -> bool:
	for slot in r.parts:
		var p: Dictionary = r.parts[slot]
		if bool(p["destroyed"]) or float(p["hp"]) < float(p["max_hp"]) - 0.01:
			return false
	return true


## Too few bots near the player: move idle far bots into the ring around
## them (out of sight). Returns how many moved.
func recycle_tick() -> int:
	var rc: Variant = cap_cfg.get("recycle", {})
	var p := _player()
	if p == null or p.dead or not (rc is Dictionary) or not bool((rc as Dictionary).get("enabled", true)):
		return 0
	var pp := p.global_position
	var near_r := _rc_num("near_radius", 150.0)
	var min_d := _rc_num("min_distance", 190.0)
	var near := 0
	var far: Array = []
	for r in _robots:
		if not is_instance_valid(r) or not (r is EnemyRobot) or r is RivalRobot or (r as Robot).dead:
			continue
		var d := Vector2(r.global_position.x - pp.x, r.global_position.z - pp.z).length()
		if d <= near_r:
			near += 1
		elif d >= min_d and cap_recyclable(r):
			far.append(r)
	if near >= ceili(_rc_num("near_fraction", 0.3) * live_cap):
		return 0
	var moved := 0
	for n in int(_rc_num("per_tick", 1.0)):
		if far.is_empty():
			break
		var k := rng.randi() % far.size()
		var e: EnemyRobot = far[k]
		far.remove_at(k)
		var spot := _cap_spot(String(e.get_meta("zone", "outer")), false)
		if spot.is_empty():
			continue
		_relocate(e, spot["pos"])
		moved += 1
	return moved


## Move an idle bot (and its drones) to `pos` and start a fresh patrol there.
func _relocate(e: EnemyRobot, pos: Vector3) -> void:
	var at := Vector3(pos.x, WorldGen.surface_y(_world_dict(), pos) + 0.3, pos.z)
	e.global_position = at
	e.velocity = Vector3.ZERO
	e.home = at
	e.wander_target = at
	e.route_index = 0
	e.patrol_route = _make_route(at, String(e.get_meta("zone", "outer")))
	if e.brain != null:
		e.brain.has_goal = false  # drop the old patrol waypoint so it patrols from here
	for d in EnemyDrone.drones_of(e):
		(d as Node3D).global_position = at + Vector3(2.5, 0.3, 0)
		(d as CharacterBody3D).velocity = Vector3.ZERO
	recycled_total += 1
	_set_awake(e, at.distance_to(_player_pos()) < sleep_distance - wake_margin, true)


# ============================================================ C62 hot zone
## High alert pays out: at enter_pct the yard becomes a HOT ZONE (Scrap from
## containers and wrecks x scrap_mult, XP for kills and searches x xp_mult)
## until the alert decays below exit_pct. Tuning: data/maps.json "hot_zone"
## (top level, a map may override with its own "hot_zone").
const GROUP := "enemy_director"
const DEFAULT_HOT_ZONE := {"enter_pct": 55.0, "exit_pct": 35.0, "scrap_mult": 1.25, "xp_mult": 1.2, "map_radius": 60.0}

var hot_zone: bool = false
var hot_zone_count: int = 0           # times the yard went hot this run
var _hot_cfg: Dictionary = {}
## Tyler 12/18 ("hot zones should be marked on the map"): where the noise
## that raised the alert came from, as an alert-weighted average of the
## alert sources (player gunfire and searches at the player, kills at the
## wreck). The maps draw the HOT ZONE as a circle of hot_cfg().map_radius
## metres around it while the yard is hot. Vector3.INF until the first noise.
var hot_center: Vector3 = Vector3.INF


func _note_alert_source(amount: float, at: Vector3) -> void:
	if amount <= 0.0:
		return
	if at == Vector3.INF:
		var p := _player()
		if p == null:
			return
		at = p.global_position
	at.y = 0.0
	var w := clampf(amount / maxf(alert, amount), 0.0, 1.0)
	hot_center = at if hot_center == Vector3.INF else hot_center.lerp(at, w)


## The HOT ZONE on the map: {"pos": Vector2 world xz, "radius": metres},
## or {} while the yard is cold.
func hot_zone_area() -> Dictionary:
	if not hot_zone or hot_center == Vector3.INF:
		return {}
	return {"pos": Vector2(hot_center.x, hot_center.z), "radius": float(hot_cfg().get("map_radius", 60.0))}


func _enter_tree() -> void:
	add_to_group(GROUP)


func hot_cfg() -> Dictionary:
	if _hot_cfg.is_empty():
		_hot_cfg = DEFAULT_HOT_ZONE.duplicate()
		var top: Variant = MapDB.data().get("hot_zone", {})
		if top is Dictionary:
			_hot_cfg.merge(top, true)
		var own: Variant = MapDB.get_map(map_id).get("hot_zone", {}) if map_id != "" else {}
		if own is Dictionary:
			_hot_cfg.merge(own, true)
	return _hot_cfg


## The live multiplier for `key` ("scrap_mult" / "xp_mult"): 1.0 when cold.
func hot_value(key: String) -> float:
	return float(hot_cfg().get(key, 1.0)) if hot_zone else 1.0


func _update_hot_zone() -> void:
	if alert_cfg.is_empty():
		return
	var pct := alert_percent()
	var cfg := hot_cfg()
	var on := hot_zone
	if not hot_zone and pct >= float(cfg["enter_pct"]):
		on = true
	elif hot_zone and pct < float(cfg["exit_pct"]):
		on = false
	if on == hot_zone:
		return
	hot_zone = on
	if on:
		hot_zone_count += 1
	hot_zone_changed.emit(on)


static func find(n: Node) -> EnemyDirector:
	if n == null or not n.is_inside_tree():
		return null
	return n.get_tree().get_first_node_in_group(GROUP) as EnemyDirector


## The yard's live HOT ZONE multiplier for `key`, 1.0 outside a deployment.
static func hot_mult(n: Node, key: String) -> float:
	var d := find(n)
	return d.hot_value(key) if d else 1.0


func _poll_gunshots() -> void:
	var p := _player()
	if p == null or p.dead:
		return
	for slot in p.cooldowns:
		var cur := float(p.cooldowns[slot])
		var prev := float(_prev_cooldowns.get(slot, 0.0))
		if cur > prev + 0.001:
			add_alert(float(alert_cfg["gunshot"]) * _zone_alert_mult(p.global_position), "")
		_prev_cooldowns[slot] = cur


func _zone_alert_mult(pos: Vector3) -> float:
	return 1.5 if MapDB.zone_at(map_id, pos) == "red" else 1.0


func _spawn_wave(index: int, cfg: Dictionary) -> void:
	var p := _player()
	if p == null:
		return
	waves_spawned += 1
	var th := int(cfg.get("threshold", 50))
	_log("Alert %d%%: reinforcements inbound" % th)
	var types: Array = cfg.get("types", ["patrol"])
	var dist_r: Array = alert_cfg.get("wave_distance", [50, 80])
	var origin := _wave_origin(p, float(dist_r[0]), float(dist_r[1]))
	var zone_id := MapDB.zone_at(map_id, origin)
	for i in int(cfg.get("count", 2)):
		var type_id := String(types[i % types.size()])
		if not PartDB.enemy_types.has(type_id):
			continue
		var entry := {"name": "%s (Response)" % String(PartDB.enemy_types[type_id].get("name", type_id)), "class": "grunt"}
		var e := _make_enemy(type_id, entry, zone_id, origin + _ring(i, 3.5))
		e.set_meta("wave", index)
		e.patrol_route = [p.global_position]
		e.investigate(p.global_position, 60.0)
		_wave_units.append({"robot": e, "until": elapsed + 90.0})
		_set_awake(e, true, true)
	wave_spawned.emit(index)


## Boss adds (BossFight armor phases): a grunt of `type_id` that drops in
## next to `pos` already hunting the player. Tracked like any roster bot.
func spawn_add(type_id: String, zone_id: String, pos: Vector3, boss_name: String = "") -> EnemyRobot:
	if not PartDB.enemy_types.has(type_id) or world == null:
		return null
	var nm := String(PartDB.enemy_types[type_id].get("name", type_id))
	var entry := {"name": "%s's %s" % [boss_name, nm] if boss_name != "" else nm, "class": "grunt"}
	var e := _make_enemy(type_id, entry, zone_id, pos)
	e.set_meta("boss_add", true)
	e.patrol_route = _guard_route(pos)
	var p := _player()
	if p:
		e.investigate(p.global_position, 30.0)
	_set_awake(e, true, true)
	return e


func _wave_origin(p: Robot, dmin: float, dmax: float) -> Vector3:
	var half := float(MapDB.get_map(map_id).get("half_size", 90)) - 6.0
	var space := p.get_world_3d().direct_space_state
	var fallback := Vector3.INF
	for attempt in 32:
		var a := rng.randf_range(0, TAU)
		var d := rng.randf_range(dmin, dmax)
		var pos := p.global_position + Vector3(cos(a), 0, sin(a)) * d
		if absf(pos.x) > half or absf(pos.z) > half:
			continue
		pos.y = WorldGen.ground_height(_world_dict(), pos)  # 12-18: on the hill / in the canyon
		# Tyler 12/18 (phantom red dots): a blocked sight line also means
		# "inside a building / cliff rock / container stack", and a wave
		# spawned there sat in the wall, on the scanner but never seen.
		if not spot_clear(pos) or _hits_safe_zone(pos, pos):
			continue
		if fallback == Vector3.INF:
			fallback = pos
		var q := PhysicsRayQueryParameters3D.create(p.chest_point(), pos + Vector3(0, 1.2, 0), 1, p.exclude_rids)
		if not space.intersect_ray(q).is_empty():
			return pos  # out of sight behind cover
	if fallback == Vector3.INF:
		fallback = p.global_position + Vector3(dmin, 0, 0)
		fallback.x = clampf(fallback.x, -half, half)
		fallback.z = clampf(fallback.z, -half, half)
		fallback = clear_spot(fallback)
	return fallback


## Tyler 12/18 (phantom red dots): true when a bot can stand at `pos` and be
## seen: walkable ground (not the void past a cliff, a hill or water) and no
## solid world geometry (building shell, cliff rock, container stack) at
## body height. Without a physics world only the ground check runs.
func spot_clear(pos: Vector3) -> bool:
	if not TerrainFeatures.is_walkable(_world_dict(), pos, 1.0):
		return false
	if world == null or not world.is_inside_tree():
		return true
	var space := world.get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new()
	var s := SphereShape3D.new()
	s.radius = SPOT_RADIUS
	q.shape = s
	q.collision_mask = 1
	for h in [0.9, 1.6]:
		q.transform = Transform3D(Basis(), Vector3(pos.x, h, pos.z))
		if not space.intersect_shape(q, 1).is_empty():
			return false
	return true


const SPOT_RADIUS := 0.55   # about a bot's half width
const SPOT_SEARCH := 16.0   # metres clear_spot looks around a blocked spot


## `pos` if a bot fits there, else the nearest clear spot on rings around it
## (up to SPOT_SEARCH m), else `pos` unchanged.
func clear_spot(pos: Vector3) -> Vector3:
	if spot_clear(pos):
		return pos
	var half := float(MapDB.get_map(map_id).get("half_size", 90)) - 6.0
	var home_bld := _building_at(pos)
	var was_safe := _hits_safe_zone(pos, pos)
	var r := 2.0
	while r <= SPOT_SEARCH:
		for k in 12:
			var a := TAU * k / 12.0
			var c := Vector3(pos.x + cos(a) * r, pos.y, pos.z + sin(a) * r)
			if absf(c.x) <= half and absf(c.z) <= half and _nudge_ok(c, home_bld, was_safe) and spot_clear(c):
				return c
		r += 2.0
	return pos


## A nudged spawn must not slip into the drop-zone safe ring, a sealed loot
## room, or a different building than the one it was meant for (review
## follow-up on PR 210).
func _nudge_ok(c: Vector3, home_bld: Dictionary, was_safe: bool) -> bool:
	if not was_safe and _hits_safe_zone(c, c):
		return false
	if _building_at(c) != home_bld:
		return false
	if world != null and world.is_inside_tree():
		for room in world.get_tree().get_nodes_in_group(LockedRoom.GROUP):
			var lr := room as LockedRoom
			if lr and not lr.is_open and lr.contains_point(c, 0.0):
				return false
	return true


## The world_info building whose footprint holds `p`, or {}.
func _building_at(p: Vector3) -> Dictionary:
	for b in _world_dict().get("buildings", []):
		var bd: Dictionary = b
		var ctr: Vector3 = bd.get("center", Vector3.ZERO)
		var size: Vector3 = bd.get("size", Vector3.ONE)
		var local := (p - ctr).rotated(Vector3.UP, -float(bd.get("rot", 0.0)))
		if absf(local.x) < size.x * 0.5 and absf(local.z) < size.z * 0.5:
			return bd
	return {}


func _steer_waves() -> void:
	var p := _player()
	var keep: Array = []
	for w in _wave_units:
		var e: EnemyRobot = w["robot"] if is_instance_valid(w["robot"]) else null
		if e == null or e.dead or elapsed > float(w["until"]):
			continue
		if p and not p.dead and e.state != "engage":
			e.investigate(p.global_position, 10.0)
		keep.append(w)
	_wave_units = keep


# ======================================================== squads / kills
func _on_enemy_alerted(e: EnemyRobot) -> void:
	if not _squad_of.has(e):
		return
	for other in squads[_squad_of[e]]:
		var o := other as EnemyRobot
		if o == null or o == e or not is_instance_valid(o) or o.dead or o.state == "engage":
			continue
		o.target = e.target
		_set_awake(o, true, false)
		o.alert(false)


func _on_robot_damaged(_slot: String, attacker: Robot, victim: Robot) -> void:
	if attacker:
		_last_attacker[victim] = attacker


func _on_robot_died(r: Robot) -> void:
	var killer: Robot = _last_attacker.get(r)
	var p := _player()
	if killer != null and killer == p:
		var amt := float(alert_cfg["kill"])
		if r.has_meta("boss"):
			amt = float(alert_cfg["boss_kill"])
		elif r is RivalRobot:
			amt = float(alert_cfg["rival_kill"])
		add_alert(amt * _zone_alert_mult(r.global_position), "", r.global_position)
		_bump_stat("boss_kills" if r.has_meta("boss") else ("rival_kills" if r is RivalRobot else "bots_destroyed"))
		if r.has_meta("boss"):
			_bump_stat("boss_kills_" + map_id)  # C65: the map ladder's boss key
	if live_cap >= 0 and r.has_meta("pool"):
		_note_pool_death(r)
	if r.has_meta("boss"):
		_log("BOSS DOWN: %s. Its vault parts are up for grabs." % r.display_name)
	if r is RivalRobot:
		_announce_rival_wreck.call_deferred(r)
	_last_attacker.erase(r)


## Lifetime raid counters for hub contracts (HubState.stats).
func _bump_stat(key: String) -> void:
	var hs := get_node_or_null("/root/HubState")
	if hs:
		hs.call("bump_stat", key)


func _announce_rival_wreck(r: Robot) -> void:
	if not is_instance_valid(r):
		return
	var rv := r as RivalRobot
	if rv and rv.jackpot and rv.jackpot_left():
		var jp := PartDB.get_part(rv.jackpot_part)
		_log("Rival %s is down! Jackpot wreck: %s (tier %d) and %d more parts to strip. Follow the gold beacon." % [
			r.display_name, PartDB.part_name(rv.jackpot_part), int(jp.get("tier", 1)), r.salvage.size() - 1])
	else:
		_log("Rival %s is down! Wreck: %d parts to strip." % [r.display_name, r.salvage.size()])


# ================================================================ rivals
func _rival_profiles() -> Array:
	var ps: Array = rival_cfg.get("profiles", [])
	return ps if ps.size() > 0 else DEFAULT_RIVALS["profiles"]


func _profile_loadout(prof: Dictionary) -> Dictionary:
	var lo: Variant = prof.get("loadout", null)
	if lo is Dictionary:
		return lo
	if lo is String and lo == "junkyard":
		return PartDB.junkyard_loadout
	var t := String(prof.get("type", lo if lo is String else ""))
	if PartDB.enemy_types.has(t):
		return PartDB.enemy_types[t]["loadout"]
	return PartDB.starter_loadout


## Spawns the next rival profile (cycling). pos defaults to a Red Yard spot
## far from the player and clear of the gates (C64).
## jackpot: true/false forces a Jackpot carrier; null rolls jackpot.chance.
func spawn_rival(profile_index: int = -1, pos: Vector3 = Vector3.INF, jackpot: Variant = null) -> RivalRobot:
	var profs := _rival_profiles()
	var idx := profile_index if profile_index >= 0 else rivals_spawned % profs.size()
	var prof: Dictionary = profs[idx % profs.size()]
	rivals_spawned += 1
	if pos == Vector3.INF:
		pos = _rival_spawn_pos()
	var r: RivalRobot = RivalRobotScript.new()
	r.display_name = String(prof.get("name", "Rival %d" % rivals_spawned))
	r.personality = String(prof.get("personality", "looter"))
	r.health_mult = float(prof.get("health_mult", 1.0))
	r.damage_mult = float(prof.get("damage_mult", 0.6))
	r.aim_error_deg = float(prof.get("aim_error", 3.0))
	r.detect_range = float(prof.get("detect", 45.0))
	r.health_mult *= float(rival_cfg.get("health_mult", 1.0))  # C33: Red Yard rivals outlast the starter rifle
	r.damage_mult *= float(rival_cfg.get("damage_mult", 1.0))
	r.map_id = map_id
	r.director = self
	r.world = world
	var ea: Variant = prof.get("extract_after", rival_cfg.get("extract_after", [200, 320]))
	if ea is Array and ea.size() >= 2:
		r.extract_after = rng.randf_range(float(ea[0]), float(ea[1]))
	elif ea != null:
		r.extract_after = float(ea)
	var lo_v: Variant = prof.get("loadout", null)
	var nem := NemesisRun.dress_rival(world, r, rng)  # nemesis: persistent roster pilot (name, trait, rank build, stolen parts)
	if not nem.is_empty():  # nemesis:
		r.setup(nem["loadout"], "rival_%d" % rivals_spawned, false, nem["instances"])  # nemesis:
	else:
		r.setup(_profile_loadout(prof), "rival_%d" % rivals_spawned, lo_v is String and lo_v == "junkyard")
	_maybe_jackpot(r, jackpot)
	r.position = Vector3(pos.x, WorldGen.surface_y(_world_dict(), pos) + 0.3, pos.z)  # 12-18: ground height
	r.rotation.y = rng.randf_range(-PI, PI)
	r.set_meta("zone", MapDB.zone_at(map_id, pos))
	r.set_meta("base_detect", r.detect_range)
	world.add_child(r)
	_track(r)
	_set_awake(r, true, true)
	if String(r.get_meta("zone")) == "red":
		_log("Rival pilot %s linked into the Red Yard" % r.display_name)
	else:
		_log("Rival pilot %s linked in" % r.display_name)
	rival_arrived.emit(r)
	return r


## C33: some rivals are Jackpot carriers with a rich part (tier from
## rival_cfg.jackpot.tiers, good condition) plus bonus scrap in their cargo.
func _maybe_jackpot(r: RivalRobot, force: Variant) -> void:
	var jc: Dictionary = rival_cfg.get("jackpot", {})
	var on: bool = bool(force) if force != null else rng.randf() < float(jc.get("chance", 0.0))
	if not on:
		return
	var id := jackpot_part_pick(jc.get("tiers", [3, 5]) as Array, rng)
	if id == "":
		return
	var cond: Array = jc.get("condition", [1.0, 1.0])
	var inst := Loot.make_instance(id, rng, rng.randf_range(float(cond[0]), float(cond[1])))
	r.make_jackpot(id, inst, int(jc.get("scrap", 0)))


## A loot-weighted part of one of `tiers` (capped at the Red Yard's loot
## tier cap) for a Jackpot wreck. Boss vault parts stay with the bosses.
func jackpot_part_pick(tiers: Array, p_rng: RandomNumberGenerator) -> String:
	if tiers.is_empty():
		return ""
	var cap := Loot.zone_cap(map_id, "red") if map_id != "" else 99
	var tier := mini(int(tiers[p_rng.randi() % tiers.size()]), maxi(cap, 1))
	for i in 8:
		var id := Loot.pick_part(tier, p_rng)
		if id != "" and not PartDB.is_boss_only(id):
			return id
	return ""


## C64 (playtest: rivals appeared just inside the gate farthest from you):
## rivals link in at a Red Yard spawn spot far from the player and at least
## rival_cfg.gate_clearance metres from every gate mouth, so a pilot coming
## through a gate never finds one parked right behind the shutter.
func _rival_spawn_pos() -> Vector3:
	var pp := _player_pos()
	var spots := _zone_spots("red").filter(func(v: Vector3) -> bool: return clear_of_gates(v))
	if spots.is_empty():
		for i in 40:
			var p := _random_in_zone("red")
			if clear_of_gates(p):
				return p
		spots = _zone_spots("red")
	if spots.is_empty():
		return _random_in_zone("red")
	spots.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.distance_to(pp) > b.distance_to(pp))
	var pick: Vector3 = spots[rng.randi() % mini(3, spots.size())]
	return pick + Vector3(rng.randf_range(-2, 2), 0, rng.randf_range(-2, 2))


## True when pos is at least gate_clearance (XZ) from every Red Yard gate.
func clear_of_gates(pos: Vector3) -> bool:
	var clear := float(rival_cfg.get("gate_clearance", 40.0))
	for g in MapDB.zone(map_id, "red").get("gates", []):
		var gv := MapDB.v3(g)
		if Vector2(pos.x - gv.x, pos.z - gv.z).length() < clear:
			return false
	return true


# ============================================================== extracts
func _connect_extracts() -> void:
	if not is_inside_tree():
		return
	for n in get_tree().get_nodes_in_group("extracts"):
		var p := n as ExtractPoint
		if p and not _connected_extracts.has(p):
			_connected_extracts[p] = true
			p.called.connect(on_extract_called)
			p.closed.connect(func(pt: ExtractPoint) -> void: _extract_handled.erase(pt))


func on_extract_called(point: ExtractPoint, caller: Robot) -> void:
	if point == null:
		return
	var key := caller.get_instance_id() if caller else 0
	if _extract_handled.get(point, -1) == key:
		return  # DeployWorld and the signal may both report the same call
	_extract_handled[point] = key
	var ppos := point.global_position
	var p := _player()
	if caller != null and caller == p:
		if point.zone == "red":
			var hunters := 0
			for r in get_tree().get_nodes_in_group("rivals"):
				var rv := r as RivalRobot
				if rv and not rv.dead and (rv.personality == "hunter" or rv.camp_extracts) and rv.global_position.distance_to(ppos) < 150.0:  # nemesis: Ambushers camp too
					rv.ambush(ppos, point.call_seconds + point.open_seconds)
					hunters += 1
			var converging := 0
			for e in get_tree().get_nodes_in_group("enemies"):
				var en := e as EnemyRobot
				if en and not en.dead and String(en.get_meta("zone", "")) == "red" and en.global_position.distance_to(ppos) < 80.0:
					_set_awake(en, true, false)
					en.investigate(ppos, point.call_seconds + point.open_seconds)
					converging += 1
			_log("Your flare is up over %s. %d hostile%s converging." % [point.display_name, converging + hunters, "" if converging + hunters == 1 else "s"])
		add_alert(float(alert_cfg["extract_call"]), "extract flare")
	elif caller is RivalRobot:
		_log("Rival %s called %s. Contest it!" % [caller.display_name, point.display_name])


## Gate scan: nearby Red Yard bots and every rival learn where the player is.
func reveal_player(seconds: float) -> void:
	var p := _player()
	if p == null:
		return
	var pp := p.global_position
	for e in get_tree().get_nodes_in_group("enemies"):
		var en := e as EnemyRobot
		if en == null or en.dead or String(en.get_meta("zone", "")) != "red":
			continue
		var d := en.global_position.distance_to(pp)
		if d > 120.0:
			continue
		_set_awake(en, true, false)
		en.target = p
		if d < en.detect_range * 2.0:
			en.alert(false)
		else:
			en.investigate(pp, seconds)
	for r in get_tree().get_nodes_in_group("rivals"):
		var rv := r as RivalRobot
		if rv and not rv.dead:
			rv.reveal(seconds)


# ================================================================ queries
func alive_enemies() -> int:
	var n := 0
	for e in get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(e) and not (e as Robot).dead:
			n += 1
	return n


func alive_rivals() -> int:
	var n := 0
	for r in get_tree().get_nodes_in_group("rivals"):
		if is_instance_valid(r) and not r.is_queued_for_deletion() and not (r as Robot).dead:
			n += 1
	return n


func robots() -> Array:
	return _robots.filter(func(r) -> bool: return is_instance_valid(r))


func _log(text: String) -> void:
	if world and world.has_method("log_msg"):
		world.log_msg(text)
