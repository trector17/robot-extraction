extends RefCounted
## Rustfield's raised structures. Emit triangles into the neighbouring
## WorldGen batches, without putting extra actors or bodies on the decks.
const IRON := Color("4e4c43")
const SEAM := Color("282725")
const RED := Color("854328")
const OCHRE := Color("af7e32")
const PLATE := Color("736c5c")
const CHALK := Color("bdab83")
const FLARE := Color(1.0, 0.7, 0.3)


static func _box(mesh, frame: Transform3D, p: Vector3, size: Vector3, col: Color) -> void:
	mesh.box(frame.translated_local(p), size, col, true)


static func _tri(mesh, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	mesh._tri(a, b, c, (c - a).cross(b - a).normalized(), col)


static func _sheet(mesh, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	_tri(mesh, a, b, c, col)
	_tri(mesh, a, c, d, col)


# The front of each panel lies on local +Z. Painted stencils and
# pressed, domed fasteners share the same steel surface as their plate.
static func _paint(m, t: Transform3D, p: Vector3, w: float, h: float, c: Color) -> void:
	var x := Vector3.RIGHT * w * 0.5
	var y := Vector3.UP * h * 0.5
	_sheet(m, t * (p - x - y), t * (p - x + y), t * (p + x + y), t * (p + x - y), c)


static func _bolt(m, t: Transform3D, p: Vector3, r: float) -> void:
	var a := t * (p + Vector3.RIGHT * r)
	var centre := t * (p + Vector3.BACK * 0.008)
	for i in 6:
		var b := t * (p + Vector3.RIGHT.rotated(Vector3.BACK, TAU * (i + 1) / 6) * r)
		_tri(m, centre, b, a, PLATE if i < 3 else IRON)
		a = b


# Actual span numbers, independent of camera or district placement.
static func _marker(m, t: Transform3D, number: int) -> void:
	const DIGITS := [63, 6, 91, 79, 102, 109, 125, 7, 127, 111]
	_box(m, t, Vector3(0, 0, 0.031), Vector3(0.69, 0.466, 0.016), SEAM)
	for i in 2:
		var bits: int = DIGITS[number % 10 if i else floori(number / 10.0) % 10]
		for j in 7:
			if not (bits & (1 << j)):
				continue
			var x := 0.132 * (2 * i - 1) + (0.089 if j in [1, 2] else -0.089 if j in [4, 5] else 0.0)
			var y := 0.083 * float([2, 1, -1, -2, -1, 1, 0][j])
			var horizontal := j in [0, 3, 6]
			_paint(m, t, Vector3(x, y, 0.043), 0.189 if horizontal else 0.035,
				0.035 if horizontal else 0.145, CHALK)
	for s in [-1.0, 1.0]:
		_bolt(m, t, Vector3(0.294 * s, 0.172, 0.039), 0.024)


# The original solid wall still supplies all cover. The folded edges,
# repair straps, bolts and caps stay within its exact collision envelope.
static func parapet(g, pose: Transform3D, size: Vector3, side: float, number: int, ramp := false) -> void:
	g.col_box(pose, size)
	var t := pose.rotated_local(Vector3.UP, PI) if side > 0 else pose
	var m = g.geo(t.origin).use("steel")
	var h := size.y * 0.5
	var n := maxi(2, roundi(size.x / (2.42 if number < 20 else 2.73)))
	var span := size.x / n
	_box(m, t, Vector3.ZERO, Vector3(size.x, size.y - 0.018, 0.026), SEAM)
	_box(m, t, Vector3(0, -h + 0.071, 0), Vector3(size.x, 0.142, 0.118), IRON.darkened(0.23))
	var last := -size.x * 0.5
	for i in n:
		var seed_value := posmod(number * 13 + i * 23 + int(side) * 9, 67)
		var next := -size.x * 0.5 + span * (i + 1)
		if i < n - 1:
			next += 0.01 * (seed_value - 33)
		var centre := (last + next) * 0.5
		var width := next - last
		var panel := t.translated_local(Vector3.RIGHT * centre)
		var paint := OCHRE.lerp(RED, (seed_value % 12) * 0.035)
		if number >= 20 and seed_value % 5 == 2:
			paint = PLATE.lerp(IRON, 0.32)
		_box(m, panel, Vector3(0, 0.021, 0), Vector3(width - 0.018, size.y - 0.167, 0.048), paint)
		_box(m, panel, Vector3(0, -h + 0.176, 0), Vector3(width - 0.012, 0.073, 0.069), paint.darkened(0.46))
		_box(m, panel, Vector3(0, h - 0.042, 0), Vector3(width - 0.014, 0.084, 0.121), IRON.lerp(RED, 0.07 * (i % 5)))
		# Uneven hand wear below the cap. Patches of old paint remain
		# between the fasteners and above the more heavily rusted toes.
		for k in 5:
			var x := (k - 2) * width * 0.171
			var y := 0.011 * ((seed_value + k * k) % 5)
			_paint(m, panel, Vector3(x, h - 0.095 - y, 0.026), width * 0.171, 0.03 + y * 1.9, paint.darkened(0.34))
		var marked := not ramp and (i == 0 or i == n - 1 or (number >= 20 and i == n / 2))
		if marked:
			_marker(m, panel, number)
		if not ramp and number >= 20 and i in [0, n - 1]:
			var light := Vector3(0.508, 0.071, 0.033)
			_box(m, panel, light, Vector3(0.179, 0.243, 0.042), IRON)
			g.gbox(panel.translated_local(light + Vector3.BACK * 0.024), Vector3(0.092, 0.12, 0.017), FLARE)
		for x in [-width * 0.5 + 0.173, width * 0.5 - 0.173]:
			for y in [-h + 0.295, h - 0.194]:
				_bolt(m, panel, Vector3(x, y, 0.024), 0.041)
		var post := t.translated_local(Vector3.RIGHT * last)
		if i > 0:
			_box(m, post, Vector3.ZERO, Vector3(0.115, size.y - 0.008, 0.09), IRON)
			_box(m, post, Vector3(0, -h + 0.189, 0), Vector3(0.218, 0.164, 0.113), RED)
			_bolt(m, post, Vector3(0, -h + 0.197, 0.0565), 0.043)
		last = next
	for s in [-1.0, 1.0]:
		var foot := t.translated_local(Vector3.RIGHT * (s * (size.x * 0.5 - 0.081)))
		_box(m, foot, Vector3(0, -0.012, 0), Vector3(0.162, size.y - 0.024, 0.123), IRON)
		_box(m, foot, Vector3(0, h - 0.069, 0), Vector3(0.157, 0.138, 0.136), RED)


static func deck(g, t: Transform3D, length: float, width: float, vault: bool) -> void:
	var m = g.geo(t.origin).use("steel")
	var h := length * 0.5
	var w := width * 0.5
	var n := ceili(length / 1.4)
	var dx := length / n
	for i in n:
		var x := -h + (i + 0.5) * dx
		var finish := PLATE.lerp(IRON, 0.4 + 0.15 * (i % 4))
		if i == 0 or i == n - 1:
			finish = IRON.lerp(RED, 0.37)
		_box(m, t, Vector3(x, 0.006, 0), Vector3(dx - 0.042, 0.012, width - 0.161), finish)
		if i:
			_box(m, t, Vector3(x - dx * 0.5, 0.008, 0), Vector3(0.061, 0.016, width - 0.154), SEAM)
		for side in [-1.0, 1.0]:
			var z: float = side * (w - 0.281)
			_box(m, t, Vector3(x, 0.011, z), Vector3(dx - 0.077, 0.017, 0.258), finish.darkened(0.2))
			_box(m, t, Vector3(x, 0.012, z - side * 0.186), Vector3(dx - 0.125, 0.018, 0.056), OCHRE.darkened(0.22))
			for sign_x in [-1.0, 1.0]:
				var p := Vector3(x + sign_x * (dx * 0.5 - 0.134), 0.02, z)
				_bolt(m, t.rotated_local(Vector3.RIGHT, -PI * 0.5), Vector3(p.x, -p.z, p.y), 0.052)
		if vault and (i == 1 or i == n - 2 or i == n / 2):
			_box(m, t, Vector3(x, 0.014, 0), Vector3(dx - 0.176, 0.017, 1.169), SEAM)
			_box(m, t, Vector3(x, 0.02, 0), Vector3(dx - 0.264, 0.012, 1.094), RED.lerp(IRON, 0.48))
			for s in [-1.0, 1.0]:
				_box(m, t, Vector3(x + s * 0.246, 0.026, 0.523), Vector3(0.153, 0.016, 0.137), IRON)
				_box(m, t, Vector3(x + s * 0.236, 0.026, -0.356), Vector3(0.174, 0.014, 0.061), SEAM)
	for side in [-1.0, 1.0]:
		# Anchor the panels to a folded end shoe. The vertical return
		# is below the roof line and never crosses the landing.
		var x: float = side * (h - 0.454)
		_box(m, t, Vector3(x, 0.01, 0), Vector3(0.835, 0.028, width - 0.184), IRON)
		for j in 5:
			_box(m, t, Vector3(x + 0.167 * (j - 2), 0.023, 0), Vector3(0.064, 0.016, width - 0.249), PLATE)
		for z in [-1.0, 1.0]:
			_box(m, t, Vector3(x, -0.208, z * w), Vector3(0.879, 0.384, 0.211), RED)


# The ramp sits 50 cm outside this wall and its upper landing returns
# over the last 30 cm of the deck. At the rear of the climb leave room
# for both, including the underside of the landing. The first tier has
# spare ground inside the reserved footprint for larger piles of offcuts.
static func mound(g, centre: Vector3, span: float, y: float, height: float, tier: int, ramp: Vector3) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 76123 + tier * 971
	for outward in [Vector3.LEFT, Vector3.BACK, Vector3.RIGHT, Vector3.FORWARD]:
		var origin: Vector3 = centre + outward * (span * 0.5) + Vector3.UP * y
		var t := Transform3D(Basis(Vector3.UP.cross(outward), Vector3.UP, outward), origin)
		var m = g.geo(origin).use("rust")
		var half := span * 0.5
		for layer in 5:
			var start := -half
			while start < half - 0.001:
				var end := minf(start + rng.randf_range(2.89, 7.81), half)
				if half - end < 1.56:
					end = half
				var low: bool = outward == ramp and start < 11.0 and end > -11.0
				# The top landing wraps past the final 9 m corner.
				if tier == 2 and absf(outward.dot(ramp)) < 0.5:
					var toward := Vector3.UP.cross(outward).dot(ramp)
					low = maxf(start * toward, end * toward) > half - 0.45
				var limit := 0.341 if low else (1.99 if tier == 0 else 0.71)
				# Keep some exposed folded steel and faded, dusty sheet
				# between the rust seams, especially on the shaded ramp face.
				var finish := rng.randi_range(0, 5)
				m.use(["steel", "rust", "corrugated", "paint", "steel", "corrugated"][finish])
				var shade: Color = [IRON, RED, Color("aa9174"), Color("916047"), Color("988977"), Color("73786c")][finish]
				_fold(m, t, start, end, layer, limit, height - 0.35 if low else height, shade, rng)
				start = end
		for k in int(span / 2.46):
			var x := -half + 1.73 + k * 2.46
			if x > half - 1.73 or (outward == ramp and absf(x) < 12.0):
				continue
			var toe := (2.46 if tier == 0 else 0.81) * rng.randf_range(0.71, 1.0)
			m.use("corrugated" if k % 2 else "steel")
			_slump(m, t, x, toe, rng)
			if k % 4 == 1 and absf(x) < half - 3.14:
				# A torn chassis rail and a smaller buckled strap span several
				# layers. Keep the upper return outside the walkable deck.
				m.use("steel")
				_crumple(m, t, x, toe, height, tier + k)
			if (k + tier) % 4 == 0:
				# A sawn pipe caught in a compressed seam.
				var pipe := t.translated_local(Vector3(x, 1.28 + 0.68 * (k % 3), toe * 0.31))
				pipe = pipe.rotated_local(Vector3.RIGHT, 1.46)
				m.cyl(pipe, 0.383, 0.338, toe * 0.76, IRON, 10)
				m.cyl(pipe.translated_local(Vector3.UP * (toe * 0.38 + 0.031)), 0.37, 0.37, 0.084, RED, 10)
				m.cyl(pipe.translated_local(Vector3.UP * (toe * 0.38 + 0.063)), 0.279, 0.279, 0.037, SEAM, 10)


## What you stand on: trodden fill with odd sheets pressed into it. The tiers
## used to be one bare slab of rust colour, 44 m across.
static func terrace_top(g, centre: Vector3, span: float, y: float, tier: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5081 + tier * 331
	var m = g.geo(centre).use("dirt")
	var half := span * 0.5 - 0.06
	var fill := Color(0.36, 0.29, 0.22)
	m.quad(centre.x - half, centre.z - half, centre.x + half, centre.z + half, y + 0.006, fill)
	for i in int(span * span / 34.0):
		var half_size := Vector3(rng.randf_range(0.7, 2.1), 0, rng.randf_range(0.45, 1.3))
		var reach := half - 2.6
		var p := centre + Vector3(rng.randf_range(-reach, reach), 0, rng.randf_range(-reach, reach))
		p.y = y + 0.018 + 0.0011 * (i % 9)
		var kind := rng.randi_range(0, 4)
		m.use(["steel", "panel", "corrugated", "paint", "rust"][kind])
		var shade: Color = [IRON, Color("5f625e"), Color("8d7d66"), Color("74594a"), Color("5a4a3f")][kind]
		shade = shade.darkened(rng.randf() * 0.2)
		var t := Transform3D(Basis(Vector3.UP, rng.randf() * TAU), p)
		_sheet(m, t * (half_size * Vector3(-1, 0, 1)), t * (half_size * Vector3(-1, 0, -1)),
			t * (half_size * Vector3(1, 0, -1)), t * half_size, shade)


static func _crumple(m, t: Transform3D, x: float, depth: float, height: float, phase: int) -> void:
	var side := 1.0 if phase % 3 == 0 else -1.0
	var size := 1.28 + 0.52 * sin(phase * 3.1)
	for band in 2:
		var last := PackedVector3Array()
		for i in 6:
			var u := i / 5.0
			var center := x + (u - 0.5) * 4.7
			var z := depth * (0.68 - u * 0.14 + 0.13 * cos(1.83 * i + phase))
			var y := height * (0.76 - band * 0.21) + size * side * (u - 0.44)
			y += 0.36 * sin(5.07 * u + phase) + 0.126 * cos(i * 3.1)
			var row := PackedVector3Array([t * Vector3(center, minf(y - 0.221, height - 0.075), -0.028),
				t * Vector3(center, y - 0.185, z), t * Vector3(center, y + 0.125, z + 0.083),
				t * Vector3(center, y + 0.17, z - 0.122),
				t * Vector3(center, minf(y + 0.057, height - 0.03), -0.018)])
			if i:
				var tint := [SEAM, IRON.lerp(RED, 0.47) if band else PLATE, OCHRE if band else CHALK, IRON]
				for j in 4:
					_sheet(m, last[j], last[j + 1], row[j + 1], row[j], tint[j])
			last = row


# Uneven seams, a buckled central fold and torn returns. Each torn
# section is closed, and is tied into the buried retaining plates.
static func _fold(m, t: Transform3D, start: float, end: float, layer: int, depth: float, height: float,
		colour: Color, rng: RandomNumberGenerator) -> void:
	var n := maxi(3, ceili((end - start) / 0.953))
	var bottom := Vector3.ZERO
	var mid := Vector3.ZERO
	var top := Vector3.ZERO
	var base := Vector3.ZERO
	var back := Vector3.ZERO
	var tier := layer / 5.0
	var reach := depth * (1.0 - tier * 0.65)
	var tilt := rng.randf_range(-0.686, 0.686)
	# Slump the stack as a whole, then offset individual crushed ends.
	var phase := t.basis.z.x * 2.16 + t.basis.z.z * 4.31 + t.origin.y * 0.85
	var slip := sin(1.03 * start + phase + layer * 1.17)
	for i in n + 1:
		var u := float(i) / n
		var x := lerpf(start, end, u)
		var sag := 0.392 * sin(0.449 * x + phase) + 0.31 * cos(0.706 * x + 1.433 * phase)
		var shift := tilt * (u - 0.5) + rng.randf_range(-0.146, 0.146) + 0.112 * slip
		shift += sag * sin(PI * tier)
		var a := 0.007 if layer == 0 else clampf(height * tier + shift, 0.025, height - 0.37)
		var b := clampf(height * (tier + 0.23) + shift - rng.randf_range(0.026, 0.097), a + 0.246, height - 0.045)
		if layer == 4:
			# Only the outside of the crest rises above the deck.
			var crest := maxf(-0.091, 0.27 + 1.08 * sag + 0.257 * slip + shift * 0.57)
			b = height if depth < 0.38 else height + crest + rng.randf_range(-0.093, 0.18)
		var z := maxf(0.228, reach * rng.randf_range(0.62, 1.0))
		if depth >= 0.38:
			z *= 1.16 + 0.51 * slip + 0.18 * sin(u * 3.19 + phase)
			z = maxf(z, 0.21)
		var next_bottom := t * Vector3(x, a, z * 0.87)
		var next_mid := t * Vector3(x, lerpf(a, b, rng.randf_range(0.32, 0.8)), z + rng.randf_range(-0.048, 0.065))
		var skew := 0.218 * sin(3.51 * layer + start) * sin(PI * u)
		var next_top := t * Vector3(x + skew, b, z * rng.randf_range(0.63, 1.03))
		var next_back := t * Vector3(x, minf(b - 0.029, height - 0.052), 0.042 if b > height else -0.026)
		var next_base := t * Vector3(x, a + 0.025, -0.046)
		if i == 0:
			_sheet(m, next_bottom, next_base, next_back, next_mid, SEAM)
			_tri(m, next_mid, next_back, next_top, SEAM)
		else:
			var tone := colour.lerp(CHALK, 0.15).darkened(rng.randf_range(0.0, 0.14))
			_sheet(m, bottom, mid, next_mid, next_bottom, tone.darkened(0.21))
			_sheet(m, mid, top, next_top, next_mid, tone)
			_sheet(m, bottom, next_bottom, next_base, base, SEAM)
			_sheet(m, top, back, next_back, next_top, tone.lerp(CHALK, 0.24))
			var edge := mid.lerp(top, 0.73) + t.basis.z * 0.022
			var edge_next := next_mid.lerp(next_top, 0.79) + t.basis.z * 0.022
			_sheet(m, edge, top, next_top, edge_next, PLATE.lerp(CHALK, rng.randf()))
		bottom = next_bottom
		mid = next_mid
		top = next_top
		back = next_back
		base = next_base
	_sheet(m, mid, back, base, bottom, SEAM)
	_tri(m, top, back, mid, SEAM)


static func _slump(m, t: Transform3D, x: float, depth: float, rng: RandomNumberGenerator) -> void:
	# Torn sheet fans have no flat, unsupported overhang. Both ends
	# are buried: one in the wall, the other under the existing ground.
	for i in 3:
		var width := rng.randf_range(0.33, 1.05)
		var p := x + (i - 1.0) * 0.58
		var d := depth * rng.randf_range(0.7, 1.08)
		var h := rng.randf_range(0.93, 3.37)
		var a := t * Vector3(p - width, h, -0.02)
		var b := t * Vector3(p + width, h * 0.77, -0.02)
		var c := t * Vector3(p + width * 0.37, h * 0.39, d * 0.77)
		var e := t * Vector3(p - width * 0.72, h * 0.32, d * 0.67)
		var f := t * Vector3(p - width * 0.31, -0.011, d)
		var j := t * Vector3(p + width * 0.58, -0.025, d * 0.83)
		var tone := RED.lerp(CHALK, rng.randf())
		_sheet(m, e, a, b, c, tone)
		_sheet(m, f, e, c, j, tone.darkened(0.24))
		var anchor := t * Vector3(p, -0.02, -0.05)
		_tri(m, e, f, anchor, SEAM)
		_tri(m, e, anchor, a, SEAM)
		_tri(m, c, b, anchor, IRON)
		_tri(m, c, anchor, j, IRON)


static func slope(g, a: Vector3, b: Vector3, width: float) -> void:
	var x := (b - a).normalized()
	var z := x.cross(Vector3.UP).normalized()
	var t := Transform3D(Basis(x, z.cross(x), z), (a + b) * 0.5)
	var m = g.geo(t.origin).use("steel")
	var length := a.distance_to(b)
	for s in [-1.0, 1.0]:
		var rail := t.translated_local(Vector3(0, -0.247, s * width * 0.5))
		if s < 0:
			rail = rail.rotated_local(Vector3.UP, PI)
		_box(m, rail, Vector3.ZERO, Vector3(length - 0.035, 0.418, 0.049), PLATE)
		_box(m, rail, Vector3(0, 0.131, 0), Vector3(length - 0.041, 0.089, 0.082), CHALK)
		for i in 5:
			var p := Vector3((i - 2) * length * 0.2, -0.012, 0.037)
			_box(m, rail, p, Vector3(0.159, 0.391, 0.06), RED)
			_bolt(m, rail, p + Vector3.BACK * 0.03, 0.064)


## Rusting shoes bear on the existing piers. The full driving lane
## between the ramp foundations stays clear up to the deck soffit.
static func shoe(g, post: Transform3D) -> void:
	var m = g.geo(post.origin).use("rust")
	_box(m, post, Vector3(0, -0.048, 0), Vector3(1.49, 0.124, 3.41), RED)
	_box(m, post, Vector3(0, -0.164, 0), Vector3(1.225, 0.166, 3.16), SEAM)
	for side in [-1.0, 1.0]:
		_box(m, post, Vector3(side * 0.479, -0.535, 0), Vector3(0.11, 0.61, 1.39), IRON)
		for edge in [-1.0, 1.0]:
			var brace := post.translated_local(Vector3(side * 0.57, -0.378, edge * 1.33))
			brace.basis *= Basis(Vector3.BACK, -side * 0.366)
			_box(m, brace, Vector3.ZERO, Vector3(0.108, 0.633, 0.19), RED)
			_box(m, post, Vector3(side * 0.539, -0.635, edge * 0.514), Vector3(0.086, 0.159, 0.139), PLATE)


## Sill plates, repairs and worn sidewalls follow the actual flyover
## frame. Only render geometry belongs here. The closed slab is still
## the full collision surface, including the two ramp landings.
static func flyover(g, top: Transform3D, length: float, width: float) -> void:
	var old: String = g.fam
	var edge := width * 0.5 - 0.6
	var pitch := 18.0
	var joint := -length * 0.5 + pitch * 0.5
	var bay := 0
	while joint < length * 0.5 - 4.0:
		var seam := top.translated_local(Vector3(joint, 0, 0))
		# Leave a narrow break under the centre dashes. The lips stay
		# below the lane paint. Boots and wheels can cross without a step.
		for side in [-1.0, 1.0]:
			g.fam = "steel"
			var steel = g.geo(seam.origin)
			var z: float = side * (edge + 0.18) * 0.5
			var span := edge - 0.18
			steel.box(seam.translated_local(Vector3(0, 0.002, z)), Vector3(0.38, 0.019, span), SEAM)
			for s in [-1.0, 1.0]:
				steel.box(seam.translated_local(Vector3(0.139 * s, 0.009, z)), Vector3(0.091, 0.018, span), PLATE)
			# Kick strip and an oxidized channel over the joint. Both
			# keep the yellow guide stripe visible from the far ramp.
			var curb := seam.translated_local(Vector3(0, 0, side * edge))
			steel.box(curb.translated_local(Vector3(0, 0.44, 0)), Vector3(0.29, 0.88, 0.078), RED, true)
			for y in [0.16, 0.73]:
				steel.box(curb.translated_local(Vector3(0, y, -0.041 * side)), Vector3(0.084, 0.085, 0.042), PLATE)
			g.fam = "concrete"
			var wall = g.geo(curb.origin)
			for k in 6:
				var d: float = -7.28 + k * 2.91 + 0.19 * sin(joint + k)
				if absf(joint + d) > length * 0.5 - 1.6:
					continue
				var h: float = 0.23 + 0.12 * sin(d + side * joint)
				wall.box(curb.translated_local(Vector3(d, h * 0.5, 0)), Vector3(2.68, h, 0.034), IRON)
				if (k + bay) % 3 == 0:
					wall.box(curb.translated_local(Vector3(d, 0.62, 0)), Vector3(1.97, 0.071, 0.039), PLATE)
		# One side has been resurfaced ahead of this joint. Leave the
		# other side dusty so alternating repairs break up the straight.
		g.fam = "asphalt"
		var asphalt = g.geo(seam.origin)
		var mid := (2.39 + 0.44 * sin(1.61 * bay)) * (1 if bay % 2 else -1)
		var reach := minf(3.3 + 2.41 * absf(cos(bay * 2.73)), length * 0.5 - joint - 0.42)
		var patch := IRON.lerp(PLATE, 0.11 * (bay % 4))
		var base := seam.translated_local(Vector3(0, 0.014, mid))
		_sheet(asphalt, base * Vector3(0.24, 0, -1.26), base * Vector3(reach, 0, -1.14),
			base * Vector3(reach - 0.39, 0, 1.41), base * Vector3(0.24, 0, 1.29), patch)
		for side in [-1.0, 1.0]:
			var z: float = 0.89 * side
			_sheet(asphalt, base * Vector3(0.29, 0.006, z - 0.18), base * Vector3(reach + 0.15, 0.006, z - 0.123),
				base * Vector3(reach - 0.24, 0.006, z + 0.086), base * Vector3(0.31, 0.006, z + 0.19), patch.darkened(0.28))
		bay += 1
		joint += pitch
	g.fam = old


static func _wash(wall, a: Vector3, b: Vector3, c: Vector3, d: Vector3, low: Color, high: Color) -> void:
	_tri(wall, a, b, c, low)
	wall.c[-2] = high
	wall.c[-1] = high
	_tri(wall, a, c, d, low)
	wall.c[-2] = high


## Face +Z points away from the concrete. Reuse the wall's original
## material and tint so the ends of the streaks fade into the surface.
static func water_marks(g, face: Transform3D, width: float, height: float, tint: Color) -> void:
	var wall = g.geo(face.origin)
	var steps := ceili(width / 0.19)
	var last := []
	var phase := face.origin.x + 0.32 * face.origin.z
	var wet := tint.lerp(SEAM, 0.64)
	var mineral := tint.lerp(CHALK, 0.58)
	for i in steps + 1:
		var x := (float(i) / steps - 0.5) * width
		var r := 0.018 * sin(i * 2.43 + phase) + 0.039 * cos(phase - i * 0.53)
		var h := 0.34 + r
		var row := [face * Vector3(x, 0.006, 0.012), face * Vector3(x, h - 0.082, 0.012),
			face * Vector3(x, h, 0.012), face * Vector3(x, h + 0.11 + r * 0.71, 0.012)]
		if i > 0:
			_wash(wall, last[0], last[1], row[1], row[0], wet, tint.darkened(0.27))
			_wash(wall, last[1], last[2], row[2], row[1], tint.darkened(0.27), mineral)
			_wash(wall, last[2], last[3], row[3], row[2], mineral, tint)
		last = row
	# A few closely spaced stains collect beneath the expansion joints.
	for j in ceili(width * 0.47):
		var x := width * (0.36 * sin(phase + j * 2.7))
		for i in 5:
			var shade := tint.lerp(wet, 0.47 if i % 2 else 0.84)
			var dx := x + 0.114 * (i - 2)
			var w := 0.047 + 0.009 * sin(i + phase)
			var bottom := height * (0.61 + 0.28 * sin(phase * 1.26 + i * 3.49 + j))
			var p := face * Vector3(dx, height, 0.007)
			var q := face * Vector3(dx + 0.053 * cos(phase + j), height - bottom, 0.007)
			var span := face.basis.x * w
			_wash(wall, q - span * 0.64, p - span, p + span, q + span * 0.68, tint, shade)
	# Shallow cap repairs with an irregular dark joint. The lower flash is
	# the scoured edge of the formwork, visible even beneath the deck.
	_paint(wall, face, Vector3(0, height - 0.079, 0.016), width, 0.134, Color("97866c"))
	_paint(wall, face, Vector3(0, height - 0.16, 0.017), width, 0.031, SEAM)
	var repairs := maxi(1, floori(width / 2.6))
	for i in repairs:
		var x := width * ((i + 0.5) / repairs - 0.5)
		var h := minf(height * 0.39, 0.65)
		var plate := face.translated_local(Vector3(x, height - 0.17 - h * 0.5, 0.018))
		_box(wall, plate, Vector3(0, 0, 0), Vector3(0.19, h, 0.06), IRON)
		for s in [-1, 1]:
			_bolt(wall, plate, Vector3(0, s * h * 0.36, 0.033), 0.052)
		_paint(wall, plate, Vector3(0.15, 0.026, 0.002), 0.054, h * 0.87, RED.darkened(0.19))


static func flyover_pier(g, foot: Transform3D, height: float, tint: Color) -> void:
	# The existing cap hides the highest 60 cm of the cast pier.
	if height < 1.9:
		return
	for i in 4:
		var face := Transform3D(foot.basis * Basis(Vector3.UP, PI * 0.5 * i), foot.origin)
		var span := 2.2 if i % 2 == 0 else 7.0
		var depth := 3.5 if i % 2 == 0 else 1.1
		water_marks(g, face.translated_local(Vector3.BACK * depth), span, height - 0.6, tint)


static func worn_dash(g, at: Transform3D, i: int) -> void:
	var c := OCHRE.lerp(CHALK, 0.13 + 0.1 * cos(i * 2.73))
	# End chipping and a crosswise break. The clear width, repetition
	# distance and centre of the original guidance line are unchanged.
	var split := 0.61 * sin(i * 1.27)
	var gap := 0.086 + 0.035 * cos(i + 0.7)
	for side in [-1.0, 1.0]:
		var inner: float = split + side * gap
		var end: float = side * (1.37 + 0.11 * cos(i + side))
		var dx: float = (inner + end) * 0.5
		var ink := c.lerp(PLATE, 0.11 * ((i + int(side) + 1) % 4))
		g.vbox(at.translated_local(Vector3(dx, 0, 0)), Vector3(absf(end - inner), 0.02, 0.223), ink)
		g.vbox(at.translated_local(Vector3(dx, 0, side * 0.118)), Vector3(absf(end - inner) * 0.69, 0.017, 0.023), ink.darkened(0.09))
