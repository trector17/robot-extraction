extends Node
## Exercise the variable crane radii, cut-bank grades and the two ends
## of the winch lead without creating a raid or changing a save.

const Spoil := preload("res://scripts/deploy/rustfield_spoil.gd")
const Crane := preload("res://scripts/deploy/rustfield_crane.gd")
const Districts := preload("res://scripts/deploy/rustfield_districts.gd")
const Works := Districts.Dressing.Works
const Lights := preload("res://scripts/deploy/rustfield_service_lights.gd")
var failures := 0


func _check(ok: bool, message: String) -> void:
	if ok:
		print("PASS ", message)
	else:
		failures += 1
		printerr("FAIL ", message)


func _ground(grade: float, cell: int) -> WorldGen._Gen:
	var g := WorldGen._Gen.new()
	g.map_id = "rustfield"
	g.half = 64.0
	g.nc = int(g.half * 2 / WorldGen.CELL)
	g.grid.resize(g.nc * g.nc)
	g.grid.fill(cell)
	g.rng = RandomNumberGenerator.new()
	g.rng.seed = 4242
	g.drng.seed = 9137
	var n := int(g.half * 2 / TerrainRelief.STEP) + 1
	var holes := PackedByteArray()
	holes.resize((n - 1) * (n - 1))
	var heights := PackedFloat32Array()
	for z in n:
		for x in n:
			heights.append(12.0 - grade * (z * TerrainRelief.STEP - g.half) if grade else 0.0)
	g.info.relief = {"n": n, "origin": -g.half, "h": heights, "holes": holes}
	return g


func _points(g: WorldGen._Gen) -> PackedVector3Array:
	var vertices := PackedVector3Array()
	for ch in g.chunks.values():
		var mesh: ArrayMesh = ch.geo.to_mesh(SurfaceMats.world_vc())
		if mesh:
			vertices.append_array(mesh.get_faces())
		_check(ch.body.get_shape_owners().is_empty(), "No added collision")
		ch.body.free()
	return vertices


func _grade() -> void:
	# The alternate layout has a steep face marked as solid. Exclude
	# the same cells if the final grade is shallow or has a cut.
	for surface in ["wall", "flat", "road", "cut", "reserved"]:
		var g := _ground(0.11 if surface == "flat" else 0.921, WorldGen.ROAD if surface == "road" else WorldGen.SOLID)
		if surface == "cut":
			g.info.relief.holes.fill(1)
		if surface == "reserved":
			g.keep.append({"pos": Vector3.ZERO, "radius": 22.0})
		Spoil._scarp(g, Vector3.ZERO, Vector3.BACK, 15.0, 4.5, 1.15, 0.278, true)
		var vertices := _points(g)
		if surface != "wall":
			_check(vertices.is_empty(), "The layer stops at " + surface)
			continue
		var high := 0.0
		var buried := 0
		for p in vertices:
			var h := p.y - g.ground_y(p)
			high = maxf(high, h)
			if h < 0.0:
				buried += 1
		_check(buried > 20 and high > 0.86 and high <= 1.16, "The exposed face has a buried toe and an uneven crest")


func _banks() -> void:
	var g := _ground(0.22, WorldGen.SLOPE)
	var knoll := Vector3(0, 0, 61)
	var bridge := {"pos": Vector3(0, 0, 54), "dir": Vector3.FORWARD,
		"name": "Rust Bridge", "length": 10.0}
	# Another span at the bend is slightly closer, but does not face
	# the exposed bank. A distant alternative should use local ground.
	g.info.bridges = [{"pos": Vector3(6.8, 0, 61)}, bridge]
	_check(Spoil.overlook(g, knoll) == bridge and Spoil.overlook(g, Vector3(16, 0, 61)) != bridge,
		"The knoll follows the main crossing only when it is nearby")
	Spoil._bank(g, knoll)
	var vertices := _points(g)
	var clear := true
	var buried := 0
	for p in vertices:
		var h := p.y - g.ground_y(p)
		clear = clear and absf(p.x) > 6.0 and h < 1.03 and h >= -0.101
		if h < 0.0:
			buried += 1
	_check(clear and buried > 60 and vertices.size() < 2200, "Low banks meet the terrain outside the crossing")
	var face := _ground(0.89, WorldGen.SOLID)
	Spoil._working_face(face, Vector3.ZERO, 44.0, 0.4)
	var layers := _points(face)
	var near := INF
	var height := 0.0
	for p in layers:
		near = minf(near, p.slide(Vector3.UP).length())
		height = maxf(height, p.y - face.ground_y(p))
	_check(layers.size() > 100 and layers.size() < 6000 and near > 2.0 and height < 1.39,
		"Short exposed courses stay clear of the summit")


func _crane() -> void:
	for radius in [10.0, 19.99]:
		var g := _ground(0.0, WorldGen.FREE)
		var before := [g.rng.state, g.drng.state, g.fam, g.grid.duplicate(), g.info.duplicate(true)]
		var dir := Vector3.RIGHT.rotated(Vector3.UP, radius * 0.819)
		var hook: Vector3 = dir * radius
		Spoil.crane(g, Vector3.ZERO, hook, 24.0, 7.0)
		var vertices := _points(g)
		var drag := _ground(0.0, WorldGen.FREE)
		Crane._sweep(drag, Vector3.ZERO, dir, radius)
		var arc := _points(drag)
		var clear := true
		for point in arc:
			clear = clear and absf(point.slide(Vector3.UP).length() - radius) < 2.8
		var rig := false
		for p in vertices:
			var off := p.slide(Vector3.UP)
			if off.length() > 3.42 and p.y < 6.18:
				clear = clear and p.y <= 0.105
			if p.y > 6.18 and p.y < 6.5 and off.distance_to(hook) < 1.43:
				rig = true
			if p.y > 0.105 and p.y < 6.18:
				clear = clear and maxf(absf(p.x), absf(p.z)) < 2.39
		_check(clear and rig and arc.size() > 500 and vertices.size() < 12000,
			"The trolley and floor wear follow the %.2f m lift radius and clear traffic" % radius)
		_check(before == [g.rng.state, g.drng.state, g.fam, g.grid, g.info], "The crane preserves placement and the occupancy grid")
	for cell in [WorldGen.RESERVED, WorldGen.ROAD, WorldGen.BRIDGE]:
		var g := _ground(0.0, cell)
		Crane._sweep(g, Vector3.ZERO, Vector3.LEFT, 16.0)
		_check(_points(g).is_empty(), "The magnet leaves protected ground clear at cell type %d" % cell)


func _winch() -> void:
	var id := "scrap_hills"
	var layout := Districts.placements(id, Districts.Sites.BAY)
	var line := WorldGen._Geo.new()
	Works.attached(line, id, layout)
	var gear := line.to_mesh(SurfaceMats.world_vc()).get_faces()
	var guide: Vector3 = layout.scrap_winch[0] * Vector3(0.87, 0.874, 1.21)
	var ends := [false, false]
	var clear := true
	for p in gear:
		ends[0] = ends[0] or p.distance_to(guide) < 0.09
		ends[1] = ends[1] or p.distance_to(Works.SHOE) < 0.09
		clear = clear and p.x < 1.41 and p.z < 2.38 and p.y > 0.107
	_check(ends.all(func(ok): return ok) and clear, "The lead reaches both guide and pin without crossing the safety stripe")
	var frame := Transform3D(Basis(Vector3.UP, -1.47), Vector3(36, 0, 8))
	var sites := {id: {"frame": frame}}
	var world := Node3D.new()
	var bed := Districts.Dressing.aprons(world, sites, {}, {id: layout})
	var apron := bed.get_node(id) as MeshInstance3D
	var mounts := apron.mesh.get_faces()
	var sky := Weather.new()
	sky.hour = 19
	var kit := Lights.new()
	kit.install(bed, sites, sky)
	var lights := kit.fixtures
	var mounted := true
	for light in lights:
		var pose := light.transform
		if light.get_parent() != kit:
			pose = light.get_parent().transform * pose
		var local := frame.affine_inverse() * pose.origin
		var support := false
		for p in mounts:
			if p.y > 1.1 and p.distance_to(local) < 0.401:
				support = true
				break
		mounted = mounted and support and light.light_specular <= 0.04 and not light.shadow_enabled
		for target in [guide, Works.SHOE]:
			var dir := pose.origin.direction_to(frame * target)
			if light is SpotLight3D:
				mounted = mounted and -pose.basis.z.dot(dir) > cos(deg_to_rad(light.spot_angle))
			elif light is OmniLight3D:
				mounted = mounted and local.distance_to(target) < light.omni_range
	_check(mounted and lights.size() == (2 if PostFX.detail_textures() else 0),
		"Both inspection lights sit over permanent posts and cover the lead on a rotated plot")
	world.free()
	sky.free()


func _ready() -> void:
	_grade()
	_banks()
	_crane()
	_winch()
	print("Rustfield Scrap Hills failures ", failures)
	get_tree().quit(1 if failures else 0)
