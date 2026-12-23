extends RefCounted
## Neon Nook art kit: procedural textures (side art, marquees, bezels,
## control-panel prints, cosmic carpet, posters, fabric, wood, grilles) and
## shared materials (chrome, gloss lacquer, glass, T-molding glow, plush
## fabric). Everything is drawn into Images at first use and cached in
## static dictionaries, so seven cabinets share one set of GPU textures.
## Also small mesh helpers (extruded side panels, part spawners).
##
## All art is original: abstract shapes and motifs per game, no text baked
## into textures (titles stay Label3D so they remain crisp).

const ArcadeLogic := preload("res://scripts/hub/arcade/arcade_logic.gd")

static var _tex: Dictionary = {}
static var _mat: Dictionary = {}
static var _mesh: Dictionary = {}


# ================================================================ drawing
static func _blend(img: Image, x: int, y: int, col: Color, a: float, wrap: bool) -> void:
	var w := img.get_width()
	var h := img.get_height()
	if wrap:
		x = posmod(x, w)
		y = posmod(y, h)
	elif x < 0 or y < 0 or x >= w or y >= h:
		return
	var b := img.get_pixel(x, y)
	img.set_pixel(x, y, Color(lerpf(b.r, col.r, a), lerpf(b.g, col.g, a), lerpf(b.b, col.b, a), maxf(b.a, a * col.a + b.a * (1.0 - a))))


## The drawing primitives below visit only the pixels a shape can touch (a row
## span per shape, not its whole bounding box) and fill solid interiors with
## one fill_rect; every pixel they do touch gets the exact blend it always had.
static func disc(img: Image, c: Vector2, r: float, col: Color, wrap: bool = false) -> void:
	var w := img.get_width()
	var y0 := int(floor(c.y - r)) - 1
	var y1 := int(ceil(c.y + r)) + 1
	var x0 := int(floor(c.x - r)) - 1
	var x1 := int(ceil(c.x + r)) + 1
	var solid := col.a >= 1.0 and not wrap and r > 1.0
	for y in range(y0, y1):
		var dy := float(y) + 0.5 - c.y
		var outer := (r + 0.5) * (r + 0.5) - dy * dy
		if outer < 0.0:
			continue
		var half := sqrt(outer)
		var xs := maxi(x0, int(floor(c.x - half - 0.5)) - 1)
		var xe := mini(x1 - 1, int(ceil(c.x + half - 0.5)) + 1)
		var ix0 := xe + 1   # solid interior [ix0, ix1] (empty by default)
		var ix1 := xe
		if solid:
			var inner := (r - 0.5) * (r - 0.5) - dy * dy
			if inner > 0.0:
				var ih := sqrt(inner)
				ix0 = maxi(xs, int(ceil(c.x - ih - 0.5)) + 1)
				ix1 = mini(xe, int(floor(c.x + ih - 0.5)) - 1)
		if ix0 <= ix1:
			for x in range(xs, ix0):
				_disc_px(img, x, y, c, r, col, wrap)
			var fx0 := maxi(ix0, 0)
			var fx1 := mini(ix1, w - 1)
			if fx0 <= fx1 and y >= 0 and y < img.get_height():
				img.fill_rect(Rect2i(fx0, y, fx1 - fx0 + 1, 1), col)
			for x in range(ix1 + 1, xe + 1):
				_disc_px(img, x, y, c, r, col, wrap)
		else:
			for x in range(xs, xe + 1):
				_disc_px(img, x, y, c, r, col, wrap)


static func _disc_px(img: Image, x: int, y: int, c: Vector2, r: float, col: Color, wrap: bool) -> void:
	var d := Vector2(x + 0.5, y + 0.5).distance_to(c)
	if d <= r + 0.5:
		_blend(img, x, y, col, clampf(r + 0.5 - d, 0.0, 1.0) * col.a, wrap)


static func ring(img: Image, c: Vector2, r: float, thick: float, col: Color, wrap: bool = false) -> void:
	var ro := r + thick * 0.5
	var t_edge := thick * 0.5 + 0.5
	var y0 := int(floor(c.y - ro)) - 1
	var y1 := int(ceil(c.y + ro)) + 1
	var x0 := int(floor(c.x - ro)) - 1
	var x1 := int(ceil(c.x + ro)) + 1
	for y in range(y0, y1):
		var dy := float(y) + 0.5 - c.y
		var outer := (r + t_edge) * (r + t_edge) - dy * dy
		if outer < 0.0:
			continue
		var half := sqrt(outer)
		var xs := maxi(x0, int(floor(c.x - half - 0.5)) - 1)
		var xe := mini(x1 - 1, int(ceil(c.x + half - 0.5)) + 1)
		var r_in := r - t_edge
		if r_in > 0.0 and absf(dy) < r_in:
			# the hole in the middle: nothing within r_in of the centre
			var hole := sqrt(r_in * r_in - dy * dy)
			var hx0 := int(floor(c.x - hole - 0.5)) + 1   # (a pixel too many is tested, never one too few)
			var hx1 := maxi(int(ceil(c.x + hole - 0.5)) - 1, hx0 + 1)
			for x in range(xs, mini(xe, hx0) + 1):
				_ring_px(img, x, y, c, r, thick, col, wrap)
			for x in range(maxi(xs, hx1), xe + 1):
				_ring_px(img, x, y, c, r, thick, col, wrap)
		else:
			for x in range(xs, xe + 1):
				_ring_px(img, x, y, c, r, thick, col, wrap)


static func _ring_px(img: Image, x: int, y: int, c: Vector2, r: float, thick: float, col: Color, wrap: bool) -> void:
	var d := absf(Vector2(x + 0.5, y + 0.5).distance_to(c) - r)
	if d <= thick * 0.5 + 0.5:
		_blend(img, x, y, col, clampf(thick * 0.5 + 0.5 - d, 0.0, 1.0) * col.a, wrap)


static func line(img: Image, a: Vector2, b: Vector2, thick: float, col: Color, wrap: bool = false) -> void:
	var r := thick * 0.5
	var rr := r + 0.5
	var lo := Vector2(minf(a.x, b.x) - r - 1, minf(a.y, b.y) - r - 1)
	var hi := Vector2(maxf(a.x, b.x) + r + 1, maxf(a.y, b.y) + r + 1)
	var ab := b - a
	var l2 := maxf(0.0001, ab.length_squared())
	var bx0 := int(lo.x)
	var bx1 := int(hi.x)
	for y in range(int(lo.y), int(hi.y) + 1):
		var py := float(y) + 0.5
		# the part of the segment within rr of this row, and so the x range to scan
		var t0 := 0.0
		var t1 := 1.0
		if absf(ab.y) < 0.000001:
			if absf(a.y - py) > rr:
				continue
		else:
			var ta := (py - rr - a.y) / ab.y
			var tb := (py + rr - a.y) / ab.y
			t0 = maxf(0.0, minf(ta, tb))
			t1 = minf(1.0, maxf(ta, tb))
			if t0 > t1:
				continue
		var xa := a.x + ab.x * t0
		var xb := a.x + ab.x * t1
		var xs := maxi(bx0, int(floor(minf(xa, xb) - rr)) - 1)
		var xe := mini(bx1, int(ceil(maxf(xa, xb) + rr)) + 1)
		for x in range(xs, xe + 1):
			var p := Vector2(x + 0.5, py)
			var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
			var d := p.distance_to(a + ab * t)
			if d <= rr:
				_blend(img, x, y, col, clampf(rr - d, 0.0, 1.0) * col.a, wrap)


## Polygon fill by scanlines (even-odd, tested at pixel centres like before).
static func poly(img: Image, pts: PackedVector2Array, col: Color, wrap: bool = false) -> void:
	var lo := pts[0]
	var hi := pts[0]
	for p in pts:
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	var n := pts.size()
	var w := img.get_width()
	var h := img.get_height()
	var opaque := col.a >= 1.0 and not wrap
	var xs: Array[float] = []
	for y in range(int(lo.y), int(hi.y) + 1):
		if not wrap and (y < 0 or y >= h):
			continue
		var py := float(y) + 0.5
		xs.clear()
		var j := n - 1
		for i in n:
			var pi := pts[i]
			var pj := pts[j]
			if (pi.y > py) != (pj.y > py):
				xs.append(pi.x + (py - pi.y) * (pj.x - pi.x) / (pj.y - pi.y))
			j = i
		xs.sort()
		for k in range(0, xs.size() - 1, 2):
			var xa := maxi(int(ceil(xs[k] - 0.5)), int(lo.x))
			var xb := mini(int(ceil(xs[k + 1] - 0.5)) - 1, int(hi.x))
			if opaque:
				xa = maxi(xa, 0)
				xb = mini(xb, w - 1)
				if xa <= xb:
					img.fill_rect(Rect2i(xa, y, xb - xa + 1, 1), col)
			else:
				for x in range(xa, xb + 1):
					_blend(img, x, y, col, col.a, wrap)


static func rect(img: Image, r: Rect2, col: Color) -> void:
	if col.a >= 1.0:
		img.fill_rect(Rect2i(r), col)
		return
	for y in range(int(r.position.y), int(r.end.y)):
		for x in range(int(r.position.x), int(r.end.x)):
			_blend(img, x, y, col, col.a, false)


static func vgrad(img: Image, top: Color, bottom: Color) -> void:
	var h := img.get_height()
	for y in h:
		img.fill_rect(Rect2i(0, y, img.get_width(), 1), top.lerp(bottom, float(y) / float(h - 1)))


static func star(c: Vector2, r_out: float, r_in: float, n: int, rot: float = 0.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n * 2:
		var a := rot + float(i) * PI / float(n) - PI / 2.0
		var r := r_out if i % 2 == 0 else r_in
		pts.append(c + Vector2(cos(a), sin(a)) * r)
	return pts


static func _finish_tex(img: Image, mip: bool = true) -> ImageTexture:
	if mip:
		img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _normal_from(img: Image, strength: float) -> ImageTexture:
	var h := img.duplicate() as Image
	h.convert(Image.FORMAT_RGBA8)
	h.bump_map_to_normal_map(strength)
	h.generate_mipmaps()
	return ImageTexture.create_from_image(h)


static func _cached(key: String, build: Callable) -> Variant:
	if not _tex.has(key):
		_tex[key] = build.call()
	return _tex[key]


# ================================================================ textures
## Cabinet side art (u = depth back->front, v = top->bottom), per game.
static func side_art(gid: String) -> Texture2D:
	return _cached("side_" + gid, func() -> Texture2D:
		var w := 256
		var h := 768
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		var col := ArcadeLogic.game_color(gid)
		vgrad(img, Color(0.05, 0.04, 0.09), col.darkened(0.78))
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(gid)
		for i in 90:   # star field
			disc(img, Vector2(rng.randf() * w, rng.randf() * h * 0.7), rng.randf_range(0.6, 1.8), Color(1, 1, 1, rng.randf_range(0.3, 0.9)))
		# Big sweeping colour bands from the bottom-front corner.
		for k in 4:
			var c2 := col.lerp(Color(1, 1, 1), 0.15 * k) if k % 2 == 0 else col.darkened(0.35)
			var y0 := h * (0.55 + k * 0.07)
			poly(img, PackedVector2Array([Vector2(0, y0), Vector2(w, y0 - 190 - k * 20), Vector2(w, y0 - 160 - k * 20), Vector2(0, y0 + 26)]), Color(c2, 0.85))
		rect(img, Rect2(0, h * 0.86, w, h * 0.14), Color(0.03, 0.03, 0.05))
		line(img, Vector2(0, h * 0.86), Vector2(w, h * 0.86), 4, col.lightened(0.3))
		match gid:
			"stacker":
				# Leaning tower of scrap bars with sparks flying off the top.
				var bw := 150.0
				var x := 60.0
				for i in 9:
					var y := h * 0.78 - i * 34.0
					bw *= 0.92
					x += rng.randf_range(-10, 12)
					var bc := Color.from_hsv(0.08 - i * 0.012, 0.8, 1.0 - i * 0.03)
					rect(img, Rect2(x, y, bw, 28), bc)
					rect(img, Rect2(x, y, bw, 5), bc.lightened(0.4))
					rect(img, Rect2(x, y + 23, bw, 5), bc.darkened(0.4))
					for r in [x + 8, x + bw - 8]:
						disc(img, Vector2(r, y + 14), 3.0, bc.darkened(0.55))
				for i in 22:
					var a := rng.randf_range(-PI, 0.0)
					var o := Vector2(x + bw * 0.5, h * 0.78 - 9 * 34.0)
					line(img, o + Vector2(cos(a), sin(a)) * 20, o + Vector2(cos(a), sin(a)) * rng.randf_range(40, 110), 2.5, Color(1, 0.9, 0.4, 0.9))
			"rivet":
				# A little ship weaving through rivets and mines, motion trails.
				var ship := Vector2(150, 300)
				for i in 6:
					line(img, ship + Vector2(-40 - i * 4, -18 + i * 7), ship + Vector2(-150 - i * 10, -40 + i * 16), 3.0, Color(col, 0.6 - i * 0.07))
				poly(img, PackedVector2Array([ship + Vector2(40, 0), ship + Vector2(-30, -32), ship + Vector2(-18, 0), ship + Vector2(-30, 32)]), Color(0.3, 0.95, 1.0))
				poly(img, PackedVector2Array([ship + Vector2(26, 0), ship + Vector2(-8, -12), ship + Vector2(-8, 12)]), Color(0.9, 1, 1))
				for i in 12:
					var p := Vector2(rng.randf_range(20, w - 20), rng.randf_range(60, h * 0.8))
					if p.distance_to(ship) < 70:
						continue
					var r := rng.randf_range(10, 22)
					disc(img, p, r + 4, Color(1, 0.85, 0.2, 0.3))
					disc(img, p, r, Color(1, 0.8, 0.15))
					ring(img, p, r * 0.55, 3.0, Color(0.6, 0.4, 0.05))
				for i in 5:
					var p2 := Vector2(rng.randf_range(20, w - 20), rng.randf_range(60, h * 0.75))
					disc(img, p2, 13, Color(1, 0.2, 0.25))
					for k in 8:
						var a2 := k * TAU / 8.0
						line(img, p2, p2 + Vector2(cos(a2), sin(a2)) * 22, 3, Color(1, 0.35, 0.3))
			_:
				# Glowing reactor core: concentric rings, a sweep needle, bursts.
				var c := Vector2(w * 0.5, h * 0.42)
				for k in 7:
					ring(img, c, 30.0 + k * 22.0, 6.0 - k * 0.5, Color(col.lightened(0.1 * k), 0.95 - k * 0.1))
				disc(img, c, 26, Color(1, 0.85, 1))
				disc(img, c, 16, Color(1, 1, 1))
				line(img, c, c + Vector2(cos(-0.7), sin(-0.7)) * 150, 6, Color(0.4, 1.0, 0.6))
				poly(img, star(c + Vector2(-70, 170), 34, 12, 6), Color(1, 0.9, 0.4))
				poly(img, star(c + Vector2(80, -180), 26, 9, 5, 0.3), Color(0.5, 1.0, 1.0))
		# Pinstripe border.
		rect(img, Rect2(0, 0, w, 3), col)
		rect(img, Rect2(w - 3, 0, 3, h), col.darkened(0.2))
		return _finish_tex(img))


## Backlit marquee art behind the title (512x128).
static func marquee_art(gid: String) -> Texture2D:
	return _cached("marq_" + gid, func() -> Texture2D:
		var w := 512
		var h := 128
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		var col := ArcadeLogic.game_color(gid)
		vgrad(img, col.darkened(0.45), col.darkened(0.8))
		var c := Vector2(w * 0.5, h * 0.62)
		for k in 24:   # sunburst
			if k % 2 == 1:
				continue
			var a0 := k * TAU / 24.0
			var a1 := (k + 1) * TAU / 24.0
			poly(img, PackedVector2Array([c, c + Vector2(cos(a0), sin(a0)) * 400, c + Vector2(cos(a1), sin(a1)) * 400]), Color(col.lightened(0.2), 0.35))
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(gid) + 3
		for i in 40:
			disc(img, Vector2(rng.randf() * w, rng.randf() * h), rng.randf_range(0.6, 1.6), Color(1, 1, 1, 0.8))
		match gid:
			"stacker":
				for i in 4:
					rect(img, Rect2(18 + i * 6, h - 24 - i * 22, 70 - i * 12, 18), Color.from_hsv(0.08, 0.8, 1.0 - i * 0.1))
					rect(img, Rect2(w - 88 - i * 4, h - 24 - i * 22, 70 - i * 12, 18), Color.from_hsv(0.1, 0.8, 1.0 - i * 0.1))
			"rivet":
				for x in [44, w - 44]:
					disc(img, Vector2(x, h * 0.5), 26, Color(1, 0.8, 0.15))
					ring(img, Vector2(x, h * 0.5), 14, 4, Color(0.6, 0.4, 0.05))
			_:
				for x in [48, w - 48]:
					ring(img, Vector2(x, h * 0.5), 30, 5, Color(1, 0.8, 1))
					ring(img, Vector2(x, h * 0.5), 18, 4, col.lightened(0.3))
					disc(img, Vector2(x, h * 0.5), 8, Color(1, 1, 1))
		# Light-box falloff: brighter middle band, chase-light dots on edges.
		for x in range(8, w, 16):
			disc(img, Vector2(x, 5), 3, Color(1, 0.95, 0.8))
			disc(img, Vector2(x, h - 6), 3, Color(1, 0.95, 0.8))
		return _finish_tex(img))


## Printed bezel around the CRT (black glass with game-coloured art).
static func bezel_art(gid: String) -> Texture2D:
	return _cached("bez_" + gid, func() -> Texture2D:
		var w := 512
		var h := 480
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		var col := ArcadeLogic.game_color(gid)
		vgrad(img, Color(0.04, 0.035, 0.06), Color(0.015, 0.015, 0.025))
		# Perspective grid floor along the bottom edge.
		var vp := Vector2(w * 0.5, h * 0.78)
		for i in 15:
			var x := -200.0 + i * 65.0
			line(img, vp, Vector2(x, h + 20), 1.5, Color(col, 0.55))
		for k in 5:
			var y := h * 0.82 + k * k * 4.0
			line(img, Vector2(0, y), Vector2(w, y), 1.5, Color(col, 0.5))
		# Corner flourishes.
		for cx in [0, 1]:
			for cy in [0, 1]:
				var o := Vector2(16 if cx == 0 else w - 16, 16 if cy == 0 else h - 16)
				var dx := 1.0 if cx == 0 else -1.0
				var dy := 1.0 if cy == 0 else -1.0
				line(img, o, o + Vector2(dx * 90, 0), 4, col.lightened(0.2))
				line(img, o, o + Vector2(0, dy * 70), 4, col.lightened(0.2))
				line(img, o + Vector2(dx * 10, dy * 10), o + Vector2(dx * 60, dy * 10), 2, Color(1, 1, 1, 0.7))
				disc(img, o + Vector2(dx * 100, 0), 5, Color(1, 0.9, 0.5))
		# Printed "instruction" bars on the sides (abstract, no text).
		for sx in [24, w - 52]:
			for k in 6:
				rect(img, Rect2(sx, 120 + k * 22, 28 - (k % 3) * 6, 6), Color(col.lightened(0.3), 0.6))
		rect(img, Rect2(6, 6, w - 12, 2), Color(col, 0.8))
		rect(img, Rect2(6, h - 8, w - 12, 2), Color(col, 0.8))
		return _finish_tex(img))


## Control panel overlay. u across the deck (x -0.475..0.475), v front->back.
static func panel_art(gid: String) -> Texture2D:
	return _cached("panel_" + gid, func() -> Texture2D:
		var w := 512
		var h := 224
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		var col := ArcadeLogic.game_color(gid)
		vgrad(img, Color(0.07, 0.065, 0.1), Color(0.03, 0.03, 0.05))
		# Swooshes.
		poly(img, PackedVector2Array([Vector2(0, h * 0.9), Vector2(w, h * 0.35), Vector2(w, h * 0.45), Vector2(0, h)]), Color(col, 0.55))
		poly(img, PackedVector2Array([Vector2(0, h * 0.78), Vector2(w, h * 0.22), Vector2(w, h * 0.27), Vector2(0, h * 0.84)]), Color(col.lightened(0.4), 0.35))
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(gid) + 9
		for i in 50:
			disc(img, Vector2(rng.randf() * w, rng.randf() * h), rng.randf_range(0.5, 1.3), Color(1, 1, 1, 0.5))
		# 8-way direction marks around the stick (u 0.29, v 0.5).
		var sc := Vector2(w * 0.275, h * 0.52)
		ring(img, sc, 46, 3, Color(1, 1, 1, 0.75))
		for k in 8:
			var a := k * TAU / 8.0
			var tip := sc + Vector2(cos(a), sin(a)) * 72
			var side := Vector2(-sin(a), cos(a)) * 8
			poly(img, PackedVector2Array([tip, tip - Vector2(cos(a), sin(a)) * 14 + side, tip - Vector2(cos(a), sin(a)) * 14 - side]), Color(1, 0.95, 0.7, 0.9) if k % 2 == 0 else Color(1, 1, 1, 0.45))
		# Printed rings under the three buttons.
		for i in 3:
			var bc := Vector2(w * (0.52 + i * 0.124), h * (0.55 - i * 0.035))
			disc(img, bc, 30, Color(0, 0, 0, 0.55))
			ring(img, bc, 30, 3, Color.from_hsv(i * 0.33, 0.7, 1.0, 0.9))
		# Coin acceptor plate print.
		rect(img, Rect2(w * 0.83, h * 0.3, w * 0.15, h * 0.5), Color(0, 0, 0, 0.45))
		rect(img, Rect2(0, 0, w, 4), col)
		rect(img, Rect2(0, h - 4, w, 4), col.darkened(0.3))
		return _finish_tex(img))


## Cosmic blacklight carpet: albedo + an emission mask of just the pigments
## that glow. Tiles seamlessly (one tile ~= 2 m).
static func carpet() -> Array:
	return _cached("carpet", func() -> Array:
		var s := 512
		var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
		var em := Image.create(s, s, false, Image.FORMAT_RGBA8)
		img.fill(Color(0.035, 0.03, 0.075))
		em.fill(Color(0, 0, 0))
		var rng := RandomNumberGenerator.new()
		rng.seed = 2024
		var neon: Array[Color] = [Color(1, 0.2, 0.75), Color(0.2, 0.9, 1.0), Color(1, 0.85, 0.2), Color(0.5, 1, 0.4), Color(0.65, 0.35, 1)]
		for i in 260:   # specks
			var p := Vector2(rng.randf() * s, rng.randf() * s)
			var c: Color = neon[rng.randi() % neon.size()]
			disc(img, p, 1.2, c, true)
			disc(em, p, 1.2, c, true)
		for i in 18:   # zig-zag squiggles
			var c2: Color = neon[rng.randi() % neon.size()]
			var p0 := Vector2(rng.randf() * s, rng.randf() * s)
			var dir := Vector2.from_angle(rng.randf() * TAU)
			var nrm := Vector2(-dir.y, dir.x)
			var pts: Array[Vector2] = []
			for k in 7:
				pts.append(p0 + dir * k * 9.0 + nrm * (6.0 if k % 2 == 0 else -6.0))
			for k in pts.size() - 1:
				line(img, pts[k], pts[k + 1], 3.0, c2, true)
				line(em, pts[k], pts[k + 1], 3.0, c2, true)
		for i in 9:   # ringed planets
			var c3: Color = neon[rng.randi() % neon.size()]
			var p3 := Vector2(rng.randf() * s, rng.randf() * s)
			var r := rng.randf_range(9, 17)
			disc(img, p3, r, c3.darkened(0.45), true)
			disc(img, p3 + Vector2(-r * 0.3, -r * 0.3), r * 0.45, c3.darkened(0.15), true)
			ring(em, p3, r, 2.0, c3, true)
			ring(img, p3, r, 2.0, c3, true)
			line(img, p3 + Vector2(-r * 1.7, r * 0.5), p3 + Vector2(r * 1.7, -r * 0.5), 2.5, c3.lightened(0.2), true)
			line(em, p3 + Vector2(-r * 1.7, r * 0.5), p3 + Vector2(r * 1.7, -r * 0.5), 2.5, c3, true)
		for i in 12:   # outlined triangles and stars
			var c4: Color = neon[rng.randi() % neon.size()]
			var p4 := Vector2(rng.randf() * s, rng.randf() * s)
			var st := star(p4, rng.randf_range(8, 13), 4.0, 4 if i % 2 == 0 else 5, rng.randf())
			poly(img, st, c4, true)
			poly(em, st, c4, true)
		# Fibre noise baked into the albedo.
		var n := FastNoiseLite.new()
		n.frequency = 0.35
		n.seed = 5
		for y in s:
			for x in s:
				var v := 0.82 + 0.3 * absf(n.get_noise_2d(x, y))
				var c5 := img.get_pixel(x, y)
				img.set_pixel(x, y, Color(c5.r * v, c5.g * v, c5.b * v))
		return [_finish_tex(img), _finish_tex(em)])


## Ceiling tile grid (one tile per 0.6 m square, texture = 2x2 tiles).
static func ceiling_tex() -> Texture2D:
	return _cached("ceil", func() -> Texture2D:
		var s := 128
		var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
		img.fill(Color(0.11, 0.1, 0.14))
		var n := FastNoiseLite.new()
		n.frequency = 0.2
		for y in s:
			for x in s:
				var v := 1.0 + 0.08 * n.get_noise_2d(x, y)
				var c := img.get_pixel(x, y)
				img.set_pixel(x, y, c * v)
		for k in [0, 64]:
			rect(img, Rect2(k, 0, 3, s), Color(0.32, 0.31, 0.36))
			rect(img, Rect2(0, k, s, 3), Color(0.32, 0.31, 0.36))
		return _finish_tex(img))


## Speaker grille: perforated hex holes (albedo with alpha-scissor holes).
static func grille_tex() -> Texture2D:
	return _cached("grille", func() -> Texture2D:
		var s := 128
		var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
		img.fill(Color(0.16, 0.16, 0.18))
		for row in 16:
			for col in 16:
				var c := Vector2(col * 8 + (4 if row % 2 == 1 else 0) + 2, row * 8 + 4)
				disc(img, c, 2.4, Color(0.0, 0.0, 0.0), true)
		return _finish_tex(img))


## Brushed metal streaks (greyscale, multiply with albedo colour).
static func brushed_tex() -> Texture2D:
	return _cached("brushed", func() -> Texture2D:
		var w := 256
		var h := 64
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		var rng := RandomNumberGenerator.new()
		rng.seed = 11
		var rowv: Array[float] = []
		for y in h:
			rowv.append(rng.randf_range(0.82, 1.0))
		for y in h:
			for x in w:
				var v := rowv[y] * (0.96 + 0.04 * sin(x * 0.05 + y * 1.3)) + rng.randf_range(-0.025, 0.025)
				img.set_pixel(x, y, Color(v, v, v))
		return _finish_tex(img))


## Plush fabric: soft fuzzy noise for albedo + a fine weave normal.
static func fabric() -> Array:
	return _cached("fabric", func() -> Array:
		var s := 128
		var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
		var n := FastNoiseLite.new()
		n.frequency = 0.25
		n.seed = 3
		for y in s:
			for x in s:
				var weave := 0.5 + 0.25 * sin(x * 1.6) * sin(y * 1.6)
				var v := clampf(0.78 + 0.22 * n.get_noise_2d(x, y) + 0.06 * weave, 0.0, 1.0)
				img.set_pixel(x, y, Color(v, v, v))
		var nm := _normal_from(img, 3.0)
		return [_finish_tex(img), nm])


## Lacquered wood grain (u across, v along the grain).
static func wood_tex() -> Array:
	return _cached("wood", func() -> Array:
		var w := 256
		var h := 256
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		var n := FastNoiseLite.new()
		n.frequency = 0.012
		n.seed = 8
		var light := Color(0.62, 0.3, 0.14)
		var dark := Color(0.3, 0.12, 0.05)
		for y in h:
			for x in w:
				var g := float(x) * 0.18 + n.get_noise_2d(x * 0.6, y * 0.08) * 9.0
				var t := 0.5 + 0.5 * sin(g)
				t = pow(t, 3.0)
				var c := light.lerp(dark, t * 0.8 + 0.1 * absf(n.get_noise_2d(x * 3.0, y * 3.0)))
				img.set_pixel(x, y, c)
		var nm := _normal_from(img, 1.5)
		return [_finish_tex(img), nm])


## Wall posters: original abstract art, one per index.
static func poster_tex(i: int) -> Texture2D:
	return _cached("poster%d" % i, func() -> Texture2D:
		var w := 256
		var h := 384
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		var rng := RandomNumberGenerator.new()
		rng.seed = 900 + i
		match i % 4:
			0:   # sunset robot
				vgrad(img, Color(0.95, 0.35, 0.3), Color(0.25, 0.05, 0.3))
				disc(img, Vector2(128, 200), 80, Color(1, 0.85, 0.3))
				for k in 6:
					rect(img, Rect2(40, 190 + k * 16, 176, 5), Color(0.25, 0.05, 0.3, 0.9))
				rect(img, Rect2(0, 280, w, h - 280), Color(0.08, 0.02, 0.12))
				poly(img, PackedVector2Array([Vector2(90, 280), Vector2(100, 170), Vector2(156, 170), Vector2(166, 280)]), Color(0.06, 0.02, 0.1))
				rect(img, Rect2(104, 120, 48, 44), Color(0.06, 0.02, 0.1))
				rect(img, Rect2(112, 134, 32, 8), Color(0.3, 1, 1))
			1:   # blue planet
				vgrad(img, Color(0.02, 0.05, 0.2), Color(0.1, 0.25, 0.55))
				for k in 80:
					disc(img, Vector2(rng.randf() * w, rng.randf() * h), rng.randf_range(0.6, 1.8), Color(1, 1, 1, 0.8))
				disc(img, Vector2(128, 190), 70, Color(0.2, 0.7, 1.0))
				disc(img, Vector2(105, 165), 30, Color(0.5, 0.9, 1.0))
				line(img, Vector2(20, 230), Vector2(236, 150), 7, Color(1, 0.8, 0.4))
			2:   # joystick icon
				vgrad(img, Color(0.12, 0.9, 0.55), Color(0.02, 0.3, 0.25))
				rect(img, Rect2(60, 250, 136, 50), Color(0.05, 0.05, 0.08))
				rect(img, Rect2(122, 140, 12, 115), Color(0.85, 0.85, 0.9))
				disc(img, Vector2(128, 130), 34, Color(1, 0.2, 0.3))
				disc(img, Vector2(118, 120), 10, Color(1, 0.7, 0.7))
				disc(img, Vector2(170, 275), 10, Color(1, 0.85, 0.2))
			_:   # lightning bolt
				vgrad(img, Color(0.4, 0.1, 0.7), Color(0.08, 0.02, 0.2))
				poly(img, PackedVector2Array([Vector2(150, 40), Vector2(70, 210), Vector2(125, 210), Vector2(95, 350), Vector2(190, 160), Vector2(135, 160), Vector2(175, 40)]), Color(1, 0.9, 0.2))
		for k in 3:   # white border + pin holes
			rect(img, Rect2(k, k, w - 2 * k, 1), Color(0.95, 0.95, 0.9))
		rect(img, Rect2(0, 0, w, 10), Color(0.95, 0.93, 0.88))
		rect(img, Rect2(0, h - 34, w, 34), Color(0.95, 0.93, 0.88))
		rect(img, Rect2(0, 0, 10, h), Color(0.95, 0.93, 0.88))
		rect(img, Rect2(w - 10, 0, 10, h), Color(0.95, 0.93, 0.88))
		for k in 4:
			rect(img, Rect2(24 + k * 54, h - 22, 36, 6), Color(0.3, 0.3, 0.35))
		return _finish_tex(img))


## Jukebox chrome grille / speaker cloth pattern (diamond lattice).
static func lattice_tex() -> Texture2D:
	return _cached("lattice", func() -> Texture2D:
		var s := 128
		var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
		img.fill(Color(0.08, 0.03, 0.03))
		for k in range(-s, s * 2, 16):
			line(img, Vector2(k, 0), Vector2(k + s, s), 3.0, Color(0.85, 0.82, 0.78), true)
			line(img, Vector2(k + s, 0), Vector2(k, s), 3.0, Color(0.85, 0.82, 0.78), true)
		return _finish_tex(img))


# ================================================================ materials
static func _m(key: String, build: Callable) -> Material:
	if not _mat.has(key):
		_mat[key] = build.call()
	return _mat[key]


static func chrome() -> StandardMaterial3D:
	return _m("chrome", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.86, 0.87, 0.9)
		m.metallic = 1.0
		m.roughness = 0.14
		m.rim_enabled = true
		m.rim = 0.35
		m.rim_tint = 0.2
		return m)


static func brushed(tint: Color = Color(0.7, 0.71, 0.74)) -> StandardMaterial3D:
	return _m("brushed%s" % tint.to_html(), func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = tint
		m.albedo_texture = brushed_tex()
		m.metallic = 0.55
		m.roughness = 0.38
		m.rim_enabled = true
		m.rim = 0.3
		m.rim_tint = 0.6
		m.uv1_triplanar = true
		m.uv1_scale = Vector3(6, 6, 6)
		return m)


## Glossy lacquer (cabinet paint, black plastic). clearcoat adds a top sheen.
static func gloss(c: Color, rough: float = 0.22) -> StandardMaterial3D:
	return _m("gloss%s%.2f" % [c.to_html(), rough], func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = rough
		m.metallic = 0.0
		m.clearcoat_enabled = true
		m.clearcoat = 0.6
		m.clearcoat_roughness = 0.15
		return m)


## Matte textured paint with fine grime (body sides not covered by art).
static func matte(c: Color) -> StandardMaterial3D:
	return _m("matte%s" % c.to_html(), func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 0.7
		SurfaceMats.detail(m, 0.5, false, 0.2)
		return m)


static func glow(c: Color, energy: float = 2.0) -> StandardMaterial3D:
	return _m("glow%s%.2f" % [c.to_html(), energy], func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = energy
		m.roughness = 0.3
		return m)


static func glass(tint: Color = Color(0.75, 0.9, 1.0, 0.07)) -> StandardMaterial3D:
	return _m("glass%s" % tint.to_html(), func() -> Material:
		var m := StandardMaterial3D.new()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = tint
		m.roughness = 0.03
		m.metallic = 0.2
		m.metallic_specular = 1.0
		m.rim_enabled = true
		m.rim = 0.6
		m.rim_tint = 0.0
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		return m)


## Art print with a lit look (side art, panel art): textured, lacquered.
static func print_mat(tex: Texture2D, emit: float = 0.0, rough: float = 0.3) -> StandardMaterial3D:
	return _m("print%d_%.2f_%.2f" % [tex.get_instance_id(), emit, rough], func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_texture = tex
		m.roughness = rough
		m.clearcoat_enabled = true
		m.clearcoat = 0.5
		m.clearcoat_roughness = 0.2
		if emit > 0.0:
			m.emission_enabled = true
			m.emission_texture = tex
			m.emission = Color(1, 1, 1)
			m.emission_energy_multiplier = emit
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		return m)


## Backlit translucent sign (marquees, jukebox panels).
static func backlit(tex: Texture2D, energy: float = 1.6) -> StandardMaterial3D:
	return _m("backlit%d_%.2f" % [tex.get_instance_id(), energy], func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_texture = tex
		m.emission_enabled = true
		m.emission_texture = tex
		m.emission_energy_multiplier = energy
		m.roughness = 0.45
		m.metallic_specular = 0.2
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		return m)


## Fuzzy plush fabric: weave texture, normal, and rim light for the fuzz.
static func plush(c: Color) -> StandardMaterial3D:
	var key := "plush" + c.to_html()
	return _m(key, func() -> Material:
		var f: Array = fabric()
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.albedo_texture = f[0]
		m.normal_enabled = true
		m.normal_texture = f[1]
		m.normal_scale = 0.6
		m.roughness = 1.0
		m.rim_enabled = true
		m.rim = 0.5
		m.rim_tint = 0.75
		m.uv1_scale = Vector3(3, 3, 3)
		return m)


static func wood() -> StandardMaterial3D:
	return _m("wood", func() -> Material:
		var t: Array = wood_tex()
		var m := StandardMaterial3D.new()
		m.albedo_texture = t[0]
		m.normal_enabled = true
		m.normal_texture = t[1]
		m.normal_scale = 0.4
		m.roughness = 0.25
		m.clearcoat_enabled = true
		m.clearcoat = 0.9
		m.clearcoat_roughness = 0.1
		m.uv1_triplanar = true
		m.uv1_scale = Vector3(1.2, 1.2, 1.2)
		return m)


# ================================================================ meshes
static func mi(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = mat
	m.position = pos
	m.rotation = rot
	m.scale = scl
	parent.add_child(m)
	return m


static func bbox(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, bevel: float = -1.0, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	return mi(parent, MeshKit.bevel_box(size, bevel), mat, pos, rot)


static func cyl(r_top: float, r_bot: float, h: float, seg: int = 20) -> CylinderMesh:
	var key := "cy%.4f_%.4f_%.4f_%d" % [r_top, r_bot, h, seg]
	if not _mesh.has(key):
		var c := CylinderMesh.new()
		c.top_radius = r_top
		c.bottom_radius = r_bot
		c.height = h
		c.radial_segments = seg
		c.rings = 1
		_mesh[key] = c
	return _mesh[key]


static func sphere(r: float, seg: int = 16, hemi: bool = false) -> SphereMesh:
	var key := "sp%.4f_%d_%s" % [r, seg, hemi]
	if not _mesh.has(key):
		var s := SphereMesh.new()
		s.radius = r
		s.height = r * (1.0 if hemi else 2.0)
		s.is_hemisphere = hemi
		s.radial_segments = seg
		s.rings = maxi(4, seg / 2)
		_mesh[key] = s
	return _mesh[key]


static func torus(inner: float, outer: float, rings: int = 24, segs: int = 8) -> TorusMesh:
	var key := "to%.4f_%.4f_%d_%d" % [inner, outer, rings, segs]
	if not _mesh.has(key):
		var t := TorusMesh.new()
		t.inner_radius = inner
		t.outer_radius = outer
		t.rings = rings
		t.ring_segments = segs
		_mesh[key] = t
	return _mesh[key]


static func quad(size: Vector2) -> QuadMesh:
	var key := "qd%.4f_%.4f" % [size.x, size.y]
	if not _mesh.has(key):
		var q := QuadMesh.new()
		q.size = size
		_mesh[key] = q
	return _mesh[key]


## Collision-only box (the visuals are built separately).
static func collider(parent: Node3D, size: Vector3, pos: Vector3) -> StaticBody3D:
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


## A polygon in the (z, y) plane extruded along X (thickness centred on 0).
## Surface 0: the two flat faces, UV-mapped over `uv_rect` (z right, y up;
## the -X face is mirrored so art reads the same from both sides).
## Surface 1: the rim around the edge (T-molding).
static func extrude_zy(profile: PackedVector2Array, thickness: float, uv_rect: Rect2) -> ArrayMesh:
	var key := "ex%d_%.3f_%s" % [hash(profile), thickness, uv_rect]
	if _mesh.has(key):
		return _mesh[key]
	var hx := thickness * 0.5
	var idx := Geometry2D.triangulate_polygon(profile)
	var faces := SurfaceTool.new()
	faces.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sgn in [1.0, -1.0]:
		var n := Vector3(sgn, 0, 0)
		for t in range(0, idx.size(), 3):
			var tri: Array[Vector3] = []
			var uvs: Array[Vector2] = []
			for k in 3:
				var p := profile[idx[t + k]]
				tri.append(Vector3(sgn * hx, p.y, p.x))
				var u := (p.x - uv_rect.position.x) / uv_rect.size.x
				uvs.append(Vector2(u if sgn > 0.0 else 1.0 - u, 1.0 - (p.y - uv_rect.position.y) / uv_rect.size.y))
			if (tri[1] - tri[0]).cross(tri[2] - tri[0]).dot(n) > 0.0:
				var tv := tri[1]
				tri[1] = tri[2]
				tri[2] = tv
				var tu := uvs[1]
				uvs[1] = uvs[2]
				uvs[2] = tu
			for k in 3:
				faces.set_normal(n)
				faces.set_uv(uvs[k])
				faces.add_vertex(tri[k])
	var mesh := faces.commit()
	var rim := SurfaceTool.new()
	rim.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cnt := profile.size()
	var run := 0.0
	for i in cnt:
		var a := profile[i]
		var b := profile[(i + 1) % cnt]
		var d := (b - a).normalized()
		var n2 := Vector2(d.y, -d.x)
		if Geometry2D.is_point_in_polygon((a + b) * 0.5 + n2 * 0.002, profile):
			n2 = -n2
		var n3 := Vector3(0, n2.y, n2.x)
		var q: Array[Vector3] = [Vector3(-hx, a.y, a.x), Vector3(hx, a.y, a.x), Vector3(hx, b.y, b.x), Vector3(-hx, b.y, b.x)]
		var l := a.distance_to(b)
		var quv: Array[Vector2] = [Vector2(0, run), Vector2(1, run), Vector2(1, run + l), Vector2(0, run + l)]
		run += l
		for tri2 in [[0, 1, 2], [0, 2, 3]]:
			var ia: int = tri2[0]
			var ib: int = tri2[1]
			var ic: int = tri2[2]
			if (q[ib] - q[ia]).cross(q[ic] - q[ia]).dot(n3) > 0.0:
				var sw := ib
				ib = ic
				ic = sw
			for k in [ia, ib, ic]:
				rim.set_normal(n3)
				rim.set_uv(quv[k])
				rim.add_vertex(q[k])
	rim.commit(mesh)
	_mesh[key] = mesh
	return mesh


# ================================================================ claw art
static func _heart(c: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 32:
		var t := float(i) / 32.0 * TAU
		var x := 16.0 * pow(sin(t), 3)
		var y := 13.0 * cos(t) - 5.0 * cos(2 * t) - 2.0 * cos(3 * t) - cos(4 * t)
		pts.append(c + Vector2(x, -y) * r / 16.0)
	return pts


## Claw machine base panels: candy pink with hearts, stars and plush faces.
static func claw_side_art() -> Texture2D:
	return _cached("claw_side", func() -> Texture2D:
		var w := 512
		var h := 320
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		vgrad(img, Color(0.95, 0.35, 0.7), Color(0.45, 0.06, 0.32))
		var rng := RandomNumberGenerator.new()
		rng.seed = 77
		for k in range(-h, w, 40):   # diagonal candy stripes
			poly(img, PackedVector2Array([Vector2(k, h), Vector2(k + h, 0), Vector2(k + h + 16, 0), Vector2(k + 16, h)]), Color(1, 1, 1, 0.08))
		for i in 14:
			poly(img, _heart(Vector2(rng.randf() * w, rng.randf() * h), rng.randf_range(8, 18)), Color(1, 0.85, 0.95, 0.75))
		for i in 12:
			poly(img, star(Vector2(rng.randf() * w, rng.randf() * h), rng.randf_range(7, 14), 3.5, 5, rng.randf()), Color(1, 0.95, 0.5, 0.9))
		# Three big plush faces along the middle.
		var cols: Array[Color] = [Color(0.6, 0.85, 1.0), Color(1.0, 0.85, 0.4), Color(0.75, 1.0, 0.6)]
		for i in 3:
			var c := Vector2(w * (0.2 + i * 0.3), h * 0.55)
			var fc: Color = cols[i]
			if i == 0:
				for sx in [-1, 1]:
					poly(img, PackedVector2Array([c + Vector2(sx * 20, -40), c + Vector2(sx * 34, -100), c + Vector2(sx * 6, -50)]), fc)
			else:
				for sx in [-1, 1]:
					disc(img, c + Vector2(sx * 40, -38), 18, fc.darkened(0.2))
			disc(img, c, 52, Color(0.25, 0.05, 0.2))
			disc(img, c, 48, fc)
			disc(img, c + Vector2(0, 14), 20, fc.lightened(0.5))
			for sx in [-1, 1]:
				disc(img, c + Vector2(sx * 18, -8), 7, Color(0.05, 0.05, 0.08))
				disc(img, c + Vector2(sx * 18 + 2, -10), 2.5, Color(1, 1, 1))
				disc(img, c + Vector2(sx * 30, 10), 7, Color(1, 0.5, 0.6, 0.6))
			disc(img, c + Vector2(0, 8), 5, Color(0.3, 0.1, 0.15))
		rect(img, Rect2(0, 0, w, 6), Color(1, 0.9, 0.97))
		rect(img, Rect2(0, h - 6, w, 6), Color(1, 0.9, 0.97))
		return _finish_tex(img))


## Claw header light box art (behind the title).
static func claw_header_art() -> Texture2D:
	return _cached("claw_head", func() -> Texture2D:
		var w := 512
		var h := 96
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		vgrad(img, Color(1.0, 0.45, 0.8), Color(0.6, 0.08, 0.45))
		var c := Vector2(w * 0.5, h * 1.1)
		for k in 20:
			if k % 2 == 0:
				var a0 := PI + k * PI / 20.0
				var a1 := PI + (k + 1) * PI / 20.0
				poly(img, PackedVector2Array([c, c + Vector2(cos(a0), sin(a0)) * 600, c + Vector2(cos(a1), sin(a1)) * 600]), Color(1, 0.9, 1, 0.22))
		for x in [40, w - 40]:
			poly(img, _heart(Vector2(x, h * 0.5), 26), Color(1, 0.95, 1))
			poly(img, _heart(Vector2(x, h * 0.5), 17), Color(1, 0.3, 0.55))
		return _finish_tex(img))


## Claw control deck overlay (u across 1.2 m deck, v back->front).
static func claw_panel_art() -> Texture2D:
	return _cached("claw_panel", func() -> Texture2D:
		var w := 512
		var h := 128
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		vgrad(img, Color(0.22, 0.05, 0.18), Color(0.12, 0.03, 0.1))
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		for i in 40:
			disc(img, Vector2(rng.randf() * w, rng.randf() * h), rng.randf_range(0.6, 1.4), Color(1, 0.9, 1, 0.6))
		# Stick at u 0.458, drop button at u 0.667 (deck spans x -0.5..0.7).
		var sc := Vector2(w * 0.458, h * 0.5)
		ring(img, sc, 34, 3, Color(1, 0.9, 0.4, 0.9))
		for k in 4:
			var a := k * TAU / 4.0
			var tip := sc + Vector2(cos(a), sin(a)) * 52
			var side := Vector2(-sin(a), cos(a)) * 9
			poly(img, PackedVector2Array([tip, tip - Vector2(cos(a), sin(a)) * 14 + side, tip - Vector2(cos(a), sin(a)) * 14 - side]), Color(1, 0.95, 0.7))
		var bc := Vector2(w * 0.667, h * 0.5)
		ring(img, bc, 44, 5, Color(1, 0.3, 0.45))
		ring(img, bc, 52, 2, Color(1, 0.8, 0.9, 0.7))
		for i in 6:
			poly(img, _heart(Vector2(w * (0.06 + i * 0.05), h * 0.25 + (i % 2) * 70), 8), Color(1, 0.6, 0.85, 0.7))
		rect(img, Rect2(0, h - 5, w, 5), Color(1, 0.4, 0.8))
		return _finish_tex(img))


## Vinyl record seen face-on: grooves, coloured label, alpha-cut disc.
static func record_tex() -> Texture2D:
	return _cached("record", func() -> Texture2D:
		var s := 256
		var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		var c := Vector2(s * 0.5, s * 0.5)
		disc(img, c, 126, Color(0.03, 0.03, 0.035))
		for r in range(40, 124, 3):
			ring(img, c, r, 1.0, Color(0.12, 0.12, 0.14, 0.6 if r % 2 == 0 else 0.3))
		# A light sheen wedge across the grooves.
		poly(img, PackedVector2Array([c, c + Vector2(cos(-0.9), sin(-0.9)) * 124, c + Vector2(cos(-0.6), sin(-0.6)) * 124]), Color(0.5, 0.5, 0.55, 0.25))
		poly(img, PackedVector2Array([c, c + Vector2(cos(2.2), sin(2.2)) * 124, c + Vector2(cos(2.5), sin(2.5)) * 124]), Color(0.5, 0.5, 0.55, 0.2))
		disc(img, c, 38, Color(0.95, 0.3, 0.3))
		ring(img, c, 30, 2, Color(1, 0.9, 0.7))
		rect(img, Rect2(c.x - 22, c.y - 14, 44, 5), Color(1, 0.95, 0.85))
		rect(img, Rect2(c.x - 16, c.y + 10, 32, 3), Color(1, 0.95, 0.85))
		disc(img, c, 4, Color(0.0, 0.0, 0.0))
		return _finish_tex(img))


static func metal(c: Color, rough: float = 0.22) -> StandardMaterial3D:
	return _m("metal%s%.2f" % [c.to_html(), rough], func() -> Material:
		# Half-metal plus a faint self-glow so gold still reads in the dim
		# arcade (there is no reflection probe for a full metal to mirror).
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.metallic = 0.6
		m.roughness = rough + 0.08
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 0.12
		m.rim_enabled = true
		m.rim = 0.4
		m.rim_tint = 0.8
		return m)


## Pegboard back panel for the prize wall.
static func pegboard_tex() -> Texture2D:
	return _cached("peg", func() -> Texture2D:
		var s := 128
		var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
		vgrad(img, Color(0.16, 0.1, 0.24), Color(0.1, 0.06, 0.16))
		for y in range(8, s, 16):
			for x in range(8, s, 16):
				disc(img, Vector2(x, y), 2.4, Color(0.03, 0.02, 0.05))
		return _finish_tex(img))
