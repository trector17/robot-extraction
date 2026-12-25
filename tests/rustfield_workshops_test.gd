extends Node
## Run isolated industrial blocks through the same layout with and without
## Rustfield's shell detailing. No raid, model import or save is required.
const Works := preload("res://scripts/deploy/rustfield_workshops.gd")
const Fittings := preload("res://scripts/deploy/rustfield_fittings.gd")
const Sites := preload("res://scripts/deploy/rustfield_sites.gd")
var failures := 0


func _check(ok: bool, label: String) -> void:
	if ok:
		print("  PASS ", label)
	else:
		failures += 1
		printerr("  FAIL ", label)


func _city(id: String) -> Dictionary:
	var g := WorldGen._Gen.new()
	g.root = Node3D.new()
	add_child(g.root)
	g.map_id = id
	g.half = 240
	g.nc = 240
	g.grid.resize(g.nc * g.nc)
	g.rng = RandomNumberGenerator.new()
	g.rng.seed = 20417
	g.drng.seed = 9137
	var districts := ["Rust Town", "Pike Street", "Vault Works", "Redline Row", "Old Foundry"]
	for i in districts.size():
		for j in 3:
			var p := Vector3(i * 43 - 90, 0, j * 38 + 27)
			g._build_building(g._spec(["shed", "shop", "house"][j]), p, i * PI * 0.5, "outer", districts[i])
		g._car(Vector3(i * 40 - 80, 0, 6), i * PI * 0.5, false)
	g._add_road(Vector3(-168, 0, -48), Vector3(183, 0, -48), 8, "street")
	g._town_props({"name": "Rust Town", "zone": "outer", "rect": Rect2(-150, -57, 84, 64),
		"xs": [], "zs": [-48]}, false)
	g._cover_piece("barrels", Vector3(14, 0, 15), "outer")
	g._factory_props({"name": "Old Foundry", "zone": "outer", "rect": Rect2(-175, -197, 116, 124)}, true)
	g._container_props({"name": "Container Port", "zone": "outer", "rect": Rect2(30, -184, 124, 112)}, true)
	g._container_props({"name": "Container Port", "zone": "outer", "rect": Rect2(30, -184, 124, 112)}, false)
	g._factory_props({"name": "Vault Works", "zone": "red", "rect": Rect2(-8, 121, 115, 108)}, true)
	g._finish()
	var doors := []
	var collision := []
	var parked := 0
	var sizes := []
	for b in g.info.buildings:
		doors.append(b.doors)
		sizes.append(b.node.get_node("Shell").mesh.get_faces().size())
	for node in g.root.find_children("*", "StaticBody3D", true, false):
		var body := node as StaticBody3D
		for owner in body.get_shape_owners():
			var shape := body.shape_owner_get_shape(owner, 0)
			var pose := body.global_transform * body.shape_owner_get_transform(owner)
			if absf(pose.origin.z - 6.0) < 0.4 and absf(fposmod(pose.origin.x + 80.0, 40.0) - 20.0) > 19.5:
				parked += 1   # the pickup here, a car elsewhere: checked below
				continue
			collision.append([pose, shape.get_debug_mesh().get_aabb()])
	var ends := 0
	var hinges := 0
	var mesh: Mesh
	var shared := true
	for node in g.root.find_children("Cargo*", "MultiMeshInstance3D", false, false):
		var cargo := node as MultiMeshInstance3D
		if String(cargo.name).begins_with("CargoEnds"):
			ends += cargo.multimesh.instance_count
			if mesh == null:
				mesh = cargo.multimesh.mesh
			shared = shared and cargo.multimesh.mesh == mesh and cargo.visibility_range_end <= 85.0
		else:
			hinges += cargo.multimesh.instance_count
	var modelled := g.root.get_node_or_null("ShippingContainers") != null
	g.root.free()
	return {"modelled": modelled, "rng": [g.rng.state, g.drng.state], "data": [g.grid, g.info.obstacles, g.info.container_spots,
		g.info.landmarks, doors, collision], "sizes": sizes, "ends": ends, "hinges": hinges, "shared": shared, "parked": parked}


func _doorways() -> void:
	var g := WorldGen._Gen.new()
	var blocked := 0
	for district in ["Rust Town", "Pike Street", "Vault Works", "Redline Row", "Old Foundry"]:
		for x in [-2.16, 0.0, 2.42]:
			var gaps := [[x, 6.5, 0.0, 5.2]]
			var geo := WorldGen._Geo.new()
			Works.wall(geo, Transform3D.IDENTITY, 22, 7, gaps,
				[[19.2, 20.6], [11 + x - 3.95, 11 + x + 3.95]], g._free_runs(22, gaps, 0.31),
				"shed", "front", district, 5, Color.GRAY)
			var points := geo.to_mesh(SurfaceMats.world_vc()).get_faces()
			var opening := AABB(Vector3(11 + x - 3.25, 0.099, 0), Vector3(6.5, 5.1, 2.5))
			for i in range(0, points.size(), 3):
				var tri := AABB(points[i], Vector3.ZERO).expand(points[i + 1]).expand(points[i + 2])
				if opening.intersects(tri):
					blocked += 1
	_check(blocked == 0, "All 15 loading openings retain their clear width and height")


# Use an actual _Gen with one street and a separate crossing. Check the
# fresh geometry only, before the original road surface is committed.
func _streets() -> void:
	var g := WorldGen._Gen.new()
	g.map_id = "rustfield"
	g.root = Node3D.new()
	add_child(g.root)
	g.half = 88
	g.nc = 88
	g.grid.resize(g.nc * g.nc)
	var d := [{"style": "factory", "rect": Rect2(-37, -45, 74, 90)}]
	_check(WorldGen.Streets.industrial(d, Vector3(-11, 0, 9), Vector3(11, 0, 11))
		and not WorldGen.Streets.industrial(d, Vector3(31, 0, 9), Vector3(47, 0, 11)),
		"Industrial verges apply only to segments fully inside the district")
	g._add_road(Vector3(-80, 0, 0), Vector3(80, 0, 0), 8, "street")
	g._add_road(Vector3(0, 0, -70), Vector3(0, 0, 68), 10, "asphalt")
	g.info.buildings.append({"doors": [Vector3(28, 0, 7)]})
	g.street_lamps.append(Vector3(-42, 0, 4))
	g._finish()
	var clean := true
	var count := 0
	for item in g.root.find_children("StreetVerge_*", "MeshInstance3D", false, false):
		for p in item.mesh.get_faces():
			count += 1
			if absf(p.x) < 5.0 or (p.z > 0 and (absf(p.x - 28.0) < 3.5 or absf(p.x + 42.0) < 0.33)) or p.y > 0.2:
				clean = false
	_check(count > 280 and clean, "Street with broken curbs stays clear of intersections, lamps and door aprons")
	var patch := MultiMeshInstance3D.new()
	var original := MultiMesh.new()
	original.transform_format = MultiMesh.TRANSFORM_3D
	original.mesh = BoxMesh.new()
	original.instance_count = 2
	original.set_instance_transform(0, Transform3D(Basis(), Vector3(4.0, 0, 4.0)))
	original.set_instance_transform(1, Transform3D(Basis(), Vector3(17.0, 0, 4.0)))
	patch.position = Vector3(48.0, 0, 0)
	# Dummy rendering backends can report an identity transform for
	# every instance. In that case exercise the same two world-space
	# positions with one translated patch per clump.
	var separate := original.get_instance_transform(0).origin != Vector3(4.0, 0, 4.0)
	if separate:
		original.instance_count = 1
		original.set_instance_transform(0, Transform3D.IDENTITY)
		patch.position = Vector3(52.0, 0, 4.0)
	patch.multimesh = original
	patch.set_meta("yard_scatter", true)
	g.root.add_child(patch)
	var outside: MultiMeshInstance3D
	if separate:
		outside = patch.duplicate() as MultiMeshInstance3D
		outside.position = Vector3(65.0, 0, 4.0)
		g.root.add_child(outside)
	var aprons := Node3D.new()
	g.root.add_child(aprons)
	var lane := Rect2(47, 3.6, 10, 8)
	WorldGen.Streets.reserve(g.root, aprons, [lane])
	var clipped := 0
	for item in g.root.find_children("StreetVerge_*", "MeshInstance3D", false, false):
		if item.mesh == null:
			continue
		for p in item.mesh.get_faces():
			clipped += 1
			if lane.has_point(Vector2(p.x, p.z)):
				clean = false
	_check(clipped < count and clipped > 280 and clean, "A late service-aisle reservation cuts only the affected curb sections")
	var grass_clear := patch.multimesh.instance_count == 1
	if separate:
		grass_clear = patch.multimesh.instance_count == 0 and outside.multimesh == original
	_check(grass_clear, "Only the grass inside the service apron is cleared")
	aprons.free()
	var restored := 0
	for item in g.root.find_children("StreetVerge_*", "MeshInstance3D", false, false):
		restored += item.mesh.get_faces().size()
	_check(restored == count and patch.multimesh == original, "Pack removal restores the uncut street and original grass")

	_check(g.root.find_children("*", "CollisionObject3D", true, false).is_empty(), "No street detail colliders")
	g.root.free()


func _aprons() -> void:
	var sites := {}
	for key in ["rust_town", "pike_street", "vault_works", "redline_row"]:
		var i := sites.size()
		sites[key] = {"frame": Transform3D(Basis(Vector3.UP, i * PI * 0.5), Vector3(10 + i * 24, 0, i * 80))}
	var world := Node3D.new()
	add_child(world)
	var root := Fittings.aprons(world, sites)
	_check(root.get_child_count() == sites.size() and root.find_children("*", "CollisionObject3D", true, false).is_empty(),
		"Four independent visual worksites without new colliders")
	for node in root.get_children():
		var item := node as MeshInstance3D
		var bounds := item.get_aabb()
		var safe := bounds.end.y < 8.0 and bounds.end.z <= Sites.BAY.end.y + 3.8
		var points := item.mesh.get_faces()
		for point in points:
			if item.name == "pike_street" and point.z >= 2.066 and point.y > 0.04:
				safe = false
			if absf(point.x) > Sites.BAY.end.x or point.z < Sites.BAY.position.y or (point.z > Sites.BAY.end.y and point.y > 0.04):
				safe = false
		_check(safe and item.transform == sites[String(item.name)].frame, "%s uses its own pose and keeps the front aisle flush" % item.name)
		_check(points.size() < 24000 and item.mesh.get_surface_count() <= 4, "%s batched within the detail budget" % item.name)
	root.queue_free()
	var next := Fittings.aprons(world, {"vault_works": sites.vault_works})
	_check(world.get_child_count() == 1 and next.get_child_count() == 1 and next.has_node("vault_works"),
		"Immediate reload replaces the old set and omits unresolved sites")
	world.free()


func _vault_hall() -> void:
	var clear := true
	for width in [14.0, 18.0]:
		for depth in [9.0, 12.0]:
			var geo := WorldGen._Geo.new()
			Works.hall(geo, Vector3.ZERO, width, depth, true)
			var pts := geo.to_mesh(SurfaceMats.world_vc()).get_faces()
			var opening := AABB(Vector3(-4, 0, depth - 0.12), Vector3(8, 6, 1.15))
			for i in range(0, pts.size(), 3):
				var hull := AABB(pts[i], Vector3.ZERO).expand(pts[i + 1]).expand(pts[i + 2])
				if opening.intersects(hull):
					clear = false
				var dz := maxf(absf(hull.end.z), absf(hull.position.z))
				var dx := maxf(absf(hull.end.x), absf(hull.position.x))
				if hull.position.y < 3.0 and (dz > depth + 0.5 or dx > width + 0.5):
					clear = false
	_check(clear, "Vault hall keeps an unobstructed 8 x 6 m shutter and confines its footings to the solid pad")
	var plinth := WorldGen._Geo.new()
	Works.stack(plinth, Vector3.ZERO, true)
	var bounds := plinth.to_mesh(SurfaceMats.world_vc()).get_aabb()
	_check(bounds.size.x < 8.0 and bounds.size.z < 8.0 and bounds.end.y <= 5.43, "Vault stack fittings remain inside the existing base reservation")


func _run() -> void:
	_returns()
	var old := _city("static_docks")
	var new := _city("rustfield")
	_check(old.rng == new.rng, "Layout and detail random streams unchanged")
	_check(old.data == new.data, "Occupancy, obstacles, crates, landmarks, doors and collision unchanged")
	_check(new.parked == 5 and old.parked == 10, "Five parked pickups are one block each, five parked cars a body and a cabin")
	var richer := true
	for i in old.sizes.size():
		richer = richer and new.sizes[i] > old.sizes[i]
	_check(richer, "Detail is part of each of the 15 generated shells")
	if new.modelled:
		# The hand-modelled container designs carry their own doors and ends.
		_check(old.ends == 0, "Modelled containers replace the legacy freight fittings")
	else:
		_check(new.shared and new.hinges > 0 and new.ends == new.hinges * 2 and old.ends == 0,
			"Shared fittings for both legacy freight ends and a single locking face")
	_doorways()
	_vault_hall()
	_streets()
	_aprons()
	print("Rustfield workshops failures ", failures)
	get_tree().quit(1 if failures else 0)


func _ready() -> void:
	_run.call_deferred()


func _returns() -> void:
	var correct := true
	var sizes := {}
	for v in 15:
		for district in ["Pike Street", "Rust Town", "Vault Works"]:
			for kind in ["house", "shop", "shed"]:
				var g := WorldGen._Geo.new()
				var w := 8.0 + 0.51 * v
				var d := 9.0 + 0.63 * v
				var height := 4.18
				Works.roof_return(g, district, kind, w, d, height, v)
				var present: bool = district in ["Pike Street", "Rust Town"]
				var m := g.to_mesh(SurfaceMats.world_vc())
				if (m != null) != present:
					correct = false
					continue
				if not present:
					continue
				var bounds := m.get_aabb()
				sizes[roundi(bounds.size.y * 100)] = true
				var tall: bool = v % 5 != 4 and w >= 9.2 and (district == "Pike Street" or kind != "shop")
				var foot := false
				var crown := false
				for point in m.get_faces():
					var y := point.y - height
					correct = correct and y > 0.3 and point.z < d * 0.5 + 0.2
					if y > 0.84:
						crown = true
						correct = correct and point.z < -0.19 and point.z > -d * 0.5
						correct = correct and absf(point.x) >= w * 0.5 - 0.49
					elif absf(y - 0.77) < 0.002:
						foot = true
				correct = correct and tall == crown and foot == tall
				correct = correct and m.get_faces().size() <= 2280 and m.get_surface_count() == 1
	_check(correct and sizes.size() >= 5, "Roof fittings sit on the side rim, away from doors, roof lights and chimneys")
