extends Node
## Headless test for the 12-18 big maps: real ground elevation and the
## multi-level structures (scripts/deploy/relief.gd, level_features.gd).
## Run:  godot --headless --path . res://tests/levels_test.tscn
## Passes when the last line reads "== N checks, 0 failed ==" (exit code 0).
##
## - ground height: WorldGen.ground_height matches the ground collision
## - every map has its hangars, tall buildings, decks and set pieces
## - a robot-sized body, driven only by LevelFeatures.waypoint (the same
##   hook the AI uses), drives down every hangar ramp, up every tower's
##   ramps to its roof, onto overpasses, skybridges and heap summits
## - loot spots on those levels can be reached that way

var MAPS := ["rustfield", "smelter_row", "static_docks", "the_crucible", "the_underworks", "moon_breakers"]
const SEED := 12345
const SPEED := 7.0           # a mid-weight robot's cruise speed (m/s)
const SUBSTEPS := 24         # move_and_slide calls per physics frame (fast-forward)
const SIM_SECONDS := 70.0
const BODY := Vector3(2.4, 3.65, 2.4)   # hitbox driven through every structure (tallest robot height)
const ROBOT_TOP := 3.9                  # tallest robot with its head part, m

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


func _ray(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> Dictionary:
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1))


func _run() -> void:
	if OS.get_environment("LEVELS_MAP") != "":
		MAPS = [OS.get_environment("LEVELS_MAP")]
	print("== levels test ==")
	for map_id in MAPS:
		await _map_checks(map_id)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _map_checks(map_id: String) -> void:
	var world := Node3D.new()
	world.name = "World_" + map_id
	add_child(world)
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var info := WorldGen.build(world, map_id, rng, [])
	await _frames(3)
	var space := world.get_world_3d().direct_space_state
	var half: float = info["nav"]["half"]

	# --- ground height matches the ground collision
	check(info.has("relief"), "%s: has a relief heightfield" % map_id)
	var r := RandomNumberGenerator.new()
	r.seed = 99
	var n := 0
	var bad := 0
	var lo := INF
	var hi := -INF
	for i in 600:
		var p := Vector3(r.randf_range(-half + 10.0, half - 10.0), 0, r.randf_range(-half + 10.0, half - 10.0))
		if TerrainRelief.is_hole(info, p):
			continue
		var hit := _ray(space, p + Vector3(0, 80, 0), p + Vector3(0, -40, 0))
		if hit.is_empty() or not String((hit["collider"] as Node).name).begins_with("GroundBody"):
			continue
		n += 1
		var gy := WorldGen.ground_height(info, p)
		lo = minf(lo, gy)
		hi = maxf(hi, gy)
		if absf((hit["position"] as Vector3).y - gy) > 0.08:
			bad += 1
	check(n > 150 and bad == 0, "%s: ground_height matches the ground collision at %d samples (%d off)" % [map_id, n, bad])
	check(hi - lo > 14.0, "%s: dramatic hills and valleys (ground spans %.1f .. %.1f m)" % [map_id, lo, hi])
	var tallest := 0.0
	for hd in info.get("hills", []):
		tallest = maxf(tallest, float(hd.get("height", 0.0)))
	check(tallest >= 10.0, "%s: a hill rises %.1f m" % [map_id, tallest])
	var stair_decks := 0
	for dk in info.get("decks", []):
		if String(dk["kind"]) == "stairs":
			stair_decks += 1
	check(stair_decks >= 4, "%s: real stairs as well as ramps (%d flights)" % [map_id, stair_decks])
	check((info.get("canyons", []) as Array).size() >= 1, "%s: at least one canyon / trench" % map_id)
	var rn: int = info["relief"]["n"]
	var quads: int = (rn - 1) * (rn - 1)
	var steep: int = int(info["relief"].get("steep_quads", 0))
	check(float(steep) / float(quads) < 0.02, "%s: steep (blocking) ground is rare: %d of %d quads" % [map_id, steep, quads])

	# --- structures present
	var lv: Dictionary = info.get("levels", {})
	var sm: Dictionary = lv.get("summary", {})
	check(int(sm.get("hangars", 0)) >= 2, "%s: %d basement hangars" % [map_id, int(sm.get("hangars", 0))])
	check(int(sm.get("tall_buildings", 0)) >= 6, "%s: %d enterable multi-storey buildings" % [map_id, int(sm.get("tall_buildings", 0))])
	check(int(sm.get("set_pieces", 0)) >= 2, "%s: %d climbable set pieces" % [map_id, int(sm.get("set_pieces", 0))])
	check(int(sm.get("skybridges", 0)) + int(sm.get("catwalks", 0)) >= 2, "%s: skybridges / catwalks (%d / %d)" % [map_id, int(sm.get("skybridges", 0)), int(sm.get("catwalks", 0))])
	var towers := 0
	for b in info["buildings"]:
		if String(b.get("type", "")) == "tower":
			towers += 1
			check(int(b.get("floors", 0)) >= 2 and b.has("roof") and (b["doors"] as Array).size() >= 1, "%s: %s keeps the building contract (floors %d)" % [map_id, b["name"], int(b.get("floors", 0))])
			break
	check(towers > 0, "%s: tall buildings listed in info.buildings" % map_id)

	# --- every storey of every block clears the tallest robot, and the camera
	# above it: look up from several floor points and measure the ceiling
	var low_ceil := INF
	var storeys := 0
	for st in lv.get("stacks", []):
		var sc: Vector3 = st["center"]
		var ssz: Vector2 = st["size"]
		var sbasis := Basis(Vector3.UP, float(st["rot"]))
		for e in st["levels"]:
			var ly: float = float(e["y"])
			if ly >= float(int(st["floors"])) * LevelFeatures.FH:
				continue   # the roof has no ceiling
			for fx in [-0.3, 0.0, 0.3]:
				for fz in [0.2, 0.3]:   # clear of the ramp wells along the back wall
					var o := sc + sbasis * Vector3(ssz.x * fx, ly + 0.2, ssz.y * fz)
					var hit := _ray(space, o, o + Vector3(0, 12.0, 0))
					storeys += 1
					if not hit.is_empty():
						low_ceil = minf(low_ceil, (hit["position"] as Vector3).y - ly)
	check(storeys > 0 and low_ceil >= ROBOT_TOP + 1.2, "%s: %d storey spots, lowest ceiling %.2f m above the floor (tallest robot %.1f m + camera room)" % [map_id, storeys, low_ceil, ROBOT_TOP])
	# --- going inside a block never makes a storey vanish (Tyler 12/23: the sky
	# showed through the ceiling because the storeys above you were hidden)
	var shown_ok := true
	var st0: Dictionary = (lv.get("stacks", []) as Array)[0]
	for k in range(0, int(st0["floors"])):
		var inside_pos: Vector3 = (st0["center"] as Vector3) + Basis(Vector3.UP, float(st0["rot"])) * Vector3(0.5, float(k) * LevelFeatures.FH + 0.3, 3.0)
		LevelFeatures.update_levels(info, inside_pos)
		for e in st0["levels"]:
			if not (e["node"] as Node3D).visible:
				shown_ok = false
	check(shown_ok, "%s: every storey of a block stays visible while you are inside it" % map_id)
	# --- drive a robot-sized body through every structure
	var body := _make_body()
	world.add_child(body)
	var drives := 0
	var ok := 0
	var spots: Array = []     # drive goals: enemy spawn spots (open floor)
	var loot: Array = []
	for s in info["spawn_spots"]:
		if s.get("level", false):
			spots.append(s["pos"])
	for s in info["container_spots"]:
		if s.get("level", false):
			loot.append(s["pos"])
	# every off-ground loot spot has room for a robot to stand next to it
	var shape := BoxShape3D.new()
	shape.size = Vector3(2.0, 2.2, 2.0)
	var cramped: Array = []
	for lp in loot:
		var room := false
		for k in 8:
			var a := TAU * float(k) / 8.0
			var q := PhysicsShapeQueryParameters3D.new()
			q.shape = shape
			q.transform = Transform3D(Basis(), (lp as Vector3) + Vector3(cos(a) * 2.2, 1.25, sin(a) * 2.2))
			q.collision_mask = 1
			if space.intersect_shape(q, 1).is_empty():
				room = true
				break
		if not room:
			cramped.append(lp)
	check(loot.size() > 20 and cramped.is_empty(), "%s: all %d off-ground loot spots have room to pull up beside them %s" % [map_id, loot.size(), cramped])
	for st in LevelFeatures.nav_structs:
		if OS.get_environment("LEVELS_KIND") != "" and st["kind"] != OS.get_environment("LEVELS_KIND"):
			continue
		var route := _route_for(st, spots)
		if route.is_empty():
			route = _route_for(st, loot)
		if route.is_empty():
			continue
		drives += 1
		var res: Dictionary = await _drive(body, route["start"], route["goal"])
		if res["ok"]:
			ok += 1
		else:
			if st["kind"] == "tower":
				var inv: Transform3D = st["inv"]
				var rl: Array = []
				for rp in st["ramps"]:
					rl.append([inv * (rp["bottom"] as Vector3), inv * (rp["top"] as Vector3)])
				print("  INFO  tower local half %s stuck %s wp %s ramps %s" % [st["half"], inv * (res["pos"] as Vector3), inv * (res["wp"] as Vector3), rl])
			print("  INFO  %s %s: stuck at %s heading for %s (from %s) wp %s hits %s" % [map_id, st["kind"], res["pos"], route["goal"], route["start"], res.get("wp"), res.get("why")])
		check(res["ok"], "%s: robot drives %s %s (%.0f s, climbs to y %.1f)" % [map_id, route["what"], st["kind"], res["t"], (route["goal"] as Vector3).y])
	check(drives >= 6, "%s: %d structure drives attempted" % [map_id, drives])
	body.queue_free()
	world.queue_free()
	await _frames(2)


func _make_body() -> CharacterBody3D:
	var b := CharacterBody3D.new()
	b.name = "TestRobot"
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = BODY   # the tallest robot (Iron Choir on legs: 3.65 m hitbox), not a mid-weight one
	cs.shape = bs
	cs.position = Vector3(0, BODY.y * 0.5, 0)
	b.add_child(cs)
	return b


## Where to start and which spot to reach for one structure.
func _route_for(st: Dictionary, spots: Array) -> Dictionary:
	var rect: Rect2 = st["rect"]
	var inside: Array = []
	for p in spots:
		if rect.has_point(Vector2(p.x, p.z)):
			inside.append(p)
	match String(st["kind"]):
		"hangar":
			var low: Variant = null
			for p in inside:
				if (p as Vector3).y < -2.0 and (low == null or (p as Vector3).distance_to(st["bottom"]) > (low as Vector3).distance_to(st["bottom"])):
					low = p
			if low == null:
				return {}
			return {"start": st["top"], "goal": low, "what": "down into"}
		"tower":
			var top: Variant = null
			for p in inside:
				if top == null or (p as Vector3).y > (top as Vector3).y:
					top = p
			if top == null or (top as Vector3).y < 3.0:
				return {}
			return {"start": ((st["doors"] as Array)[0] as Dictionary)["out"], "goal": top, "what": "up to the top of"}
		"overpass", "skybridge":
			var deck: Variant = null
			for p in inside:
				if (p as Vector3).y > 3.0:
					deck = p
					break
			if deck == null:
				return {}
			return {"start": (st["ends"] as Array)[0], "goal": deck, "what": "up onto"}
		"heap":
			var top: Variant = null
			for p in inside:
				if top == null or (p as Vector3).y > (top as Vector3).y:
					top = p
			if top == null:
				return {}
			var b0: Vector3 = ((st["ups"] as Array)[0] as Dictionary)["bottom"]
			var c: Vector3 = st["center"]
			var out := Vector3(b0.x - c.x, 0, b0.z - c.z).normalized()
			return {"start": b0 + out * 6.0, "goal": top, "what": "to the summit of"}
	return {}


## Drive the body toward goal using only LevelFeatures.waypoint + gravity.
func _drive(body: CharacterBody3D, start: Vector3, goal: Vector3) -> Dictionary:
	var info: Dictionary = WorldGen.live_info
	start.y = WorldGen.surface_y(info, start) + 0.4
	body.global_position = start
	body.velocity = Vector3.ZERO
	await _frames(1)
	var dt := 1.0 / float(Engine.physics_ticks_per_second)
	var t := 0.0
	# a stand-in for Steering: when pinned against something, veer for a
	# moment (props, pillars and parked wrecks stand on these floors)
	var veer := 0.0
	var veer_t := 0.0
	var pinned := 0.0
	while t < SIM_SECONDS:
		await get_tree().physics_frame
		for i in SUBSTEPS:
			var pos := body.global_position
			if Vector2(pos.x - goal.x, pos.z - goal.z).length() < 2.0 and absf(pos.y - goal.y) < 1.3:
				return {"ok": true, "t": t, "pos": pos}
			var wp := LevelFeatures.waypoint(pos, goal)
			var d := Vector3(wp.x - pos.x, 0, wp.z - pos.z)
			var v := d.normalized() * SPEED if d.length() > 0.3 else Vector3.ZERO
			if veer_t > 0.0:
				veer_t -= dt
				v = v.rotated(Vector3.UP, veer)
			elif body.is_on_wall() and body.get_real_velocity().length() < SPEED * 0.4:
				pinned += dt
				if pinned > 0.4:
					pinned = 0.0
					veer = 1.3 if veer <= 0.0 else -1.3   # alternate sides
					veer_t = 1.0
			else:
				pinned = 0.0
			body.velocity.x = v.x
			body.velocity.z = v.z
			body.velocity.y = 0.0 if body.is_on_floor() else body.velocity.y - 24.0 * dt
			body.move_and_slide()
			t += dt
			if OS.get_environment("LEVELS_TRACE") != "" and fmod(t, 1.0) < dt:
				print("    trace t%.0f pos %s wp %s" % [t, body.global_position.snapped(Vector3(0.1, 0.1, 0.1)), wp.snapped(Vector3(0.1, 0.1, 0.1))])
	var why := ""
	var sq := PhysicsShapeQueryParameters3D.new()
	var bsh := BoxShape3D.new()
	bsh.size = BODY
	sq.shape = bsh
	var ahead := (LevelFeatures.waypoint(body.global_position, goal) - body.global_position)
	ahead.y = 0
	sq.transform = Transform3D(Basis(), body.global_position + ahead.normalized() * 0.3 + Vector3(0, 1.25, 0))
	for h in body.get_world_3d().direct_space_state.intersect_shape(sq, 8):
		var co := h["collider"] as CollisionObject3D
		var sh_owner := co.shape_find_owner(int(h["shape"]))
		var sxf: Transform3D = co.global_transform * co.shape_owner_get_transform(sh_owner)
		var shp := co.shape_owner_get_shape(sh_owner, 0)
		why += "[%s/%s shape@%s %s] " % [co.get_parent().name, co.name, sxf.origin.snapped(Vector3(0.1, 0.1, 0.1)), (shp as BoxShape3D).size if shp is BoxShape3D else shp.get_class()]
	for i in body.get_slide_collision_count():
		var c := body.get_slide_collision(i)
		var cn := c.get_collider() as Node
		why += "%s/%s n%s; " % [cn.get_parent().name if cn else "?", cn.name if cn else "?", c.get_normal().snapped(Vector3(0.01, 0.01, 0.01))]
	why += " vel %s real %s floor %s wall %s ceil %s" % [body.velocity, body.get_real_velocity(), body.is_on_floor(), body.is_on_wall(), body.is_on_ceiling()]
	return {"ok": false, "t": t, "pos": body.global_position, "why": why, "wp": LevelFeatures.waypoint(body.global_position, goal)}
