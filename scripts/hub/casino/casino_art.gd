class_name CasinoArt
extends RefCounted
## Shared procedural art for the Lucky Bolt casino: materials (felt, lacquered
## wood, stitched leather, chrome, brass, acrylic, marble, carpet), generated
## textures (all drawn in code at first use and cached statically), a small
## anti-aliased stroke font for printing numbers into textures, and mesh
## helpers (lathe, sweep along a path, rounded slabs) so table parts read as
## shaped objects instead of boxes.

static var _tex: Dictionary = {}
static var _mats: Dictionary = {}
static var _meshes: Dictionary = {}

const GOLD := Color(0.95, 0.75, 0.3)
const STITCH := Color(0.93, 0.84, 0.62)


# ================================================================== font
## Glyph polylines in a 0.6 x 1.0 box (y down). Built once.
static var _glyphs: Dictionary = {}


static func _arc(cx: float, cy: float, rx: float, ry: float, a0: float, a1: float, n: int = 14) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n + 1:
		var a := deg_to_rad(lerpf(a0, a1, float(i) / n))
		pts.append(Vector2(cx + rx * cos(a), cy + ry * sin(a)))
	return pts


static func _pl(pts: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		out.append(p)
	return out


static func _init_glyphs() -> void:
	if not _glyphs.is_empty():
		return
	_glyphs["0"] = [_arc(0.3, 0.5, 0.26, 0.46, 0, 360, 28)]
	_glyphs["1"] = [_pl([Vector2(0.1, 0.22), Vector2(0.34, 0.04), Vector2(0.34, 0.96)]), _pl([Vector2(0.12, 0.96), Vector2(0.54, 0.96)])]
	var two := _arc(0.3, 0.28, 0.25, 0.24, 195, 370, 14)
	two.append(Vector2(0.04, 0.96))
	two.append(Vector2(0.57, 0.96))
	_glyphs["2"] = [two]
	_glyphs["3"] = [_arc(0.29, 0.27, 0.23, 0.23, 200, 450, 14), _arc(0.29, 0.73, 0.27, 0.23, 270, 520, 14)]
	_glyphs["4"] = [_pl([Vector2(0.44, 0.96), Vector2(0.44, 0.04), Vector2(0.03, 0.68), Vector2(0.59, 0.68)])]
	_glyphs["5"] = [_pl([Vector2(0.53, 0.04), Vector2(0.11, 0.04), Vector2(0.07, 0.46)]), _arc(0.3, 0.66, 0.27, 0.3, 228, 505, 16)]
	var six_loop := _arc(0.31, 0.7, 0.26, 0.26, 0, 360, 20)
	var six_stem := _arc(0.56, 0.64, 0.51, 0.6, 250, 180, 10)
	_glyphs["6"] = [six_loop, six_stem]
	_glyphs["7"] = [_pl([Vector2(0.03, 0.04), Vector2(0.57, 0.04), Vector2(0.22, 0.96)])]
	_glyphs["8"] = [_arc(0.3, 0.27, 0.22, 0.22, 0, 360, 20), _arc(0.3, 0.73, 0.27, 0.23, 0, 360, 20)]
	var nine: Array = []
	for pl in [six_loop, six_stem]:
		var f := PackedVector2Array()
		for p in pl:
			f.append(Vector2(0.6 - p.x, 1.0 - p.y))
		nine.append(f)
	_glyphs["9"] = nine
	_glyphs["A"] = [_pl([Vector2(0.02, 0.96), Vector2(0.3, 0.04), Vector2(0.58, 0.96)]), _pl([Vector2(0.12, 0.64), Vector2(0.48, 0.64)])]
	var j_hook := _pl([Vector2(0.46, 0.04), Vector2(0.46, 0.7)])
	j_hook.append_array(_arc(0.27, 0.7, 0.19, 0.26, 0, 165, 10))
	_glyphs["J"] = [_pl([Vector2(0.22, 0.04), Vector2(0.58, 0.04)]), j_hook]
	_glyphs["Q"] = [_arc(0.3, 0.48, 0.27, 0.44, 0, 360, 28), _pl([Vector2(0.34, 0.7), Vector2(0.6, 1.0)])]
	_glyphs["K"] = [_pl([Vector2(0.06, 0.04), Vector2(0.06, 0.96)]), _pl([Vector2(0.57, 0.04), Vector2(0.06, 0.62)]), _pl([Vector2(0.24, 0.46), Vector2(0.58, 0.96)])]


## Width of `text` at `height` pixels.
static func text_width(text: String, height: float) -> float:
	var n := text.length()
	return height * (0.6 * n + 0.14 * maxf(0.0, n - 1))


## Draws `text` centred on `center` (pixels) into `img`, anti-aliased.
## `stroke` is the line width as a fraction of the height. `flip` turns it
## 180 degrees about the centre (card indices at the bottom corner).
static func draw_text(img: Image, text: String, center: Vector2, height: float, col: Color, stroke: float = 0.13, flip: bool = false) -> void:
	_init_glyphs()
	var segs: Array[Vector4] = []
	var w := text_width(text, height)
	var x0 := center.x - w / 2.0
	var y0 := center.y - height / 2.0
	for i in text.length():
		var ch := text.substr(i, 1)
		if not _glyphs.has(ch):
			continue
		var gx := x0 + i * height * 0.74
		for pl in _glyphs[ch]:
			var line: PackedVector2Array = pl
			for k in line.size() - 1:
				var a := Vector2(gx + line[k].x * height, y0 + line[k].y * height)
				var b := Vector2(gx + line[k + 1].x * height, y0 + line[k + 1].y * height)
				if flip:
					a = center * 2.0 - a
					b = center * 2.0 - b
				segs.append(Vector4(a.x, a.y, b.x, b.y))
	_draw_segments(img, segs, height * stroke, col)


## Strokes line segments (x0, y0, x1, y1) of width `width` pixels.
static func _draw_segments(img: Image, segs: Array[Vector4], width: float, col: Color) -> void:
	if segs.is_empty():
		return
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for s in segs:
		lo = Vector2(minf(lo.x, minf(s.x, s.z)), minf(lo.y, minf(s.y, s.w)))
		hi = Vector2(maxf(hi.x, maxf(s.x, s.z)), maxf(hi.y, maxf(s.y, s.w)))
	var pad := width + 2.0
	var xa := clampi(int(lo.x - pad), 0, img.get_width() - 1)
	var xb := clampi(int(hi.x + pad), 0, img.get_width() - 1)
	var ya := clampi(int(lo.y - pad), 0, img.get_height() - 1)
	var yb := clampi(int(hi.y + pad), 0, img.get_height() - 1)
	var half := width * 0.5
	for y in range(ya, yb + 1):
		for x in range(xa, xb + 1):
			var p := Vector2(x + 0.5, y + 0.5)
			var d := INF
			for s in segs:
				var a := Vector2(s.x, s.y)
				var ab := Vector2(s.z, s.w) - a
				var t := 0.0
				var l2 := ab.length_squared()
				if l2 > 0.0001:
					t = clampf((p - a).dot(ab) / l2, 0.0, 1.0)
				d = minf(d, p.distance_to(a + ab * t))
			var cov := clampf(half - d + 0.5, 0.0, 1.0) * col.a
			if cov > 0.0:
				var old := img.get_pixel(x, y)
				var c := old.lerp(Color(col.r, col.g, col.b, 1.0), cov)
				c.a = maxf(old.a, cov)
				img.set_pixel(x, y, c)


## Fills a disc (anti-aliased) into `img`.
static func fill_circle(img: Image, c: Vector2, r: float, col: Color) -> void:
	for y in range(maxi(0, int(c.y - r - 1)), mini(img.get_height(), int(c.y + r + 2))):
		for x in range(maxi(0, int(c.x - r - 1)), mini(img.get_width(), int(c.x + r + 2))):
			var cov := clampf(r - Vector2(x + 0.5, y + 0.5).distance_to(c) + 0.5, 0.0, 1.0) * col.a
			if cov > 0.0:
				var old := img.get_pixel(x, y)
				var nc := old.lerp(Color(col.r, col.g, col.b, 1.0), cov)
				nc.a = maxf(old.a, cov)
				img.set_pixel(x, y, nc)


## Fills a convex/concave polygon (even-odd, 2x2 supersampled).
static func fill_poly(img: Image, poly: PackedVector2Array, col: Color) -> void:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in poly:
		lo = lo.min(p)
		hi = hi.max(p)
	for y in range(maxi(0, int(lo.y) - 1), mini(img.get_height(), int(hi.y) + 2)):
		for x in range(maxi(0, int(lo.x) - 1), mini(img.get_width(), int(hi.x) + 2)):
			var hits := 0
			for sy in 2:
				for sx in 2:
					if Geometry2D.is_point_in_polygon(Vector2(x + 0.25 + sx * 0.5, y + 0.25 + sy * 0.5), poly):
						hits += 1
			if hits > 0:
				var cov := hits / 4.0 * col.a
				var old := img.get_pixel(x, y)
				var nc := old.lerp(Color(col.r, col.g, col.b, 1.0), cov)
				nc.a = maxf(old.a, cov)
				img.set_pixel(x, y, nc)


# ================================================================ noise
## Seamless 2D noise: samples 3D noise on a torus so both axes wrap.
static func torus_noise(n: FastNoiseLite, x: float, y: float, w: float, h: float, scale: float = 1.0) -> float:
	var u := x / w * TAU
	var v := y / h * TAU
	var big := w / TAU * scale
	var small := h / TAU * scale * 0.5
	var rr := big + small * cos(v)
	return n.get_noise_3d(rr * cos(u), rr * sin(u), small * sin(v))


static func _noise_tex(freq: float, ramp_lo: float, ramp_hi: float, normal: bool, bump: float, seed_v: int, size: int = 256, cellular: bool = false) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_CELLULAR if cellular else FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = 3
	n.seed = seed_v
	var t := NoiseTexture2D.new()
	t.width = size
	t.height = size
	t.seamless = true
	t.noise = n
	t.generate_mipmaps = true
	if normal:
		t.as_normal_map = true
		t.bump_strength = bump
	else:
		var g := Gradient.new()
		g.set_color(0, Color(ramp_lo, ramp_lo, ramp_lo))
		g.set_color(1, Color(ramp_hi, ramp_hi, ramp_hi))
		t.color_ramp = g
	return t


static func _cached_tex(key: String, build: Callable) -> Texture2D:
	if not _tex.has(key):
		_tex[key] = build.call()
	return _tex[key]


static func _image_tex(img: Image, mips: bool = true) -> ImageTexture:
	if mips:
		img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# ============================================================ materials
static func _cached_mat(key: String, build: Callable) -> StandardMaterial3D:
	if not _mats.has(key):
		_mats[key] = build.call()
	return _mats[key]


## Matte felt with a fibre texture and fine normal noise (world triplanar so
## neighbouring pieces line up).
static func felt(col: Color) -> StandardMaterial3D:
	return _cached_mat("felt" + col.to_html(), func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.albedo_texture = _cached_tex("felt_a", func() -> Texture2D: return _noise_tex(0.09, 0.78, 1.08, false, 0.0, 515))
		m.normal_enabled = true
		m.normal_texture = _cached_tex("felt_n", func() -> Texture2D: return _noise_tex(0.32, 0, 0, true, 2.5, 516))
		m.normal_scale = 0.45
		m.roughness = 1.0
		m.metallic_specular = 0.25
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * 2.2
		return m)


## Glossy lacquered wood: generated grain under a clear coat.
static func wood(col: Color, gloss: bool = true, scale: float = 1.6) -> StandardMaterial3D:
	return _cached_mat("wood%s%s%.2f" % [col.to_html(), gloss, scale], func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.albedo_texture = wood_tex()
		m.roughness = 0.32 if gloss else 0.6
		if gloss:
			m.clearcoat_enabled = true
			m.clearcoat = 0.8
			m.clearcoat_roughness = 0.12
		m.uv1_triplanar = true
		m.uv1_scale = Vector3.ONE * scale
		return m)


static func wood_tex() -> Texture2D:
	return _cached_tex("wood", func() -> Texture2D:
		var w := 256
		var h := 256
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = 0.012
		n.fractal_octaves = 3
		n.seed = 1234
		var f := FastNoiseLite.new()
		f.noise_type = FastNoiseLite.TYPE_VALUE
		f.frequency = 0.3
		f.seed = 77
		var img := Image.create(w, h, false, Image.FORMAT_RGB8)
		for y in h:
			for x in w:
				var p := torus_noise(n, x, y, w, h, 0.9)
				var g := y / float(h) * 9.0 * TAU + p * 4.5
				var ring := 0.5 + 0.5 * sin(g)
				var v := 0.72 + 0.24 * pow(ring, 2.5) + torus_noise(f, x, y * 0.15, w, h * 0.15, 1.0) * 0.05
				img.set_pixel(x, y, Color(v * 1.04, v, v * 0.94))
		return _image_tex(img))


## Leather with a pebbled normal map and soft sheen.
static func leather(col: Color) -> StandardMaterial3D:
	return _cached_mat("leather" + col.to_html(), func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.normal_enabled = true
		m.normal_texture = _cached_tex("leather_n", func() -> Texture2D: return _noise_tex(0.12, 0, 0, true, 4.0, 88, 256, true))
		m.normal_scale = 0.5
		m.roughness = 0.42
		m.clearcoat_enabled = true
		m.clearcoat = 0.35
		m.clearcoat_roughness = 0.35
		m.uv1_triplanar = true
		m.uv1_scale = Vector3.ONE * 3.0
		return m)


## Leather for sweep() tubes: the texture carries two rows of stitching
## along the length (u runs along the tube, v around it).
static func leather_stitched(col: Color) -> StandardMaterial3D:
	return _cached_mat("leatherst" + col.to_html(), func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		var pair := _stitch_textures(col)
		m.albedo_texture = pair[0]
		m.normal_enabled = true
		m.normal_texture = pair[1]
		m.normal_scale = 0.8
		m.roughness = 0.4
		m.clearcoat_enabled = true
		m.clearcoat = 0.4
		m.clearcoat_roughness = 0.3
		return m)


static func _stitch_textures(col: Color) -> Array:
	var w := 128
	var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var hgt := Image.create(w, h, false, Image.FORMAT_RGB8)
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_CELLULAR
	n.frequency = 0.09
	n.seed = 5
	for y in h:
		for x in w:
			var pebble := torus_noise(n, x, y, w, h, 1.0)
			var c := col * (0.92 + pebble * 0.08)
			var e := 0.5 + pebble * 0.12
			# Seam grooves and stitch dashes at v = 0.2 and 0.8 (the upper
			# shoulders of the tube profile, which starts at the bottom).
			for row in [0.3, 0.7]:
				var dy := absf(y - row * h)
				if dy < 2.5:
					e -= 0.3 * (1.0 - dy / 2.5)
					c = c.darkened(0.25 * (1.0 - dy / 2.5))
				var sy := absf(y - (row + (0.045 if row < 0.5 else -0.045)) * h)
				if sy < 1.6 and (x % 16) < 10:
					c = STITCH.lerp(c, sy / 1.6 * 0.5)
					e += 0.25
			c.a = 1.0
			img.set_pixel(x, y, c)
			hgt.set_pixel(x, y, Color(e, e, e))
	hgt.bump_map_to_normal_map(6.0)
	return [_image_tex(img), _image_tex(hgt)]


static func chrome() -> StandardMaterial3D:
	return _cached_mat("chrome", func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.86, 0.88, 0.92)
		m.metallic = 0.9
		m.roughness = 0.14
		m.metallic_specular = 0.8
		m.rim_enabled = true
		m.rim = 0.35
		m.rim_tint = 0.2
		return m)


static func brass(shine: float = 1.0) -> StandardMaterial3D:
	return _cached_mat("brass%.2f" % shine, func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.95, 0.74, 0.34)
		m.metallic = 0.85
		m.roughness = lerpf(0.5, 0.18, shine)
		m.metallic_specular = 0.8
		m.rim_enabled = true
		m.rim = 0.25
		m.rim_tint = 0.6
		return m)


static func brushed() -> StandardMaterial3D:
	return _cached_mat("brushed", func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.75, 0.77, 0.8)
		m.metallic = 0.85
		m.roughness = 0.32
		m.albedo_texture = _cached_tex("brushed", func() -> Texture2D:
			var img := Image.create(256, 64, false, Image.FORMAT_RGB8)
			var f := FastNoiseLite.new()
			f.noise_type = FastNoiseLite.TYPE_VALUE
			f.frequency = 0.9
			f.seed = 3
			for y in 64:
				var row := 0.88 + f.get_noise_1d(y * 1.0) * 0.1
				for x in 256:
					var v := row + torus_noise(f, x * 0.04, y, 256 * 0.04, 64, 1.0) * 0.05
					img.set_pixel(x, y, Color(v, v, v))
			return _image_tex(img))
		m.uv1_triplanar = true
		m.uv1_scale = Vector3.ONE * 4.0
		return m)


## Clear acrylic / glass.
static func glass(tint: Color = Color(0.8, 0.9, 1.0, 0.18)) -> StandardMaterial3D:
	return _cached_mat("glass" + tint.to_html(), func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = tint
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.roughness = 0.04
		m.metallic_specular = 1.0
		m.rim_enabled = true
		m.rim = 0.6
		m.rim_tint = 0.0
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		return m)


static func plastic(col: Color, rough: float = 0.3) -> StandardMaterial3D:
	return _cached_mat("plastic%s%.2f" % [col.to_html(), rough], func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.roughness = rough
		m.clearcoat_enabled = true
		m.clearcoat = 0.5
		m.clearcoat_roughness = 0.15
		return m)


static func glow(col: Color, energy: float = 2.0) -> StandardMaterial3D:
	return _cached_mat("glow%s%.2f" % [col.to_html(), energy], func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = energy
		return m)


## Polished marble (veined, glossy).
static func marble(col: Color = Color(0.92, 0.9, 0.86)) -> StandardMaterial3D:
	return _cached_mat("marble" + col.to_html(), func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.albedo_texture = _cached_tex("marble", func() -> Texture2D:
			var w := 256
			var n := FastNoiseLite.new()
			n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
			n.frequency = 0.01
			n.fractal_octaves = 5
			n.seed = 2024
			var img := Image.create(w, w, false, Image.FORMAT_RGB8)
			for y in w:
				for x in w:
					var t := torus_noise(n, x, y, w, w, 1.0)
					var vein := absf(sin((x + y) / float(w) * TAU * 2.0 + t * 7.0))
					var v := 1.0 - 0.45 * pow(1.0 - vein, 10.0) - 0.08 * (0.5 + t * 0.5)
					img.set_pixel(x, y, Color(v, v * 0.985, v * 0.96))
			return _image_tex(img))
		m.roughness = 0.12
		m.clearcoat_enabled = true
		m.clearcoat = 1.0
		m.clearcoat_roughness = 0.05
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * 0.6
		return m)


## Patterned casino carpet: a repeating gold/teal medallion on burgundy.
static func carpet(base: Color) -> StandardMaterial3D:
	return _cached_mat("carpet" + base.to_html(), func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_texture = _carpet_tex(base)
		m.normal_enabled = true
		m.normal_texture = _cached_tex("felt_n", func() -> Texture2D: return _noise_tex(0.32, 0, 0, true, 2.5, 516))
		m.normal_scale = 0.6
		m.roughness = 1.0
		m.metallic_specular = 0.2
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * 0.8
		return m)


static func _carpet_tex(base: Color) -> Texture2D:
	return _cached_tex("carpet" + base.to_html(), func() -> Texture2D:
		var s := 256
		var img := Image.create(s, s, false, Image.FORMAT_RGB8)
		var f := FastNoiseLite.new()
		f.noise_type = FastNoiseLite.TYPE_VALUE
		f.frequency = 0.6
		f.seed = 9
		var gold := Color(0.6, 0.42, 0.16)
		var teal := Color(0.05, 0.25, 0.28)
		var dark := base.darkened(0.45)
		for y in s:
			for x in s:
				# Two motif cells per axis (128 px each), offset diamond grid.
				var cx := fposmod(x, 128.0) - 64.0
				var cy := fposmod(y, 128.0) - 64.0
				var d := absf(cx) + absf(cy)            # diamond distance
				var r := sqrt(cx * cx + cy * cy)
				var c := base
				if d > 60.0:
					c = dark
				if absf(d - 56.0) < 2.2:
					c = gold
				if absf(r - 22.0) < 2.0:
					c = gold
				if r < 14.0:
					c = teal
				if r < 6.0:
					c = gold
				# Little stars on the diamond corners.
				var ex := fposmod(x + 64.0, 128.0) - 64.0
				var ey := fposmod(y + 64.0, 128.0) - 64.0
				if absf(ex) + absf(ey) < 9.0 and (absf(ex) < 2.0 or absf(ey) < 2.0):
					c = teal.lightened(0.2)
				# Petals around the medallion.
				var ang := atan2(cy, cx)
				if r > 28.0 and r < 44.0 and absf(sin(ang * 4.0)) * (44.0 - r) > 7.0:
					c = c.lerp(teal, 0.85)
				var k := 0.9 + torus_noise(f, x, y, s, s, 1.0) * 0.12
				img.set_pixel(x, y, Color(c.r * k, c.g * k, c.b * k))
		return _image_tex(img))


## Dark wall panelling with a vertical satin stripe (used with triplanar).
static func wall_panel(col: Color) -> StandardMaterial3D:
	return _cached_mat("wallp" + col.to_html(), func() -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.albedo_texture = _cached_tex("damask", func() -> Texture2D:
			var s := 128
			var img := Image.create(s, s, false, Image.FORMAT_RGB8)
			for y in s:
				for x in s:
					var cx := fposmod(x, 64.0) - 32.0
					var cy := fposmod(y, 64.0) - 32.0
					var ang := atan2(cy, cx)
					var r := sqrt(cx * cx + cy * cy)
					var v := 0.86
					if absf(r - (14.0 + 6.0 * cos(ang * 4.0))) < 1.6:
						v = 1.0
					if absf(absf(cx) + absf(cy) - 30.0) < 1.0:
						v = 0.95
					img.set_pixel(x, y, Color(v, v, v))
			return _image_tex(img))
		m.roughness = 0.6
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE * 1.2
		return m)


# =============================================================== meshes
## Lathe: revolves `profile` (Vector2(radius, y) points, bottom to top or any
## order) around +Y. Normals are smooth along the profile unless a point is
## repeated (a crease). UV: u = angle, v = profile length.
static func lathe(profile: PackedVector2Array, segs: int = 24, key: String = "") -> ArrayMesh:
	if key != "" and _meshes.has(key):
		return _meshes[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := profile.size()
	# Profile normals per segment (pointing outward = right of travel when
	# going from bottom to top with radius on +x).
	var seg_n: Array[Vector2] = []
	var lens: Array[float] = [0.0]
	for i in n - 1:
		var d := profile[i + 1] - profile[i]
		seg_n.append(Vector2(d.y, -d.x).normalized() if d.length() > 0.00001 else Vector2.ZERO)
		lens.append(lens[i] + d.length())
	var total := maxf(lens[n - 1], 0.0001)
	for i in n - 1:
		var a := profile[i]
		var b := profile[i + 1]
		if a.distance_to(b) < 0.00001:
			continue
		var na := seg_n[i]
		var nb := seg_n[i]
		if i > 0 and seg_n[i - 1] != Vector2.ZERO and seg_n[i - 1].dot(na) > 0.5:
			na = (na + seg_n[i - 1]).normalized()
		if i < n - 2 and seg_n[i + 1] != Vector2.ZERO and seg_n[i + 1].dot(nb) > 0.5:
			nb = (nb + seg_n[i + 1]).normalized()
		for k in segs:
			var t0 := TAU * k / segs
			var t1 := TAU * (k + 1) / segs
			var p := [
				Vector3(cos(t0) * a.x, a.y, sin(t0) * a.x), Vector3(cos(t1) * a.x, a.y, sin(t1) * a.x),
				Vector3(cos(t1) * b.x, b.y, sin(t1) * b.x), Vector3(cos(t0) * b.x, b.y, sin(t0) * b.x)]
			var nn := [
				Vector3(cos(t0) * na.x, na.y, sin(t0) * na.x), Vector3(cos(t1) * na.x, na.y, sin(t1) * na.x),
				Vector3(cos(t1) * nb.x, nb.y, sin(t1) * nb.x), Vector3(cos(t0) * nb.x, nb.y, sin(t0) * nb.x)]
			var uv := [Vector2(float(k) / segs, lens[i] / total), Vector2(float(k + 1) / segs, lens[i] / total),
				Vector2(float(k + 1) / segs, lens[i + 1] / total), Vector2(float(k) / segs, lens[i + 1] / total)]
			_tri_n(st, p[0], p[1], p[2], nn[0], nn[1], nn[2], uv[0], uv[1], uv[2])
			_tri_n(st, p[0], p[2], p[3], nn[0], nn[2], nn[3], uv[0], uv[2], uv[3])
	var m := st.commit()
	if key != "":
		_meshes[key] = m
	return m


## Sweeps an elliptical (or rounded-rectangle) profile along a path in the XZ
## plane. `w` is the width across the path, `h` the height; the profile is
## centred on the path at its y. u = metres along the path * u_scale, v goes
## around the profile starting at the bottom. `closed` joins the ends.
static func sweep(path: PackedVector3Array, w: float, h: float, closed: bool = false, prof_segs: int = 12, u_scale: float = 4.0, squareness: float = 0.0) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := path.size()
	var prof: Array[Vector2] = []     # (side, up) offsets
	var pnorm: Array[Vector2] = []
	for j in prof_segs + 1:
		var a := -PI / 2 + TAU * j / prof_segs
		var c := cos(a)
		var s := sin(a)
		# Superellipse blend toward a rounded rectangle.
		var e := 1.0 / (1.0 + squareness * 3.0)
		var cx := signf(c) * pow(absf(c), e)
		var sy := signf(s) * pow(absf(s), e)
		prof.append(Vector2(cx * w * 0.5, sy * h * 0.5))
		var nrm := Vector2(signf(c) * pow(absf(c), 2.0 - e) / (w * 0.5), signf(s) * pow(absf(s), 2.0 - e) / (h * 0.5))
		pnorm.append(nrm.normalized() if nrm.length() > 0.0 else Vector2(c, s))
	var sides: Array[Vector3] = []
	var dist: Array[float] = [0.0]
	for i in n:
		var prev := path[i - 1] if (i > 0 or closed) else path[i]
		var next := path[(i + 1) % n] if (i < n - 1 or closed) else path[i]
		var tng := (next - prev)
		tng.y = 0.0
		tng = tng.normalized()
		sides.append(Vector3(-tng.z, 0, tng.x))
		if i > 0:
			dist.append(dist[i - 1] + path[i].distance_to(path[i - 1]))
	var count := n if closed else n - 1
	for i in count:
		var i2 := (i + 1) % n
		var d0 := dist[i] * u_scale
		var d1 := (dist[i] + path[i].distance_to(path[i2])) * u_scale
		for j in prof_segs:
			var q := [
				path[i] + sides[i] * prof[j].x + Vector3.UP * prof[j].y,
				path[i2] + sides[i2] * prof[j].x + Vector3.UP * prof[j].y,
				path[i2] + sides[i2] * prof[j + 1].x + Vector3.UP * prof[j + 1].y,
				path[i] + sides[i] * prof[j + 1].x + Vector3.UP * prof[j + 1].y]
			var nq := [
				(sides[i] * pnorm[j].x + Vector3.UP * pnorm[j].y).normalized(),
				(sides[i2] * pnorm[j].x + Vector3.UP * pnorm[j].y).normalized(),
				(sides[i2] * pnorm[j + 1].x + Vector3.UP * pnorm[j + 1].y).normalized(),
				(sides[i] * pnorm[j + 1].x + Vector3.UP * pnorm[j + 1].y).normalized()]
			var v0 := float(j) / prof_segs
			var v1 := float(j + 1) / prof_segs
			var uv := [Vector2(d0, v0), Vector2(d1, v0), Vector2(d1, v1), Vector2(d0, v1)]
			_tri_n(st, q[0], q[1], q[2], nq[0], nq[1], nq[2], uv[0], uv[1], uv[2])
			_tri_n(st, q[0], q[2], q[3], nq[0], nq[2], nq[3], uv[0], uv[2], uv[3])
	if not closed:
		# Cap the ends with fans.
		for e in [0, n - 1]:
			var c0 := path[e]
			var out := (path[e] - path[1 if e == 0 else n - 2]).normalized()
			for j in prof_segs:
				var a := path[e] + sides[e] * prof[j].x + Vector3.UP * prof[j].y
				var b := path[e] + sides[e] * prof[j + 1].x + Vector3.UP * prof[j + 1].y
				_tri_n(st, c0, a, b, out, out, out, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
	return st.commit()


## Points along an arc around `center` (XZ plane) from angle a0 to a1, using
## the same convention as the blackjack table (x = cos, z = sin).
static func arc_path(center: Vector3, r: float, a0: float, a1: float, segs: int) -> PackedVector3Array:
	var pts := PackedVector3Array()
	for k in segs + 1:
		var a := lerpf(a0, a1, float(k) / segs)
		pts.append(center + Vector3(cos(a) * r, 0, sin(a) * r))
	return pts


## Rounded rectangle path (closed, XZ plane) centred on `center`.
static func rrect_path(center: Vector3, size: Vector2, r: float, corner_segs: int = 6) -> PackedVector3Array:
	var pts := PackedVector3Array()
	var hx := size.x / 2 - r
	var hz := size.y / 2 - r
	var corners := [Vector2(hx, hz), Vector2(-hx, hz), Vector2(-hx, -hz), Vector2(hx, -hz)]
	for c in 4:
		for k in corner_segs + 1:
			var a := c * PI / 2 + PI / 2 * k / corner_segs
			var cc: Vector2 = corners[c]
			pts.append(center + Vector3(cc.x + cos(a) * r, 0, cc.y + sin(a) * r))
	return pts


## Slab with rounded corners in XZ (w x d), height h, base at y = 0.
## Surfaces: 0 = top (planar UV 0..1 over the footprint), 1 = bottom,
## 2 = sides. Cached by size.
static func rounded_slab(w: float, d: float, h: float, r: float, corner_segs: int = 5) -> ArrayMesh:
	var key := "rs%.4f_%.4f_%.4f_%.4f_%d" % [w, d, h, r, corner_segs]
	if _meshes.has(key):
		return _meshes[key]
	var outline := PackedVector2Array()
	var hx := w / 2 - r
	var hz := d / 2 - r
	var corners := [Vector2(hx, hz), Vector2(-hx, hz), Vector2(-hx, -hz), Vector2(hx, -hz)]
	for c in 4:
		for k in corner_segs + 1:
			var a := c * PI / 2 + PI / 2 * k / corner_segs
			var cc: Vector2 = corners[c]
			outline.append(Vector2(cc.x + cos(a) * r, cc.y + sin(a) * r))
	var m := ArrayMesh.new()
	for surf in 3:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var n := outline.size()
		if surf < 2:
			var y := h if surf == 0 else 0.0
			var nrm := Vector3.UP if surf == 0 else Vector3.DOWN
			var cuv := Vector2(0.5, 0.5)
			for i in n:
				var a := outline[i]
				var b := outline[(i + 1) % n]
				var uva := Vector2(a.x / w + 0.5, a.y / d + 0.5)
				var uvb := Vector2(b.x / w + 0.5, b.y / d + 0.5)
				if surf == 1:
					uva.x = 1.0 - uva.x
					uvb.x = 1.0 - uvb.x
					cuv.x = 0.5
				_tri_n(st, Vector3(0, y, 0), Vector3(a.x, y, a.y), Vector3(b.x, y, b.y), nrm, nrm, nrm, cuv, uva, uvb)
		else:
			for i in n:
				var a := outline[i]
				var b := outline[(i + 1) % n]
				var na := Vector3(a.x, 0, a.y).normalized()
				var nb := Vector3(b.x, 0, b.y).normalized()
				# Corner-centred normals for the rounded parts.
				var mid := (a + b) * 0.5
				var face_n := Vector3(b.y - a.y, 0, a.x - b.x).normalized()
				if face_n.dot(Vector3(mid.x, 0, mid.y)) < 0.0:
					face_n = -face_n
				if absf(a.x) < hx - 0.0001 or absf(a.y) < hz - 0.0001:
					na = face_n
				if absf(b.x) < hx - 0.0001 or absf(b.y) < hz - 0.0001:
					nb = face_n
				var p0 := Vector3(a.x, 0, a.y)
				var p1 := Vector3(b.x, 0, b.y)
				var p2 := Vector3(b.x, h, b.y)
				var p3 := Vector3(a.x, h, a.y)
				_tri_n(st, p0, p1, p2, na, nb, nb, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
				_tri_n(st, p0, p2, p3, na, nb, na, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
		st.commit(m)
	_meshes[key] = m
	return m


## Adds a triangle with per-vertex normals and UVs, fixing the winding so it
## faces along its normals (Godot: clockwise = front).
static func _tri_n(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, ua: Vector2, ub: Vector2, uc: Vector2) -> void:
	if (b - a).cross(c - a).dot(na + nb + nc) > 0.0:
		var t := b
		b = c
		c = t
		var tn := nb
		nb = nc
		nc = tn
		var tu := ub
		ub = uc
		uc = tu
	st.set_normal(na)
	st.set_uv(ua)
	st.add_vertex(a)
	st.set_normal(nb)
	st.set_uv(ub)
	st.add_vertex(b)
	st.set_normal(nc)
	st.set_uv(uc)
	st.add_vertex(c)


## Adds a MeshInstance3D.
static func add(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3 = Vector3.ZERO, rot: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	parent.add_child(mi)
	return mi


## Bevelled box (MeshKit) with a material.
static func bbox(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, bevel: float = -1.0, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	return add(parent, MeshKit.bevel_box(size, bevel), mat, pos, rot)


## Simple cylinder (cached mesh).
static func cyl_mesh(r_top: float, r_bot: float, h: float, segs: int = 20) -> CylinderMesh:
	var key := "cy%.4f_%.4f_%.4f_%d" % [r_top, r_bot, h, segs]
	if not _meshes.has(key):
		var c := CylinderMesh.new()
		c.top_radius = r_top
		c.bottom_radius = r_bot
		c.height = h
		c.radial_segments = segs
		c.rings = 1
		_meshes[key] = c
	return _meshes[key]


static func sphere_mesh(r: float, segs: int = 16) -> SphereMesh:
	var key := "sp%.4f_%d" % [r, segs]
	if not _meshes.has(key):
		var s := SphereMesh.new()
		s.radius = r
		s.height = r * 2
		s.radial_segments = segs
		s.rings = segs / 2
		_meshes[key] = s
	return _meshes[key]


static func torus_mesh(r_in: float, r_out: float, rings: int = 32, segs: int = 8) -> TorusMesh:
	var key := "to%.4f_%.4f_%d_%d" % [r_in, r_out, rings, segs]
	if not _meshes.has(key):
		var t := TorusMesh.new()
		t.inner_radius = r_in
		t.outer_radius = r_out
		t.rings = rings
		t.ring_segments = segs
		_meshes[key] = t
	return _meshes[key]


## A bar stool: chrome footring and column on a flared base, leather
## cushion with piping. Base at `pos` (parent-local).
static func stool(parent: Node3D, pos: Vector3, seat_h: float, cushion: Color, seat_r: float = 0.22) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	parent.add_child(root)
	var base := lathe(PackedVector2Array([Vector2(0, 0), Vector2(0.2, 0), Vector2(0.2, 0.012), Vector2(0.16, 0.03), Vector2(0.05, 0.06), Vector2(0.035, 0.09), Vector2(0, 0.09)]), 28, "stool_base")
	add(root, base, chrome())
	add(root, cyl_mesh(0.026, 0.026, seat_h - 0.1, 14), chrome(), Vector3(0, (seat_h - 0.1) / 2 + 0.05, 0))
	add(root, torus_mesh(0.15, 0.17, 28, 8), chrome(), Vector3(0, seat_h * 0.38, 0), Vector3.ZERO, Vector3(1, 0.7, 1))
	for k in 3:
		var a := k * TAU / 3.0
		add(root, cyl_mesh(0.008, 0.008, 0.14, 6), chrome(), Vector3(cos(a) * 0.09, seat_h * 0.38, sin(a) * 0.09), Vector3(0, -a, PI / 2))
	add(root, cyl_mesh(seat_r * 0.55, seat_r * 0.4, 0.05, 20), brass(0.8), Vector3(0, seat_h - 0.045, 0))
	var cush := lathe(PackedVector2Array([Vector2(0, 0), Vector2(seat_r * 0.92, 0), Vector2(seat_r, 0.02), Vector2(seat_r, 0.045), Vector2(seat_r * 0.9, 0.075), Vector2(seat_r * 0.5, 0.088), Vector2(0, 0.09)]), 28, "cush%.3f" % seat_r)
	add(root, cush, leather(cushion), Vector3(0, seat_h - 0.02, 0))
	add(root, torus_mesh(seat_r - 0.008, seat_r + 0.006, 32, 6), leather(cushion.darkened(0.35)), Vector3(0, seat_h + 0.006, 0), Vector3.ZERO, Vector3(1, 0.6, 1))
	return root
