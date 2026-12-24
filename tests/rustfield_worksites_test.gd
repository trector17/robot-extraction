extends Node
## Focused fixtures: generate only the detail meshes. Use real district
## rotations, both foundry bounds, a blocked route and a cleared route.
const Districts := preload("res://scripts/deploy/rustfield_districts.gd")
const Fittings := Districts.Dressing
const Works := Fittings.Works
const Sites := Districts.Sites
const Depot := Works.Depot
var failures := 0


func _check(ok: bool, label: String) -> void:
	if ok:
		print("  PASS ", label)
	else:
		failures += 1
		printerr("  FAIL ", label)


func _site(id: String, bounds: Rect2, turn: int) -> void:
	var frame := Transform3D(Basis(Vector3.UP, turn * PI * 0.5), Vector3(13.0, 0.0, -31.0))
	var site := {"frame": frame, "bounds": bounds}
	var layout := Districts.placements(id, bounds)
	var saved := hash(layout)
	var works := WorldGen._Geo.new()
	Works.permanent(works, id, site, layout, {})
	var before := works.to_mesh(SurfaceMats.world_vc())
	_check(before != null, id + " has substantial worksite details without the equipment")
	if not before:
		return
	var points := before.get_faces()
	var safe := true
	var safety_clear := true
	var limits := AABB(Vector3(bounds.position.x, -0.11, bounds.position.y),
		Vector3(bounds.size.x, 8.12, bounds.size.y + 3.8))
	for p in points:
		if not p.is_finite() or not limits.has_point(p) or (p.z > bounds.end.y and p.y > 0.04):
			if safe:
				print("First unsafe vertex ", p, " limits ", limits)
			safe = false
		if id in ["scrap_hills", "crusher_heap"] and p.z >= 2.414 and p.z <= 2.726 and absf(p.x) <= 1.34 and p.y >= 0.033:
			safety_clear = false
	_check(safe and safety_clear, id + " avoids the safety band and keeps a flush service lane")
	var again := WorldGen._Geo.new()
	Works.permanent(again, id, site, layout, {})
	_check(hash(again.to_mesh(SurfaceMats.world_vc()).get_faces()) == hash(points) and saved == hash(layout),
		id + " retains the authored transforms and produces repeatable geometry")
	var world := Node3D.new()
	add_child(world)
	var aprons := Fittings.aprons(world, {id: site}, {}, {id: layout})
	var patch := aprons.get_child(0) as MeshInstance3D
	var item := Node3D.new()
	world.add_child(item)
	if id != "annex":
		Fittings.build(item, id, layout)
	item.visible = false
	var count := patch.mesh.get_faces().size()
	print(id, " added ground vertices ", points.size(), " combined apron ", count)
	_check(patch.get_parent() == aprons and patch.transform == frame and patch.is_visible_in_tree()
		and patch.has_meta("no_auto_surface") and patch.mesh.get_surface_count() <= 4 and count < 24000,
		id + " carries civil work across visibility toggles in one batched apron")
	_check(world.find_children("*", "CollisionObject3D", true, false).is_empty(), id + " adds no physics or interactions")
	world.free()


func _links() -> void:
	for turn in 4:
		var frame := Transform3D(Basis(Vector3.UP, turn * PI * 0.5), Vector3(42, 0, -36))
		var query := Sites.new()
		var stack := "Vault Works Smokestack"
		var hall := "Old Foundry Hall"
		query._marks[stack] = frame * Vector3(-0.57, 0, -15.56)
		query._marks[hall] = frame * Vector3(26, 0, 3.5)
		query.sites = {"vault_works": {"source": stack, "frame": frame}, "old_foundry": {"source": hall, "frame": frame}}
		query._blocks.append(frame * AABB(Vector3(-4.07, 0, -19.06), Vector3(7.0, 5.0, 7.0)))
		query._blocks.append(frame * AABB(Vector3(10.0, 0, -7.5), Vector3(32, 12, 22)))
		query._connections()
		var vault: Dictionary = query.sites.vault_works
		var foundry: Dictionary = query.sites.old_foundry
		_check(vault.has("stack_face") and foundry.has("hall_face"), "Turn %d resolves both actual solid walls" % turn)
		for id in query.sites:
			var g := WorldGen._Geo.new()
			Works.permanent(g, id, query.sites[id], Districts.placements(id, Sites.HALL), {})
			var extended := false
			var clear := true
			for p in g.to_mesh(SurfaceMats.world_vc()).get_faces():
				if id == "vault_works" and p.z < -3.0:
					extended = extended or p.z < -12.05
					clear = clear and p.y > 3.72
				if id == "old_foundry" and p.x > 4.8:
					extended = extended or p.x > 9.7
					clear = clear and (p.y <= 0.04 or p.x > 9.29)
			_check(extended and clear, id + " extended run is attached and preserves clearance")
		vault.erase("stack_face")
		foundry.erase("hall_face")
		query._blocks.append(frame * AABB(Vector3(-0.3, 0, -6.5), Vector3(1.0, 6.0, 1.0)))
		query._blocks.append(frame * AABB(Vector3(6.1, 0, 1.2), Vector3(0.7, 1.0, 1.0)))
		query._connections()
		_check(not vault.has("stack_face") and not foundry.has("hall_face"), "A blocked span keeps the local fittings only")
		var road := {"from": frame * Vector3(-9, 0, 9), "to": frame * Vector3(5.65, 0, 8.54), "width": 10.0}
		var z := Works.shoulder(frame, [road], 1.0)
		_check(z > 3.57 and z < 3.72 and Works.shoulder(frame, [], 1.0) < 6.75, "The scrub ends at the local road shoulder")


func _verges() -> void:
	for turn in 4:
		var frame := Transform3D(Basis(Vector3.UP, turn * PI * 0.5), Vector3(-23, 0, 41))
		var strips := PackedVector3Array()
		for x in [-1.96, 1.96]:
			for row in [Vector2(0.051, 4.07), Vector2(0.132, 3.75), Vector2(0.09, 3.25), Vector2(-0.016, 1.95)]:
				strips.append(frame * Vector3(x, row.x, row.y))
		var g := WorldGen._Geo.new()
		g.v = PackedVector3Array([Vector3(-0.23, 0.03, 1.1), Vector3(0.14, 0.02, 3.5),
			Vector3(0.14, 0.009, 3.5), Vector3(2.71, 0.018, 3.5)])
		Works.Wear.follow_verge(g, 0, frame, strips)
		_check(absf(g.v[1].y - 0.131) < 0.0001 and absf(g.v[2].y - 0.12) < 0.0001
			and g.v[0].y < 0.031 and g.v[3].y < 0.019, "Turn %d follows real drift triangles, preserving relative offsets" % turn)
		var root := Node3D.new()
		root.transform = frame
		var rig := Districts.placements("crusher_heap", Sites.BAY)
		Fittings.build(root, "crusher_heap", rig, strips)
		var high := 0.0
		for p in root.get_child(0).mesh.get_faces():
			if p.z > 2.41 and p.z < 2.73 and absf(p.x) < 1.33:
				high = maxf(high, p.y)
		_check(high > 0.061 and high < 0.088, "Safety bars follow the windrow surface")
		root.free()


func _depot() -> void:
	var frame := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(4, 0, 8))
	var workshop := {"district": "Rust Town", "type": "shed", "center": frame * Vector3(16, 0, -10),
		"size": Vector3(10, 5, 6), "rot": PI * 0.5, "doors": [frame * Vector3(12.36, 0, -7)]}
	var dest := Depot.depot_wall(frame, [workshop])
	_check(dest.distance_to(Vector3(19.64, 0, -6.813)) < 0.001, "The branch goes to the workshop's non-door corner")
	var grid := PackedByteArray()
	grid.resize(32 * 32)
	var info := {"nav": {"grid": grid, "half": 32.0, "nc": 32, "cell": 2.0}, "buildings": [workshop]}
	var a := Vector3(7.0, 0, 5.33)
	var b := Vector3(8.1, 0, 5.33)
	_check(Depot._safe(frame, info, a, b, Vector3.BACK * 0.47), "The workshop branch can cross clear ungraded ground")
	for occupied in [WorldGen.RESERVED, WorldGen.ROAD, WorldGen.SOLID]:
		grid.fill(occupied)
		_check(not Depot._safe(frame, info, a, b, Vector3.BACK * 0.47), "The branch goes underground at cell type %d" % occupied)


func _budget() -> void:
	var root := Node3D.new()
	var sites := {"vault_works": {"frame": Transform3D.IDENTITY, "stack_face": Vector3(-1.51, 0, -21)},
		"old_foundry": {"frame": Transform3D.IDENTITY, "hall_face": Vector3(14, 0, 1.61)}}
	var layouts := {}
	for id in sites:
		layouts[id] = Districts.placements(id, Sites.BAY)
	var aprons := Fittings.aprons(root, sites, {}, layouts)
	for patch in aprons.get_children():
		var count: int = patch.mesh.get_faces().size()
		_check(count < 24000 and patch.mesh.get_surface_count() <= 4,
			"%s with the longest permitted link uses %d vertices" % [patch.name, count])
	root.free()


func _water_gauge() -> void:
	var g := WorldGen._Geo.new()
	Depot._gauge(g)
	var points := g.to_mesh(SurfaceMats.world_vc()).get_faces()
	var foot := false
	var scale := false
	var outside := true
	for v in points:
		if v.y > 0.31:
			outside = outside and absf(v.x + 4.377) < 0.25 and v.z > 0.39 and v.z < 1.03
			foot = foot or v.y < 0.345
			scale = scale or v.y > 2.05
		else:
			outside = outside and v.z < 2.328
	_check(foot and scale and outside and points.size() < 2988,
		"Pike level gauge sits on the pit wall and keeps its spill above the drain lip")


func _run() -> void:
	_water_gauge()
	_site("vault_works", Sites.BAY, 0)
	_site("crusher_heap", Sites.BAY, 3)
	_site("scrap_hills", Sites.BAY, 1)
	_site("old_foundry", Sites.HALL, 2)
	_site("old_foundry", Sites.BAY, 3)
	_site("annex", Sites.ANNEX, 2)
	_site("redline_row", Sites.BAY, 2)
	_site("rust_town", Sites.BAY, 3)
	_site("pike_street", Sites.BAY, 0)
	_site("container_port", Sites.PORT, 2)
	_links()
	_verges()
	_depot()
	_budget()
	print("Rustfield worksite failures ", failures)
	get_tree().quit(1 if failures else 0)


func _ready() -> void:
	_run.call_deferred()
