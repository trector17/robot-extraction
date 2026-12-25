extends Node
## The hill dressers see only an isolated slope and the reserved service
## areas below. This test never spawns a raid or consumes the layout RNG.
const Ridges := preload("res://scripts/deploy/rustfield_ridges.gd")
const Spoil := preload("res://scripts/deploy/rustfield_spoil.gd")
const CENTRE := Vector3(0, 16, 0)
var failures := 0


func _check(pass_test: bool, message: String) -> void:
	if not pass_test:
		failures += 1
	print("  PASS  " if pass_test else "FAIL ", message)


func _slope() -> WorldGen._Gen:
	var g := WorldGen._Gen.new()
	g.map_id = "rustfield"
	g.cfg = WorldGen.config(g.map_id)
	g.half = 64
	g.nc = int(2 * g.half / WorldGen.CELL)
	g.grid.resize(g.nc * g.nc)
	g.grid.fill(WorldGen.SLOPE)
	g.rng = RandomNumberGenerator.new()
	g.rng.seed = 20417
	g.drng.seed = 9137
	g.info["bridges"] = [{"pos": Vector3(1, 0, -42)}, {"pos": Vector3(220, 0, 22)}]
	for d in g.cfg["districts"]:
		g.districts.append(g._norm_district(d))
	var n := int(2 * g.half / TerrainRelief.STEP) + 1
	var h := PackedFloat32Array()
	for z in n:
		for x in n:
			var distance := Vector2(x, z) * TerrainRelief.STEP - Vector2.ONE * g.half
			h.append(maxf(0.0, 16.0 - 0.011 * distance.length_squared()))
	var holes := PackedByteArray()
	holes.resize((n - 1) * (n - 1))
	g.info["relief"] = {"h": h, "holes": holes, "origin": -g.half, "n": n}
	return g


func _release(g) -> void:
	for ch in g.chunks.values():
		ch["body"].free()


func _eye_line() -> void:
	var g := _slope()
	Spoil.mast(g, CENTRE)
	var clear := true
	var vertices := 0
	for ch in g.chunks.values():
		for v in ch["geo"].v:
			var d: Vector3 = v - CENTRE
			# A 1.68 m eye, 0.2 m off the centre post, looking down the
			# valley. Keep the entire upper 21-degree cone open.
			var reach := Vector2(d.x, d.z).length() + 0.2
			clear = clear and d.y > 1.68 + tan(deg_to_rad(21.0)) * reach
			vertices += 1
	_check(clear and vertices > 0, "no mast stay or shelf across the summit sightline")
	_release(g)


func _footing() -> void:
	var g := _slope()
	var input := {"center": Vector3.ZERO, "name": "Signal Hill", "yaw": 0.78, "rocks": [], "radius": 44.0}
	TerrainRelief._seat_hill(g, input)
	var count := 0
	var unchanged := true
	var service := false
	for ch in g.chunks.values():
		var geo: WorldGen._Geo = ch["geo"]
		service = service or not geo.use("rubber").v.is_empty()
		var body: StaticBody3D = ch["body"]
		for owner in body.get_shape_owners():
			var centre := body.shape_owner_get_transform(owner).origin
			unchanged = unchanged and centre.is_equal_approx(CENTRE + Vector3.UP * 0.3)
			for i in body.shape_owner_get_shape_count(owner):
				var shape := body.shape_owner_get_shape(owner, i) as BoxShape3D
				unchanged = unchanged and shape != null and shape.size.is_equal_approx(Vector3(2.6, 1.0, 2.6))
				count += 1
	_check(unchanged and count == 1, "the original 2.6 m mast pad is the only collider")
	_check(service, "Signal Hill gets a cable sleeve at the final terrain height")
	_release(g)


func _routes() -> void:
	var total := 0
	var g := _slope()
	var titles: Array = g.cfg["terrain"]["hills"]["names"]
	_check(Ridges._towards(g, CENTRE, "Antenna Rise").dot(Vector3.FORWARD) > 0.98, "trail aims at the nearer bridge")
	_release(g)
	for title in titles:
		g = _slope()
		var grid := g.grid.duplicate()
		var old := g.info.duplicate(true)
		var states := [g.rng.state, g.drng.state, g.fam]
		Ridges.dress(g, CENTRE, title, 44.0)
		var low := true
		var faces := 0
		var pure := g.info == old and g.grid == grid and states == [g.rng.state, g.drng.state, g.fam]
		for ch in g.chunks.values():
			pure = pure and ch["body"].get_shape_owners().is_empty()
			var geo: WorldGen._Geo = ch["geo"]
			var buffers := [geo.v]
			for group in geo._store.values():
				buffers.append(group[0])
			for buffer in buffers:
				faces += buffer.size() / 3
				for v in buffer:
					var outside := Vector2(v.x, v.z).length() > 3.0
					var above: float = v.y - g.ground_y(v)
					if above > (0.52 if outside else 1.12) or above < -0.62:
						low = false
		_check(pure and low and faces > 0, "%s stays low and visual only (%d triangles)" % [title, faces])
		total += faces
		_release(g)
	_check(total < 6500, "%d triangles for all seven approaches" % total)


func _clearances() -> void:
	var g := _slope()
	g.mark_rect(16, 0, 6, 16, WorldGen.RESERVED)
	Ridges._trail(g, CENTRE, Vector3.RIGHT, 48.0, true)
	var seen := false
	var clear := true
	for ch in g.chunks.values():
		for p in ch["geo"].v:
			seen = true
			clear = clear and p.x < 10.0
	_check(seen and clear, "the switchback stops short of a reserved area")
	_release(g)
	g = _slope()
	g.info["relief"]["holes"].fill(1)
	Ridges.dress(g, CENTRE, "Signal Hill", 48.0)
	_check(g.chunks.is_empty(), "no apron above a cut")
	g.info["relief"]["holes"].fill(0)
	g.map_id = "smelter_row"
	Ridges.dress(g, CENTRE, "Tin Hill", 48.0)
	_check(g.chunks.is_empty(), "other maps unchanged")
	_release(g)


func _ready() -> void:
	_pressed_sections()
	_eye_line()
	_footing()
	_routes()
	_clearances()
	print("Rustfield ridges, %d failed" % failures)
	get_tree().quit(1 if failures else 0)


func _pressed_sections() -> void:
	var g := _slope()
	var before := [g.rng.state, g.drng.state, g.fam]
	var grid := g.grid.duplicate()
	Spoil._ore_seams(g, CENTRE, 40.0)
	var indices := 0
	var secured := true
	for ch in g.chunks.values():
		var m: ArrayMesh = ch.geo.to_mesh(SurfaceMats.world_vc())
		var points := m.get_faces()
		indices += points.size()
		for v in points:
			var gap: float = v.y - g.ground_y(v)
			if not v.is_finite() or gap < -0.144 or gap > 0.46 or v.y < 0.18:
				secured = false
		if not ch.body.get_shape_owners().is_empty():
			secured = false
	_check(secured and indices > 700 and indices <= 7080, "Exposed seams seated on the hill, %d visual triangles" % (indices / 3))
	_check(g.grid == grid and before == [g.rng.state, g.drng.state, g.fam], "Seams preserve occupancy, finish and placement streams")
	_release(g)
	g = _slope()
	g.info.relief.holes.fill(1)
	Spoil._ore_seams(g, CENTRE, 40.0)
	_check(g.chunks.is_empty(), "No buried courses over a cut")
	g.info.relief.holes.fill(0)
	g.keep = [{"pos": Vector3.ZERO, "radius": 42.0}]
	Spoil._ore_seams(g, CENTRE, 40.0)
	_check(g.chunks.is_empty(), "No courses in a reserved bay")
	_release(g)
