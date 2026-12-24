extends Node
## The apron and Titan art should only emit surface geometry. Exercise the
## same pieces used by the generator, including an empty (inactive) pad.
const Aprons := preload("res://scripts/deploy/rustfield_extraction_aprons.gd")
const Wreck := preload("res://scripts/deploy/rustfield_salvage.gd")
const River := preload("res://scripts/deploy/rustfield_channel.gd")

var bad := 0
var checks := 0


func _check(ok: bool, title: String) -> void:
	checks += 1
	if not ok:
		bad += 1
		printerr("FAIL ", title)
	else:
		print("PASS ", title)


func _mesh(geo: WorldGen._Geo) -> ArrayMesh:
	var mat := StandardMaterial3D.new()
	return geo.to_mesh(mat)


func _exit_works() -> void:
	var p := Vector3(4.0, 0.0, -9.0)
	var road := {"from": p, "to": p + Vector3.RIGHT * 12.0}
	var reverse := {"from": road.to, "to": p}
	_check(Aprons.approach(p, [road]) == Vector3.RIGHT and Aprons.approach(p, [reverse]) == Vector3.RIGHT,
		"Both road directions point service marks up the route")
	var pads := MapDB.extracts("rustfield")
	var deck_tris := 0
	var unique := {}
	for cfg in pads:
		var g := WorldGen._Geo.new()
		Aprons.pad(g, Transform3D.IDENTITY, cfg.id, MapDB.extract_radius())
		var mesh := _mesh(g)
		var box := mesh.get_aabb()
		var v: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		deck_tris += v.size() / 3
		unique[hash(v)] = true
		_check(box.end.y < 0.10 and box.end.y >= 0.086 and box.position.y < 0.0
				and box.size.x > MapDB.extract_radius() * 2 and box.size.z < 18.0,
				"%s stays below the disc and out of its visual signals" % cfg.name)
	_check(pads.size() == 10 and unique.size() >= 8, "Ten known exits have distinct service layouts")
	_check(deck_tris < 9200, "All exit aprons total %d triangles" % deck_tris)


func _wreck() -> void:
	var g := WorldGen._Geo.new()
	var xf := Transform3D(Basis(Vector3.UP, 0.93), Vector3(12, 0, -3))
	var t := TerrainFeatures.TITAN_S
	for b in TerrainFeatures.TITAN_BLOCKS:
		var local := Transform3D(Basis(Vector3.RIGHT, b[3]), b[0] * t)
		Wreck.casing(g, xf * local, b[1] * t, b[2] == "rust")
	for link in TerrainFeatures.TITAN_LIMBS:
		var a: Vector3 = xf * (link[0] * t)
		var b: Vector3 = xf * (link[1] * t)
		var d := b - a
		var mid := Transform3D(Basis(Vector3.UP, atan2(-d.z, d.x)), (a + b) / 2.0)
		Wreck.limb(g, mid, a, d.length(), link[2] * t, link[3] == "rust")
	for hand in TerrainFeatures.TITAN_HANDS:
		Wreck.hand(g, xf * Transform3D(Basis(Vector3.UP, 0.3), hand * t), Vector3(3.2, 1.8, 3.4) * t)
	for foot in TerrainFeatures.TITAN_FEET:
		Wreck.foot(g, xf.translated_local(foot * t), Vector3(1.8, 5.2, 4.2) * t)
	var m := _mesh(g)
	var box := m.get_aabb()
	_check(box.is_finite() and box.position.y > -1 and box.end.y < 10, "Titan details fit the original vertical envelope")
	var vertices: PackedVector3Array = m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	_check(vertices.size() > 1000 and vertices.size() <= 42000, "Complete wreck adds %d triangles" % (vertices.size() / 3))


func _channel() -> void:
	var g := WorldGen._Geo.new()
	var bend := [Vector3(-8, 0, 0), Vector3.ZERO, Vector3(8, 0, 1.8)]
	for i in 2:
		River.reach(g, bend, i, 18, Color("354641"))
	var good := g.v.size() == 72 and g.n.size() == g.v.size() and g.c.size() == g.v.size()
	var sealed := true
	if good:
		for j in range(0, 36, 6):
			sealed = sealed and g.v[j+1] == g.v[36+j] and g.v[j+2] == g.v[36+j+5]
		for i in range(0, 72, 3):
			var a := g.v[i]
			var b := g.v[i+1]
			var c := g.v[i+2]
			good = good and is_equal_approx(a.y, 0.06) and (b-a).cross(c-a).y < -0.001
	_check(good and sealed, "River bends meet without gaps, flipped faces or overlapping slabs")
	_check(River.material(false) is StandardMaterial3D, "Low uses the unanimated opaque channel")
	_check(River.material(true) is ShaderMaterial, "Medium uses a single shared normal map for the water")


func _ready() -> void:
	_exit_works()
	_wreck()
	_channel()
	print("== %d checks, %d failed ==" % [checks, bad])
	get_tree().quit(1 if bad else 0)
