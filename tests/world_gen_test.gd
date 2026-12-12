extends Node
## Headless test for WorldGen (scripts/deploy/world_gen.gd).
## Run:  godot --headless --path . res://tests/world_gen_test.tscn
## Passes when the last line reads "== N checks, 0 failed ==" (exit code 0).

const NODE_BUDGET := 2500
const SEED := 12345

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


func _count(n: Node) -> int:
	var c := 1
	for ch in n.get_children():
		c += _count(ch)
	return c


func _ray(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	return space.intersect_ray(q)


## 9. Freeform terrain on every map: cliffs, water + bridges, hills, set
## pieces, and nothing important cut off from the drop zone.
func _freeform_checks() -> void:
	for map_id in ["rustfield", "smelter_row"]:
		var cfg := WorldGen.config(map_id)
		var t: Dictionary = cfg.get("terrain", {})
		check(not t.is_empty(), "%s has a terrain block" % map_id)
		var sp: Array = cfg["spawn"]
		var spawn := Vector3(float(sp[0]), 0, float(sp[1]))
		var keep: Array = [{"pos": spawn, "radius": 18.0}]
		for e in MapDB.extracts(map_id):
			keep.append({"pos": MapDB.v3(e["pos"]), "radius": MapDB.extract_radius() + 8.0})
		for zid in ["outer", "red"]:
			for entry in (cfg["zones"][zid] as Dictionary).get("roster", []):
				if entry.get("at") is Array:
					keep.append({"pos": MapDB.v3(entry["at"]), "radius": 9.0})
		var world := Node3D.new()
		add_child(world)
		var rng := RandomNumberGenerator.new()
		rng.seed = SEED
		var info := WorldGen.build(world, map_id, rng, keep)
		await _frames(3)
		var space := world.get_world_3d().direct_space_state
		check(info.has("outline"), "%s: irregular cliff outline built" % map_id)
		# inset varies a lot along the edges (not a plain square)
		var spread := 0.0
		for arr in (info["outline"]["edges"] as Array):
			var lo := INF
			var hi := 0.0
			for v in (arr as PackedFloat32Array):
				lo = minf(lo, v)
				hi = maxf(hi, v)
			spread = maxf(spread, hi - lo)
		check(spread > 25.0, "%s: cliffs bulge in and out (spread %.0f m)" % [map_id, spread])
		var important: Array = [["drop zone", spawn]]
		for e in MapDB.extracts(map_id):
			important.append([String(e.get("name", "extract")), MapDB.v3(e["pos"])])
		var red: Dictionary = cfg["zones"]["red"]
		for g in red.get("gates", []):
			important.append(["gate approach", Vector3(float(g[0]), 0, float(g[1]) + 12.0)])
			important.append(["gate inside", Vector3(float(g[0]), 0, float(g[1]) - 12.0)])
		for c in red.get("crate_spawns", []):
			important.append(["crate spawn", Vector3(float(c[0]), 0, float(c[1]))])
		var bad: Array = []
		for it in important:
			if not WorldGen.is_walkable(info, it[1], 0.5):
				bad.append(it[0])
		check(bad.is_empty(), "%s: drop zone, extracts, gates and crate spawns are open ground %s" % [map_id, bad])
		# water and bridges
		var waters: Array = info.get("water", [])
		check(waters.size() == (t.get("water", []) as Array).size(), "%s: %d water bodies" % [map_id, waters.size()])
		var bridges: Array = info.get("bridges", [])
		for wi in waters.size():
			var n := 0
			for b in bridges:
				if int(b["water"]) == wi:
					n += 1
			check(n >= int((t["water"][wi] as Dictionary).get("bridges_min", 1)), "%s: %s has %d bridges" % [map_id, waters[wi]["name"], n])
		var blocked_br := 0
		for b in bridges:
			var bp: Vector3 = b["pos"]
			var d: Vector3 = b["dir"]
			var half_l := float(b["length"]) * 0.5 + 1.0
			var bh := _ray(space, bp - d * half_l + Vector3(0, 1.0, 0), bp + d * half_l + Vector3(0, 1.0, 0))
			if not bh.is_empty():
				blocked_br += 1
				var co: CollisionObject3D = bh["collider"]
				var own := co.shape_find_owner(int(bh["shape"]))
				print("  INFO  %s blocked at %s by %s shape at %s size %s" % [b["name"], bh["position"], co.name, co.shape_owner_get_transform(own).origin, co.shape_owner_get_shape(own, 0)])
		check(blocked_br == 0, "%s: all %d bridges can be driven across (%d blocked)" % [map_id, bridges.size(), blocked_br])
		var tested := 0
		var leaks := 0
		for w in waters:
			var pts: Array = w["points"]
			for i in range(4, pts.size() - 4, 9):
				var p: Vector3 = pts[i]
				if TerrainFeatures.in_void(info, p, 8.0):
					continue
				var near_bridge := false
				for b in bridges:
					if (b["pos"] as Vector3).distance_to(p) < float(b["width"]) + 6.0:
						near_bridge = true
				if near_bridge:
					continue
				var tng: Vector3 = ((pts[i + 1] as Vector3) - p).normalized()
				var nrm := Vector3(-tng.z, 0, tng.x)
				var reach := float(w["width"]) * 0.5 + 3.0
				tested += 1
				if _ray(space, p - nrm * reach + Vector3(0, 1.0, 0), p + nrm * reach + Vector3(0, 1.0, 0)).is_empty():
					leaks += 1
		check(tested >= 4 and leaks == 0, "%s: water blocks robots away from bridges (%d spots, %d leaks)" % [map_id, tested, leaks])
		# hills are solid ground you can climb
		var hills: Array = info.get("hills", [])
		var hill_bad := 0
		for h in hills:
			var hp: Vector3 = h["pos"]
			var hit := _ray(space, hp + Vector3(0, 40, 0), hp + Vector3(0, -2, 0))
			if hit.is_empty() or absf((hit["position"] as Vector3).y - float(h["height"])) > 1.2:
				hill_bad += 1
		check(hills.size() >= 3 and hill_bad == 0, "%s: %d climbable hills with ground at their summits" % [map_id, hills.size()])
		# set pieces
		var names: Array = []
		for l in info["landmarks"]:
			names.append(l["name"])
		for spc in t.get("set_pieces", []):
			check(names.has(String(spc.get("name", ""))), "%s: set piece %s placed" % [map_id, spc.get("name", "")])
		# AI / loot spots never inside cliffs or water
		var spot_bad := 0
		for key in ["spawn_spots", "container_spots", "patrol_points"]:
			for s in info[key]:
				if not WorldGen.is_walkable(info, s["pos"], 0.0):
					spot_bad += 1
		check(spot_bad == 0, "%s: spawn, container and patrol spots are all on walkable ground (%d bad)" % [map_id, spot_bad])
		# reachability from the drop zone over the occupancy grid
		var reach := _flood(info["nav"], spawn)
		var unreached: Array = []
		for it in important:
			if not _reached_near(info["nav"], reach, it[1], 6.0):
				unreached.append(it[0])
		check(unreached.is_empty(), "%s: everything important is reachable from the drop zone %s" % [map_id, unreached])
		var ss_ok := 0
		for s in info["spawn_spots"]:
			if _reached_near(info["nav"], reach, s["pos"], 3.0):
				ss_ok += 1
		var frac := float(ss_ok) / maxf(1.0, float((info["spawn_spots"] as Array).size()))
		check(frac > 0.97, "%s: %.0f%% of enemy spawn spots reachable" % [map_id, frac * 100.0])
		world.queue_free()
		await _frames(2)


func _cell_of(nav: Dictionary, p: Vector3) -> Vector2i:
	var nc: int = nav["nc"]
	var half: float = nav["half"]
	var cs: float = nav["cell"]
	return Vector2i(clampi(int(floor((p.x + half) / cs)), 0, nc - 1), clampi(int(floor((p.z + half) / cs)), 0, nc - 1))


func _flood(nav: Dictionary, from: Vector3) -> PackedByteArray:
	var nc: int = nav["nc"]
	var grid: PackedByteArray = nav["grid"]
	var seen := PackedByteArray()
	seen.resize(nc * nc)
	var start := _cell_of(nav, from)
	var q := [start.y * nc + start.x]
	seen[q[0]] = 1
	var head := 0
	while head < q.size():
		var i: int = q[head]
		head += 1
		var x := i % nc
		var z := i / nc
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx: int = x + d.x
			var nz: int = z + d.y
			if nx < 0 or nz < 0 or nx >= nc or nz >= nc:
				continue
			var j := nz * nc + nx
			if seen[j] == 0 and grid[j] != WorldGen.SOLID:
				seen[j] = 1
				q.append(j)
	return seen


func _reached_near(nav: Dictionary, seen: PackedByteArray, p: Vector3, r: float) -> bool:
	var nc: int = nav["nc"]
	var c := _cell_of(nav, p)
	var k := int(ceil(r / float(nav["cell"])))
	for dz in range(-k, k + 1):
		for dx in range(-k, k + 1):
			var x := c.x + dx
			var z := c.y + dz
			if x >= 0 and z >= 0 and x < nc and z < nc and seen[z * nc + x] == 1:
				return true
	return false


func _run() -> void:
	print("== WorldGen test ==")
	var map_id := MapDB.default_map()
	var cfg := WorldGen.config(map_id)
	if bool(cfg.get("from_defaults", false)):
		print("  NOTE  maps.json has no 'districts' for %s; using WorldGen.DEFAULT_MAP" % map_id)
	var sp: Array = cfg["spawn"]
	var spawn := Vector3(float(sp[0]), 0, float(sp[1]))
	var keep: Array = [{"pos": spawn, "radius": 12.0}]
	for e in MapDB.extracts(map_id):
		keep.append({"pos": MapDB.v3(e["pos"]), "radius": 8.0})
	keep.append({"pos": Vector3(60, 0, 60), "radius": 10.0})

	var world := Node3D.new()
	world.name = "TestWorld"
	add_child(world)
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var t0 := Time.get_ticks_usec()
	var info := WorldGen.build(world, map_id, rng, keep)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("  INFO  build time %.0f ms" % ms)

	# 1. contract keys
	for k in ["buildings", "container_spots", "crate_spots", "spawn_spots", "patrol_points", "landmarks", "roads", "obstacles"]:
		check(info.has(k) and info[k] is Array, "returns key '%s' (%d)" % [k, (info.get(k, []) as Array).size()])

	# 2. buildings
	var blds: Array = info["buildings"]
	check(blds.size() >= 30, "at least 30 buildings (%d)" % blds.size())
	var all_ok := true
	var bkeys := ["node", "name", "center", "size", "rot", "zone", "district", "doors", "roof"]
	var zones_seen := {}
	for b in blds:
		for k in bkeys:
			if not b.has(k):
				all_ok = false
		if (b["doors"] as Array).is_empty() or not (b["roof"] is Node3D) or not (b["node"] as Node).is_in_group("buildings"):
			all_ok = false
		if (b["roof"] as Node3D).get_parent() != b["node"]:
			all_ok = false
		zones_seen[b["zone"]] = true
	check(all_ok, "every building has all keys, >= 1 door, a roof child node and the 'buildings' group")
	check(zones_seen.has("outer") and zones_seen.has("red"), "buildings in both zones")
	check(get_tree().get_nodes_in_group("buildings").size() == blds.size(), "group 'buildings' matches the list")

	# 3. spawn spots
	var ss: Array = info["spawn_spots"]
	var zc := {"outer": 0, "red": 0}
	var near_spawn := 0
	var in_keep := 0
	for s in ss:
		zc[s["zone"]] = int(zc.get(s["zone"], 0)) + 1
		var p: Vector3 = s["pos"]
		if Vector2(p.x - spawn.x, p.z - spawn.z).length() < 40.0:
			near_spawn += 1
		for k in keep:
			if p.distance_to(k["pos"]) < float(k["radius"]):
				in_keep += 1
	check(ss.size() >= 150, "at least 150 spawn spots (%d: outer %d, red %d)" % [ss.size(), zc["outer"], zc["red"]])
	check(int(zc["outer"]) > 20 and int(zc["red"]) > 20, "spawn spots in both zones")
	check(near_spawn == 0, "no spawn spot within 40 m of the player spawn")
	check(in_keep == 0, "no spawn spot inside keep_clear")
	check((info["patrol_points"] as Array).size() >= 30, "patrol points (%d)" % (info["patrol_points"] as Array).size())

	# 4. container spots
	var indoor := 0
	var outdoor := 0
	var kinds := {}
	for c in info["container_spots"]:
		if c["indoor"]:
			indoor += 1
		else:
			outdoor += 1
		kinds[c["kind"]] = true
	check(indoor >= blds.size() * 3, "indoor container spots (%d)" % indoor)
	check(outdoor >= 40, "outdoor container spots (%d)" % outdoor)
	check(kinds.has("locker") and kinds.has("crate") and kinds.has("safe"), "container kinds %s" % [kinds.keys()])
	var crate_red := 0
	for c in info["crate_spots"]:
		if c["zone"] == "red":
			crate_red += 1
	check(crate_red >= 3, "red-zone crate spots (%d)" % crate_red)

	# 5. keep_clear
	var bad := 0
	for o in info["obstacles"]:
		for k in keep:
			if (o["pos"] as Vector3).distance_to(k["pos"]) < float(k["radius"]):
				bad += 1
	for b in blds:
		for k in keep:
			if (b["center"] as Vector3).distance_to(k["pos"]) < float(k["radius"]) + 4.0:
				bad += 1
	check(bad == 0, "keep_clear respected by obstacles and buildings (%d violations)" % bad)

	# 6. node budget
	var nodes := _count(world) - 1
	print("  INFO  nodes created: %d" % nodes)
	check(nodes < NODE_BUDGET, "node count under budget (%d < %d)" % [nodes, NODE_BUDGET])

	# 7. physics checks
	await _frames(3)
	var space := world.get_world_3d().direct_space_state
	var red: Dictionary = (cfg["zones"] as Dictionary)["red"]
	var wall_z := float((red["bounds"]["z"] as Array)[1])
	var gw := float(red.get("gate_width", 10))
	var gates: Array = red["gates"]
	var gx: Array = []
	for g in gates:
		gx.append(float(g[0]))
	gx.sort()
	var gate_ok := true
	for x in gx:
		var hit := _ray(space, Vector3(x, 1.5, wall_z + 8), Vector3(x, 1.5, wall_z - 8))
		if not hit.is_empty():
			gate_ok = false
			print("        gate x=%.0f blocked at %s" % [x, hit["position"]])
	check(gx.size() >= 1 and gate_ok, "raycast through every Red Yard gate centre hits nothing (%d gates)" % gx.size())
	var mid_x: float = (gx[0] + gx[1]) * 0.5 if gx.size() > 1 else gx[0] + gw * 2.0
	var hit_w := _ray(space, Vector3(mid_x, 1.5, wall_z + 3), Vector3(mid_x, 1.5, wall_z - 3))
	check(not hit_w.is_empty() and absf((hit_w["position"] as Vector3).z - wall_z) < 1.5, "raycast through the wall between gates hits the wall")

	# door passability: every building, every door
	var door_bad := 0
	var door_total := 0
	for b in blds:
		var c: Vector3 = b["center"]
		for d in b["doors"]:
			var dp: Vector3 = d
			var inward := Vector3(c.x - dp.x, 0, c.z - dp.z)
			# snap the inward direction to the door's wall normal
			var bt := Basis(Vector3.UP, float(b["rot"]))
			var local := bt.inverse() * (dp - c)
			var sz: Vector3 = b["size"]
			var ln := Vector3.ZERO
			if absf(absf(local.z) - sz.z * 0.5) < 0.05:
				ln = Vector3(0, 0, -signf(local.z))
			else:
				ln = Vector3(-signf(local.x), 0, 0)
			inward = (bt * ln).normalized()
			door_total += 1
			var from := dp - inward * 3.0 + Vector3(0, 1.2, 0)
			var to := dp + inward * 0.8 + Vector3(0, 1.2, 0)
			var hit := _ray(space, from, to)
			# also check the door's full width (robot ~2 m wide)
			var side := inward.cross(Vector3.UP).normalized()
			var hit_l := _ray(space, from + side * 1.0, to + side * 1.0)
			var hit_r := _ray(space, from - side * 1.0, to - side * 1.0)
			if not hit.is_empty() or not hit_l.is_empty() or not hit_r.is_empty():
				door_bad += 1
	check(door_total > 0 and door_bad == 0, "all %d doors passable 2 m wide at y=1.2 (%d blocked)" % [door_total, door_bad])
	# walls really block: a ray through a building corner region hits
	var b0: Dictionary = blds[0]
	var c0: Vector3 = b0["center"]
	var hit_b := _ray(space, c0 + Vector3(0, 30, 0), c0 + Vector3(0, -1, 0))
	check(not hit_b.is_empty() and (hit_b["position"] as Vector3).y < 0.5, "roof has no collision (ray from above reaches the floor)")
	var hit_g := _ray(space, Vector3(spawn.x, 5, spawn.z), Vector3(spawn.x, -5, spawn.z))
	check(not hit_g.is_empty(), "ground collision exists at spawn")

	# 8. determinism
	var world2 := Node3D.new()
	add_child(world2)
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = SEED
	var info2 := WorldGen.build(world2, map_id, rng2, keep)
	var same: bool = (info2["buildings"] as Array).size() == blds.size() and (info2["spawn_spots"] as Array).size() == ss.size()
	if same and not ss.is_empty():
		same = (info2["spawn_spots"][0]["pos"] as Vector3).is_equal_approx(ss[0]["pos"]) and (info2["buildings"][blds.size() - 1]["center"] as Vector3).is_equal_approx(blds[blds.size() - 1]["center"])
	check(same, "deterministic for the same seed")
	world2.queue_free()

	world.queue_free()   # the freeform checks build each map in the same physics space
	await _frames(2)
	await _freeform_checks()

	var lm: Array = []
	for l in info["landmarks"]:
		lm.append(l["name"])
	print("  INFO  landmarks: ", ", ".join(PackedStringArray(lm)))
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
