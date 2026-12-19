class_name HaulerConvoyEvent
extends RaidEvent
## A Scrap Hauler drives a road route between two districts with 2-3
## escorts. Destroy it to spill loot containers and a locked crate; if it
## reaches the end of its route it leaves the map. Escorts are normal roster
## types spawned through the EnemyDirector; while they sleep (far from the
## player) they are kept in formation behind the hauler, awake and calm
## they patrol toward their formation slot, and they defend it when it is hit.

const HaulerScript := preload("res://scripts/events/hauler_bot.gd")

var hauler: HaulerBot
var escorts: Array = []
var route: Array = []
var from_name: String = ""
var to_name: String = ""
var _formation_t: float = 0.0
var _alerted: bool = false
var _gone: bool = false
var wreck_exit: ExtractPoint = null  # C63: late-run haulers open a Wreck Lift when killed


func begin() -> bool:
	route = build_route()
	if route.size() < 2:
		return false
	site = route[0]
	from_name = place_name(route[0])
	to_name = place_name(route[route.size() - 1])
	_spawn()
	banner("SCRAP HAULER CONVOY\n%s to %s" % [from_name, to_name], 3.5)
	log_msg("Scrap Hauler convoy rolling from %s to %s. Destroy it before it leaves to spill its cargo." % [from_name, to_name])
	if has_bonus_exit():
		log_msg("Its salvage transponder is live: kill the hauler and a Wreck Lift homes in on the wreck. A way out, late in the raid.")
	return true


## C63: a hauler from a late-run slot carries a salvage transponder.
func has_bonus_exit() -> bool:
	return late_run and cfg.has("bonus_exit")


## C63: the hauler's death calls a Wreck Lift to the wreck (an extra exit),
## if the raid clock can still fit it.
func _open_wreck_exit(at: Vector3) -> void:
	if not has_bonus_exit() or director == null or not director.has_method("open_event_exit"):
		return
	var bx: Dictionary = cfg["bonus_exit"]
	var inbound := float(bx.get("inbound_seconds", 15))
	var open_for := float(bx.get("open_seconds", 75))
	# Beside the wreck, clear of the spilled containers.
	var side := Vector3(1, 0, -1).normalized().rotated(Vector3.UP, rng.randf_range(0, TAU))
	wreck_exit = director.call("open_event_exit", Vector3(at.x, 0, at.z) + side * 8.0, "wreck_lift", "Wreck Lift", inbound, open_for)
	if wreck_exit:
		log_msg("Hauler transponder pinged home: a Wreck Lift lands by the wreck in %ds and holds %ds." % [int(inbound), int(open_for)])
	else:
		log_msg("Hauler transponder pinged, but there's no time left on the raid clock for a lift.")


# ------------------------------------------------------------ route
## A road path between two districts of the event's zone, from WorldGen's
## road segments (endpoints merged into a graph, Dijkstra). Falls back to a
## straight hop between district centres.
func build_route() -> Array:
	var wi := world_info()
	var ds := RaidEventDB.districts(wi, zone)
	if ds.size() < 2:
		ds = RaidEventDB.districts(wi)
	if ds.size() < 2:
		return []
	var nodes: Array = []
	var adj: Dictionary = {}
	var node_of := func(p: Vector3) -> int:
		for i in nodes.size():
			if (nodes[i] as Vector3).distance_to(p) < 4.0:
				return i
		nodes.append(Vector3(p.x, WorldGen.surface_at(p), p.z))  # relief-aware
		adj[nodes.size() - 1] = []
		return nodes.size() - 1
	for r in wi.get("roads", []):
		var a: int = node_of.call(r["from"])
		var b: int = node_of.call(r["to"])
		if a == b:
			continue
		var d := (nodes[a] as Vector3).distance_to(nodes[b])
		adj[a].append([b, d])
		adj[b].append([a, d])
	var min_len := float(cfg.get("min_route", 140))
	var pairs: Array = []
	for i in ds.size():
		for j in ds.size():
			if i != j:
				pairs.append([i, j])
	# Deterministic shuffle.
	for i in range(pairs.size() - 1, 0, -1):
		var k := rng.randi() % (i + 1)
		var t: Variant = pairs[i]
		pairs[i] = pairs[k]
		pairs[k] = t
	var fallback: Array = []
	for pr in pairs:
		var a: Vector3 = ds[pr[0]]["center"]
		var b: Vector3 = ds[pr[1]]["center"]
		if a.distance_to(b) < min_len * 0.6:
			continue
		if fallback.is_empty():
			fallback = [a, b]
		if nodes.is_empty():
			break
		var path := _dijkstra(nodes, adj, _nearest(nodes, a), _nearest(nodes, b))
		if path.size() < 2:
			continue
		var length := 0.0
		for k in range(1, path.size()):
			length += (path[k - 1] as Vector3).distance_to(path[k])
		if length >= min_len:
			return _densify(path)
	return _densify(fallback)


static func _nearest(nodes: Array, p: Vector3) -> int:
	var best := -1
	var bd := INF
	for i in nodes.size():
		var d := (nodes[i] as Vector3).distance_to(p)
		if d < bd:
			bd = d
			best = i
	return best


static func _dijkstra(nodes: Array, adj: Dictionary, s: int, t: int) -> Array:
	if s < 0 or t < 0 or s == t:
		return []
	var dist: Dictionary = {s: 0.0}
	var prev: Dictionary = {}
	var open: Array = [s]
	var done: Dictionary = {}
	while not open.is_empty():
		var bi := 0
		for i in open.size():
			if float(dist[open[i]]) < float(dist[open[bi]]):
				bi = i
		var u: int = open[bi]
		open.remove_at(bi)
		if done.has(u):
			continue
		done[u] = true
		if u == t:
			break
		for e in adj.get(u, []):
			var v: int = e[0]
			var nd := float(dist[u]) + float(e[1])
			if not dist.has(v) or nd < float(dist[v]):
				dist[v] = nd
				prev[v] = u
				open.append(v)
	if not prev.has(t):
		return []
	var path: Array = [nodes[t]]
	var c := t
	while prev.has(c):
		c = prev[c]
		path.push_front(nodes[c])
	return path


## Adds waypoints every ~25 m so the hauler hugs the road on long legs.
static func _densify(path: Array) -> Array:
	if path.size() < 2:
		return path
	var out: Array = [path[0]]
	for i in range(1, path.size()):
		var a: Vector3 = path[i - 1]
		var b: Vector3 = path[i]
		var n := maxi(1, int(a.distance_to(b) / 25.0))
		for k in range(1, n + 1):
			out.append(a.lerp(b, float(k) / n))
	return out


# ------------------------------------------------------------ spawning
func _spawn() -> void:
	var type_id := String(cfg.get("enemy_type", "brute"))
	var t: Dictionary = PartDB.enemy_types.get(type_id, PartDB.enemy_types.values()[0])
	hauler = HaulerScript.new()
	hauler.display_name = "Scrap Hauler"
	hauler.health_mult = float(cfg.get("health_mult", 3.5))
	hauler.damage_mult = 0.0
	hauler.detect_range = 0.0
	hauler.setup(t["loadout"], "enemy", false)
	hauler.enemy_type = type_id
	hauler.route = route.duplicate()
	hauler.wp = 1
	hauler.drive_speed = float(cfg.get("speed", 4.2))
	var s := float(cfg.get("scale", 1.7))
	for c in hauler.get_children():
		if c is Node3D and not (c is Label3D):
			(c as Node3D).scale = Vector3.ONE * s
	hauler.chest_height *= s
	var start: Vector3 = route[0]
	hauler.position = Vector3(start.x, 0.3, start.z)
	var first: Vector3 = route[1] - start
	hauler.rotation.y = atan2(-first.x, -first.z)  # face down the road so escorts form up behind
	hauler.set_meta("zone", MapDB.zone_at(map_id(), start))
	hauler.set_meta("event", id)
	world.add_child(hauler)
	hauler.add_to_group("robots")
	if world.has_method("_tag_robot"):
		world.call("_tag_robot", hauler)
	hauler.died.connect(_on_hauler_died)
	hauler.reached_end.connect(_on_reached_end)
	hauler.damaged.connect(_on_hauler_damaged)
	var ec := RaidEventDB.range2(cfg.get("escorts", [2, 3]), Vector2(2, 3))
	var n := rng.randi_range(int(ec.x), int(ec.y))
	var types: Array = cfg.get("escort_types", ["patrol"])
	for i in n:
		var et := String(types[i % types.size()])
		var e := spawn_enemy(et, _slot_pos(i), {"name": "Convoy Escort"})
		if e:
			escorts.append(e)


func _slot_pos(i: int) -> Vector3:
	if hauler == null or not is_instance_valid(hauler):
		return site
	var back := hauler.global_transform.basis.z if hauler.is_inside_tree() else Vector3.BACK
	back.y = 0.0
	back = back.normalized() if back.length() > 0.01 else Vector3.BACK
	var side := back.cross(Vector3.UP)
	var p := hauler.global_position if hauler.is_inside_tree() else hauler.position
	return p + back * (6.0 + 3.0 * (i / 2)) + side * (3.5 if i % 2 == 0 else -3.5)


func tick(delta: float) -> void:
	if state != "active":
		return
	age += delta
	if hauler == null or not is_instance_valid(hauler):
		return
	site = hauler.global_position
	_formation_t -= delta
	if _formation_t > 0.0:
		return
	_formation_t = 0.5
	for i in escorts.size():
		var e := escorts[i] as EnemyRobot
		if e == null or not is_instance_valid(e) or e.dead:
			continue
		var slot := _slot_pos(i)
		if not e.is_physics_processing():
			e.global_position = Vector3(slot.x, e.global_position.y, slot.z)  # asleep: ride along
		elif e.brain and not e.brain.is_aware():
			e.home = slot
			e.patrol_route = [slot]
			e.route_index = 0
			e.brain.has_goal = false


func _on_hauler_damaged(_slot: String, attacker: Robot) -> void:
	if _alerted or attacker == null:
		return
	_alerted = true
	for e in escorts:
		if is_instance_valid(e) and not (e as Robot).dead:
			wake(e)
			(e as EnemyRobot).target = attacker
			(e as EnemyRobot).alert(false)
	if attacker == player():
		log_msg("The hauler is under attack! Escorts engaging.")


func _on_hauler_died(_r: Robot) -> void:
	var at := hauler.global_position
	site = at
	_spill(at)
	EventFx.burst(world, at + Vector3(0, 1.5, 0), Color(1.0, 0.6, 0.2), 60, 12.0, 1.2, 1.4, 0.3)
	_open_wreck_exit(at)  # C63
	if hauler.last_hit_player:
		complete("Scrap Hauler destroyed near %s. Cargo spilled." % place_name(at))
		banner("HAULER DOWN\nCargo spilled%s" % ("\nWreck Lift inbound" if wreck_exit else ""), 3.0)
	else:
		fail("The Scrap Hauler was destroyed near %s by someone else. Cargo spilled." % place_name(at))
	log_msg(result_text)


## Spills loot containers and one locked crate around the wreck.
func _spill(at: Vector3) -> void:
	var kinds: Array = cfg.get("spill_containers", ["crate", "toolbox", "box"])
	var z := MapDB.zone_at(map_id(), at)
	for i in kinds.size():
		var a := TAU * i / kinds.size() + rng.randf_range(-0.3, 0.3)
		var c := LootContainer.create(String(kinds[i]), map_id(), z, rng.randi() | 1)
		c.display_name = "Hauler " + c.display_name
		world.add_child(c)
		c.global_position = Vector3(at.x + cos(a) * 3.6, 0.0, at.z + sin(a) * 3.6)
		c.rotation.y = rng.randf_range(0, TAU)
	var ct := RaidEventDB.range2(cfg.get("crate_tier", [1, 2]), Vector2(1, 2))
	var crate := LockedCrate.create(rng.randi_range(int(ct.x), int(ct.y)))
	world.add_child(crate)
	crate.global_position = Vector3(at.x - 2.2, 0.0, at.z + 2.6)


func _on_reached_end(_h: HaulerBot) -> void:
	if state != "active":
		return
	fail("The Scrap Hauler reached %s and left the map." % to_name)
	log_msg(result_text)
	_gone = true
	hauler.queue_free()
	for e in escorts:
		if is_instance_valid(e) and not (e as Robot).dead and dist_to_player((e as Node3D).global_position) > 80.0:
			(e as Node).queue_free()  # the escort leaves with it; close ones stay to fight


func markers() -> Array:
	if state != "active" or hauler == null or not is_instance_valid(hauler):
		return []
	var p := hauler.global_position
	var out: Array = [{"pos": Vector2(p.x, p.z), "kind": "hauler", "color": Color(1.0, 0.75, 0.25), "label": "HAULER", "pin": true}]
	var end: Vector3 = route[route.size() - 1]
	out.append({"pos": Vector2(end.x, end.z), "kind": "route_end", "color": Color(1.0, 0.75, 0.25, 0.6), "label": "", "from": Vector2(p.x, p.z), "pin": false})
	return out


func objective() -> String:
	if hauler == null or not is_instance_valid(hauler):
		return ""
	return "HAULER to %s: %d%% of route (%dm)%s" % [to_name, int(hauler.progress() * 100.0), int(dist_to_player(hauler.global_position)), " · kill it for a lift" if has_bonus_exit() else ""]
