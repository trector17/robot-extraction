extends RefCounted
## Scatter wind-blown tussocks in clumps on unoccupied ground. Separate
## random stream and one small vertex-coloured mesh per tuft type. Split
## instances into cells for culling without a node per plant.
const PATCH := 36.0


static func scatter(root: Node3D, half: float, cell: Callable, spawn: Vector3) -> void:
	if not PostFX.detail_textures():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 81563
	var mesh := _tuft(rng)
	var patches := {}
	for i in int(half * half / 17):
		var p := Vector3(rng.randf_range(-half, half), 0, rng.randf_range(-half, half))
		if p.distance_squared_to(spawn) < 145 or cell.call(p.x, p.z) != 0:
			continue
		for j in rng.randi_range(4, 12):
			var at := p + Vector3(rng.randfn(0, 1.6), 0, rng.randfn(0, 0.66))
			if cell.call(at.x, at.z) != 0 or at.distance_squared_to(spawn) < 110:
				continue
			var offset := (at / PATCH).floor() * PATCH
			if not patches.has(offset):
				patches[offset] = []
			var s := rng.randf_range(0.38, 1.65)
			patches[offset].append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s), at - offset))
	for offset in patches:
		var transforms: Array = patches[offset]
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = mesh
		batch.instance_count = transforms.size()
		for i in transforms.size():
			batch.set_instance_transform(i, transforms[i])
		var patch := MultiMeshInstance3D.new()
		patch.multimesh = batch
		patch.position = offset
		patch.visibility_range_end = 98
		patch.visibility_range_end_margin = 8
		patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(patch)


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
