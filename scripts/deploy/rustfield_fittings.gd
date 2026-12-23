extends RefCounted
## Small permanent fittings, grouped by material into one static mesh per bay.

const COAL := Color("252827")
const IRON := Color("605e54")
const RUST := Color("77452e")
const CREAM := Color("ad9870")
const AMBER := Color("9f7740")
const CRIMSON := Color("80432c")
const CONCRETE := Color("665e52")


static func build(parent: Node3D, id: String) -> void:
	var g := WorldGen._Geo.new()
	if id in ["scrap_hills", "crusher_heap"]:
		_rails(g, id == "crusher_heap")
	elif id == "container_port":
		_strokes(g, -0.4, 1.65, 2.55, AMBER)
	elif id == "old_foundry":
		_drain(g, -2.58, 0.80, 3.5)
	else:
		_pad(g, CRIMSON if id == "redline_row" else AMBER)
		match id:
			"redline_row":
				_boom(g)
			"vault_works":
				_bunker(g)
			"rust_town":
				_conduits(g)
			"pike_street":
				_main(g)
	var mesh := MeshInstance3D.new()
	mesh.name = "SiteWorks"
	mesh.set_meta("no_auto_surface", true)
	mesh.mesh = g.to_mesh(func(f: String) -> Material: return SurfaceMats.family(f, false))
	mesh.visibility_range_end = 74.0
	parent.add_child(mesh)


static func _box(g, p: Vector3, size: Vector3, col: Color, tilt := 0.0) -> void:
	g.box(Transform3D(Basis(Vector3.BACK, tilt), p), size, col, true)


static func _pipe(g, a: Vector3, b: Vector3, r: float, col: Color) -> void:
	var axis := (b - a).normalized()
	var frame := Basis(Quaternion(Vector3.UP, axis))
	g.cyl(Transform3D(frame, (a + b) * 0.5), r, r, a.distance_to(b), col, 10)


static func _strokes(g, x: float, z: float, width: float, color: Color) -> void:
	g.use("paint")
	for side in [-1, 1]:
		var cx: float = x + side * width
		for j in range(10):
			var patch := 0.13 if j in [2, 6] else 0.27
			var edge := z - j * 0.33
			# Worn breaks interrupt the stripe at the larger tread marks.
			var chip := 0.012 * posmod(j * 7 + int(side), 4)
			g.quad(cx - 0.047 + chip, edge + chip, cx + 0.047, edge + patch, 0.013,
				color.lerp(RUST, 0.19 * (j % 3)).darkened(0.08 * (j % 4)))
		for j in range(3):
			var a: float = cx - side * (0.14 + j * 0.29)
			g.quad(a - 0.13, z + 0.27, a + 0.13, z + 0.36, 0.014, color)


static func _drain(g, x: float, z: float, width: float) -> void:
	g.use("steel")
	_box(g, Vector3(x, 0.013, z), Vector3(width, 0.018, 0.33), COAL)
	for side in [-1, 1]:
		_box(g, Vector3(x, 0.027, z + side * 0.14), Vector3(width, 0.025, 0.035), IRON)
	var count := floori(width / 0.108)
	for i in count:
		_box(g, Vector3(x + (i + 0.5) * width / count - width * 0.5, 0.023, z),
			Vector3(0.032, 0.023, 0.255), RUST if i % 7 == 0 else IRON)


# Stain the concrete itself. No decal surface or transparent draw.
# The machine runners sit over two oil tracks. Rust spreads from
# the post sockets and a dusty rim remains along the outer slabs.
static func _stained_tile(g, x: float, z: float, base: Color) -> void:
	const CELLS := 6
	for i in CELLS:
		for j in CELLS:
			var u := x - 0.897 + i * 1.794 / CELLS
			var v := z - 1.244 + j * 2.488 / CELLS
			g.quad(u, v, u + 1.794 / CELLS, v + 2.488 / CELLS, 0.007, base)
			for k in range(g.v.size() - 6, g.v.size()):
				var p: Vector3 = g.v[k]
				var patch := 0.5 + 0.5 * sin(p.x * 7.1 + p.z * 1.8) * cos(p.z * 5.7)
				var line := absf(absf(p.x) - 1.61)
				var runners := (1.0 - smoothstep(0.10, 0.71, line)) * (1.0 - smoothstep(1.0, 1.9, absf(p.z + 0.3)))
				var hull := (1.0 - smoothstep(1.72, 2.57, absf(p.x))) * (1.0 - smoothstep(0.81, 1.65, absf(p.z + 0.33)))
				var foot := Vector2(absf(p.x) - 2.63, p.z - 1.68)
				var rust := 1.0 - smoothstep(0.08, 0.59 + 0.21 * patch, foot.length())
				var oil := (0.21 * hull + 0.36 * runners + 0.38 * rust) * (0.75 + 0.25 * patch)
				g.c[k] = base.lerp(RUST, 0.66 * rust).darkened(oil + 0.085 * patch)


static func _pad(g, stripe: Color) -> void:
	g.use("concrete")
	for i in range(-2, 3):
		for j in [-1, 1]:
			var x := i * 1.82
			var z: float = j * 1.255
			_stained_tile(g, x, z, CONCRETE.darkened(0.04 * abs(i + j)))
	_strokes(g, 0.0, 1.49, 2.57, stripe)
	_drain(g, 0.0, 2.205, 4.75)
	for s in [-1.0, 1.0]:
		_post(g, Vector3(s * 2.63, 0, 1.68), stripe)


static func _post(g, p: Vector3, accent: Color) -> void:
	g.use("steel")
	_box(g, p + Vector3.UP * 0.04, Vector3(0.33, 0.08, 0.33), IRON)
	for x in [-0.12, 0.12]:
		for z in [-0.12, 0.12]:
			_pipe(g, p + Vector3(x, 0.08, z), p + Vector3(x, 0.115, z), 0.024, COAL)
	g.use("paint")
	var start: int = g.v.size()
	_pipe(g, p + Vector3.UP * 0.075, p + Vector3.UP * 1.14, 0.11, accent)
	for i in range(start, g.v.size()):
		var v: Vector3 = g.v[i] - p
		var scuff := 0.14 + 0.12 * sin(v.x * 58.0 + v.z * 72.0)
		var scale := 1.0 - smoothstep(0.0, 1.0, v.y)
		g.c[i] = accent.lerp(RUST, scuff + 0.48 * scale).darkened(0.34 * scale)
	for h in [0.24, 0.54, 0.84]:
		_pipe(g, p + Vector3.UP * h, p + Vector3.UP * (h + 0.145), 0.113, COAL.lerp(RUST, 0.37 * (1.0 - h)))
	_pipe(g, p + Vector3.UP * 1.024, p + Vector3.UP * 1.091, 0.113, CREAM)
	_pipe(g, p + Vector3.UP * 1.14, p + Vector3.UP * 1.178, 0.115, IRON)


static func _boom(g) -> void:
	g.use("steel")
	_box(g, Vector3(4.06, 0.64, 0.09), Vector3(0.63, 1.28, 0.68), COAL)
	_box(g, Vector3(4.06, 1.30, 0.09), Vector3(0.69, 0.1, 0.74), IRON)
	g.use("paint")
	_box(g, Vector3(4.06, 0.57, 0.44), Vector3(0.51, 0.91, 0.035), CRIMSON)
	_box(g, Vector3(3.19, 1.13, 0.57), Vector3(2.53, 0.17, 0.12), CREAM)
	for i in 6:
		_box(g, Vector3(2.13 + i * 0.391, 1.13, 0.57), Vector3(0.187, 0.171, 0.125), CRIMSON)
	_pipe(g, Vector3(4.06, 1.13, 0.43), Vector3(4.06, 1.13, 0.72), 0.16, COAL)


static func _bunker(g) -> void:
	g.use("concrete")
	_box(g, Vector3(0, 2.2, -2.06), Vector3(5.56, 4.4, 1.26), CONCRETE.darkened(0.15))
	_box(g, Vector3(0, 4.53, -2.06), Vector3(5.87, 0.26, 1.52), IRON)
	for i in 5:
		_box(g, Vector3(3.26, 0.392 + 0.782 * i, -2.09), Vector3(0.94, 0.75, 1.17), CONCRETE)
	g.use("steel")
	for x in [-2.646, 2.646]:
		_box(g, Vector3(x, 2.17, -1.42), Vector3(0.20, 4.34, 0.32), IRON)


static func _conduits(g) -> void:
	for x in [-0.28, 0.28]:
		g.use("steel")
		_pipe(g, Vector3(x, 0.07, 0.72), Vector3(x, 0.07, 1.88), 0.064, COAL)
		for z in [1.33, 1.67]:
			_pipe(g, Vector3(x, 0.07, z), Vector3(x, 0.07, z + 0.047), 0.077, IRON)
	_box(g, Vector3(0, 0.082, 1.914), Vector3(1.15, 0.15, 0.25), RUST)


static func _main(g) -> void:
	g.use("steel")
	for z in [-0.75, 0.112]:
		var p := Vector3(-3.48, 0.81, z)
		_pipe(g, p - Vector3.UP * 0.81, p, 0.185, IRON)
		_pipe(g, p, p + Vector3.RIGHT, 0.187, IRON)
		for i in [0.25, 0.82]:
			_pipe(g, p + Vector3.RIGHT * i, p + Vector3.RIGHT * (i + 0.094), 0.258, RUST)


static func _rails(g, red: bool) -> void:
	g.use("steel")
	for side in [-1, 1]:
		var x: float = side * 1.60
		_box(g, Vector3(x, 0.04, 1.84), Vector3(0.22, 0.08, 1.99), RUST)
		for j in 5:
			_box(g, Vector3(x, 0.085, 1.19 + j * 0.38), Vector3(0.31, 0.067, 0.077), IRON)
	g.use("paint")
	for i in range(-4, 5):
		_box(g, Vector3(i * 0.31, 0.022, 2.57), Vector3(0.19, 0.022, 0.31), AMBER if i % 2 else COAL)
	_post(g, Vector3(-2.23, 0, 1.74), CRIMSON if red else AMBER)


# Reuse one mesh per type across all the generated landmarks, including
# secondary stacks and cranes. The first horizontal braces are above traffic.
static func landmarks(parent: Node3D, marks: Array) -> void:
	var cache := {}
	for mark in marks:
		var label := String(mark.name).trim_suffix(" 2").trim_suffix(" 3")
		var kind := ""
		if label.ends_with(" Water Tower"):
			kind = "Tower"
		elif label in ["Scrap Hills Crane", "Crusher Heap Crane"]:
			kind = "Crane"
		elif label in ["Old Foundry Smokestack", "Vault Works Smokestack"]:
			kind = "Stack"
		elif label == "Container Port Gantry":
			kind = "Gantry"
		else:
			continue
		if not cache.has(kind):
			var g := WorldGen._Geo.new()
			match kind:
				"Tower":
					_truss(g, 3.0, 4.0, 5.0, 2)
					_catwalk(g, 14.91, 4.1, 4.98)
					_ladder(g, Vector3(0, 4.05, 5.14), 11.81, 2.15, 5.0)
				"Crane":
					_truss(g, 0.90, 5.0, 3.0, 6)
					_catwalk(g, 11.0, 1.41, 2.00)
					_ladder(g, Vector3(0, 5.0, 2.17), 6.95, 1.28, 3.0)
				"Stack":
					_catwalk(g, 13.28, 2.35, 3.24)
					_ladder(g, Vector3(0, 5.0, 3.40), 9.2, 1.15)
					for y in [7.1, 10.9, 16.2]:
						_band(g, y, 2.64 - (y - 5.0) * 0.018)
				"Gantry":
					for side in [-1, 1]:
						_ladder(g, Vector3(10 * side, 3.75, 5.23), 14.88, 0.31)
			cache[kind] = g.to_mesh(func(f: String) -> Material: return SurfaceMats.family(f, false))
		var detail := MeshInstance3D.new()
		detail.name = kind + "Steelwork"
		detail.position = mark.pos
		detail.set_meta("no_auto_surface", true)
		detail.set_meta("landmark", mark.name)
		detail.mesh = cache[kind]
		detail.visibility_range_end = 117.0
		parent.add_child(detail, true)


static func _truss(g, half: float, start: float, height: float, levels: int) -> void:
	g.use("steel")
	for face in 4:
		var side := Basis(Vector3.UP, face * PI * 0.5)
		for i in levels:
			var y := start + height * i
			var span := half * (1.0 if i % 2 else -1.0)
			var a := side * Vector3(span, y + 0.05, half)
			var b := side * Vector3(-span, y + height - 0.05, half)
			_pipe(g, a, b, 0.077, IRON)
			if half > 1.0:
				_pipe(g, a + Vector3.UP * (height - 0.1), b - Vector3.UP * (height - 0.1), 0.057, RUST)
			g.box(Transform3D(side, a + side.z * (0.24 if half > 1.0 else 0.13)), Vector3(0.33, 0.49, 0.08), COAL, true)


static func _band(g, y: float, radius: float) -> void:
	g.use("steel")
	for i in 24:
		var side := Basis(Vector3.UP, TAU * i / 24.0)
		g.box(Transform3D(side, side.z * radius + Vector3.UP * y), Vector3(radius * 0.27, 0.22, 0.13), COAL, true)
		if i % 4 == 0:
			g.box(Transform3D(side, side.z * (radius + 0.09) + Vector3.UP * y), Vector3(0.22, 0.29, 0.13), RUST, true)


static func _catwalk(g, y: float, inner: float, outer: float) -> void:
	var centre := (inner + outer) * 0.5
	var width := outer - inner
	for i in 24:
		var side := Basis(Vector3.UP, TAU * i / 24.0)
		var p := side.z * outer + Vector3.UP * y
		var q := Basis(Vector3.UP, TAU * (i + 1) / 24.0).z * outer + Vector3.UP * y
		g.use("steel")
		g.box(Transform3D(side, side.z * centre + Vector3.UP * y), Vector3(outer * 0.268, 0.12, width),
			IRON.darkened(0.07 * (i % 3)), true)
		if i % 2 == 0:
			_pipe(g, p, p - side.z * (width + 0.19) - Vector3.UP * 0.77, 0.061, RUST)
			_pipe(g, p, p + Vector3.UP * 1.03, 0.046, COAL)
		if i == 0 or i == 23:
			continue
		_pipe(g, p + Vector3.UP * 0.49, q + Vector3.UP * 0.49, 0.029, IRON)
		g.use("paint")
		_pipe(g, p + Vector3.UP, q + Vector3.UP, 0.042, AMBER)


static func _ladder(g, origin: Vector3, height: float, bracket: float, spacing := 2.4) -> void:
	g.use("steel")
	for x in [-0.32, 0.32]:
		var rail: Vector3 = origin + Vector3.RIGHT * x
		_box(g, rail + Vector3.UP * height * 0.5, Vector3(0.055, height, 0.083), IRON)
		for i in range(ceili(height / spacing)):
			_box(g, rail + Vector3(0, i * spacing, -bracket * 0.5), Vector3(0.07, 0.10, bracket), COAL)
	for i in floori((height - 0.8) / 0.32):
		var p := origin + Vector3.UP * (0.18 + 0.32 * i)
		_box(g, p, Vector3(0.65, 0.037, 0.052), RUST if i % 6 == 0 else IRON)
	g.use("paint")
	var hoops := floori((height - 1.6) / 1.35)
	for j in 8:
		var a := Vector3(-cos(j * PI / 8), 0, sin(j * PI / 8)) * 0.49
		var b := Vector3(-cos((j + 1) * PI / 8), 0, sin((j + 1) * PI / 8)) * 0.49
		for i in hoops:
			var p := origin + Vector3.UP * (1.50 + i * 1.35)
			_pipe(g, p + a, p + b, 0.024, AMBER)
			if j == 0 or j == 7:
				_box(g, p + Vector3.RIGHT * (-0.405 if j == 0 else 0.405), Vector3(0.19, 0.045, 0.045), AMBER)
		if j in [2, 4, 6]:
			_pipe(g, origin + a + Vector3.UP * 1.5, origin + a + Vector3.UP * (1.5 + 1.35 * (hoops - 1)), 0.02, IRON)
