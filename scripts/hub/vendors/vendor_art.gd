class_name VendorArt
extends RefCounted
## Procedural textures, materials and meshes for Vendor Row. Everything is
## drawn in code (Image + set_pixel) and cached in static dictionaries, so
## each texture/material/mesh is built once and shared by every stall.
##
##   VendorArt.wood(Color, gloss)     lacquered plank wood (grain texture)
##   VendorArt.metal(Color, rough)    brushed metal (streak texture)
##   VendorArt.corrugated(Color)      ridged roof sheet material
##   VendorArt.awning(c1, c2)         striped canvas with weave
##   VendorArt.valance(c1, c2)        scalloped hanging edge (alpha scissor)
##   VendorArt.crate()/cork()/paper() and friends
##   VendorArt.mi(parent, mesh, pos, mat) helper

static var _tex := {}
static var _mats := {}
static var _meshes := {}


# ---------------------------------------------------------------- helpers
static func mi(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.position = pos
	m.rotation = rot
	m.material_override = mat
	parent.add_child(m)
	return m


static func bbox(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, bevel: float = -1.0) -> MeshInstance3D:
	return mi(parent, MeshKit.bevel_box(size, bevel), pos, mat)


static func box_mesh(size: Vector3) -> BoxMesh:
	var key := "box%.3f_%.3f_%.3f" % [size.x, size.y, size.z]
	if not _meshes.has(key):
		var b := BoxMesh.new()
		b.size = size
		_meshes[key] = b
	return _meshes[key]


static func cyl_mesh(r_top: float, r_bot: float, h: float, segs: int = 16) -> CylinderMesh:
	var key := "cyl%.3f_%.3f_%.3f_%d" % [r_top, r_bot, h, segs]
	if not _meshes.has(key):
		var c := CylinderMesh.new()
		c.top_radius = r_top
		c.bottom_radius = r_bot
		c.height = h
		c.radial_segments = segs
		c.rings = 1
		_meshes[key] = c
	return _meshes[key]


## Cylinder without a top cap (bowls, cups, pots you can see into).
static func open_cyl_mesh(r_top: float, r_bot: float, h: float, segs: int = 24) -> CylinderMesh:
	var key := "ocyl%.3f_%.3f_%.3f_%d" % [r_top, r_bot, h, segs]
	if not _meshes.has(key):
		var c := CylinderMesh.new()
		c.top_radius = r_top
		c.bottom_radius = r_bot
		c.height = h
		c.radial_segments = segs
		c.rings = 1
		c.cap_top = false
		_meshes[key] = c
	return _meshes[key]


static func sphere_mesh(r: float, segs: int = 12) -> SphereMesh:
	var key := "sph%.3f_%d" % [r, segs]
	if not _meshes.has(key):
		var s := SphereMesh.new()
		s.radius = r
		s.height = r * 2.0
		s.radial_segments = segs
		s.rings = segs / 2
		_meshes[key] = s
	return _meshes[key]


static func torus_mesh(inner: float, outer: float) -> TorusMesh:
	var key := "tor%.3f_%.3f" % [inner, outer]
	if not _meshes.has(key):
		var t := TorusMesh.new()
		t.inner_radius = inner
		t.outer_radius = outer
		t.rings = 24
		t.ring_segments = 8
		_meshes[key] = t
	return _meshes[key]


static func cyl(parent: Node3D, r: float, h: float, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO, segs: int = 16) -> MeshInstance3D:
	return mi(parent, cyl_mesh(r, r, h, segs), pos, mat, rot)


static func sphere(parent: Node3D, r: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	return mi(parent, sphere_mesh(r), pos, mat)


## Thin rod between two points (cables, struts, chopsticks).
static func rod(parent: Node3D, a: Vector3, b: Vector3, r: float, mat: Material) -> MeshInstance3D:
	var m := mi(parent, cyl_mesh(r, r, 1.0, 6), (a + b) * 0.5, mat)
	var d := b - a
	var len := d.length()
	if len < 0.0001:
		return m
	var y := d / len
	var x := y.cross(Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT).normalized()
	var z := x.cross(y)
	m.basis = Basis(x, y * len, z)
	return m


## Sagging cable through n segments from a to b.
static func cable(parent: Node3D, a: Vector3, b: Vector3, sag: float, r: float, mat: Material, segs: int = 8) -> Array[Vector3]:
	var pts: Array[Vector3] = []
	for i in segs + 1:
		var u := float(i) / segs
		pts.append(a.lerp(b, u) + Vector3(0, -sag * 4.0 * u * (1.0 - u), 0))
	for i in segs:
		rod(parent, pts[i], pts[i + 1], r, mat)
	return pts


static func _std(key: String, build: Callable) -> StandardMaterial3D:
	if not _mats.has(key):
		_mats[key] = build.call()
	return _mats[key]


static func _img_tex(key: String, build: Callable) -> Texture2D:
	if not _tex.has(key):
		var img: Image = build.call()
		img.generate_mipmaps()
		_tex[key] = ImageTexture.create_from_image(img)
	return _tex[key]


static func _hash01(x: int, y: int, s: int) -> float:
	var h := (x * 374761393 + y * 668265263 + s * 2147483647) & 0x7fffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	return float(h & 0xffff) / 65535.0


static func _noise(seed_v: int, freq: float, octaves: int = 3) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = seed_v
	n.frequency = freq
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.fractal_octaves = octaves
	return n


# ------------------------------------------------------------------ wood
## Plank wood albedo: vertical boards with grain streaks, knots and seams.
static func wood_tex() -> Texture2D:
	return _img_tex("wood", func() -> Image:
		var w := 256
		var h := 256
		var img := Image.create(w, h, false, Image.FORMAT_RGB8)
		var n := _noise(11, 0.02, 4)
		var planks := 4
		for y in h:
			for x in w:
				var plank := x * planks / w
				var px := float(x % (w / planks))
				var g := n.get_noise_2d(float(x) * 6.0 + plank * 91.0, float(y) * 0.35)
				var ring := 0.5 + 0.5 * sin((float(x) * 0.9 + g * 18.0 + plank * 7.0))
				var v := 0.72 + 0.16 * ring + 0.1 * g + (_hash01(plank, 0, 3) - 0.5) * 0.18
				if px < 1.5 or px > float(w / planks) - 1.5:
					v *= 0.45   # seam between boards
				img.set_pixel(x, y, Color(v, v * 0.93, v * 0.86))
		# A couple of knots.
		for k in 5:
			var cx := int(_hash01(k, 1, 9) * w)
			var cy := int(_hash01(k, 2, 9) * h)
			for dy in range(-6, 7):
				for dx in range(-4, 5):
					var d := sqrt(float(dx * dx) * 2.0 + float(dy * dy) * 0.6)
					if d < 6.0:
						var px2 := (cx + dx + w) % w
						var py2 := (cy + dy + h) % h
						var c := img.get_pixel(px2, py2)
						img.set_pixel(px2, py2, c.darkened(0.35 * (1.0 - d / 6.0) + 0.1 * sin(d * 2.0)))
		return img)


## Lacquered wood. gloss 0..1 (1 = varnished bar top with clearcoat).
static func wood(c: Color, gloss: float = 0.3, scale: float = 1.0) -> StandardMaterial3D:
	return _std("wood%s_%.2f_%.2f" % [c.to_html(), gloss, scale], func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.albedo_texture = wood_tex()
		m.roughness = lerpf(0.8, 0.25, gloss)
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * scale
		m.normal_enabled = true
		m.normal_texture = wood_normal()
		m.normal_scale = 0.5
		if gloss > 0.6:
			m.clearcoat_enabled = true
			m.clearcoat = 0.8
			m.clearcoat_roughness = 0.15
		return m)


static func wood_normal() -> Texture2D:
	if not _tex.has("wood_n"):
		var img: Image = (wood_tex() as ImageTexture).get_image().duplicate()
		img.clear_mipmaps()
		img.convert(Image.FORMAT_RGBA8)
		img.bump_map_to_normal_map(4.0)
		img.generate_mipmaps()
		_tex["wood_n"] = ImageTexture.create_from_image(img)
	return _tex["wood_n"]


# ----------------------------------------------------------------- metal
## Brushed metal streaks (horizontal) with a few scratches.
static func brushed_tex() -> Texture2D:
	return _img_tex("brushed", func() -> Image:
		var w := 256
		var h := 128
		var img := Image.create(w, h, false, Image.FORMAT_RGB8)
		for y in h:
			var row := 0.82 + 0.1 * _hash01(0, y, 5)
			for x in w:
				var v := row + 0.06 * (_hash01(x / 7, y, 6) - 0.5) + 0.03 * (_hash01(x, y, 2) - 0.5)
				img.set_pixel(x, y, Color(v, v, v))
		for k in 14:
			var x0 := int(_hash01(k, 0, 8) * w)
			var y0 := int(_hash01(k, 1, 8) * h)
			var len := 10 + int(_hash01(k, 2, 8) * 40)
			var slope := _hash01(k, 3, 8) - 0.5
			for i in len:
				var px := (x0 + i) % w
				var py := (y0 + int(i * slope)) % h
				if py < 0:
					py += h
				img.set_pixel(px, py, Color(1, 1, 1))
		return img)


static func metal(c: Color, rough: float = 0.35, metallic: float = 0.6) -> StandardMaterial3D:
	return _std("metal%s_%.2f_%.2f" % [c.to_html(), rough, metallic], func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.albedo_texture = brushed_tex()
		m.metallic = metallic
		m.roughness = rough
		m.metallic_specular = 0.7
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * 2.0
		return m)


## Worn painted steel (grime + dents via SurfaceMats).
static func painted(c: Color, rough: float = 0.6) -> StandardMaterial3D:
	return _std("paint%s_%.2f" % [c.to_html(), rough], func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = rough
		m.metallic = 0.3
		SurfaceMats.detail(m, 0.8, true, 0.4)
		return m)


static func chrome() -> StandardMaterial3D:
	return _std("chrome", func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.9, 0.91, 0.95)
		m.metallic = 0.75
		m.roughness = 0.18
		m.rim_enabled = true
		m.rim = 0.3
		return m)


static func brass() -> StandardMaterial3D:
	return _std("brass", func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.92, 0.7, 0.32)
		m.albedo_texture = brushed_tex()
		m.metallic = 0.65
		m.roughness = 0.3
		m.rim_enabled = true
		m.rim = 0.25
		m.uv1_triplanar = true
		m.uv1_scale = Vector3.ONE * 3.0
		return m)


static func plain(c: Color, rough: float = 0.6, metallic: float = 0.0) -> StandardMaterial3D:
	return _std("plain%s_%.2f_%.2f" % [c.to_html(), rough, metallic], func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = rough
		m.metallic = metallic
		return m)


static func glow(c: Color, energy: float = 2.0) -> StandardMaterial3D:
	return _std("glow%s_%.2f" % [c.to_html(), energy], func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = energy
		return m)


static func glass(c: Color = Color(0.8, 0.9, 1.0, 0.25)) -> StandardMaterial3D:
	return _std("glass%s" % c.to_html(), func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.roughness = 0.05
		m.metallic_specular = 1.0
		m.rim_enabled = true
		m.rim = 0.4
		return m)


static func rubber() -> StandardMaterial3D:
	return plain(Color(0.06, 0.06, 0.07), 0.9)


# ------------------------------------------------------- corrugated roof
## Corrugated sheet mesh: `size.x` across the ridges, `size.z` along them,
## ridge height `amp`. Two-sided via cull disabled in the material.
static func corrugated_mesh(size: Vector2, ridges: int, amp: float = 0.025) -> ArrayMesh:
	var key := "corr%.2f_%.2f_%d_%.3f" % [size.x, size.y, ridges, amp]
	if _meshes.has(key):
		return _meshes[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := ridges * 8
	for i in steps:
		var u0 := float(i) / steps
		var u1 := float(i + 1) / steps
		var x0 := (u0 - 0.5) * size.x
		var x1 := (u1 - 0.5) * size.x
		var y0 := sin(u0 * ridges * TAU) * amp
		var y1 := sin(u1 * ridges * TAU) * amp
		var d0 := cos(u0 * ridges * TAU) * amp * ridges * TAU / size.x
		var d1 := cos(u1 * ridges * TAU) * amp * ridges * TAU / size.x
		var n0 := Vector3(-d0, 1, 0).normalized()
		var n1 := Vector3(-d1, 1, 0).normalized()
		var z0 := -size.y / 2
		var z1 := size.y / 2
		var a := Vector3(x0, y0, z0)
		var b := Vector3(x1, y1, z0)
		var c := Vector3(x1, y1, z1)
		var d := Vector3(x0, y0, z1)
		for v in [[a, n0, Vector2(u0, 0)], [b, n1, Vector2(u1, 0)], [c, n1, Vector2(u1, 1)], [a, n0, Vector2(u0, 0)], [c, n1, Vector2(u1, 1)], [d, n0, Vector2(u0, 1)]]:
			st.set_normal(v[1])
			st.set_uv(v[2])
			st.add_vertex(v[0])
	var m := st.commit()
	_meshes[key] = m
	return m


## Galvanised / rusty corrugated metal: streaky rust running down the sheet.
static func corrugated_tex() -> Texture2D:
	return _img_tex("corr", func() -> Image:
		var w := 128
		var h := 256
		var img := Image.create(w, h, false, Image.FORMAT_RGB8)
		var n := _noise(5, 0.03, 4)
		for y in h:
			for x in w:
				var streak := n.get_noise_2d(float(x) * 3.0, float(y) * 0.15)
				var spots := n.get_noise_2d(float(x) * 1.5 + 300.0, float(y) * 1.5)
				var rust := clampf(streak * 1.6 + spots * 0.8 + float(y) / h * 0.5 - 0.15, 0.0, 1.0)
				var base := Color(0.78, 0.79, 0.8).lerp(Color(0.62, 0.64, 0.66), _hash01(x / 3, y / 40, 1) * 0.4)
				img.set_pixel(x, y, base.lerp(Color(0.55, 0.3, 0.15), rust * 0.85))
		return img)


static func corrugated(tint: Color) -> StandardMaterial3D:
	return _std("corrm%s" % tint.to_html(), func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = tint
		m.albedo_texture = corrugated_tex()
		m.metallic = 0.6
		m.roughness = 0.5
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		return m)


# ------------------------------------------------------------- fabrics
## Striped canvas: alternating stripes with a woven fibre pattern.
static func canvas_tex(c1: Color, c2: Color, stripes: int = 8) -> Texture2D:
	return _img_tex("canvas%s%s%d" % [c1.to_html(), c2.to_html(), stripes], func() -> Image:
		var w := 1024
		var h := 512
		var sw := w / stripes
		# Four row variants (weave parity x running stitch), blitted per row.
		var rows: Array[Image] = []
		for variant in 4:
			var row := Image.create(w, 1, false, Image.FORMAT_RGB8)
			for x in w:
				var c := c1 if (x / sw) % 2 == 0 else c2
				var weave := 0.9 + 0.1 * float((x + variant % 2) % 2)
				var edge := x % sw
				if edge < 3:
					weave *= 0.78   # seam between stripes
				elif edge < 6 and variant >= 2:
					weave *= 0.86   # running stitch
				row.set_pixel(x, 0, c * weave)
			rows.append(row)
		var img := Image.create(w, h, false, Image.FORMAT_RGB8)
		for y in h:
			img.blit_rect(rows[(y / 2) % 2 + 2 * ((y / 4) % 2)], Rect2i(0, 0, w, 1), Vector2i(0, y))
		return img)


static func awning(c1: Color, c2: Color, stripes: int = 8) -> StandardMaterial3D:
	return _std("awn%s%s%d" % [c1.to_html(), c2.to_html(), stripes], func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_texture = canvas_tex(c1, c2, stripes)
		m.roughness = 0.95
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		return m)


static func weave_normal() -> Texture2D:
	if not _tex.has("weave_n"):
		var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
		for y in 64:
			for x in 64:
				var v := 0.5 + 0.5 * sin(float(x) * PI / 2.0) * (1.0 if (y / 4) % 2 == 0 else -1.0)
				img.set_pixel(x, y, Color(v, v, v))
		img.bump_map_to_normal_map(2.0)
		img.generate_mipmaps()
		_tex["weave_n"] = ImageTexture.create_from_image(img)
	return _tex["weave_n"]


## Scalloped valance strip (alpha scissor): stripes plus a bound hem.
static func valance(c1: Color, c2: Color, scallops: int = 8) -> StandardMaterial3D:
	return _std("val%s%s%d" % [c1.to_html(), c2.to_html(), scallops], func() -> StandardMaterial3D:
		var key := "valtex%s%s%d" % [c1.to_html(), c2.to_html(), scallops]
		var tex := _img_tex(key, func() -> Image:
			var w := 512
			var h := 64
			var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
			var sw := float(w) / scallops
			for y in h:
				for x in w:
					var lx := fmod(float(x), sw) / sw - 0.5
					var edge := 30.0 + 30.0 * sqrt(maxf(0.0, 0.25 - lx * lx)) * 2.0
					if float(y) > edge:
						img.set_pixel(x, y, Color(0, 0, 0, 0))
						continue
					var s := int(float(x) / sw) % 2
					var c := c1 if s == 0 else c2
					if float(y) > edge - 4.0 or y < 4:
						c = c1.darkened(0.45)   # bound hem
					var weave := 0.92 + 0.08 * float((x + (y / 2) % 2) % 2)
					img.set_pixel(x, y, Color(c.r * weave, c.g * weave, c.b * weave, 1))
			return img)
		var m := StandardMaterial3D.new()
		m.albedo_texture = tex
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = 0.5
		m.roughness = 0.95
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		return m)


## Noren curtain panel: indigo cloth with a white printed glyph ring.
static func noren(c: Color) -> StandardMaterial3D:
	return _std("noren%s" % c.to_html(), func() -> StandardMaterial3D:
		var tex := _img_tex("norentex%s" % c.to_html(), func() -> Image:
			var w := 128
			var h := 192
			var img := Image.create(w, h, false, Image.FORMAT_RGB8)
			for y in h:
				for x in w:
					var weave := 0.9 + 0.1 * float((x + (y / 2) % 2) % 2)
					var col := c * weave
					# Bowl-and-steam emblem in the lower half.
					var dx := float(x - w / 2)
					var dy := float(y - 120)
					var d := sqrt(dx * dx + dy * dy)
					if (d > 30.0 and d < 36.0 and dy > -4.0) or (absf(dy + 4.0) < 3.0 and absf(dx) < 40.0):
						col = Color(0.95, 0.92, 0.85)
					for sx in [-14, 0, 14]:
						var sy := float(y - 70)
						if sy > -30.0 and sy < 0.0 and absf(dx - sx - sin(sy * 0.25) * 4.0) < 2.5:
							col = Color(0.95, 0.92, 0.85)
					if y < 10:
						col = c.darkened(0.4)
					img.set_pixel(x, y, col)
			return img)
		var m := StandardMaterial3D.new()
		m.albedo_texture = tex
		m.roughness = 0.95
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		return m)


# ------------------------------------------------------------- crates
## Crate side: horizontal slats, frame boards and nail heads.
static func crate_tex() -> Texture2D:
	return _img_tex("crate", func() -> Image:
		var s := 128
		var img := Image.create(s, s, false, Image.FORMAT_RGB8)
		var n := _noise(21, 0.05, 3)
		for y in s:
			for x in s:
				var slat := y / 32
				var g := n.get_noise_2d(float(x) * 0.4, float(y) * 4.0 + slat * 50.0)
				var v := 0.75 + 0.15 * g + (_hash01(slat, 0, 7) - 0.5) * 0.15
				if y % 32 < 2:
					v *= 0.4
				var frame := x < 12 or x >= s - 12
				if frame:
					v = 0.82 + 0.12 * n.get_noise_2d(float(x) * 4.0, float(y) * 0.4)
					if x == 12 or x == s - 13:
						v *= 0.5
				img.set_pixel(x, y, Color(v, v * 0.88, v * 0.72))
		for slat in 4:
			for side in [6, s - 7]:
				var cy := slat * 32 + 16
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						img.set_pixel(side + dx, cy + dy, Color(0.25, 0.24, 0.24))
		return img)


static func crate_mat(tint: Color) -> StandardMaterial3D:
	return _std("crate%s" % tint.to_html(), func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = tint
		m.albedo_texture = crate_tex()
		m.roughness = 0.85
		return m)


## Crate with stencilled text on its plaza-facing side.
static func crate(parent: Node3D, pos: Vector3, size: Vector3, tint: Color, stencil: String = "", rot_y: float = 0.0) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = rot_y
	parent.add_child(root)
	var m := MeshInstance3D.new()
	m.mesh = box_mesh(size)
	m.position.y = size.y / 2
	m.material_override = crate_mat(tint)
	root.add_child(m)
	# Corner battens.
	var dark := crate_mat(tint.darkened(0.25))
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			mi(root, box_mesh(Vector3(0.03, size.y, 0.03)), Vector3(sx * (size.x / 2 - 0.005), size.y / 2, sz * (size.z / 2 - 0.005)), dark)
	if stencil != "":
		var l := Label3D.new()
		l.text = stencil
		l.font_size = 64
		l.pixel_size = size.y * 0.004
		l.modulate = Color(0.12, 0.1, 0.08, 0.8)
		l.outline_size = 0
		l.position = Vector3(-size.x / 2 - 0.003, size.y / 2, 0)
		l.rotation.y = -PI / 2
		l.width = size.z / l.pixel_size
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		root.add_child(l)
	return root


# ------------------------------------------------------- paper & cork
static func cork_tex() -> Texture2D:
	return _img_tex("cork", func() -> Image:
		var s := 256
		var img := Image.create(s, s, false, Image.FORMAT_RGB8)
		for y in s:
			for x in s:
				var r := _hash01(x, y, 13)
				var r2 := _hash01(x / 3, y / 3, 17)
				var v := 0.75 + 0.25 * r2 - (0.35 if r > 0.93 else 0.0) + (0.12 if r < 0.05 else 0.0)
				img.set_pixel(x, y, Color(0.66 * v, 0.47 * v, 0.29 * v))
		return img)


static func cork() -> StandardMaterial3D:
	return _std("cork", func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_texture = cork_tex()
		m.roughness = 1.0
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * 1.5
		m.normal_enabled = true
		m.normal_texture = SurfaceMats.dent_normal()
		m.normal_scale = 0.8
		return m)


## Paper: off-white fibres, faint ruled lines, darkened edges.
static func paper_tex() -> Texture2D:
	return _img_tex("paper", func() -> Image:
		var w := 128
		var h := 160
		var img := Image.create(w, h, false, Image.FORMAT_RGB8)
		var n := _noise(41, 0.04, 3)
		for y in h:
			for x in w:
				var v := 0.95 + 0.04 * n.get_noise_2d(float(x), float(y)) + 0.03 * (_hash01(x, y, 1) - 0.5)
				var c := Color(0.96 * v, 0.92 * v, 0.8 * v)
				if y > 14 and y % 10 == 0 and x > 8 and x < w - 8:
					c = c.lerp(Color(0.55, 0.65, 0.8), 0.25)
				var ed := mini(mini(x, w - 1 - x), mini(y, h - 1 - y))
				if ed < 5:
					c = c.darkened(0.12 * (1.0 - ed / 5.0))
				img.set_pixel(x, y, c)
		return img)


static func paper() -> StandardMaterial3D:
	# Not cached: notes glow individually when finished.
	var m := StandardMaterial3D.new()
	m.albedo_texture = paper_tex()
	m.roughness = 0.9
	return m


# -------------------------------------------------------- floor & misc
## Diamond-plate steel floor.
static func tread_tex() -> Texture2D:
	return _img_tex("tread", func() -> Image:
		var s := 64
		var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
		for y in s:
			for x in s:
				var cx := fmod(float(x), 16.0) - 8.0
				var cy := fmod(float(y + (8 if (x / 16) % 2 == 0 else 0)), 16.0) - 8.0
				var a := (cx + cy) * 0.7071
				var b := (cx - cy) * 0.7071
				var v := 0.0
				if absf(a) < 1.6 and absf(b) < 5.0:
					v = 1.0 - absf(b) / 5.0
				img.set_pixel(x, y, Color(v, v, v))
		img.bump_map_to_normal_map(3.0)
		img.generate_mipmaps()
		return img)


static func tread(c: Color) -> StandardMaterial3D:
	return _std("tread%s" % c.to_html(), func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.metallic = 0.7
		m.roughness = 0.45
		m.normal_enabled = true
		m.normal_texture = tread_tex()
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * 2.0
		SurfaceMats.detail(m, 2.0, true, 0.0)
		m.normal_texture = tread_tex()
		m.normal_scale = 0.8
		m.uv1_scale = Vector3.ONE * 2.0
		return m)


## Price tag card with a punched hole and a string loop (hangs from `pos`).
static func tag(parent: Node3D, pos: Vector3, size: Vector2, card: Color, string_len: float = 0.08) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	parent.add_child(root)
	rod(root, Vector3.ZERO, Vector3(0, -string_len, -size.x * 0.12), 0.0025, plain(Color(0.85, 0.82, 0.7), 0.9))
	var c := mi(root, box_mesh(Vector3(0.006, size.y, size.x)), Vector3(0, -string_len - size.y / 2 + 0.008, 0), plain(card, 0.8))
	c.name = "Card"
	mi(root, cyl_mesh(0.007, 0.007, 0.008, 8), Vector3(-0.002, -string_len, -size.x * 0.12), plain(Color(0.8, 0.7, 0.4), 0.3, 0.9), Vector3(0, 0, PI / 2))
	return root


## Rivet heads along a line (MultiMesh: one draw call).
static func rivets(parent: Node3D, points: Array[Vector3], normal_axis: Vector3, r: float = 0.008) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = sphere_mesh(r, 8)
	mm.instance_count = points.size()
	var b := Basis()
	if normal_axis != Vector3.UP:
		b = Basis(Quaternion(Vector3.UP, normal_axis.normalized()))
	b = b * Basis.from_scale(Vector3(1, 0.45, 1))   # squash along the face normal (local)
	for i in points.size():
		mm.set_instance_transform(i, Transform3D(b, points[i]))
	var m := MultiMeshInstance3D.new()
	m.multimesh = mm
	m.material_override = metal(Color(0.7, 0.68, 0.62), 0.3)
	parent.add_child(m)
	return m


## Pegboard: painted hardboard with a grid of punched holes.
static func pegboard() -> StandardMaterial3D:
	return _std("peg", func() -> StandardMaterial3D:
		var tex := _img_tex("pegtex", func() -> Image:
			var s := 64
			var img := Image.create(s, s, false, Image.FORMAT_RGB8)
			for y in s:
				for x in s:
					var v := 0.9 + 0.05 * (_hash01(x, y, 3) - 0.5)
					var dx := float(x % 16) - 7.5
					var dy := float(y % 16) - 7.5
					var d := sqrt(dx * dx + dy * dy)
					if d < 2.2:
						v = 0.12
					elif d < 3.0:
						v *= 0.8
					img.set_pixel(x, y, Color(0.62 * v, 0.5 * v, 0.38 * v))
			return img)
		var m := StandardMaterial3D.new()
		m.albedo_texture = tex
		m.roughness = 0.85
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * 6.0
		return m)


## Green rubber trade mat with a printed grid and a border line.
static func sell_mat() -> StandardMaterial3D:
	return _std("sellmat", func() -> StandardMaterial3D:
		var tex := _img_tex("selltex", func() -> Image:
			var s := 128
			var img := Image.create(s, s, false, Image.FORMAT_RGB8)
			for y in s:
				for x in s:
					var c := Color(0.1, 0.24, 0.16) * (0.94 + 0.1 * _hash01(x, y, 8))
					if x % 16 == 0 or y % 16 == 0:
						c = c.lerp(Color(0.5, 0.75, 0.55), 0.35)
					if x % 64 == 0 or y % 64 == 0:
						c = c.lerp(Color(0.85, 0.95, 0.85), 0.5)
					img.set_pixel(x, y, c)
			return img)
		var m := StandardMaterial3D.new()
		m.albedo_texture = tex
		m.roughness = 0.75
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * 2.5
		return m)


## Round gauge face: cream dial, black ticks every 10%, red zone at the end.
static func dial() -> StandardMaterial3D:
	return _std("dial", func() -> StandardMaterial3D:
		var tex := _img_tex("dialtex", func() -> Image:
			var s := 128
			var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
			var c := Vector2(63.5, 63.5)
			for y in s:
				for x in s:
					var d := Vector2(x, y) - c
					var r := d.length()
					if r > 63.0:
						img.set_pixel(x, y, Color(0, 0, 0, 0))
						continue
					var col := Color(0.93, 0.9, 0.8)
					if r > 58.0:
						col = Color(0.15, 0.13, 0.1)
					else:
						var ang := atan2(d.x, -d.y)   # 0 at the top, clockwise
						if absf(ang) < 2.2 and r > 44.0 and r < 54.0:
							var step := fmod(absf(ang) + 0.0, 0.22)
							if step < 0.03 or step > 0.19:
								col = Color(0.1, 0.1, 0.1)
							if r > 50.0 and ang > 1.5:
								col = Color(0.75, 0.12, 0.1)
							if r > 50.0 and ang < -1.5:
								col = Color(0.15, 0.5, 0.2)
						if r < 5.0:
							col = Color(0.2, 0.2, 0.2)
					img.set_pixel(x, y, col)
			return img)
		var m := StandardMaterial3D.new()
		m.albedo_texture = tex
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.roughness = 0.3
		return m)
