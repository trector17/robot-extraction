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


## Anti-reflective shop glazing. Keep cases and lamp covers on their
## original materials, and share the same coating across all twelve bays.
static func display_glass() -> StandardMaterial3D:
	return _std("display_glass", func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(0.62, 0.78, 0.8, 0.078)
		m.roughness = 0.42
		m.metallic_specular = 0.095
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


# ============================================================ storefronts
# Facade materials for the freestanding shops: each texture is drawn with
# a matching height image, turned into a normal map, and both are cached.
# All are world-triplanar so a 9 m wall and a 0.3 m pier share the scale.

## Builds (once) an albedo + normal pair. `build` returns [albedo, height].
static func _pair(key: String, build: Callable, strength: float = 3.0) -> void:
	if _tex.has(key):
		return
	var imgs: Array = build.call()
	var alb: Image = imgs[0]
	alb.generate_mipmaps()
	_tex[key] = ImageTexture.create_from_image(alb)
	var hgt: Image = imgs[1]
	hgt.convert(Image.FORMAT_RGBA8)
	hgt.bump_map_to_normal_map(strength)
	hgt.generate_mipmaps()
	_tex[key + "_n"] = ImageTexture.create_from_image(hgt)


static func _surface(key: String, tint: Color, rough: float, scale: float, metallic: float = 0.0, nscale: float = 1.0) -> StandardMaterial3D:
	return _std("surf_%s_%s_%.2f_%.2f_%.2f" % [key, tint.to_html(), rough, scale, metallic], func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = tint
		m.albedo_texture = _tex[key]
		m.normal_enabled = true
		m.normal_texture = _tex[key + "_n"]
		m.normal_scale = nscale
		m.roughness = rough
		m.metallic = metallic
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * scale
		return m)


## Brick: running bond, per-brick colour drift, recessed mortar.
static func brick(tint: Color, scale: float = 0.75) -> StandardMaterial3D:
	_pair("brick", func() -> Array:
		var s := 256
		var alb := Image.create(s, s, false, Image.FORMAT_RGB8)
		var hgt := Image.create(s, s, false, Image.FORMAT_RGB8)
		var n := _noise(61, 0.08, 3)
		for y in s:
			var row := y / 32
			var off := 32 if row % 2 == 1 else 0
			for x in s:
				var bx := ((x + off) % s) / 64
				var lx := (x + off) % 64
				var ly := y % 32
				var mortar := lx < 3 or ly < 3
				var r := _hash01(bx, row, 4)
				var g := n.get_noise_2d(float(x), float(y))
				var c := Color(0.82, 0.8, 0.76) * (0.85 + 0.1 * g)
				var h := 0.2
				if not mortar:
					var v := 0.8 + 0.25 * r + 0.12 * g + 0.08 * (_hash01(x, y, 5) - 0.5)
					c = Color(v, v, v)
					if _hash01(bx, row, 9) > 0.86:
						c = c.darkened(0.3)   # the odd burnt brick
					var edge := mini(mini(lx - 3, 63 - lx), mini(ly - 3, 31 - ly))
					h = 0.75 + 0.15 * g - (0.25 if edge < 1 else 0.0)
				alb.set_pixel(x, y, c)
				hgt.set_pixel(x, y, Color(h, h, h))
		return [alb, hgt], 4.0)
	return _surface("brick", tint, 0.85, scale, 0.0, 1.0)


## Horizontal lap siding: boards with a shadow under each lap and grain.
static func siding(tint: Color, scale: float = 0.6) -> StandardMaterial3D:
	_pair("siding", func() -> Array:
		var s := 256
		var alb := Image.create(s, s, false, Image.FORMAT_RGB8)
		var hgt := Image.create(s, s, false, Image.FORMAT_RGB8)
		var n := _noise(71, 0.02, 4)
		for y in s:
			var board := y / 32
			var ly := float(y % 32) / 32.0
			for x in s:
				var g := n.get_noise_2d(float(x) * 0.25 + board * 70.0, float(y) * 5.0)
				var v := 0.78 + 0.14 * g + (_hash01(board, x / 128, 3) - 0.5) * 0.12
				v *= lerpf(1.0, 0.62, pow(ly, 4.0))   # lap shadow at the bottom
				if y % 32 == 31:
					v *= 0.4
				alb.set_pixel(x, y, Color(v, v, v))
				var h := 0.3 + 0.6 * ly + 0.05 * g
				hgt.set_pixel(x, y, Color(h, h, h))
		return [alb, hgt], 3.0)
	return _surface("siding", tint, 0.55, scale, 0.0, 0.9)


## Plaster/stucco: soft blotches, fine sand grain and a few hairline cracks.
static func stucco(tint: Color, scale: float = 0.5) -> StandardMaterial3D:
	_pair("stucco", func() -> Array:
		var s := 256
		var alb := Image.create(s, s, false, Image.FORMAT_RGB8)
		var hgt := Image.create(s, s, false, Image.FORMAT_RGB8)
		var n := _noise(81, 0.01, 4)
		var f := _noise(82, 0.3, 2)
		for y in s:
			for x in s:
				var b := n.get_noise_2d(float(x), float(y))
				var g := f.get_noise_2d(float(x), float(y))
				var v := 0.9 + 0.08 * b + 0.05 * g
				alb.set_pixel(x, y, Color(v, v, v))
				var h := 0.5 + 0.3 * g + 0.1 * b
				hgt.set_pixel(x, y, Color(h, h, h))
		for k in 4:
			var px := _hash01(k, 0, 83) * s
			var py := _hash01(k, 1, 83) * s
			var ang := _hash01(k, 2, 83) * TAU
			for i in 60:
				ang += (_hash01(k, i, 84) - 0.5) * 0.8
				px += cos(ang)
				py += sin(ang)
				var ix := posmod(int(px), s)
				var iy := posmod(int(py), s)
				alb.set_pixel(ix, iy, alb.get_pixel(ix, iy).darkened(0.3))
				hgt.set_pixel(ix, iy, Color(0.1, 0.1, 0.1))
		return [alb, hgt], 2.5)
	return _surface("stucco", tint, 0.9, scale, 0.0, 0.7)


## Riveted steel panels: seams, rivet rows and rust tears under each rivet.
static func plate(tint: Color, scale: float = 0.5) -> StandardMaterial3D:
	_pair("plate", func() -> Array:
		var s := 256
		var alb := Image.create(s, s, false, Image.FORMAT_RGB8)
		var hgt := Image.create(s, s, false, Image.FORMAT_RGB8)
		var n := _noise(91, 0.02, 4)
		for y in s:
			for x in s:
				var px := x / 128
				var py := y / 128
				var lx := x % 128
				var ly := y % 128
				var g := n.get_noise_2d(float(x), float(y))
				var v := 0.82 + 0.1 * g + (_hash01(px, py, 2) - 0.5) * 0.1
				var h := 0.6
				if lx < 2 or ly < 2:
					v *= 0.35
					h = 0.1
				# Rivets 8 px in from each seam, every 16 px.
				for cc: Vector2 in [Vector2(8, float(ly - ly % 16) + 8.0), Vector2(float(lx - lx % 16) + 8.0, 8)]:
					var d := Vector2(lx, ly).distance_to(cc)
					if d < 3.0:
						v = 0.95 - d * 0.1
						h = 1.0 - d * 0.15
				# Rust tears running down from the rivet line.
				if lx > 4 and ly > 10 and ly < 60 and (lx % 16) > 6 and (lx % 16) < 10:
					var tear := clampf(n.get_noise_2d(float(x) * 4.0, 50.0) * 2.0, 0.0, 1.0) * (1.0 - float(ly - 10) / 50.0)
					alb.set_pixel(x, y, Color(v, v, v).lerp(Color(0.5, 0.3, 0.18), tear * 0.6))
				else:
					alb.set_pixel(x, y, Color(v, v, v))
				hgt.set_pixel(x, y, Color(h, h, h))
		return [alb, hgt], 3.0)
	return _surface("plate", tint, 0.5, scale, 0.45, 0.9)


## Roof shingles: staggered rows of round-bottomed tiles, darker under each lap.
static func shingles(tint: Color, scale: float = 0.8) -> StandardMaterial3D:
	_pair("shingle", func() -> Array:
		var s := 256
		var alb := Image.create(s, s, false, Image.FORMAT_RGB8)
		var hgt := Image.create(s, s, false, Image.FORMAT_RGB8)
		var n := _noise(101, 0.05, 3)
		for y in s:
			var row := y / 32
			var off := 16 if row % 2 == 1 else 0
			for x in s:
				var tx := ((x + off) % s) / 32
				var lx := float((x + off) % 32) - 15.5
				var ly := float(y % 32)
				# Rounded bottom edge: the tile ends lower in its middle.
				var bottom := 31.0 - (lx * lx) / 40.0
				var inside := ly < bottom
				var v := 0.75 + 0.2 * _hash01(tx, row, 6) + 0.08 * n.get_noise_2d(float(x), float(y))
				v *= lerpf(0.65, 1.0, ly / 32.0)
				var h := ly / 32.0
				if not inside:
					v *= 0.45
					h = 0.0
				alb.set_pixel(x, y, Color(v, v, v))
				hgt.set_pixel(x, y, Color(h, h, h))
		return [alb, hgt], 4.0)
	var m := _surface("shingle", tint, 0.6, scale, 0.1, 1.0)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## Street pavers: 2:1 stones in running bond with sandy joints.
static func pavers(tint: Color, scale: float = 0.6) -> StandardMaterial3D:
	_pair("paver", func() -> Array:
		var s := 256
		var alb := Image.create(s, s, false, Image.FORMAT_RGB8)
		var hgt := Image.create(s, s, false, Image.FORMAT_RGB8)
		var n := _noise(111, 0.06, 3)
		for y in s:
			var row := y / 32
			var off := 32 if row % 2 == 1 else 0
			for x in s:
				var bx := ((x + off) % s) / 64
				var lx := (x + off) % 64
				var ly := y % 32
				var g := n.get_noise_2d(float(x), float(y))
				var joint := lx < 2 or ly < 2
				var v := 0.72 + 0.2 * _hash01(bx, row, 12) + 0.08 * g
				var edge := mini(mini(lx - 2, 63 - lx), mini(ly - 2, 31 - ly))
				var h := 0.8 - (0.2 if edge < 2 else 0.0) + 0.05 * g
				if joint:
					v = 0.4
					h = 0.0
				alb.set_pixel(x, y, Color(v, v * 0.98, v * 0.95))
				hgt.set_pixel(x, y, Color(h, h, h))
		return [alb, hgt], 3.0)
	var m := _surface("paver", tint, 0.7, scale, 0.0, 1.0)
	return m


## Arched (Quonset) roof shell: half-ellipse `span` wide and `rise` high,
## extruded `length` along X, with corrugation ripples across the arc.
static func arch_mesh(span: float, rise: float, length: float, ridges: int = 40, amp: float = 0.03) -> ArrayMesh:
	var key := "arch%.2f_%.2f_%.2f_%d_%.3f" % [span, rise, length, ridges, amp]
	if _meshes.has(key):
		return _meshes[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := ridges * 6
	var pts: Array[Vector3] = []
	for i in steps + 1:
		var u := float(i) / steps
		var a := PI * u
		var base := Vector3(0, sin(a) * rise, -cos(a) * span / 2)
		var out := Vector3(0, sin(a) / rise, -cos(a) / (span / 2)).normalized()   # ellipse normal
		pts.append(base + out * sin(u * ridges * TAU) * amp)
	var nrm: Array[Vector3] = []
	for i in steps + 1:
		var t := pts[mini(i + 1, steps)] - pts[maxi(i - 1, 0)]
		var nv := Vector3(0, t.z, -t.y).normalized()
		if nv.dot(Vector3(0, pts[i].y, pts[i].z)) < 0.0:
			nv = -nv
		nrm.append(nv)
	for i in steps:
		var u0 := float(i) / steps
		var u1 := float(i + 1) / steps
		var a0 := pts[i] + Vector3(-length / 2, 0, 0)
		var a1 := pts[i] + Vector3(length / 2, 0, 0)
		var b0 := pts[i + 1] + Vector3(-length / 2, 0, 0)
		var b1 := pts[i + 1] + Vector3(length / 2, 0, 0)
		for v in [[a0, nrm[i], Vector2(u0 * 4.0, 0)], [b0, nrm[i + 1], Vector2(u1 * 4.0, 0)], [b1, nrm[i + 1], Vector2(u1 * 4.0, length / 3.0)],
				[a0, nrm[i], Vector2(u0 * 4.0, 0)], [b1, nrm[i + 1], Vector2(u1 * 4.0, length / 3.0)], [a1, nrm[i], Vector2(u0 * 4.0, length / 3.0)]]:
			st.set_normal(v[1])
			st.set_uv(v[2])
			st.add_vertex(v[0])
	var m := st.commit()
	_meshes[key] = m
	return m


## Half-ellipse end wall for arch_mesh (in the Y-Z plane, facing -X).
static func arch_cap_mesh(span: float, rise: float, segs: int = 24) -> ArrayMesh:
	var key := "archcap%.2f_%.2f_%d" % [span, rise, segs]
	if _meshes.has(key):
		return _meshes[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in segs:
		var a0 := PI * float(i) / segs
		var a1 := PI * float(i + 1) / segs
		var p0 := Vector3(0, sin(a0) * rise, -cos(a0) * span / 2)
		var p1 := Vector3(0, sin(a1) * rise, -cos(a1) * span / 2)
		for p in [Vector3.ZERO, p1, p0]:
			st.set_normal(Vector3.LEFT)
			st.set_uv(Vector2(p.z, -p.y))
			st.add_vertex(p)
		for p in [Vector3.ZERO, p0, p1]:   # both sides (seen from inside too)
			st.set_normal(Vector3.RIGHT)
			st.set_uv(Vector2(p.z, -p.y))
			st.add_vertex(p + Vector3(0.002, 0, 0))
	var m := st.commit()
	_meshes[key] = m
	return m


## A slab mesh instance whose local X/Z axes are given (roof planes etc.).
static func slab(parent: Node3D, mesh: Mesh, center: Vector3, ax: Vector3, az: Vector3, mat: Material) -> MeshInstance3D:
	var m := mi(parent, mesh, center, mat)
	var x := ax.normalized()
	var z := az.normalized()
	m.basis = Basis(x, z.cross(x), z)
	return m


## Measures a label's text in metres (single or multi-line).
static func text_size(l: Label3D) -> Vector2:
	var font: Font = l.font if l.font else ThemeDB.fallback_font
	var sz := font.get_multiline_string_size(l.text, HORIZONTAL_ALIGNMENT_CENTER, -1, l.font_size)
	return (sz + Vector2.ONE * l.outline_size) * l.pixel_size


## Shrinks a label's pixel_size until its text fits inside `box` (metres).
static func fit(l: Label3D, box: Vector2) -> Label3D:
	var sz := text_size(l)
	var k := minf(1.0, minf(box.x / maxf(sz.x, 0.001), box.y / maxf(sz.y, 0.001)))
	l.pixel_size *= k
	return l
