extends RefCounted
## Scatter wind-blown tussocks in clumps on open earth. On concrete and tarmac
## nothing takes root in the slab itself: there, plants only come up out of a
## crack or a broken-out corner (a crack decal with its tufts along it).
## Separate random stream and one small vertex-coloured mesh per tuft type.
## Split instances into cells for culling without a node per plant.
const PATCH := 36.0
## Where the slab is open in each decal, in decal widths from its middle
## (printed by tools/textures/bake_cracks.py).
const CRACKS := {
	"crack_a": [Vector2(-0.072, 0.045), Vector2(-0.123, 0.079), Vector2(-0.143, 0.137), Vector2(-0.177, 0.21), Vector2(-0.175, 0.269), Vector2(-0.141, 0.328), Vector2(-0.168, 0.32), Vector2(-0.198, 0.219), Vector2(-0.238, 0.254), Vector2(-0.061, -0.014), Vector2(-0.104, -0.045), Vector2(-0.137, -0.101), Vector2(-0.193, -0.18), Vector2(-0.222, -0.215), Vector2(-0.273, -0.215), Vector2(-0.25, -0.161), Vector2(-0.318, -0.157), Vector2(-0.359, -0.135), Vector2(-0.195, -0.144), Vector2(-0.216, -0.222), Vector2(-0.22, -0.237), Vector2(-0.256, -0.27), Vector2(-0.028, -0.028), Vector2(-0.042, -0.086), Vector2(0.005, -0.14), Vector2(0.011, -0.217), Vector2(0.006, -0.308), Vector2(-0.016, -0.183), Vector2(-0.052, -0.249), Vector2(0.052, -0.147), Vector2(0.118, -0.201), Vector2(0, 0.009), Vector2(0.06, -0.007), Vector2(0.132, -0.009), Vector2(0.195, -0.019), Vector2(0.263, 0.002), Vector2(0.08, -0.019), Vector2(0.129, -0.062), Vector2(0.169, -0.087), Vector2(0.224, -0.1), Vector2(0.177, -0.006), Vector2(0.248, 0.03), Vector2(0.018, 0.01), Vector2(-0.121, -0.045), Vector2(-0.082, -0.081), Vector2(0.042, 0.024), Vector2(-0.034, -0.024), Vector2(-0.086, -0.023), Vector2(0.015, -0.015)],
	"crack_b": [Vector2(-0.058, 0.019), Vector2(-0.064, 0.075), Vector2(-0.032, 0.147), Vector2(-0.03, 0.201), Vector2(-0.082, 0.241), Vector2(-0.039, 0.296), Vector2(-0.078, 0.318), Vector2(0.011, 0.316), Vector2(-0.106, 0.244), Vector2(-0.158, 0.261), Vector2(-0.26, 0.239), Vector2(-0.064, -0.035), Vector2(-0.03, -0.097), Vector2(-0.06, -0.127), Vector2(-0.019, -0.189), Vector2(-0.04, -0.253), Vector2(-0.032, -0.313), Vector2(-0.046, -0.079), Vector2(-0.108, -0.097), Vector2(-0.146, -0.166), Vector2(-0.22, -0.21), Vector2(-0.022, -0.233), Vector2(-0.005, -0.272), Vector2(0.052, -0.305), Vector2(-0.05, 0.045), Vector2(0.023, 0.043), Vector2(0.063, 0.082), Vector2(0.135, 0.105), Vector2(0.172, 0.121), Vector2(0.251, 0.129), Vector2(-0.006, 0.03), Vector2(0.01, -0.008), Vector2(0.063, -0.033)],
}


## `paved(x, z) -> bool`: true where the ground is a hard surface.
static func scatter(root: Node3D, half: float, cell: Callable, spawn: Vector3, paved: Callable) -> void:
	if not PostFX.detail_textures():
		return
	var tufts := plan(half, cell, spawn, paved)
	var rng := RandomNumberGenerator.new()
	rng.seed = 81563
	var meshes := {"tuft": _tuft(rng)}
	for kind in CRACKS:
		meshes[kind] = _crack(kind)
	for offset in tufts:
		for kind in tufts[offset]:
			var transforms: Array = tufts[offset][kind]
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.mesh = meshes[kind]
			batch.instance_count = transforms.size()
			for i in transforms.size():
				batch.set_instance_transform(i, transforms[i])
			var patch := MultiMeshInstance3D.new()
			patch.name = "Grass" if kind == "tuft" else "SlabCracks"
			patch.multimesh = batch
			patch.position = offset
			patch.visibility_range_end = 98
			patch.visibility_range_end_margin = 8
			patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			patch.set_meta("no_auto_surface", true)
			root.add_child(patch)


## Where everything goes: patch corner -> "tuft" or crack kind -> transforms
## relative to that corner.
static func plan(half: float, cell: Callable, spawn: Vector3, paved: Callable) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 81563
	var tufts := {}
	for i in int(half * half / 17):
		var p := Vector3(rng.randf_range(-half, half), 0, rng.randf_range(-half, half))
		# Once per clump, wide enough for its farthest tuft: this lookup is the slow part.
		if p.distance_squared_to(spawn) < 145 or cell.call(p.x, p.z) != 0 or near_paved(paved, p, 7.0):
			continue
		for j in rng.randi_range(4, 12):
			var at := p + Vector3(rng.randfn(0, 1.6), 0, rng.randfn(0, 0.66))
			var s := rng.randf_range(0.38, 1.65)
			var turn := rng.randf() * TAU
			if cell.call(at.x, at.z) != 0 or at.distance_squared_to(spawn) < 110:
				continue
			_put(tufts, "tuft", Transform3D(Basis(Vector3.UP, turn).scaled(Vector3.ONE * s), at))
	_cracks(tufts, half, cell, spawn, paved)
	return tufts


## Ground tiles are up to 8 m wide, so look a little way around the point too.
static func near_paved(paved: Callable, p: Vector3, reach: float) -> bool:
	for o in [Vector2.ZERO, Vector2(reach, 0), Vector2(-reach, 0), Vector2(0, reach), Vector2(0, -reach)]:
		if paved.call(p.x + o.x, p.z + o.y):
			return true
	return false


static func _put(into: Dictionary, kind: String, xf: Transform3D) -> void:
	var offset := (xf.origin / PATCH).floor() * PATCH
	offset.y = 0.0
	if not into.has(offset):
		into[offset] = {}
	if not into[offset].has(kind):
		into[offset][kind] = []
	xf.origin -= offset
	(into[offset][kind] as Array).append(xf)


static func _cracks(into: Dictionary, half: float, cell: Callable, spawn: Vector3, paved: Callable) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 40127
	var kinds := CRACKS.keys()
	for i in int(half * half / 60):
		var p := Vector3(rng.randf_range(-half, half), 0, rng.randf_range(-half, half))
		var kind: String = kinds[rng.randi() % kinds.size()]
		var size := rng.randf_range(2.2, 4.4)
		var turn := rng.randf() * TAU
		var green := rng.randf() < 0.7      # some cracks are still bare
		if p.distance_squared_to(spawn) < 160 or cell.call(p.x, p.z) != 0:
			continue
		var clear := true
		for o in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var q := Vector2(p.x, p.z) + (o as Vector2) * size * 0.45
			clear = clear and cell.call(q.x, q.y) == 0 and paved.call(q.x, q.y)
		if not clear:
			continue
		var basis := Basis(Vector3.UP, turn)
		_put(into, kind, Transform3D(basis.scaled(Vector3(size, 1, size)), p + Vector3(0, 0.014 + 0.004 * rng.randf(), 0)))
		if not green:
			continue
		for spot: Vector2 in CRACKS[kind]:
			if rng.randf() < 0.42:
				var at := p + basis * Vector3(spot.x * size, 0, spot.y * size)
				var s := rng.randf_range(0.22, 0.72)
				_put(into, "tuft", Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s * 0.7, s, s * 0.7)), at))


static func _crack(kind: String) -> Mesh:
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_texture = load("res://art/surfaces/%s.webp" % kind)
	m.roughness = 1.0
	m.metallic_specular = 0.2
	plane.material = m
	return plane


static func _tuft(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 26:
		var direction := Vector3.FORWARD.rotated(Vector3.UP, rng.randf() * TAU)
		var base := direction * rng.randf_range(0.01, 0.26)
		var width := direction.cross(Vector3.UP) * rng.randf_range(0.008, 0.022)
		var tip := base + Vector3.UP * rng.randf_range(0.13, 0.45) + direction * rng.randf_range(0.07, 0.31)
		var color := Color("645134").lerp(Color("dcc079"), rng.randf())
		st.set_normal((Vector3.UP + direction * 0.45).normalized())
		st.set_color(color.darkened(0.68))
		st.add_vertex(base - width)
		st.add_vertex(base + width)
		st.set_color(color)
		st.add_vertex(tip)
	var material := StandardMaterial3D.new()
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	st.set_material(material)
	return st.commit()
