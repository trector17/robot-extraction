extends Node
## Regression probes for non-interactive freight and exit detail.
const Freight := preload("res://scripts/deploy/rustfield_freight.gd")
const Lanes := preload("res://scripts/deploy/rustfield_loading_lanes.gd")
const Aprons := preload("res://scripts/deploy/rustfield_extraction_aprons.gd")
var checked := 0
var failed := 0


func _check(ok: bool, label: String) -> void:
	checked += 1
	if not ok:
		failed += 1
	print("PASS " if ok else "FAIL ", label)


func _world() -> WorldGen._Gen:
	var g := WorldGen._Gen.new()
	g.half = 80
	g.nc = 80
	g.grid.resize(6400)
	g.rng = RandomNumberGenerator.new()
	g.rng.seed = 20417
	g.map_id = "rustfield"
	return g


func _sound(mesh: ArrayMesh) -> bool:
	if mesh == null or mesh.get_surface_count() != 1:
		return false
	var a := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var colors: PackedColorArray = a[Mesh.ARRAY_COLOR]
	for i in range(0, vertices.size(), 3):
		var v := vertices[i]
		var n := (vertices[i + 2] - v).cross(vertices[i + 1] - v)
		if not n.is_finite() or n.is_zero_approx() or n.dot(normals[i]) <= 0.0:
			print("Invalid face at ", v, " normal ", n, " expected ", normals[i])
			return false
	for col in colors:
		if col.v > 0.84 or col.a < 1.0:
			return false
	return true


# Check whole edges, not just the positions of the outside corners.
func _clear_ring(mesh: ArrayMesh, center: Vector3, r: float) -> bool:
	var v := mesh.get_faces()
	for i in range(0, v.size(), 3):
		for j in 3:
			var a := v[i + j] - center
			var b := v[i + (j + 1) % 3] - center
			a.y = 0
			b.y = 0
			if Geometry3D.get_closest_point_to_segment(Vector3.ZERO, a, b).length() < r:
				print("Inside ring ", a, " to ", b)
				return false
	return true


func _lanes() -> void:
	var r := MapDB.extract_radius()
	var count := 0
	for site in MapDB.extracts("rustfield"):
		var id := String(site.id)
		if id == "toll_gantry":
			continue
		count += 1
		var at := MapDB.v3(site.pos)
		var t := Transform3D(Basis(Vector3.UP, count * 0.736), at)
		var art := WorldGen._Geo.new()
		Lanes.decorate(art, t, id, r)
		var districts := []
		for d in MapDB.get_map("rustfield").districts:
			districts.append({"name": d.name, "center": MapDB.v3(d.center)})
		Lanes.dispatch(art, at, id, r, districts)
		Lanes.approach(art, t, r, id, 17.1, false)
		Lanes.approach(art, t.rotated_local(Vector3.UP, 1.7), r, id, 15.1, true)
		var mesh := art.to_mesh(StandardMaterial3D.new())
		_check(_sound(mesh), id + " has finite, matte, opaque geometry")
		_check(_clear_ring(mesh, at, r), id + " keeps the active circle clear")
		var bounds := mesh.get_aabb()
		_check(bounds.end.y < 0.10 and bounds.position.y >= -0.1, id + " stays below the pad")
		var n := mesh.surface_get_array_len(0) / 3
		_check(n > 600 and n < 4100, id + " detail triangles with two roads " + str(n))
	_check(count == 9, "Four service aprons, both crate routes and all lifts surveyed")
	var none := WorldGen._Geo.new()
	Lanes.approach(none, Transform3D.IDENTITY, r, "port_beacon", 4.1, false)
	_check(none.to_mesh(StandardMaterial3D.new()) == null, "No marks on a short stub")
	var g := _world()
	var p := Vector3(20, 0, 20)
	var road := {"from": p, "to": p + Vector3.LEFT * 16.0}
	g.info.roads = [road]
	_check(Aprons.approach(p, g.info.roads).is_equal_approx(Vector3.LEFT), "Reversed road still points toward the yard")
	var state := g.rng.state
	Aprons.build(g, [{"id": "town_beacon", "pos": [20, 20]}], r)
	var chunk := g.chunk(p)
	var box: AABB = chunk.geo.to_mesh(StandardMaterial3D.new()).get_aabb()
	_check(box.position.x < 6.0 and box.end.x < 27.1, "Tire wear follows the generated road")
	_check(g.rng.state == state and chunk.body.get_shape_owners().is_empty(), "Aprons add no collision or random draws")
	chunk.body.free()


# Each road mesh has its own top. Horizontal markings should stay
# within two centimetres of that surface, including the lowest tier.
func _grade() -> void:
	for top: float in [0.045, 0.065]:
		var g := WorldGen._Geo.new()
		Lanes.approach(g, Transform3D.IDENTITY, 4.0, "town_beacon", 16.0, false, top)
		var flat := 0
		var flush := true
		for i in range(0, g.v.size(), 3):
			if g.n[i] != Vector3.UP:
				continue
			flat += 1
			var gap := g.v[i].y - top
			flush = flush and gap > 0.001 and gap < 0.02
		_check(flush and flat > 300, "Tire marks sit on the %.3f m road" % top)
	var path := WorldGen._Geo.new()
	Lanes.dispatch(path, Vector3.ZERO, "town_beacon", 4, [{"name": "Rust Town", "center": Vector3.RIGHT * 65}])
	var bounds := path.to_mesh(StandardMaterial3D.new()).get_aabb()
	_check(bounds.position.x > 4 and bounds.end.x > 12 and bounds.end.y < 0.02,
		"The yard tracks turn toward the actual district and stay on unpaved ground")


func _furnaces() -> void:
	for vault: bool in [false, true]:
		var art := WorldGen._Geo.new()
		Freight.cleanout(art, Vector3.ZERO, vault)
		var mesh := art.to_mesh(StandardMaterial3D.new())
		_check(_sound(mesh) and mesh.surface_get_array_len(0) < 3650, "Four cleanout doors stay within budget")
		var handles := 0
		var vents := 0
		var enclosed := true
		for v in mesh.get_faces():
			# Runoff reaches the ground past the plinth. Only that flat stain
			# may cross the eight metre square.
			var radius := maxf(absf(v.x), absf(v.z))
			enclosed = enclosed and (radius < 4.0 or (is_equal_approx(v.y, 0.019) and radius < 5.0))
			if v.y > 1.75 and v.y < 2.05 and maxf(absf(v.x), absf(v.z)) > 3.91:
				handles |= (1 if v.x > 0 else 2) if absf(v.x) > absf(v.z) else (4 if v.z > 0 else 8)
			if v.y > 3.21 and v.y < 4.13 and maxf(absf(v.x), absf(v.z)) > 3.85:
				vents |= (1 if v.x > 0 else 2) if absf(v.x) > absf(v.z) else (4 if v.z > 0 else 8)
		_check(vents == 15 and enclosed, "The four vents clear freight and stay inside the base reservation")
		_check(handles == 15 and mesh.get_aabb().end.y < 4.6, "Each keeper has a pull below the plinth cap")
	var g := _world()
	var points := PackedVector3Array([Vector3(4, 0, 6), Vector3(18, 0, 4.2)])
	_check(not Freight.connect_stacks(g, PackedVector3Array()), "No orphan trench")
	_check(not Freight.connect_stacks(g, PackedVector3Array([points[0], Vector3(16, 0, 14)])), "Skip misaligned stacks")
	_check(not Freight.connect_stacks(g, PackedVector3Array([points[0], Vector3(40, 0, 5)])), "Skip long unprotected runs")
	g.mark_rect(11, 5, 0.4, 0.4, WorldGen.SOLID)
	_check(not Freight.connect_stacks(g, points), "No trench through marked obstacles")
	g.grid.fill(WorldGen.FREE)
	var heights := PackedFloat32Array()
	heights.resize(256)
	var holes := PackedByteArray()
	holes.resize(225)
	g.info.relief = {"n": 16, "origin": 0.0, "h": heights, "holes": holes}
	heights.fill(0.25)
	_check(not Freight.connect_stacks(g, points), "No duct on a raised slope")
	heights.fill(0)
	holes.fill(1)
	_check(not Freight.connect_stacks(g, points), "No duct across a canyon")
	g.info.erase("relief")
	for p in points:
		g.mark_rect(p.x, p.z, 4, 4, WorldGen.SOLID)
	var state := g.rng.state
	_check(Freight.connect_stacks(g, points), "A pair of nearby furnace doors share a service trench")
	var chunk := g.chunk(points[0])
	var mesh: ArrayMesh = chunk.geo.to_mesh(StandardMaterial3D.new())
	_check(_sound(mesh) and mesh.get_aabb().end.y < 0.09, "Grates are flush and opaque")
	_check(g.rng.state == state and chunk.body.get_shape_owners().is_empty(), "Duct is visual only")
	chunk.body.free()


func _port() -> void:
	var g := _world()
	var state := g.rng.state
	var t := Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(8, 1.3, 12))
	_check(not Freight.port(g, t, 6.1), "No loading marks without a crane")
	g.landmark("Container Port Gantry 2", Vector3(23, 0, 10))
	_check(not Freight.port(g, t, 12.2), "Long containers stay unchanged")
	_check(Freight.port(g, t, 6.1), "Short freight under either gantry gets a fork path")
	var chunk := g.chunk(t.origin)
	var mesh: ArrayMesh = chunk.geo.to_mesh(StandardMaterial3D.new())
	_check(_sound(mesh) and mesh.surface_get_array_len(0) < 1850, "Grounded freight detail stays within budget")
	_check(mesh.get_aabb().end.x < 8 and mesh.get_aabb().end.y < 0.25, "Wear faces the outer aisle of a rotated container")
	_check(g.rng.state == state and chunk.body.get_shape_owners().is_empty(), "Freight does not change placement or blockers")
	chunk.body.free()


func _ready() -> void:
	_lanes()
	_grade()
	_furnaces()
	_port()
	print("== %d checks, %d failed ==" % [checked, failed])
	get_tree().quit(1 if failed else 0)
