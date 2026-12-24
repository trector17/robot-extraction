class_name BayKit
extends RefCounted
## Shared look for the public Pilot Bay: cached materials, procedural
## textures (hazard stripes, floor panels, corrugated walls, diamond plate,
## stitched leather), chamfered meshes and a few builders (crate model,
## I-beam, cable run, stencil text). Everything is cached so the many pods,
## lockers and beams share meshes and materials.

const HAZARD_Y := Color(0.95, 0.72, 0.1)
const STEEL := Color(0.42, 0.44, 0.48)
const DARK := Color(0.11, 0.115, 0.13)
const BAY_BLUE := Color(0.16, 0.24, 0.36)
const PAINT_ORANGE := Color(0.86, 0.42, 0.12)

static var _mats: Dictionary = {}
static var _tex: Dictionary = {}
static var _meshes: Dictionary = {}


# --------------------------------------------------------------- meshes
static func bevel(size: Vector3, b: float = -1.0) -> Mesh:
	return MeshKit.bevel_box(size, b)


static func cyl(top: float, bottom: float, h: float, seg: int = 16) -> Mesh:
	var key := "c%.3f_%.3f_%.3f_%d" % [top, bottom, h, seg]
	if not _meshes.has(key):
		var c := CylinderMesh.new()
		c.top_radius = top
		c.bottom_radius = bottom
		c.height = h
		c.radial_segments = seg
		c.rings = 1
		_meshes[key] = c
	return _meshes[key]


static func box_mesh(size: Vector3) -> Mesh:
	var key := "b%.3f_%.3f_%.3f" % [size.x, size.y, size.z]
	if not _meshes.has(key):
		var b := BoxMesh.new()
		b.size = size
		_meshes[key] = b
	return _meshes[key]


static func torus(inner: float, outer: float) -> Mesh:
	var key := "t%.3f_%.3f" % [inner, outer]
	if not _meshes.has(key):
		var t := TorusMesh.new()
		t.inner_radius = inner
		t.outer_radius = outer
		t.rings = 24
		t.ring_segments = 10
		_meshes[key] = t
	return _meshes[key]


static func sphere(r: float) -> Mesh:
	var key := "s%.3f" % r
	if not _meshes.has(key):
		var s := SphereMesh.new()
		s.radius = r
		s.height = r * 2.0
		s.radial_segments = 14
		s.rings = 8
		_meshes[key] = s
	return _meshes[key]


static func mi(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.position = pos
	m.rotation = rot
	m.material_override = mat
	parent.add_child(m)
	return m


## Chamfered box.
static func bb(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO, b: float = -1.0) -> MeshInstance3D:
	return mi(parent, bevel(size, b), pos, mat, rot)


## Plain box (thin trims, glow strips).
static func bx(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	return mi(parent, box_mesh(size), pos, mat, rot)


## Chamfered box with collision.
static func solid(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, b: float = -1.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	parent.add_child(body)
	mi(body, bevel(size, b), Vector3.ZERO, mat)
	return body


## Invisible collision box (keeps the pilot out of a prop's footprint).
static func blocker(parent: Node3D, size: Vector3, pos: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	parent.add_child(body)
	return body


## A cylinder between two points (cables, pipes, rails).
static func rod(parent: Node3D, a: Vector3, b: Vector3, r: float, mat: Material) -> MeshInstance3D:
	var d := b - a
	var m := mi(parent, cyl(r, r, 1.0, 10), (a + b) * 0.5, mat)
	m.scale = Vector3(1, d.length(), 1)
	var up := d.normalized()
	if absf(up.dot(Vector3.UP)) > 0.999:
		m.basis = Basis.IDENTITY.scaled(Vector3(1, d.length() * signf(up.y), 1))
	else:
		var x := up.cross(Vector3.UP).normalized()
		var z := x.cross(up).normalized()
		m.basis = Basis(x, up * d.length(), z)
	return m


## A sagging cable through a few points (quadratic droop between a and b).
static func cable(parent: Node3D, a: Vector3, b: Vector3, sag: float, r: float, mat: Material, segs: int = 5) -> void:
	var prev := a
	for i in range(1, segs + 1):
		var t := float(i) / segs
		var p := a.lerp(b, t) + Vector3(0, -sag * 4.0 * t * (1.0 - t), 0)
		rod(parent, prev, p, r, mat)
		prev = p


## Rivets / bolts as one MultiMesh.
static func rivets(parent: Node3D, points: Array, r: float, mat: Material, normal_axis: Vector3 = Vector3.FORWARD) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = cyl(r, r * 1.1, r * 0.7, 8)
	mm.instance_count = points.size()
	var basis := Basis.IDENTITY
	var up := normal_axis.normalized()
	if absf(up.y) < 0.99:
		var x := up.cross(Vector3.UP).normalized()
		basis = Basis(x, up, x.cross(up))
	for i in points.size():
		mm.set_instance_transform(i, Transform3D(basis, points[i]))
	var m := MultiMeshInstance3D.new()
	m.multimesh = mm
	m.material_override = mat
	parent.add_child(m)
	return m


static func label(parent: Node3D, pos: Vector3, text: String, color: Color, size: int = 48, pixel: float = 0.004, rot_y: float = 0.0, outline: int = 8) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = pixel
	l.modulate = color
	l.outline_size = outline
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.position = pos
	l.rotation.y = rot_y
	parent.add_child(l)
	return l


## Label that shrinks its font until the text fits inside max_w x max_h metres.
static func fit_label(parent: Node3D, pos: Vector3, text: String, color: Color, max_w: float, max_h: float, size: int = 48, pixel: float = 0.004, rot_y: float = 0.0, outline: int = 8) -> Label3D:
	var l := label(parent, pos, text, color, size, pixel, rot_y, outline)
	l.font_size = fit_size(text, max_w, max_h, size, pixel)
	l.outline_size = mini(outline, maxi(2, l.font_size / 6))
	return l


## Largest font size <= size whose rendered text fits max_w x max_h metres.
static func fit_size(text: String, max_w: float, max_h: float, size: int = 48, pixel: float = 0.004) -> int:
	var font: Font = ThemeDB.fallback_font
	var s := size
	while s > 8:
		var dim := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, s)
		if dim.x * pixel <= max_w and dim.y * pixel <= max_h:
			break
		s -= 2
	return s


## Painted stencil lettering (no outline, slightly worn look).
static func stencil(parent: Node3D, pos: Vector3, text: String, color: Color, size: int = 64, pixel: float = 0.006, rot: Vector3 = Vector3.ZERO) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = pixel
	l.modulate = color
	l.outline_size = 0
	l.position = pos
	l.rotation = rot
	l.shaded = true
	l.double_sided = false
	parent.add_child(l)
	return l


# ------------------------------------------------------------ materials
static func _cached(key: String, build: Callable) -> StandardMaterial3D:
	if not _mats.has(key):
		_mats[key] = build.call()
	return _mats[key]


static func steel(c: Color = STEEL, rough: float = 0.38) -> StandardMaterial3D:
	return _cached("steel%s%.2f" % [c.to_html(), rough], func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.metallic = 0.75
		m.roughness = rough
		SurfaceMats.detail(m, 0.9, true, 0.25)
		return m)


static func painted(c: Color, rough: float = 0.55) -> StandardMaterial3D:
	return _cached("paint%s%.2f" % [c.to_html(), rough], func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.metallic = 0.25
		m.roughness = rough
		m.clearcoat_enabled = true
		m.clearcoat = 0.3
		SurfaceMats.detail(m, 0.7, true, 0.3)
		return m)


static func chrome() -> StandardMaterial3D:
	return _cached("chrome", func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.78, 0.8, 0.84)
		m.metallic = 1.0
		m.roughness = 0.14
		return m)


static func brushed() -> StandardMaterial3D:
	return _cached("brushed", func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.66, 0.68, 0.72)
		m.metallic = 0.9
		m.roughness = 0.32
		m.albedo_texture = brushed_tex()
		m.uv1_triplanar = true
		m.uv1_scale = Vector3.ONE * 1.4
		return m)


static func rubber(c: Color = Color(0.06, 0.06, 0.065)) -> StandardMaterial3D:
	return _cached("rubber%s" % c.to_html(), func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 0.85
		return m)


## Padded seat leather with a stitched normal map and a soft sheen.
static func leather(c: Color) -> StandardMaterial3D:
	return _cached("leather%s" % c.to_html(), func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 0.42
		m.metallic = 0.0
		m.clearcoat_enabled = true
		m.clearcoat = 0.5
		m.clearcoat_roughness = 0.3
		m.rim_enabled = true
		m.rim = 0.25
		m.normal_enabled = true
		m.normal_texture = stitch_normal()
		m.normal_scale = 0.8
		m.uv1_triplanar = true
		m.uv1_scale = Vector3.ONE * 2.2
		return m)


static func glow(c: Color, e: float = 2.0) -> StandardMaterial3D:
	return _cached("glow%s%.2f" % [c.to_html(), e], func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = e
		return m)


## A fresh (uncached) glow material, for things that pulse individually.
static func glow_own(c: Color, e: float = 2.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = e
	return m


static func glass(c: Color = Color(0.5, 0.8, 1.0, 0.22)) -> StandardMaterial3D:
	return _cached("glass%s" % c.to_html(), func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.metallic = 0.3
		m.roughness = 0.05
		m.metallic_specular = 0.9
		m.rim_enabled = true
		m.rim = 0.4
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		return m)


static func hazard() -> StandardMaterial3D:
	return _cached("hazard", func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_texture = hazard_tex()
		m.roughness = 0.6
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * 1.6
		return m)


## Floor paint decal (lines, boxes): flat, slightly glossy.
static func floor_paint(c: Color) -> StandardMaterial3D:
	return _cached("fpaint%s" % c.to_html(), func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 0.5
		m.albedo_texture = SurfaceMats.grime_tex(false) if PostFX.detail_textures() else null
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * 0.5
		return m)


static func floor_mat() -> StandardMaterial3D:
	return _cached("floor", func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_texture = floor_tex()
		m.normal_enabled = true
		m.normal_texture = floor_normal()
		m.normal_scale = 0.6
		m.roughness = 0.32
		m.metallic = 0.1
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * 0.25   # one texture = 4 m (2 x 2 m slabs)
		return m)


static func wall_mat() -> StandardMaterial3D:
	return _cached("wall", func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.26, 0.29, 0.34)
		m.metallic = 0.45
		m.roughness = 0.5
		m.normal_enabled = true
		m.normal_texture = corrugated_normal()
		m.albedo_texture = SurfaceMats.ENAMEL
		m.normal_scale = 1.4
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * 0.5
		return m)


static func diamond_plate() -> StandardMaterial3D:
	return _cached("diamond", func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.5, 0.52, 0.56)
		m.metallic = 0.85
		m.roughness = 0.3
		m.normal_enabled = true
		m.normal_texture = diamond_normal()
		m.normal_scale = 1.2
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * 2.0
		return m)


# ------------------------------------------------------------- textures
static func _cache_tex(key: String, build: Callable) -> Texture2D:
	if not _tex.has(key):
		_tex[key] = build.call()
	return _tex[key]


static func hazard_tex() -> Texture2D:
	return _cache_tex("hazard", func() -> Texture2D:
		var n := 64
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		var rng := RandomNumberGenerator.new()
		rng.seed = 11
		for y in n:
			for x in n:
				var band := int(floor(float(x + y) / (n / 4.0))) % 2
				var c := HAZARD_Y if band == 0 else Color(0.07, 0.07, 0.08)
				c = c.darkened(rng.randf() * 0.12)
				if rng.randf() < 0.02:
					c = c.lerp(Color(0.4, 0.4, 0.42), 0.6)   # chipped paint
				img.set_pixel(x, y, c)
		var t := ImageTexture.create_from_image(img)
		return t)


static func brushed_tex() -> Texture2D:
	return _cache_tex("brushed", func() -> Texture2D:
		var n := 128
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		var rows: Array[float] = []
		for y in n:
			rows.append(rng.randf_range(0.82, 1.0))
		for y in n:
			for x in n:
				var v := rows[y] * rng.randf_range(0.96, 1.0)
				img.set_pixel(x, y, Color(v, v, v))
		img.generate_mipmaps()
		return ImageTexture.create_from_image(img))


## 2 x 2 m concrete-and-steel floor slabs: seams, a bolt at each corner,
## tyre scuffs and stains. One texture covers 4 m.
static func floor_tex() -> Texture2D:
	return _cache_tex("floor", func() -> Texture2D:
		var n := 256
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		var rng := RandomNumberGenerator.new()
		rng.seed = 23
		var noise := FastNoiseLite.new()
		noise.seed = 4
		noise.frequency = 0.02
		for y in n:
			for x in n:
				var v := 0.27 + noise.get_noise_2d(x, y) * 0.05 + rng.randf() * 0.025
				var c := Color(v, v * 1.01, v * 1.05)
				var sx := x % 128
				var sy := y % 128
				if sx < 2 or sy < 2:
					c = c.darkened(0.55)
				elif sx < 4 or sy < 4:
					c = c.lightened(0.08)
				img.set_pixel(x, y, c)
		# corner bolts
		for cx in [6, 122, 134, 250]:
			for cy in [6, 122, 134, 250]:
				img.fill_rect(Rect2i(cx - 2, cy - 2, 4, 4), Color(0.45, 0.46, 0.48))
		# skid marks and stains
		for i in 14:
			var p := Vector2(rng.randf_range(0, n), rng.randf_range(0, n))
			var d := Vector2.from_angle(rng.randf() * TAU)
			for k in 60:
				var q := p + d * k
				var px := int(q.x) % n
				var py := int(q.y) % n
				if px < 0 or py < 0:
					continue
				var o := img.get_pixel(px, py)
				img.set_pixel(px, py, o.darkened(0.12))
		# Break up the obvious repeating circular stamps. Weather the slabs
		# with soft, uneven patches and a few fine drags in the same direction.
		for i in 7:
			var center := Vector2i(rng.randi_range(16, n - 16), rng.randi_range(16, n - 16))
			var rx := rng.randf_range(6.0, 15.0)
			var ry := rng.randf_range(3.0, 9.0)
			for dy in range(-12, 13):
				for dx in range(-15, 16):
					var p := center + Vector2i(dx, dy)
					var radial := Vector2(dx / rx, dy / ry).length()
					var grime := noise.get_noise_2d(p.x * 7, p.y * 7)
					var weight := clampf(1.0 - radial + 0.43 * grime, 0.0, 1.0)
					if weight > 0.0:
						img.set_pixelv(p, img.get_pixelv(p).darkened(weight * 0.13))
		img.generate_mipmaps()
		return ImageTexture.create_from_image(img))


static func floor_normal() -> Texture2D:
	return _cache_tex("floorn", func() -> Texture2D:
		var n := 256
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for y in n:
			for x in n:
				var sx := x % 128
				var sy := y % 128
				var h := 0.0 if (sx < 3 or sy < 3) else 1.0
				img.set_pixel(x, y, Color(h, h, h))
		img.bump_map_to_normal_map(2.0)
		img.generate_mipmaps()
		return ImageTexture.create_from_image(img))


static func corrugated_normal() -> Texture2D:
	return _cache_tex("corr", func() -> Texture2D:
		var n := 128
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for y in n:
			for x in n:
				var h := 0.5 + 0.5 * sin(float(x) / n * TAU * 8.0)
				img.set_pixel(x, y, Color(h, h, h))
		img.bump_map_to_normal_map(3.0)
		img.generate_mipmaps()
		return ImageTexture.create_from_image(img))


static func diamond_normal() -> Texture2D:
	return _cache_tex("diam", func() -> Texture2D:
		var n := 64
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0))
		for cy in [8, 40]:
			for cx in [8, 40]:
				for k in range(-6, 7):
					for w in range(-1, 2):
						var x: int = (int(cx) + k + n) % n
						var y: int = (int(cy) + k + w + n) % n
						img.set_pixel(x, y, Color(1, 1, 1))
			for cx2 in [24, 56]:
				for k in range(-6, 7):
					for w in range(-1, 2):
						var x2: int = (int(cx2) + k + n) % n
						var y2: int = (int(cy) + 16 - k + w + n) % n
						img.set_pixel(x2, y2, Color(1, 1, 1))
		img.bump_map_to_normal_map(4.0)
		img.generate_mipmaps()
		return ImageTexture.create_from_image(img))


## Quilted padding with stitch lines.
static func stitch_normal() -> Texture2D:
	return _cache_tex("stitch", func() -> Texture2D:
		var n := 64
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for y in n:
			for x in n:
				var dy := absf(float(y % 32) - 16.0) / 16.0
				var h := 1.0 - dy * dy
				if y % 32 == 0:
					h = 0.0
				if y % 32 == 3 and x % 4 < 2:
					h = 0.25   # stitch dashes beside the seam
				img.set_pixel(x, y, Color(h, h, h))
		img.bump_map_to_normal_map(2.5)
		img.generate_mipmaps()
		return ImageTexture.create_from_image(img))


# -------------------------------------------------------------- builders
## Vertical I-beam column (flanges + web + base plate with bolts).
static func ibeam(parent: Node3D, base: Vector3, h: float, w: float = 0.36, along_x: bool = true) -> void:
	var m := painted(Color(0.2, 0.22, 0.26))
	var fl := Vector3(w, h, 0.05) if along_x else Vector3(0.05, h, w)
	var off := Vector3(0, 0, w * 0.45) if along_x else Vector3(w * 0.45, 0, 0)
	bx(parent, fl, base + Vector3(0, h / 2, 0) + off, m)
	bx(parent, fl, base + Vector3(0, h / 2, 0) - off, m)
	bx(parent, Vector3(0.05, h, w * 0.9) if along_x else Vector3(w * 0.9, h, 0.05), base + Vector3(0, h / 2, 0), m)
	bb(parent, Vector3(w + 0.2, 0.05, w + 0.2), base + Vector3(0, 0.025, 0), steel(Color(0.3, 0.31, 0.33)))
	var pts: Array = []
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			pts.append(base + Vector3(sx * (w / 2 + 0.05), 0.06, sz * (w / 2 + 0.05)))
	rivets(parent, pts, 0.025, chrome(), Vector3.UP)
	# hazard wrap at the foot
	bx(parent, Vector3(w + 0.04, 0.5, w + 0.04), base + Vector3(0, 0.3, 0), hazard())


## Locked crate model (no collision, no lights). Returns {root, lid, glow}.
static func crate_model(parent: Node3D, tier: int, scale: float = 1.0) -> Dictionary:
	var root := Node3D.new()
	root.scale = Vector3.ONE * scale
	parent.add_child(root)
	var col := Loot.crate_color(tier)
	var tcol := Loot.tier_color(tier)
	var size := Vector3(0.62, 0.4, 0.44)
	var body := painted(col.darkened(0.1), 0.6)
	bb(root, Vector3(size.x, size.y * 0.72, size.z), Vector3(0, size.y * 0.36, 0), body, Vector3.ZERO, 0.03)
	# Glowing interior, seen when the lid opens.
	bx(root, Vector3(size.x - 0.08, 0.012, size.z - 0.08), Vector3(0, size.y * 0.72 + 0.002, 0), glow(tcol.darkened(0.3), 1.6))
	var lid := Node3D.new()
	lid.position = Vector3(0, size.y * 0.72, size.z / 2)   # hinge at the back top edge
	root.add_child(lid)
	bb(lid, Vector3(size.x + 0.02, size.y * 0.28, size.z + 0.02), Vector3(0, size.y * 0.14, -size.z / 2), painted(col, 0.55), Vector3.ZERO, 0.03)
	# reinforcement bands + corner caps
	var sm := steel(Color(0.3, 0.31, 0.34), 0.35)
	for sx in [-0.21, 0.21]:
		bx(root, Vector3(0.05, size.y * 0.74, size.z + 0.025), Vector3(sx, size.y * 0.36, 0), sm)
		bx(lid, Vector3(0.05, size.y * 0.3, size.z + 0.04), Vector3(sx, size.y * 0.14, -size.z / 2), sm)
	for cx in [-1, 1]:
		for cz in [-1, 1]:
			bb(root, Vector3(0.07, 0.07, 0.07), Vector3(cx * size.x / 2, 0.035, cz * size.z / 2), sm, Vector3.ZERO, 0.012)
	# lock plate with a glowing tier slot
	bb(root, Vector3(0.14, 0.12, 0.03), Vector3(0, size.y * 0.6, -size.z / 2 - 0.01), chrome(), Vector3.ZERO, 0.01)
	var g := bx(root, Vector3(0.08, 0.02, 0.012), Vector3(0, size.y * 0.6, -size.z / 2 - 0.028), glow(tcol, 3.0))
	bx(root, Vector3(size.x * 0.9, 0.02, 0.01), Vector3(0, size.y * 0.15, -size.z / 2 - 0.004), glow(tcol, 1.2))
	stencil(root, Vector3(0.0, size.y * 0.36, -size.z / 2 - 0.006), "T%d" % tier, Color(0.9, 0.88, 0.8), 40, 0.0026, Vector3(0, PI, 0))
	# handles
	for sx2 in [-1, 1]:
		bx(root, Vector3(0.02, 0.04, 0.16), Vector3(sx2 * (size.x / 2 + 0.02), size.y * 0.5, 0), sm)
	return {"root": root, "lid": lid, "glow": g}
