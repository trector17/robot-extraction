extends RefCounted
## Organic ground dressing for deployment yards (graphics pass): clusters of
## weathered stones, broken concrete rubble with scrap bits, and dark oil
## stains / puddles, so the open ground stops reading as flat tiles.
##
## Visual only: no collision, nothing taller than ~0.35 m, only on free
## ground (stains also on roads). Like YardGrass it uses its own random
## stream (the map layout RNG is untouched), MultiMesh batches per patch
## with their own visibility range (DrawDistance leaves them alone), and no
## shadows. Skipped on low quality; medium places half as much.

const PATCH := 64.0
const RANGE_END := 95.0
const FREE := 0
const ROAD := 2


static func scatter(root: Node3D, half: float, cell: Callable, spawn: Vector3) -> int:
	if not PostFX.detail_textures():
		return 0
	var density := 1.0 if PostFX.quality() in ["high", "ultra"] else 0.5
	var rng := RandomNumberGenerator.new()
	rng.seed = 60913
	var meshes := {
		"stone_a": _stone(rng, 7, 0.55),
		"stone_b": _stone(rng, 6, 0.4),
		"stone_c": _stone(rng, 5, 0.7),
		"chunk": _chunks(rng),
		"scrap": _scrap(rng),
		"stain": _stain_mesh(),
	}
	var patches := {}   # Vector3 offset -> {kind: [Transform3D]}
	var add := func(kind: String, xf: Transform3D) -> void:
		var off := (xf.origin / PATCH).floor() * PATCH
		off.y = 0.0
		if not patches.has(off):
			patches[off] = {}
		var d: Dictionary = patches[off]
		if not d.has(kind):
			d[kind] = []
		xf.origin -= off
		(d[kind] as Array).append(xf)
	var area := half * half
	# Stone clusters: a few bigger stones with pebbles around them.
	for i in int(area / 28.0 * density):
		var c := Vector3(rng.randf_range(-half, half), 0, rng.randf_range(-half, half))
		if c.distance_squared_to(spawn) < 200.0 or int(cell.call(c.x, c.z)) != FREE:
			continue
		var n := rng.randi_range(3, 9)
		for j in n:
			var p := c + Vector3(rng.randfn(0, 1.1), 0, rng.randfn(0, 1.1))
			if int(cell.call(p.x, p.z)) != FREE:
				continue
			var big := j < 2
			var s := rng.randf_range(0.3, 0.7) if big else rng.randf_range(0.08, 0.24)
			var b := Basis.from_euler(Vector3(rng.randf_range(-0.3, 0.3), rng.randf() * TAU, rng.randf_range(-0.3, 0.3)))
			b = b.scaled(Vector3(s * rng.randf_range(0.8, 1.3), s * rng.randf_range(0.55, 0.9), s * rng.randf_range(0.8, 1.3)))
			var kind: String = ["stone_a", "stone_b", "stone_c"][rng.randi() % 3]
			add.call(kind, Transform3D(b, p + Vector3(0, -s * 0.18, 0)))
	# Rubble piles: broken concrete and scrap where the ground is free.
	for i in int(area / 110.0 * density):
		var c := Vector3(rng.randf_range(-half, half), 0, rng.randf_range(-half, half))
		if c.distance_squared_to(spawn) < 200.0 or int(cell.call(c.x, c.z)) != FREE:
			continue
		for j in rng.randi_range(2, 6):
			var p := c + Vector3(rng.randfn(0, 0.9), 0, rng.randfn(0, 0.9))
			if int(cell.call(p.x, p.z)) != FREE:
				continue
			var s := rng.randf_range(0.6, 1.25)
			var b := Basis.from_euler(Vector3(rng.randf_range(-0.25, 0.25), rng.randf() * TAU, rng.randf_range(-0.25, 0.25))).scaled(Vector3.ONE * s)
			add.call("chunk" if rng.randf() < 0.65 else "scrap", Transform3D(b, p))
	# Oil stains and shallow puddles: now and then, where machines stood. Too
	# many of them and the whole yard looks blotched.
	for i in int(area / 210.0 * density):
		var p := Vector3(rng.randf_range(-half, half), 0, rng.randf_range(-half, half))
		var cv := int(cell.call(p.x, p.z))
		if (cv != FREE and cv != ROAD) or p.distance_squared_to(spawn) < 120.0:
			continue
		var s := rng.randf_range(0.7, 2.1)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s * rng.randf_range(0.7, 1.4), 1.0, s))
		var lift := 0.072 if cv == ROAD else 0.012   # roads are a raised slab (top <= 0.065)
		add.call("stain", Transform3D(b, p + Vector3(0, lift + rng.randf() * 0.006, 0)))
	var count := 0
	for off in patches:
		var d: Dictionary = patches[off]
		for kind in d:
			var xfs: Array = d[kind]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = meshes[kind]
			mm.instance_count = xfs.size()
			for k in xfs.size():
				mm.set_instance_transform(k, xfs[k])
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "Scatter_" + kind
			mmi.multimesh = mm
			mmi.position = off
			mmi.visibility_range_end = RANGE_END if kind != "stain" else RANGE_END * 0.8
			mmi.visibility_range_end_margin = 8.0
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.set_meta("no_auto_surface", true)
			root.add_child(mmi)
			count += xfs.size()
	return count


## A weathered stone: a low-poly sphere pushed around by noise, flattened
## underneath, with smooth normals and a mottled vertex colour.
static func _stone(rng: RandomNumberGenerator, segs: int, lumpy: float) -> ArrayMesh:
	var noise := FastNoiseLite.new()
	noise.seed = rng.randi()
	noise.frequency = 1.6
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = segs * 2
	sm.rings = segs
	var arr := sm.get_mesh_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var cols := PackedColorArray()
	cols.resize(verts.size())
	var base := Color(0.46, 0.43, 0.38).lerp(Color(0.38, 0.36, 0.33), rng.randf())
	for i in verts.size():
		var v := verts[i]
		var dir := v.normalized() if v.length() > 0.0001 else Vector3.UP
		var nz := noise.get_noise_3dv(dir * 1.3)
		var r := 0.5 * (1.0 + nz * lumpy) * (1.0 + 0.25 * absf(noise.get_noise_3dv(dir * 4.0 + Vector3(9, 0, 0))))
		var p := dir * r
		if p.y < -0.05:
			p.y = -0.05 + (p.y + 0.05) * 0.25   # sits flat on the ground
		verts[i] = p
		var shade := 0.82 + 0.3 * noise.get_noise_3dv(dir * 3.0 + Vector3(0, 7, 0))
		var c := base * shade
		if dir.y > 0.55:
			c = c.lerp(Color(0.5, 0.45, 0.33), 0.35)   # dust settles on top
		cols[i] = Color(c.r, c.g, c.b, 1.0)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_NORMAL] = null
	arr[Mesh.ARRAY_TANGENT] = null
	var tmp := ArrayMesh.new()
	tmp.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var st := SurfaceTool.new()
	st.create_from(tmp, 0)
	st.generate_normals()
	st.set_material(SurfaceMats.family("rock"))
	return st.commit()


## Broken concrete lumps (rounded boxes, tilted, half sunk) in one mesh.
static func _chunks(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 3:
		var sz := Vector3(rng.randf_range(0.18, 0.42), rng.randf_range(0.08, 0.2), rng.randf_range(0.15, 0.35))
		var box := MeshKit.bevel_box(sz, minf(sz.y * 0.3, 0.03), 1)
		var b := Basis.from_euler(Vector3(rng.randf_range(-0.5, 0.5), rng.randf() * TAU, rng.randf_range(-0.4, 0.4)))
		var o := Vector3(rng.randf_range(-0.3, 0.3), sz.y * 0.2, rng.randf_range(-0.3, 0.3))
		var tone := rng.randf_range(0.42, 0.6)
		_append_coloured(st, box, Transform3D(b, o), Color(tone, tone * 0.98, tone * 0.93))
	st.set_material(SurfaceMats.family("concrete"))
	return st.commit()


## Scrap bits: a bent plate and a short pipe stub, rusty.
static func _scrap(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var plate := MeshKit.bevel_box(Vector3(0.5, 0.02, 0.32), 0.006, 1)
	_append_coloured(st, plate, Transform3D(Basis.from_euler(Vector3(0.12, 0.4, -0.18)), Vector3(0, 0.04, 0)),
		Color(0.45, 0.27, 0.15))
	var cm := CylinderMesh.new()
	cm.top_radius = 0.05
	cm.bottom_radius = 0.05
	cm.height = 0.45
	cm.radial_segments = 10
	cm.rings = 1
	_append_coloured(st, cm, Transform3D(Basis.from_euler(Vector3(PI * 0.5, rng.randf() * TAU, 0.1)), Vector3(0.22, 0.05, 0.15)),
		Color(0.36, 0.3, 0.26))
	st.set_material(SurfaceMats.family("rust"))
	return st.commit()


static func _append_coloured(st: SurfaceTool, m: Mesh, xf: Transform3D, c: Color) -> void:
	var arr := m.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	var order: PackedInt32Array = idx
	if order.is_empty():
		order.resize(verts.size())
		for i in verts.size():
			order[i] = i
	for i in order:
		st.set_color(c)
		st.set_normal((xf.basis * norms[i]).normalized())
		st.add_vertex(xf * verts[i])


## Flat quad with a soft, irregular dark stain; glossy so it reads as oil or
## a shallow puddle (SSR picks it up on medium / high).
static func _stain_mesh() -> Mesh:
	var pm := PlaneMesh.new()
	pm.size = Vector2(1, 1)
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_texture = _stain_tex()
	m.albedo_color = Color(0.05, 0.045, 0.04, 0.8)
	m.roughness = 0.12
	m.metallic = 0.0
	m.metallic_specular = 0.7
	m.cull_mode = BaseMaterial3D.CULL_BACK
	m.set_meta("no_auto_surface", true)
	pm.material = m
	return pm


static func _stain_tex() -> Texture2D:
	const SZ := 128
	var noise := FastNoiseLite.new()
	noise.seed = 4471
	noise.frequency = 0.035
	noise.fractal_octaves = 3
	var img := Image.create(SZ, SZ, false, Image.FORMAT_RGBA8)
	for y in SZ:
		for x in SZ:
			var u := (float(x) / SZ - 0.5) * 2.0
			var v := (float(y) / SZ - 0.5) * 2.0
			var r := sqrt(u * u + v * v) + noise.get_noise_2d(x, y) * 0.3
			var a := clampf((0.78 - r) * 2.6, 0.0, 1.0)
			a *= 0.75 + 0.25 * noise.get_noise_2d(x * 3.0 + 300.0, y * 3.0)
			img.set_pixel(x, y, Color(1, 1, 1, clampf(a, 0.0, 1.0)))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
