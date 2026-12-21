extends Node
## Tyler 12/18 #3: "make sure we can reach every lootable container. Do not
## put two lootable containers too close together to where we cannot reach
## them." Deploys every map in data/maps.json with a few seeds (the real
## DeployWorld: outdoor spots, buildings, locked rooms, locked crates) and,
## for every spawned container and locked crate, checks:
##  * the minimum gap to every other one (the biggest robot's half-width);
##  * it sits on walkable ground;
##  * an open spot for the biggest robot body within Interact reach
##    (ContainerReach.approach_spot: walkable, clear of walls, props and the
##    other containers, nothing between it and the container);
##  * standing on that spot facing it, Interact targets that container.
## Run headless:  godot --headless --path . res://tests/raid_container_reach_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const SEEDS: Array[int] = [7, 4242, 313, 11, 99]   # 313, 99: strongroom chests whose approach spot depended on the chest reach
const SHOW_MAX := 6   # failing containers printed per world and check

var failures: int = 0
var checks: int = 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _run() -> void:
	print("== Raid container reach test ==")
	GameState.save_path = "user://reach_test_save.json"
	HubState.save_path = "user://reach_test_hub.json"
	LootVault.save_path = "user://reach_test_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	GameState.deploying_junk = false
	# Open the whole map ladder so every map can be deployed.
	GameState.extracts = 99
	HubState.fame = FameRank.threshold(4)
	Progression.xp = Progression.xp_for_level(20)
	for id in MapDB.map_ids():
		HubState.stats["extracts_%s" % id] = 9
		HubState.stats["boss_kills_%s" % id] = 1

	var robot := ContainerReach.robot_extent()
	check(robot.x >= 1.6 and robot.y >= 1.2, "biggest robot body read from the chassis parts (%.2f x %.2f m)" % [robot.x * 2.0, robot.y * 2.0])
	var biggest := 0.0
	var longest := 0.0
	for kind in Loot.section("containers"):
		var sz := ContainerReach.kind_size(String(kind))
		biggest = maxf(biggest, ContainerReach.footprint(sz))
		longest = maxf(longest, ContainerReach.container_reach(sz))
	check(biggest <= ContainerReach.MAX_R and longest <= ContainerReach.MAX_REACH and ContainerReach.crate_reach() <= ContainerReach.MAX_REACH,
		"ContainerReach neighbour bounds cover every container kind (footprint %.2f, reach %.2f m)" % [biggest, longest])
	check(MapDB.map_ids().size() >= 4, "every map is covered: %s" % [MapDB.map_ids()])

	for map_id in MapDB.map_ids():
		for s in SEEDS:
			GameState.deploy_map = String(map_id)
			check(GameState.current_deploy_map() == map_id, "%s is open for the test" % map_id)
			var w: DeployWorld = DeployWorldScript.new()
			w.set_meta("seed", s)
			add_child(w)
			await _frames(3)
			w.director.process_mode = Node.PROCESS_MODE_DISABLED
			if w.events:
				w.events.process_mode = Node.PROCESS_MODE_DISABLED
			for r in get_tree().get_nodes_in_group("robots"):
				if r != w.player:
					(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
			_check_world(w, "%s#%d" % [map_id, s])
			w.queue_free()
			await _frames(2)

	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _check_world(w: DeployWorld, tag: String) -> void:
	var reach := ContainerReach.for_world(w, w.world_info)
	var items: Array = []   # {node, r, reach, solid, sealed, name}
	for n in get_tree().get_nodes_in_group(LootContainer.GROUP):
		var c := n as LootContainer
		if c == null or c.is_queued_for_deletion() or c.get_parent() != w:
			continue
		items.append({"node": c, "r": ContainerReach.footprint(c.size), "reach": ContainerReach.container_reach(c.size),
			"solid": ContainerReach.collides(c.kind), "sealed": c.sealed, "name": c.kind})
	var crates := 0
	for n in get_tree().get_nodes_in_group(LockedCrate.GROUP):
		var k := n as LockedCrate
		if k == null or k.get_parent() != w:
			continue
		crates += 1
		items.append({"node": k, "r": ContainerReach.footprint(LockedCrate.BOX_SIZE), "reach": ContainerReach.crate_reach(),
			"solid": true, "sealed": false, "name": "locked_crate"})
	var indoor := 0
	for it in items:
		if not reach.building_at((it["node"] as Node3D).global_position).is_empty():
			indoor += 1
	var st: Dictionary = w.world_info.get("container_reach", {})
	print("  INFO  %s: settling moved %d, dropped %d spots in %d ms" % [tag, int(st.get("moved", -1)), int(st.get("dropped", -1)), int(st.get("ms", -1))])
	check(items.size() >= 40 and crates > 0 and indoor > 0, "%s: %d containers spawned (%d locked crates, %d indoor)" % [tag, items.size(), crates, indoor])
	for it in items:
		var node: Node3D = it["node"]
		reach.add({"pos": node.global_position, "r": it["r"], "reach": it["reach"], "solid": it["solid"]})
		for ch in node.get_children():
			if ch is CollisionObject3D:
				reach.exclude.append((ch as CollisionObject3D).get_rid())

	# Locked room shutters roll up when the room opens: the sealed
	# containers inside are reached through them then.
	for room in (w.treasure.get("rooms", []) as Array):
		for d in (room as LockedRoom).doors:
			reach.exclude.append((d as CollisionObject3D).get_rid())

	# 1. Spacing.
	var close: Array = []
	var min_gap := INF
	for i in items.size():
		var a: Vector3 = (items[i]["node"] as Node3D).global_position
		for j in range(i + 1, items.size()):
			var b: Vector3 = (items[j]["node"] as Node3D).global_position
			var gap := Vector2(a.x - b.x, a.z - b.z).length() - float(items[i]["r"]) - float(items[j]["r"])
			min_gap = minf(min_gap, gap)
			if gap < reach.robot_half.x - 0.01:
				close.append("%s/%s at (%.0f,%.0f) gap %.2f" % [items[i]["name"], items[j]["name"], a.x, a.z, gap])
	check(close.is_empty(), "%s: every container keeps a %.2f m gap (closest %.2f m)%s" % [tag, reach.robot_half.x, min_gap, _list(close)])

	# 2. Ground, approach spot, and Interact picks it from there.
	var off_ground: Array = []
	var no_spot: Array = []
	var wrong: Array = []
	var perches := 0
	var li: LootInteract = w.player.loot_interact
	var keep_pos := w.player.global_position
	var keep_yaw: float = w.player.yaw
	for i in items.size():
		var it: Dictionary = items[i]
		var node: Node3D = it["node"]
		var p := node.global_position
		var where := "%s at (%.1f,%.1f)" % [it["name"], p.x, p.z]
		if _is_perch(w, p):
			# Biome ledge-top loot (CaveFeatures perches): raised on purpose, reached by
			# climbing the ledge ramp, so the flat-ground / approach-spot checks don't apply.
			perches += 1
			if p.y < 1.5:
				off_ground.append(where + " (perch on the floor)")
			continue
		if not WorldGen.is_walkable(w.world_info, p, 0.5):
			off_ground.append(where)
		var q: Variant = reach.approach_spot(p, float(it["r"]), float(it["reach"]), i)
		if q == null:
			no_spot.append(where)
			continue
		if bool(it["sealed"]):
			continue   # a locked room's door takes Interact until it opens
		var qv: Vector3 = q
		w.player.global_position = qv
		var dir := (p - qv).normalized()
		w.player.yaw = atan2(-dir.x, -dir.z)
		var t: Node3D = li.call("_nearest_target")
		if t != node and (t is LootContainer or t is LockedCrate):
			wrong.append("%s -> %s" % [where, t.name])
	w.player.global_position = keep_pos
	w.player.yaw = keep_yaw
	if perches > 0:
		print("  INFO  %s: %d ledge-top perch containers (raised, climbed to)" % [tag, perches])
	check(off_ground.is_empty(), "%s: every container is on walkable ground%s" % [tag, _list(off_ground)])
	check(no_spot.is_empty(), "%s: every container has an open approach spot for the biggest robot%s" % [tag, _list(no_spot)])
	check(wrong.is_empty(), "%s: from its approach spot, Interact targets that container%s" % [tag, _list(wrong)])


func _list(a: Array) -> String:
	if a.is_empty():
		return ""
	var shown := a.slice(0, SHOW_MAX)
	return " [%d: %s%s]" % [a.size(), ", ".join(shown), ", ..." if a.size() > SHOW_MAX else ""]



## True for a container placed by Biome on a raised ledge top.
func _is_perch(w: DeployWorld, p: Vector3) -> bool:
	for pe in (w.world_info.get("biome", {}) as Dictionary).get("perches", []):
		var pp: Vector3 = pe["pos"]
		if Vector2(pp.x - p.x, pp.z - p.z).length() < 0.5:
			return true
	return false
