extends Node
## Intersect the actual generated fittings with the imported triangles,
## not the conservative art bounds. Check each contact at all three LODs.
## Runs off-tree without a raid, physics world, game state or captures.
const Districts := preload("res://scripts/deploy/rustfield_districts.gd")
const Works := Districts.Dressing.Works
const Sites := Districts.Sites
const Art := Districts.Art
var pack := Art.Pack.new()
var failures := 0
var checks := 0


func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", message)


func _region(center: Vector3, radius: Vector3) -> AABB:
	return AABB(center - radius, radius * 2.0)


# Sample each triangle edge, including the long edges of the underside
# plates. The hit itself must be within the intended connection region.
func _touches(glb: TriangleMesh, points: PackedVector3Array, bound: AABB) -> bool:
	for i in range(0, points.size(), 3):
		for j in 3:
			var a := points[i + j]
			var b := points[i + (j + 1) % 3]
			if bound.intersects_segment(a, b) == null:
				continue
			var hit := glb.intersect_segment(a, b)
			if not hit.is_empty() and bound.has_point(hit.position):
				return true
	return false


func _contacts(id: String, stem: String, probes: Dictionary) -> void:
	var bounds := Sites.BAY
	match id:
		"container_port": bounds = Sites.PORT
		"old_foundry": bounds = Sites.HALL
		"annex": bounds = Sites.ANNEX
	var rig := Districts.placements(id, bounds)
	var detail := WorldGen._Geo.new()
	Works.attached(detail, id, rig)
	Works.permanent(detail, id, {"frame": Transform3D.IDENTITY}, rig, {})
	var pose: Transform3D = rig[stem][0]
	var faces: PackedVector3Array = pose.affine_inverse() * detail.to_mesh(SurfaceMats.world_vc()).get_faces()
	for lod in Art.SUFFIX.size():
		var filename: String = stem + Art.SUFFIX[lod]
		var mesh := pack.read_mesh(filename, Art.ASSETS[stem][lod])
		_check(mesh != null, "Cannot open " + filename)
		if not mesh:
			continue
		var model := mesh.generate_triangle_mesh()
		for name in probes:
			_check(_touches(model, faces, probes[name]), "%s does not meet %s" % [filename, name])


func _run() -> void:
	if pack.open(Districts.Bundled.RUSTFIELD) != OK:
		printerr("FAIL missing bundled art")
		get_tree().quit(1)
		return
	_contacts("vault_works", "vault_lock", {
		"supply socket": _region(Vector3(2.29, 2.93, 0.435), Vector3(0.062, 0.106, 0.112)),
		"threshold": _region(Vector3(0, 0.043, 1.00), Vector3(0.43, 0.024, 0.106)),
	})
	var pike := {}
	for y in [1.014, 1.201, 1.911, 2.261]:
		pike["pipe or stay at %.3f" % y] = _region(Vector3(-1.952, y, -0.081), Vector3(0.173, 0.054, 0.22))
	_contacts("pike_street", "pike_filter", pike)
	var foot := Vector3(0.305, 0.011, 0.155)
	_contacts("crusher_heap", "crusher_rolls", {
		"left shoe": _region(Vector3(-1.39, 0.04, 1.26), foot),
		"right shoe": _region(Vector3(1.791, 0.04, 1.26), foot),
	})
	_contacts("scrap_hills", "scrap_winch", {
		"drum": _region(Vector3(0.87, 0.92, 0.51), Vector3(0.087, 0.077, 0.112)),
		"fairlead": _region(Vector3(0.87, 0.874, 1.172), Vector3(0.087, 0.087, 0.108)),
		"left shoe": _region(Vector3(-1.767, 0.04, 1.26), foot),
		"right shoe": _region(Vector3(1.464, 0.04, 1.26), foot),
	})
	_contacts("old_foundry", "pipe_skid", {
		"outfall": _region(Vector3(-1.758, 0.655, 0.201), Vector3(0.107, 0.186, 0.186)),
	})
	_contacts("annex", "foundry_annex", {
		"loading threshold": _region(Vector3(0, 0.021, 4.1), Vector3(0.319, 0.007, 0.109)),
	})
	_contacts("redline_row", "redline_checkpoint", {
		"buried conductor panel": _region(Vector3(2.04, 0.544, 0.476), Vector3(0.081, 0.223, 0.214)),
	})
	var sockets := {}
	var shoes := {}
	var lift := {}
	var tug := {}
	var pallet := {}
	for s in [-1.0, 1.0]:
		sockets["socket %d" % s] = _region(Vector3(0.28 * s, 0.212, 1.138), Vector3(0.105, 0.091, 0.14))
		pallet["runner %d" % s] = _region(Vector3(0.62 * s, 0.019, 0.45), Vector3(0.167, 0.006, 0.214))
		for t in [-1.0, 1.0]:
			var key := "contact %d/%d" % [s, t]
			shoes[key] = _region(Vector3(1.041 * s, 0.022, 3.0 * t), Vector3(0.19, 0.008, 0.211))
			lift[key] = _region(Vector3(0.672 * s, 0.014, -1.70 if t < 0 else 0.222), Vector3(0.244, 0.005, 0.244))
			tug[key] = _region(Vector3(0.813 * s, 0.018, -1.22 if t < 0 else 1.32), Vector3(0.358, 0.005, 0.44))
	_contacts("rust_town", "town_substation", sockets)
	_contacts("container_port", "freight", shoes)
	_contacts("container_port", "yard_lift", lift)
	_contacts("container_port", "salvage_pallet", pallet)
	_contacts("old_foundry", "yard_wreck", tug)
	print("Rustfield contact checks ", checks, ", failures ", failures)
	get_tree().quit(1 if failures else 0)


func _ready() -> void:
	_run.call_deferred()
