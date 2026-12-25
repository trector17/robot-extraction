extends Node
## Run with godot --headless --path . res://tests/rustfield_terrain_test.tscn
## Inspect the actual chunk colliders and rendered triangles, including the
## canyon floor. A check against the original, pre-cut hills would miss both
## the floating rock regression and a slab with an invisible underside.

const Spoil := preload("res://scripts/deploy/rustfield_spoil.gd")
const Crossings := preload("res://scripts/deploy/rustfield_crossings.gd")

var failures := 0


func _check(ok: bool, message: String) -> void:
	if ok:
		print("  PASS  ", message)
	else:
		failures += 1
		printerr("  FAIL  ", message)


func _rocks(world: Node3D, info: Dictionary) -> void:
	var registered := {}
	for obstacle in info["obstacles"]:
		var p: Vector3 = obstacle["pos"]
		registered[Vector2(p.x, p.z)] = obstacle["radius"]
	var count := 0
	var low := 0
	var errors := 0
	for node in world.find_children("Static_*", "StaticBody3D", true, false):
		var body := node as StaticBody3D
		for owner in body.get_shape_owners():
			var p := (body.global_transform * body.shape_owner_get_transform(owner)).origin
			var radius: float = registered.get(Vector2(p.x, p.z), -1.0)
			if radius < 0.79 or radius > 2.09:
				continue
			for i in body.shape_owner_get_shape_count(owner):
				var box := body.shape_owner_get_shape(owner, i) as BoxShape3D
				if not box or box.size.distance_to(Vector3(1.5, 1.0, 1.2) * (radius / 0.8)) > 0.004:
					continue
				count += 1
				# The land under it: a ridge drawn later may lap a rock's foot.
				var floor_y := TerrainRelief.base_height(info["relief"], p)
				if floor_y < -1.5:
					low += 1
				if absf(p.y - box.size.y * 0.25 - floor_y) > 0.005 or TerrainRelief.is_hole(info, p):
					errors += 1
	_check(count >= 45 and low > 0, "%d registered rocks include %d on cut terrain" % [count, low])
	_check(errors == 0, "%d rocks miss the final terrain" % errors)
	_check(not info["relief"].has("pending_dress") and not info["relief"].has("vault_cut"), "released temporary hill and bridge data")


func _closed_at(props: Array, point: Vector3, thickness: float, up := Vector3.UP) -> bool:
	var top := false
	var bottom := false
	for item in props:
		var prop := item as MeshInstance3D
		if not prop.mesh or not prop.is_visible_in_tree():
			continue
		var bounds: AABB = prop.global_transform * prop.get_aabb()
		if not bounds.has_point(point - up * thickness * 0.5):
			continue
		var faces: PackedVector3Array = prop.global_transform * prop.mesh.get_faces()
		for i in range(0, faces.size(), 3):
			var a := faces[i]
			var offset := (a - point).dot(up)
			if absf(offset) > 0.005 and absf(offset + thickness) > 0.005:
				continue
			var b := faces[i + 1]
			var c := faces[i + 2]
			var hit: Variant = Geometry3D.ray_intersects_triangle(point - up * 2.0, up, a, b, c)
			if hit == null:
				continue
			var normal := (c - a).cross(b - a).normalized()
			var distance := ((hit as Vector3) - point).dot(up)
			top = top or (normal.dot(up) > 0.99 and absf(distance) < 0.005)
			bottom = bottom or (normal.dot(up) < -0.99 and absf(distance + thickness) < 0.005)
			if top and bottom:
				return true
	return false


## A river bank offset from a curved centreline used to run across both
## wheel paths, even though the movement barrier stopped at the rail.
func _bank_cut() -> void:
	var tangent := Vector3(1.0, 0, 0.36).normalized()
	var bridges := [{"pos": Vector3.ZERO, "tangent": tangent}]
	var mid := Vector3(0, 0, 9.7)
	var parts := Crossings._dry_spans(mid, Vector3.RIGHT, 36.0, bridges, 18.0, 11.0)
	var fitted := parts.size() == 2
	for part in parts:
		var a := (mid + Vector3.RIGHT * float(part.x)).dot(tangent)
		var b := (mid + Vector3.RIGHT * float(part.y)).dot(tangent)
		fitted = fitted and a < b and (a > 5.5 or b < -5.5)
	_check(fitted, "shaped bank clears the full width of an oblique bridge")
	var inside := Crossings._dry_spans(mid, Vector3.RIGHT, 1.5, bridges, 18.0, 11.0)
	_check(inside.is_empty(), "no bank fragments across the centre of the deck")


## Compare the same non-stair ramp in both map modes. Only the hidden
## underside triangles may differ. Its deck and solid stay identical.
func _ramp_contract() -> void:
	var samples := []
	for id in ["rustfield", "smelter_row"]:
		var g := WorldGen._Gen.new()
		g.map_id = id
		var start := Vector3(5, 0, 10)
		var finish := Vector3(20, 4, 10)
		LevelFeatures._ramp(g, start, finish, 4.0, Color.GRAY, false)
		var ch := g.chunk(start)
		var body: StaticBody3D = ch["body"]
		var owner: int = body.get_shape_owners()[0]
		var box := body.shape_owner_get_shape(owner, 0) as BoxShape3D
		samples.append([g.info["decks"], box.size, body.shape_owner_get_transform(owner)])
		var mesh: WorldGen._Geo = ch["geo"]
		var vertices := mesh.use("concrete").v
		_check(vertices.size() == (36 if id == "rustfield" else 30), "%s ramp has expected faces" % id)
		for chunk in g.chunks.values():
			chunk["body"].free()
	_check(samples[0] == samples[1], "same ramp deck and collider on either map")


func _junction_clearance() -> void:
	var a := Vector3(-23, 0, 0)
	var b := Vector3(23, 0, 0)
	var roads := [
		{"from": a, "to": b, "width": 10.0},
		{"from": b, "to": Vector3(37, 0, 3), "width": 10.0},
		{"from": Vector3(-12, 0, -20), "to": Vector3(12, 0, 20), "width": 8.0}]
	var near := Spoil._junctions(roads, a, b, 10.0)
	_check(near.size() == 1, "the continuing bend is not a junction")
	_check(Spoil._in_junction(near, Vector3(3, 0, 5), Vector3.BACK), "no windrow across the diagonal lane")
	_check(not Spoil._in_junction(near, Vector3(14, 0, 5), Vector3.BACK), "the verge resumes beyond the turn")


func _turnaround() -> void:
	var g := WorldGen._Gen.new()
	g.map_id = "rustfield"
	g.half = 70.0
	g.nc = int(g.half * 2 / WorldGen.CELL)
	g.grid.resize(g.nc * g.nc)
	g.grid.fill(WorldGen.FREE)
	g.keep = [{"pos": Vector3.ZERO, "radius": 18.0}]
	g.rng = RandomNumberGenerator.new()
	g.rng.seed = 20417
	var state := g.rng.state
	var next := g.drng.state
	var grid := g.grid.duplicate()
	Spoil._turnaround(g)
	var faces := 0
	var check := true
	for chunk in g.chunks.values():
		var body := chunk["body"] as StaticBody3D
		check = check and body.get_shape_owners().is_empty()
		for family in ["dirt", "rock"]:
			var geo := (chunk["geo"] as WorldGen._Geo).use(family)
			for i in geo.v.size():
				var p := geo.v[i]
				check = check and absf(p.y) < 0.15 and p.length() > 18.0
				if family == "dirt":
					check = check and geo.n[i].y > 0.7
				faces += 1
		body.free()
	_check(check and faces > 400, "Tire marks face up and stay low outside the clear launch area")
	_check(grid == g.grid and state == g.rng.state and next == g.drng.state,
			"Launch tracks leave reservations and both random streams intact")
	g.chunks.clear()
	# The actual drop zone is on gentle relief, including soil that
	# looks flat but sits well above or below the old reference plane.
	g.grid.fill(WorldGen.SLOPE)
	var n := ceili(2.0 * g.half / TerrainRelief.STEP) + 1
	var h := PackedFloat32Array()
	for z in n:
		for x in n:
			h.append(0.85 + 0.043 * (TerrainRelief.STEP * x - g.half))
	var holes := PackedByteArray()
	holes.resize((n - 1) * (n - 1))
	g.info["relief"] = {"h": h, "holes": holes, "origin": -g.half, "n": n}
	Spoil._turnaround(g)
	var on_grade := not g.chunks.is_empty()
	for chunk in g.chunks.values():
		for family in ["dirt", "rock"]:
			var geo := (chunk["geo"] as WorldGen._Geo).use(family)
			for vertex in geo.v:
				on_grade = on_grade and absf(vertex.y - g.ground_y(vertex)) < 0.15
		chunk["body"].free()
	_check(on_grade, "Both tread strips and loose chips follow gentle relief")
	g.chunks.clear()
	g.grid.fill(WorldGen.ROAD)
	Spoil._turnaround(g)
	_check(g.chunks.is_empty(), "An intersecting road takes priority over dirt tracks")
	for chunk in g.chunks.values():
		chunk["body"].free()


func _shale_underside() -> void:
	var g := WorldGen._Gen.new()
	var center := Vector3(5, 3, 5)
	var pose := Transform3D(Basis.IDENTITY, center)
	Spoil.shale(g, pose, Vector3(4.0, 2.0, 3.0), Color.GRAY, 0.74)
	var mesh := g.geo(center)
	var seen := false
	for i in range(0, mesh.v.size(), 3):
		var hit: Variant = Geometry3D.ray_intersects_triangle(center - Vector3.UP * 4, Vector3.UP,
			mesh.v[i], mesh.v[i + 1], mesh.v[i + 2])
		if hit != null and (hit as Vector3).y < center.y and mesh.n[i].y < -0.9:
			seen = true
	_check(seen, "a fractured ledge has an outward face visible from below")
	var start := mesh.v.size()
	Spoil.grit(g, pose, Vector3.ONE, Color.GRAY)
	var closed := mesh.v.size() - start == 18
	for i in range(start, mesh.v.size(), 3):
		closed = closed and mesh.n[i].dot(mesh.v[i] - center) > 0.0
	_check(closed, "small gravel uses six outward faces")
	for chunk in g.chunks.values():
		chunk["body"].free()


## The audited bends use a pressed-earth service road and a wider asphalt
## crossing. Recreate only the segments near the cut so this fixture doesn't
## depend on the weather, roster or the ordering of unrelated random rolls.
func _vault_clearance() -> void:
	var g := WorldGen._Gen.new()
	g.map_id = "rustfield"
	g.cfg = WorldGen.config(g.map_id)
	g.half = g.cfg["half_size"]
	g.nc = int(g.half * 2 / WorldGen.CELL)
	g.grid.resize(g.nc * g.nc)
	g.rng = RandomNumberGenerator.new()
	g.rng.seed = 20417
	g._reserve()
	for district in g.cfg["districts"]:
		g.districts.append(g._norm_district(district))
	var roads := [
		[Vector3(128.14, 0, -360.04), Vector3(142.48, 0, -357.48), Vector3(156.85, 0, -354.00), Vector3(171.22, 0, -349.77)],
		[Vector3(173.26, 0, -337.17), Vector3(158.74, 0, -330.83), Vector3(144.23, 0, -324.75), Vector3(129.73, 0, -319.36), Vector3(115.24, 0, -315.10)]]
	for i in roads.size():
		var pts: Array = roads[i]
		for k in pts.size() - 1:
			g._add_road(pts[k], pts[k + 1], 7.0 if i == 0 else 10.0, "dirt" if i == 0 else "asphalt")
	var n := int(2.0 * g.half / TerrainRelief.STEP) + 1
	var h := PackedFloat32Array()
	h.resize(n * n)
	var holes := PackedByteArray()
	holes.resize((n - 1) * (n - 1))
	g.info["relief"] = {"n": n, "step": TerrainRelief.STEP, "origin": -g.half, "h": h, "holes": holes}
	var dist := TerrainRelief._dev_distance(g, n, g.half, ["scrapheap"])
	for canyon in g.cfg["terrain"]["relief"]["canyons"]:
		if canyon["name"] == "Vault Cut":
			TerrainRelief._canyon(g, canyon, dist, n, g.half, 8.0)
	TerrainRelief._mark_grid(g, n, g.half)
	var rng_state := g.rng.state
	var grid := g.grid.duplicate()
	var north := Vector3(148, 0, -364)
	var south := Vector3(144, 0, -336)
	_check(g.ground_y(north) > -3.0 and g.ground_y(south) > -3.0, "fixture recreates both steep road-mask peaks")
	var rel: Dictionary = g.info["relief"]
	# Simulate a structural pad flattening a candidate after carving.
	var sample_index := TerrainRelief._sample_i(n, g.half, north)
	var prior := h[sample_index]
	h[sample_index] = 0.0
	var pad_sample := {sample_index: rel["vault_cut"]["grades"][sample_index]}
	TerrainRelief.VaultCut.finish(g, {"grades": pad_sample, "faces": []})
	_check(is_zero_approx(h[sample_index]), "a later pad takes priority over the cut")
	h[sample_index] = prior
	TerrainRelief.VaultCut.finish(g, rel["vault_cut"])
	_check(g.ground_y(north) < -11.5 and g.ground_y(south) < -11.5, "both peaks cut to the channel floor")
	_check(is_zero_approx(g.ground_y(Vector3(140, 0, -300))), "reserved crate stays at its original height")
	_check(g.grid == grid and g.rng.state == rng_state, "terrain finish preserves placement reservations and layout RNG")
	_check(g.info["decks"].size() == 2, "both Vault crossings built")
	for deck in g.info["decks"]:
		var previous := INF
		var steepest := 0.0
		var clear := INF
		var end := ceili(deck["half"].y + 4.0)
		for j in range(-end, end + 1):
			var sample: Vector3 = deck["xf"] * Vector3(0, 0, j)
			var floor_y := g.ground_y(sample)
			if is_finite(previous):
				steepest = maxf(steepest, absf(floor_y - previous))
			previous = floor_y
			clear = minf(clear, -1.8 - floor_y)  # bottom of the girders
		_check(clear > 6.0 and steepest < 0.74, "underpass clearance %.2f m, highest grade %.2f m/m" % [clear, steepest])
		for side in [-1.0, 1.0]:
			var tip: Vector3 = deck["xf"] * Vector3(deck["half"].x * side, 0, 0)
			_check(absf(g.ground_y(tip)) < 0.34, "upper landing still joins the road at %s" % tip)
	for chunk in g.chunks.values():
		chunk["body"].free()


func _run() -> void:
	_vault_clearance()
	_bank_cut()
	_ramp_contract()
	_junction_clearance()
	_turnaround()
	_shale_underside()
	var world := Node3D.new()
	add_child(world)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20417
	var info := WorldGen.build(world, "rustfield", rng, [])
	_rocks(world, info)
	var props := world.find_children("Props_*", "MeshInstance3D", true, false)
	var spans := 0
	var ramps := 0
	for deck in info["decks"]:
		if deck["kind"] == "ramp" and deck["y1"] > 6.9 and deck["half"].y >= 5.0:
			ramps += 1
			var slope: float = (deck["y1"] - deck["y0"]) / (deck["half"].x * 2.0)
			var up: Vector3 = deck["xf"].basis * Vector3(-slope, 1.0, 0).normalized()
			var mid: Vector3 = deck["xf"] * Vector3(0.0, (deck["y0"] + deck["y1"]) * 0.5, 0.8)
			_check(_closed_at(props, mid, 0.5, up), "Pike approach has its underside at %s" % mid)
		if deck["kind"] not in ["road_deck", "overpass"]:
			continue
		spans += 1
		var depth := 1.0 if deck["kind"] == "overpass" else 0.9
		for ratio in [-0.39, 0.33]:
			var p: Vector3 = deck["xf"] * Vector3(deck["half"].x * ratio, deck["y0"], deck["half"].y * 0.18)
			_check(_closed_at(props, p, depth), "%s has two outward faces at %s" % [deck["kind"], p])
	_check(spans >= 2 and ramps == 2, "tested both raised and canyon decks and both Pike ramps")
	var crossings := 0
	for bridge in info["bridges"]:
		var clear := true
		for f in [-0.40, -0.22, 0.0, 0.22, 0.40]:
			var p: Vector3 = bridge["pos"] + bridge["dir"] * bridge["length"] * f
			clear = clear and TerrainFeatures.is_walkable(info, p)
		if clear:
			crossings += 1
	_check(crossings > 0 and crossings == info["bridges"].size(), "%d clear river crossings" % crossings)
	world.free()
	print("Rustfield terrain test, %d failed" % failures)
	get_tree().quit(1 if failures else 0)


func _ready() -> void:
	_run.call_deferred()
