extends Node
## ArcadeArt drawing primitives: new (span) versions against the old (bounding box) versions.
const New := preload("res://scripts/hub/arcade/arcade_art.gd")

static func old__blend(img: Image, x: int, y: int, col: Color, a: float, wrap: bool) -> void:
	var w := img.get_width()
	var h := img.get_height()
	if wrap:
		x = posmod(x, w)
		y = posmod(y, h)
	elif x < 0 or y < 0 or x >= w or y >= h:
		return
	var b := img.get_pixel(x, y)
	img.set_pixel(x, y, Color(lerpf(b.r, col.r, a), lerpf(b.g, col.g, a), lerpf(b.b, col.b, a), maxf(b.a, a * col.a + b.a * (1.0 - a))))


static func old_disc(img: Image, c: Vector2, r: float, col: Color, wrap: bool = false) -> void:
	for y in range(int(floor(c.y - r)) - 1, int(ceil(c.y + r)) + 1):
		for x in range(int(floor(c.x - r)) - 1, int(ceil(c.x + r)) + 1):
			var d := Vector2(x + 0.5, y + 0.5).distance_to(c)
			if d <= r + 0.5:
				old__blend(img, x, y, col, clampf(r + 0.5 - d, 0.0, 1.0) * col.a, wrap)


static func old_ring(img: Image, c: Vector2, r: float, thick: float, col: Color, wrap: bool = false) -> void:
	var ro := r + thick * 0.5
	for y in range(int(floor(c.y - ro)) - 1, int(ceil(c.y + ro)) + 1):
		for x in range(int(floor(c.x - ro)) - 1, int(ceil(c.x + ro)) + 1):
			var d := absf(Vector2(x + 0.5, y + 0.5).distance_to(c) - r)
			if d <= thick * 0.5 + 0.5:
				old__blend(img, x, y, col, clampf(thick * 0.5 + 0.5 - d, 0.0, 1.0) * col.a, wrap)


static func old_line(img: Image, a: Vector2, b: Vector2, thick: float, col: Color, wrap: bool = false) -> void:
	var r := thick * 0.5
	var lo := Vector2(minf(a.x, b.x) - r - 1, minf(a.y, b.y) - r - 1)
	var hi := Vector2(maxf(a.x, b.x) + r + 1, maxf(a.y, b.y) + r + 1)
	var ab := b - a
	var l2 := maxf(0.0001, ab.length_squared())
	for y in range(int(lo.y), int(hi.y) + 1):
		for x in range(int(lo.x), int(hi.x) + 1):
			var p := Vector2(x + 0.5, y + 0.5)
			var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
			var d := p.distance_to(a + ab * t)
			if d <= r + 0.5:
				old__blend(img, x, y, col, clampf(r + 0.5 - d, 0.0, 1.0) * col.a, wrap)


static func old_poly(img: Image, pts: PackedVector2Array, col: Color, wrap: bool = false) -> void:
	var lo := pts[0]
	var hi := pts[0]
	for p in pts:
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	for y in range(int(lo.y), int(hi.y) + 1):
		for x in range(int(lo.x), int(hi.x) + 1):
			if Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), pts):
				old__blend(img, x, y, col, col.a, wrap)




func _ready() -> void:
	_run.call_deferred()


func _diff(a: Image, b: Image) -> int:
	var da := a.get_data()
	var db := b.get_data()
	var n := 0
	for i in range(0, da.size(), 4):
		if da[i] != db[i] or da[i + 1] != db[i + 1] or da[i + 2] != db[i + 2] or da[i + 3] != db[i + 3]:
			n += 1
	return n


func _run() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var worst := {}
	var total := {}
	for trial in 160:
		var size := 128 if trial % 2 == 0 else 200
		var a := Image.create(size, size, false, Image.FORMAT_RGBA8)
		var b := Image.create(size, size, false, Image.FORMAT_RGBA8)
		var fill := Color(rng.randf(), rng.randf(), rng.randf(), 1.0 if trial % 5 != 0 else 0.0)
		a.fill(fill)
		b.fill(fill)
		var kind := trial % 4
		var col := Color(rng.randf(), rng.randf(), rng.randf(), 1.0 if rng.randf() < 0.5 else rng.randf_range(0.1, 0.95))
		var wrap := rng.randf() < 0.25
		var name := ""
		match kind:
			0:
				name = "disc"
				var c := Vector2(rng.randf_range(-20, size + 20), rng.randf_range(-20, size + 20))
				var r := rng.randf_range(0.5, 70)
				old_disc(a, c, r, col, wrap)
				New.disc(b, c, r, col, wrap)
			1:
				name = "ring"
				var c := Vector2(rng.randf_range(-20, size + 20), rng.randf_range(-20, size + 20))
				var r := rng.randf_range(0.5, 70)
				var th := rng.randf_range(0.5, 12)
				if trial < 40:
					print("ring c=%s r=%.2f th=%.2f col.a=%.2f wrap=%s" % [c, r, th, col.a, wrap])
				old_ring(a, c, r, th, col, wrap)
				New.ring(b, c, r, th, col, wrap)
			2:
				name = "line"
				var p0 := Vector2(rng.randf_range(-30, size + 30), rng.randf_range(-30, size + 30))
				var p1 := Vector2(rng.randf_range(-30, size + 30), rng.randf_range(-30, size + 30))
				if trial % 8 == 2:
					p1.y = p0.y
				var th := rng.randf_range(0.5, 10)
				old_line(a, p0, p1, th, col, wrap)
				New.line(b, p0, p1, th, col, wrap)
			_:
				name = "poly"
				var pts := PackedVector2Array()
				var cc := Vector2(rng.randf_range(10, size - 10), rng.randf_range(10, size - 10))
				if trial % 8 == 3:
					pts = New.star(cc, rng.randf_range(15, 60), rng.randf_range(5, 14), 5, rng.randf())
				else:
					for k in rng.randi_range(3, 5):
						pts.append(cc + Vector2(rng.randf_range(-70, 70), rng.randf_range(-70, 70)))
				old_poly(a, pts, col, wrap)
				New.poly(b, pts, col, wrap)
		var d := _diff(a, b)
		if d > 0 and name == "ring" and trial < 40:
			print("ring trial %d diff %d" % [trial, d])
			var shown := 0
			for yy in size:
				for xx in size:
					if a.get_pixel(xx, yy) != b.get_pixel(xx, yy) and shown < 4:
						shown += 1
						print("   px %d,%d old %s new %s" % [xx, yy, a.get_pixel(xx, yy), b.get_pixel(xx, yy)])
		total[name] = int(total.get(name, 0)) + d
		worst[name] = maxi(int(worst.get(name, 0)), d)
	for k in total:
		print("prim %s: differing pixels total %d worst image %d" % [k, total[k], worst[k]])
	# the real textures, drawn both ways
	get_tree().quit(0)
