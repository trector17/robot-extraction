extends Node
## Raid feedback 12/18 #7 "Allow shooting over the waterways".
## Rivers / slag canals keep robots out with an invisible barrier. That
## barrier lives on Robot.WATER_LAYER, which only robot bodies (and movement
## probes) collide with, so every weapon and line-of-sight ray crosses water.
##
## 1. On every map with water: rays across the water at chest height with the
##    weapon / sight masks (1, Robot.RAY_MASK) never touch the barrier, while
##    the movement mask (Robot.MOVE_MASK) is blocked everywhere off a bridge.
## 2. Rustfield, two bots on opposite banks: a hitscan rifle, an ion laser
##    beam, a tesla arc, a slug cannon and a rocket pod all damage the target
##    across the river; enemy AI has line of sight across it.
## 3. A bot driven straight at the river stops at the bank.
##
## Run:  godot --headless --path . res://tests/raid_water_shot_test.tscn

const ProjectileScript := preload("res://scripts/combat/projectile.gd")
const Cover := preload("res://scripts/ai/cover_finder.gd")
const SEED := 12345
const WATER_MAPS := ["rustfield", "smelter_row", "static_docks", "the_crucible"]

const SHOOTER := {"chassis": "brawler_hull", "legs": "walker_legs", "weapon_l": "scrap_rifle", "weapon_r": "ion_laser", "core": "reactor_core"}
const HEAVY := {"chassis": "siege_body", "legs": "heavy_treads", "weapon_l": "slug_cannon", "weapon_r": "flock_pod", "core": "overclock_core"}
const ARC := {"chassis": "brawler_hull", "legs": "walker_legs", "weapon_l": "scrap_rifle", "weapon_r": "arc_caster", "core": "reactor_core"}
const TARGET := {"chassis": "siege_body", "legs": "heavy_treads", "weapon_l": "scrap_rifle", "weapon_r": "ion_laser", "core": "overclock_core"}

var failures: int = 0
var checks: int = 0


class Arena extends Node3D:
	func log_msg(_t: String) -> void:
		pass

	func spawn_part_pickup(_id: String, _pos: Vector3) -> void:
		pass


## Holds still (like tests/combat_dummy.gd) unless `walk` is set.
class Bot extends Robot:
	var walk := Vector3.ZERO

	func _physics_process(delta: float) -> void:
		robot_tick(delta)
		velocity.x = walk.x * 6.0
		velocity.z = walk.z * 6.0
		move_and_slide()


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


func _ray(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3, mask: int, areas: bool = false) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(a, b, mask)
	q.collide_with_areas = areas
	return space.intersect_ray(q)


func _is_barrier(hit: Dictionary) -> bool:
	return not hit.is_empty() and (hit["collider"] as Node).name == "WaterBarrier"


func _total_hp(r: Robot) -> float:
	var t := 0.0
	for slot in r.parts:
		t += float(r.parts[slot]["hp"])
	return t


func _keep(map_id: String) -> Array:
	var cfg := WorldGen.config(map_id)
	var sp: Array = cfg["spawn"]
	var keep: Array = [{"pos": Vector3(float(sp[0]), 0, float(sp[1])), "radius": 18.0}]
	for e in MapDB.extracts(map_id):
		keep.append({"pos": MapDB.v3(e["pos"]), "radius": MapDB.extract_radius() + 8.0})
	return keep


## Water sample points off the bridges and out of the cliffs:
## [{p, nrm, width}].
func _water_spots(info: Dictionary) -> Array:
	var out: Array = []
	var bridges: Array = info.get("bridges", [])
	var waters: Array = info.get("water", [])
	for wi in waters.size():
		var w: Dictionary = waters[wi]
		var pts: Array = w["points"]
		for j in range(4, (pts.size() - 2) * 3):
			var i := j / 3
			var p: Vector3 = (pts[i] as Vector3).lerp(pts[i + 1], float(j % 3) / 3.0)
			if TerrainFeatures.in_void(info, p, -4.0):
				continue
			var near_bridge := false
			for b in bridges:
				if int(b["water"]) == wi and (b["pos"] as Vector3).distance_to(p) < float(b["width"]) * 0.5 + 2.0:
					near_bridge = true
			if near_bridge:
				continue
			var tng: Vector3 = ((pts[i + 1] as Vector3) - (pts[maxi(i - 1, 0)] as Vector3)).normalized()
			out.append({"p": p, "nrm": Vector3(-tng.z, 0, tng.x), "width": float(w["width"])})
	return out


func _run() -> void:
	print("== Raid water shot test ==")
	GameState.save_path = "user://raid_water_shot_save.json"
	GameState.new_game()
	await _test_rays_all_maps()
	await _test_weapons_across_river()
	print("== %d checks, %d failed ==" % [checks, failures])
	SafeSave.remove_all(GameState.save_path)
	get_tree().quit(1 if failures > 0 else 0)


# ------------------------------------------------- 1. masks on every map
func _test_rays_all_maps() -> void:
	check(Robot.WATER_LAYER & Robot.RAY_MASK == 0, "weapon ray mask leaves out the water layer")
	check(Robot.WATER_LAYER & 1 == 0, "sight mask (world layer 1) leaves out the water layer")
	check(Robot.MOVE_MASK & Robot.WATER_LAYER != 0, "movement probes include the water layer")
	for map_id in WATER_MAPS:
		var world := Node3D.new()
		add_child(world)
		var rng := RandomNumberGenerator.new()
		rng.seed = SEED
		var info := WorldGen.build(world, map_id, rng, _keep(map_id))
		await _frames(3)
		var space := world.get_world_3d().direct_space_state
		var barrier := world.find_child("WaterBarrier", true, false) as StaticBody3D
		check(barrier != null and barrier.collision_layer == Robot.WATER_LAYER,
			"%s: water barrier is its own body on the water layer only" % map_id)
		var spots := _water_spots(info)
		var shot_blocked := 0
		var sight_blocked := 0
		var walk_leaks := 0
		for s in spots:
			var p: Vector3 = s["p"]
			var reach: float = float(s["width"]) * 0.5 + 3.0
			var a: Vector3 = p - (s["nrm"] as Vector3) * reach
			var b: Vector3 = p + (s["nrm"] as Vector3) * reach
			for h in [0.6, 1.4, 2.5]:
				var up := Vector3(0, h, 0)
				if _is_barrier(_ray(space, a + up, b + up, Robot.RAY_MASK, true)):
					shot_blocked += 1
				if _is_barrier(_ray(space, a + up, b + up, 1)):
					sight_blocked += 1
			if _ray(space, a + Vector3(0, 1.0, 0), b + Vector3(0, 1.0, 0), Robot.MOVE_MASK).is_empty():
				walk_leaks += 1
		check(spots.size() >= 10, "%s: %d water spots sampled" % [map_id, spots.size()])
		check(shot_blocked == 0, "%s: weapon rays cross the water (%d blocked by the barrier)" % [map_id, shot_blocked])
		check(sight_blocked == 0, "%s: sight / melee rays cross the water (%d blocked)" % [map_id, sight_blocked])
		check(walk_leaks == 0, "%s: robots still can't walk into the water (%d leaks)" % [map_id, walk_leaks])
		world.queue_free()
		await _frames(2)


# --------------------------------------- 2. real weapons across the river
func _bot(arena: Node3D, lo: Dictionary, team: String, pos: Vector3, face: Vector3) -> Bot:
	var r := Bot.new()
	r.display_name = "%s bot" % team
	r.setup(lo, team, false)
	arena.add_child(r)
	r.global_position = Vector3(pos.x, WorldGen.surface_at(pos), pos.z) + Vector3(0, 0.3, 0)   # 12-18 relief: stand on the ground
	r.look_at(Vector3(face.x, r.global_position.y, face.z), Vector3.UP)
	return r


func _clear(arena: Node3D) -> void:
	for c in arena.get_children():
		if c is Robot or (c is Node3D and c.get_script() == ProjectileScript):
			c.queue_free()
	await _frames(3)


## A river spot with open, walkable ground on both banks and no other
## world geometry between them at chest height.
func _pick_spot(info: Dictionary, space: PhysicsDirectSpaceState3D) -> Dictionary:
	for s in _water_spots(info):
		var p: Vector3 = s["p"]
		var n: Vector3 = s["nrm"]
		var off: float = float(s["width"]) * 0.5 + 4.5
		var a: Vector3 = p - n * off
		var b: Vector3 = p + n * off
		if not (WorldGen.is_walkable(info, a, 2.0) and WorldGen.is_walkable(info, b, 2.0)):
			continue
		var clear := true
		for h in [0.5, 1.0, 1.6, 2.2]:
			if not _ray(space, a + Vector3(0, h, 0), b + Vector3(0, h, 0), 1).is_empty():
				clear = false
		if clear:
			return {"a": a, "b": b, "p": p, "n": n, "width": float(s["width"])}
	return {}


func _fire_for(shooter: Robot, slot: String, t: Robot, frames: int) -> void:
	for i in frames:
		shooter.heat = 0.0
		shooter.fire_weapon(slot, (t.pivots["chassis"] as Node3D).global_position)
		await _frames(1)
	shooter.release_weapon(slot, (t.pivots["chassis"] as Node3D).global_position)
	await _frames(40)


func _test_weapons_across_river() -> void:
	var arena := Arena.new()
	arena.add_to_group("yard")
	add_child(arena)
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var info := WorldGen.build(arena, "rustfield", rng, _keep("rustfield"))
	await _frames(3)
	var space := arena.get_world_3d().direct_space_state
	var spot := _pick_spot(info, space)
	check(not spot.is_empty(), "rustfield: found open banks facing each other across the river")
	if spot.is_empty():
		return
	var a: Vector3 = spot["a"]
	var b: Vector3 = spot["b"]
	print("  INFO  river spot %s, banks %s <-> %s" % [spot["p"], a, b])
	check(_is_barrier(_ray(space, a + Vector3(0, 1, 0), b + Vector3(0, 1, 0), Robot.MOVE_MASK)),
		"the water barrier lies between the two banks")

	for case in [[SHOOTER, "weapon_l", "hitscan rifle", 20], [SHOOTER, "weapon_r", "ion laser beam", 30],
			[ARC, "weapon_r", "tesla arc", 30], [HEAVY, "weapon_l", "slug cannon (projectile)", 1],
			[HEAVY, "weapon_r", "rocket pod (splash)", 1]]:
		# The 22 m tesla arc can't cross the 12-18 rivers from the usual banks
		# (18 m water + 9 m of bank): it stands 1.5 m from the water's edge instead.
		var sa := a
		var sb := b
		if case[2] == "tesla arc":
			var near: float = minf(float(spot["width"]) * 0.5 + 1.5, 10.5)
			sa = (spot["p"] as Vector3) - (spot["n"] as Vector3) * near
			sb = (spot["p"] as Vector3) + (spot["n"] as Vector3) * near
		var s := _bot(arena, case[0], "player", sa, sb)
		var t := _bot(arena, TARGET, "enemy", sb, sa)
		t.health_mult = 50.0
		await _frames(4)
		var kind := s.weapons.behaviour(case[1])
		var hp0 := _total_hp(t)
		await _fire_for(s, case[1], t, case[3])
		var hp1 := _total_hp(t)
		check(hp1 < hp0, "%s [%s] hits a bot across the river (%.0f -> %.0f)" % [case[2], kind, hp0, hp1])
		await _clear(arena)

	# AI sight + melee/lunge LOS across the water
	var e := EnemyRobot.new()
	e.setup(PartDB.enemy_types["scav"]["loadout"], "enemy", false)
	arena.add_child(e)
	e.global_position = b + Vector3(0, 0.3, 0)
	e.set_physics_process(false)
	var p := _bot(arena, SHOOTER, "player", a, b)
	await _frames(4)
	e.target = p
	check(e.has_line_of_sight(), "enemy AI has line of sight across the river")
	check(Cover.visible_from(e, p.chest_point(), e.global_position), "cover finder: a bot across the water is exposed (water is not cover)")
	check(not Cover.clear_path(e, e.global_position, p.global_position), "cover finder: a straight walk across the water is not a path")
	check(Steering.line_clear(space, e.chest_point(), p.chest_point(), e.exclude_rids), "steering line_clear sees across the water")
	await _clear(arena)

	# 3. a bot driven straight at the river stops on the bank
	var n: Vector3 = spot["n"]
	var walker := _bot(arena, SHOOTER, "player", a, b)
	await _frames(4)
	var start := walker.global_position
	walker.walk = n
	await _frames(150)
	var pos := walker.global_position
	var into := (pos - (spot["p"] as Vector3)).dot(n)   # signed offset along the crossing
	var moved := Vector2(pos.x - start.x, pos.z - start.z).length()
	check(moved > 1.5, "walker reached the bank (moved %.1f m)" % moved)
	check(into < -float(spot["width"]) * 0.5, "a robot can't walk into the water (stopped %.1f m from mid-river, half width %.1f)" % [-into, float(spot["width"]) * 0.5])
	arena.queue_free()
	await _frames(2)
