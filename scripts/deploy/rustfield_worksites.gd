extends RefCounted
## The civil works share the site's existing batch. Only short hoses, cable
## ends and other parts fastened to equipment follow the visible machinery.
const Depot := preload("res://scripts/deploy/rustfield_depot_runs.gd")
const Wear := preload("res://scripts/deploy/rustfield_yard_wear.gd")
const Plate := preload("res://scripts/deploy/rustfield_structures.gd")
const INK := Color("262421")
const METAL := Color("645e51")
const LIP := Color("94846b")
const RUST := Color("86472a")
const DUST := Color("a4825d")
const STONE := Color("766653")
const AMBER := Color("aa7734")
const SHOE := Vector3(0.56, 0.29, 2.027)


static func attached(g, id: String, rig: Dictionary) -> void:
	if id in ["rust_town", "pike_street", "redline_row"]:
		Depot.attached(g, id, rig)
	elif id == "scrap_hills":
		_winch(g, rig.scrap_winch[0])
	elif id == "old_foundry":
		# Skid end flange into the low return, clear of the tug's wheels.
		var flange: Vector3 = rig.pipe_skid[0] * Vector3(-1.735, 0.655, 0.201)
		var turn := Vector3(-4.715, 0.634, -1.216)
		g.use("steel")
		Wear.pipe(g, flange, turn, 0.129, RUST)
		Wear.pipe(g, turn, Vector3(-4.715, 0.133, -1.216), 0.13, METAL)
		Wear.pipe(g, turn - Vector3.UP * 0.177, turn - Vector3.UP * 0.079, 0.166, LIP)
	elif id == "vault_works" and rig.vault_lock[0].basis.get_scale().x < 1.01:
		# Recessed supply on the right stile. No extra light, sign or prompt.
		var socket: Vector3 = rig.vault_lock[0] * Vector3(2.259, 2.93, 0.435)
		g.use("steel")
		Wear.pipe(g, socket, Vector3(2.588, 2.93, 0.28), 0.056, INK)
		Wear.pipe(g, socket, socket + Vector3.RIGHT * 0.154, 0.096, RUST)


static func permanent(g, id: String, site: Dictionary, rig: Dictionary, info: Dictionary,
		strips := PackedVector3Array()) -> void:
	match id:
		"rust_town", "pike_street", "container_port", "redline_row":
			Depot.bay(g, id, site, rig, info)
		"vault_works":
			var open: bool = site.get("open_vault", false)
			if not open:   # the one that opens has its own (VaultRoom)
				_threshold(g)
			if site.has("stack_face"):
				_duct(g, site.stack_face, -8.87 if open else -2.77)
		"scrap_hills", "crusher_heap":
			_loading_bed(g, site, rig, info, id == "crusher_heap", strips)
		"old_foundry":
			_tug(g, site, rig)
		"annex":
			_pump_house(g)


static func _threshold(g) -> void:
	# The floor plate has a rolled edge at the old grate, no step into the aisle.
	g.use("rust")
	Wear.box(g, Vector3(0, 0.019, 1.38), Vector3(4.53, 0.036, 1.36), INK)
	for i in 6:
		var x := -1.879 + i * 0.75
		var col := METAL.lerp(STONE, (i % 3) * 0.22).darkened(0.12 + 0.066 * (i % 3))
		Wear.box(g, Vector3(x, 0.04, 1.333), Vector3(0.723, 0.039, 1.208), col)
		for j in 4:
			g.quad(x - 0.314, 1.186 + j * 0.184, x + 0.314, 1.224 + j * 0.184, 0.064, col.darkened(0.45))
		for s in [-1.0, 1.0]:
			Wear.pipe(g, Vector3(x + s * 0.251, 0.053, 1.868), Vector3(x + s * 0.251, 0.077, 1.868), 0.035, INK, 6)
		# Dark sediment at the downstream edge and in the joints. Let
		# the lip wear away independently above each grate section.
		g.quad(x - 0.36, 1.756, x + 0.36, 1.939, 0.062, col.darkened(0.46))
		Wear.box(g, Vector3(x, 0.029, 1.993), Vector3(0.749, 0.038, 0.118), col.darkened(0.33))
		for k in 4:
			var u := x - 0.36 + k * 0.175
			g.quad(u, 1.963, u + 0.113 + 0.032 * sin(i * 3 + k), 2.004, 0.051, col.lightened(0.082))
	# Silt lies below the grate bars and bleeds into the slab apron.
	g.use("concrete")
	for j in 5:
		var x := -1.936 + 0.947 * j
		var silt := Color("30251e")
		Wear.stain(g, Vector3(x, 0.025, 2.203), Vector2(0.543, 0.135), silt, INK, j * 3.758)
		Wear.stain(g, Vector3(x - 0.12, 0.013 + j * 0.001, 2.496), Vector2(0.692, 0.343 + 0.126 * sin(j * 3.7)),
			silt, Color("55463a"), j * 1.39)
	for side in [-1.0, 1.0]:
		# Dust trapped at the cheeks, not over the grate or lamp.
		Wear.stain(g.use("concrete"), Vector3(side * 2.864, 0.018, 1.538), Vector2(0.674, 0.452), Color("493525"), STONE, side * 5.24)
		for i in 11:
			var x: float = side * (2.128 + i * 0.108)
			var z := 1.828 + 0.19 * sin(i * 4.498)
			Wear.flake(g, Vector3(x, -0.01, z), Vector3(0.124, 0.068, 0.149), METAL if i % 3 == 0 else STONE, i * 3.21)
	# Feed box closes the dead end of the conduit bank. Pulls run along the
	# face of the cheek and return beneath the existing three access covers.
	g.use("steel")
	Wear.box(g, Vector3(2.764, 2.997, 1.021), Vector3(0.557, 0.729, 0.296), INK)
	Wear.box(g, Vector3(2.764, 2.997, 1.172), Vector3(0.477, 0.634, 0.062), METAL)
	Wear.box(g, Vector3(2.764, 3.376, 1.048), Vector3(0.62, 0.073, 0.406), RUST)
	for i in 4:
		g.use("steel")
		Wear.box(g, Vector3(2.764, 2.851 + 0.061 * i, 1.207), Vector3(0.32, 0.025, 0.047), INK)
	var points := [Vector3(2.972, 3.12, 1.104), Vector3(3.228, 3.12, 1.104),
		Vector3(3.228, 3.12, -0.045), Vector3(3.228, 2.51, -0.045), Vector3(3.396, 2.315, -0.045)]
	for i in points.size() - 1:
		Wear.pipe(g, points[i], points[i + 1], 0.069, LIP if i % 2 else METAL)
		Wear.box(g, points[i], Vector3.ONE * 0.167, RUST)
	Wear.box(g, Vector3(3.208, 3.122, -0.181), Vector3(0.262, 0.325, 0.2), METAL)
	for i in 3:
		var x := 3.368 + 0.432 * i
		Wear.pipe(g, Vector3(x, 0.023, 0.139), Vector3(x, 0.133, 0.139), 0.219, RUST)
		Wear.box(g, Vector3(x, 0.018, 1.349), Vector3(0.224, 0.038, 2.292), INK)
		for k in 7:
			g.quad(x - 0.093, 0.378 + 0.29 * k, x + 0.093, 0.627 + 0.29 * k, 0.041, LIP.darkened(0.118 * (k % 4)))
	# Back of the casting has a framed cleanout instead of a bare block.
	var rear := Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, -2.9))
	Plate._box(g, rear, Vector3(0, 2.003, 0.011), Vector3(3.83, 2.883, 0.049), INK)
	for i in 10:
		Plate._box(g, rear, Vector3(0, 0.81 + i * 0.264, 0.034), Vector3(3.568, 0.167, 0.029), METAL if i % 4 else RUST)
	for x in [-1.637, -0.074, 1.656]:
		Plate._box(g, rear, Vector3(x, 2.005, 0.043), Vector3(0.109, 2.799, 0.013), LIP)


# Only the resolver can supply a clear route and an actual stack face.
# The insulated chase has a deep lower sill cast into the chamber, with
# its opposite end fastened to the stack's coping. Keep the lane open.
static func _duct(g, end: Vector3, back := -2.77) -> void:
	var span := back - end.z
	var f := Transform3D(Basis(), Vector3(end.x, 4.426, back))
	var n := maxi(2, ceili(span / 2.022))
	var step := span / n
	g.use("rust")
	Plate._box(g, f, Vector3(0, 0, -span * 0.5), Vector3(1.893, 1.097, span + 0.04), INK)
	Plate._box(g, f, Vector3(0, 0.586, -span * 0.5), Vector3(2.193, 0.137, span + 0.087), METAL)
	Plate._box(g, f, Vector3(0, -0.577, -span * 0.5), Vector3(2.307, 0.116, span + 0.089), METAL.darkened(0.28))
	for z in [-span + 0.133, -0.241]:
		Plate._box(g, f, Vector3(0, 0, z), Vector3(2.48, 1.351, 0.389), RUST)
		Plate._box(g, f, Vector3(0, 0, z), Vector3(2.549, 1.267, 0.287), METAL)
	for side in [-1.0, 1.0]:
		var a := f * Vector3(1.079 * side, -0.23, 0)
		Wear.pipe(g, a, a + Vector3.FORWARD * (span + 0.051), 0.116, RUST if side < 0 else STONE)
		for i in n:
			var z := -(i + 0.5) * step
			var panel := Transform3D(f.basis * Basis(Vector3.UP, side * PI * 0.5), f * Vector3(side * 0.95, 0, z))
			var tint := METAL.lerp(RUST, 0.136 * (i % 4))
			Plate._paint(g, panel, Vector3.ZERO, step - 0.06, 0.991, tint)
			for j in 3:
				Plate._paint(g, panel, Vector3(0, 0.091 + j * 0.122, 0.004), step - 0.162, 0.04, tint.darkened(0.38))
			var cross := Basis(Vector3.BACK, atan2(0.431, step - 0.22) * (1.0 if i % 2 == 0 else -1.0))
			Plate._box(g, panel * Transform3D(cross, Vector3(0, 0.214, 0.039)), Vector3.ZERO, Vector3(step - 0.142, 0.081, 0.066), STONE)
		for i in range(1, n):
			var z := -i * step
			Plate._box(g, f, Vector3(0.974 * side, 0, z), Vector3(0.15, 1.253, 0.119), INK)
			var p := a + Vector3.BACK * z
			Wear.pipe(g, p - Vector3.BACK * 0.069, p + Vector3.BACK * 0.069, 0.151, METAL)
			Plate._box(g, f, Vector3(0.991 * side, 0.443, z), Vector3(0.188, 0.136, 0.234), RUST)
	for i in range(1, n):
		Plate._box(g, f, Vector3(0, -0.633, -i * step), Vector3(2.131, 0.076, 0.14), RUST)


# Project each wheel track separately against nearby road edges. Stop just
# before the painted kerb even when the apron is at a bend in the road.
static func shoulder(frame: Transform3D, roads: Array, x: float) -> float:
	var inv := frame.affine_inverse()
	var stop := 6.47
	for road in roads:
		var a: Vector3 = inv * road.from
		var b: Vector3 = inv * road.to
		var axis := a.direction_to(b)
		if absf(axis.x) < 0.46:
			continue
		var z := a.z + (x - a.x) * axis.z / axis.x - 0.5 * float(road.width) / absf(axis.x)
		if z < 2.95 or z > stop:
			continue
		var along := (Vector3(x, 0, z) - a).dot(axis)
		if along >= 0 and along <= a.distance_to(b):
			stop = z
	return stop


static func _loading_bed(g, site: Dictionary, rig: Dictionary, info: Dictionary, crusher: bool,
		strips: PackedVector3Array) -> void:
	var base: Transform3D = rig.crusher_rolls[0] if crusher else rig.scrap_winch[0]
	var earth := Color("634431") if crusher else Color("75563a")
	g.use("dirt")
	Wear.stain(g, Vector3(0, 0.011, -0.16), Vector2(3.04, 2.51), INK, earth, 1.3)
	var start_dirt: int = g.v.size()
	for s in [-1.0, 1.0]:
		var delta: float = s * (0.962 if crusher else 0.633)
		var exit := base * Vector3(delta, 0.02, 1.25)
		var end_x: float = exit.x + (0.55 if crusher else 0.385) + delta * 0.14
		var end := shoulder(site.frame, info.get("roads", []), end_x) + 0.056
		var inner := Vector3(exit.x, 0.018, 1.0)
		# Two separate stretches leave the safety bars completely exposed.
		var cut := Vector3(exit.x + 0.113, 0.019, 2.354)
		var scar := Color("31211b") if crusher else Color("282118")
		var width := 0.476 if crusher else 0.389
		Wear.trail(g, inner, inner + base.basis.z * 0.43, cut - Vector3.BACK * 0.6,
			cut, width, scar, DUST, crusher, 6)
		if end < 3.02:
			continue
		var start := cut + Vector3.BACK * 0.432
		var final := Vector3(end_x, 0.032, end)
		var run := end - start.z
		var mid := start.lerp(final, 0.58)
		Wear.trail(g, start, start + base.basis.z * run * 0.33, mid, final, width * 1.41, scar, earth, crusher)
		Wear.trail(g, start + Vector3(s * 0.137, 0.002, 0), start + Vector3(s * 0.134, 0.002, run * 0.33),
			mid + Vector3(s * 0.086, 0.002, 0), final + Vector3.UP * 0.002, 0.072, INK, DUST)
		for i in 23:
			var t := (i + 0.38) / 23
			var r := 0.072 + 0.052 * sin(i * 4.43 + delta)
			var p := start.lerp(final, t)
			p.x += s * (0.396 + 0.151 * sin(i * 1.739))
			p.y = -0.012
			Wear.chip(g, p, Vector3(r * 1.67, 0.031 + r * 0.136, r), RUST.lerp(DUST, 0.186 * (i % 5)), float(i))
	Wear.follow_verge(g, start_dirt, site.frame, strips)
	# Iron shoes seat the rail ends against the worked bed.
	g.use("steel")
	var start_iron: int = g.v.size()
	for x in [-1.60, 1.60]:
		# A skewed machine has one foot farther back. Carry the shoe
		# below both feet, leaving the front termination unchanged.
		var toe := 0.528 if crusher else 0.784
		Wear.box(g, Vector3(x, 0.017, (2.895 + toe) * 0.5), Vector3(0.47, 0.049, 2.895 - toe), METAL)
		for z in [1.048, 2.766]:
			Wear.box(g, Vector3(x, 0.048, z), Vector3(0.472, 0.057, 0.143), RUST)
			for s in [-0.157, 0.157]:
				Wear.pipe(g, Vector3(x + s, 0.071, z), Vector3(x + s, 0.104, z), 0.061, INK, 6)
	Wear.follow_verge(g, start_iron, site.frame, strips)
	if crusher:
		_crushed(g, base)
	else:
		_anchor(g)


# Run the rope out through the actual roller. Shared rings twist along the
# lead so the strands survive the bend without a row of disconnected caps.
static func _winch(g, rig: Transform3D) -> void:
	var first := rig * Vector3(0.87, 0.92, 0.51)
	var guide := rig * Vector3(0.87, 0.874, 1.21)
	var exit := rig * Vector3(0.87, 0.874, 1.79)
	var bend := Vector3(0.87, 0.404, 1.831)
	# The dirty jacket stays matte under the inspection light.
	g.use("rubber")
	Wear.pipe(g, first, guide, 0.059, LIP, 10)
	var previous := PackedVector3Array()
	for i in 19:
		var t := i / 18.0
		var center := guide.bezier_interpolate(exit, bend, SHOE, t)
		var along := guide.bezier_derivative(exit, bend, SHOE, t).normalized()
		var side := Vector3.UP.cross(along).normalized()
		var top := along.cross(side)
		var row := PackedVector3Array()
		for k in 12:
			var angle := k * TAU / 12.0 + i * 0.283
			var radius := 0.072 if k % 2 else 0.062
			row.append(center + (side * cos(angle) + top * sin(angle)) * radius)
		if i:
			for k in 12:
				var next := (k + 1) % 12
				var strand := Color("baad96") if k % 2 else Color("786752")
				Plate._sheet(g, previous[k], row[k], row[next], previous[next], strand)
		previous = row
	# Rolled ferrules seat against the guide and the eye on the pin.
	g.use("paint")
	for t in [0.063, 0.842]:
		var p := guide.bezier_interpolate(exit, bend, SHOE, t)
		var axis := guide.bezier_derivative(exit, bend, SHOE, t).normalized()
		Wear.pipe(g, p - axis * 0.092, p + axis * 0.103, 0.109, RUST, 10)
		Wear.pipe(g, p - axis * 0.057, p + axis * 0.061, 0.118, Color("be8641"), 10)
		Wear.pipe(g, p + axis * 0.052, p + axis * 0.076, 0.122, Color("c7b498"), 10)
	Wear.pipe(g, SHOE - Vector3.RIGHT * 0.103, SHOE + Vector3.RIGHT * 0.103, 0.141, METAL, 10)


static func _anchor(g) -> void:
	# Splayed cheeks keep the shackle and rusted pivot visible between
	# the rails even when the drum and its cable have been removed.
	var foot := SHOE - Vector3.UP * 0.247
	Wear.box(g.use("steel"), foot, Vector3(0.784, 0.103, 0.693), INK)
	g.use("paint")
	Wear.box(g, foot + Vector3.UP * 0.049, Vector3(0.749, 0.031, 0.661), RUST)
	for s in [-1.0, 1.0]:
		var eye: Vector3 = SHOE + Vector3.RIGHT * (s * 0.179)
		Wear.pipe(g, eye - Vector3.RIGHT * 0.056, eye + Vector3.RIGHT * 0.056, 0.154, AMBER, 10)
		Wear.box(g, eye - Vector3.UP * 0.094, Vector3(0.108, 0.21, 0.306), AMBER)
		Wear.box(g, eye - Vector3.UP * 0.166, Vector3(0.153, 0.091, 0.412), RUST)
		for z in [-0.236, 0.228]:
			var a := foot + Vector3(0.281 * s, 0.054, z)
			Wear.pipe(g, a, a + Vector3.UP * 0.069, 0.06, LIP, 6)
		Wear.pipe(g, eye + Vector3.RIGHT * (0.05 * s), eye + Vector3.RIGHT * (0.095 * s), 0.102, INK, 10)
		var x: float = 0.183 * s + foot.x
		g.quad(x - 0.069, 2.261, x + 0.069, 2.331, 0.112, DUST)
	Wear.pipe(g, SHOE - Vector3.RIGHT * 0.31, SHOE + Vector3.RIGHT * 0.31, 0.077, Color("baa278"), 8)
	# Deposits at the shoulders churned up by the dragged skids.
	g.use("dirt")
	for i in 3:
		var p := Vector3(-0.86 + i * 0.663, 0.015, 1.522 + 0.248 * (i % 2))
		Wear.stain(g, p, Vector2(0.526, 0.603), RUST.darkened(0.29), STONE, i * 2.1)
		for k in 8:
			var point := p + Vector3(0.164 * sin(k * 8.34), -0.019, (k - 4) * 0.128)
			Wear.chip(g, point, Vector3(0.143, 0.069, 0.22), DUST if k % 3 else METAL, k * 2.3)


static func _crushed(g, base: Transform3D) -> void:
	# The unprocessed sheet stock lies between the old scrap and the post at
	# the left edge. On the right are progressively smaller ejected pieces.
	var pile := Vector3(-3.631, 0.011, 1.699)
	Wear.stain(g.use("dirt"), pile, Vector2(1.305, 1.157), INK, STONE, 3.924)
	for k in 23:
		var angle := k * 2.3999
		var p := pile + Vector3(0.795 * sin(angle), -0.028, 0.639 * cos(angle))
		Wear.chip(g, p, Vector3(0.36, 0.277 + 0.12 * cos(k * 3), 0.385), RUST if k % 3 else METAL, angle)
	g.use("rust")
	for k in 8:
		var d := 0.29 * sin(k * 4.129)
		var pose := Transform3D(Basis(Vector3.UP, d) * Basis(Vector3.BACK, 0.117 * cos(k)),
			pile + Vector3(0.15 * sin(k * 2.236), 0.101 + k * 0.078, d * 0.52))
		Wear.bent(g, pose, 1.908 - k * 0.079, 1.28, [METAL, RUST, STONE, METAL][k % 4], k)
	var start := base * Vector3(1.37, 0.016, 1.373)
	Wear.trail(g.use("dirt"), start, Vector3(2.04, 0.024, 1.183), Vector3(3.032, 0.016, 1.972),
		Vector3(3.877, 0.015, 2.866), 0.937, INK, STONE)
	g.use("rust")
	for i in 79:
		var t := i / 78.0
		var x := 2.194 + 1.81 * t + 0.348 * cos(i * 2.644)
		var z := 1.208 + 1.358 * t + 0.217 * sin(i * 4.37)
		var scale := (1.0 - 0.64 * t) * (0.334 + 0.125 * sin(i * 5.237))
		var c: Color = [RUST, STONE, METAL, INK, METAL][i % 5]
		var p := Vector3(x, -0.032, z)
		if i % 5 == 1:
			Wear.box(g, p + Vector3.UP * (scale * 0.228), Vector3(scale, scale * 0.494, scale * 0.4), c, i * 2.293)
		else:
			Wear.flake(g, p, Vector3(scale, scale * 0.429, scale * 0.876), c, i * 2.311)
	# Fine curl and scale beneath the rollers, ending before the warning band.
	for i in 23:
		var p := base * Vector3(0.881 * sin(i * 3.47), -0.027, 1.531 + (i % 6) * 0.16)
		Wear.flake(g, p, Vector3(0.269, 0.094, 0.154), METAL if i % 3 == 1 else RUST, i * 2.102)


static func _tug(g, site: Dictionary, rig: Dictionary) -> void:
	var tug: Transform3D = rig.yard_wreck[0]
	g.use("concrete")
	# Saw-cut patches below the tug. Their joints turn with the axle and
	# end before the underground ramp's hazard paint.
	for i in 3:
		for j in 4:
			var t := tug.translated_local(Vector3((i - 1) * 1.08, 0.003, (j - 1.5) * 1.057))
			g.box(t, Vector3(1.06, 0.017, 1.04), STONE.lerp(METAL, 0.247 * ((i * 7 + j) % 4)).darkened(0.077 * (j % 3)))
	Wear.stain(g, tug.origin + Vector3.UP * 0.014, Vector2(1.56, 1.681), INK, STONE, 2.23)
	Wear.stain(g, Vector3(-2.77, 0.012, -0.315), Vector2(2.164, 1.358), INK, RUST, 4.12)
	for s in [-1.0, 1.0]:
		var rear := tug * Vector3(s * 0.804, 0.017, -1.22)
		var axle := tug * Vector3(s * 0.804, 0.018, 1.32)
		Wear.trail(g, rear, rear + tug.basis.z * 1.061, axle, axle + tug.basis.z * 0.456, 0.38, INK, STONE, true)
		Wear.trail(g, axle + Vector3.UP * 0.002, axle + tug.basis.z * 1.41, Vector3(-0.669, 0.019, 4.15 + 0.81 * s),
			Vector3(-4.508, 0.024, 4.361 + 0.82 * s), 0.434, Color("332f2a"), Color("574e44"), true, 24)
	# Drain outfall and oxidized apron. Pipe runs along the far edge,
	# terminates at a metal socket and never turns across the driving path.
	var terminal := Vector3(-4.715, 0.145, 0.963)
	g.use("steel")
	Wear.pipe(g, Vector3(-4.715, 0.145, -1.216), terminal, 0.118, RUST)
	for i in 4:
		var p := terminal - Vector3.BACK * (0.688 * i)
		Wear.box(g, p - Vector3.UP * 0.078, Vector3(0.407, 0.163, 0.211), METAL)
		Wear.pipe(g, p - Vector3.BACK * 0.065, p + Vector3.BACK * 0.065, 0.162, LIP if i % 2 else INK)
	Wear.pipe(g, terminal, terminal + Vector3.RIGHT * 0.526, 0.115, METAL)
	Wear.pipe(g, terminal + Vector3.RIGHT * 0.497, terminal + Vector3(0.497, -0.15, 0), 0.134, RUST)
	# Silt gathers in shallow depressions at the grate ends. The small
	# pale islands are mineral deposits on the dull brown outfall.
	g.use("concrete")
	var silt := Color("392c24")
	var dry := Color("514943")
	Wear.runoff(g, Vector3(-3.41, 0.011, 1.681), Vector2(1.215, 0.862), silt, dry, 1.829)
	Wear.stain(g, Vector3(-4.009, 0.016, 1.153), Vector2(0.518, 0.273), INK, silt, 3.574)
	Wear.stain(g, Vector3(-2.069, 0.012, 1.085), Vector2(0.581, 0.316), silt, dry, 2.197)
	for i in 16:
		var x := -3.222 + 0.72 * sin(i * 3.31)
		var z := 1.475 + 0.529 * cos(i * 7.31)
		Wear.flake(g, Vector3(x, -0.014, z), Vector3(0.161, 0.038, 0.124), METAL if i % 3 else STONE, i * 1.83)
	if site.has("hall_face"):
		_hall_line(g, site.hall_face)


static func _hall_line(g, face: Vector3) -> void:
	# Look up the actual generated wall, since the foundry's dimensions
	# vary. At grade the return is covered wherever a robot could cross.
	var length := face.x - 3.86
	var n := maxi(2, ceili(length / 1.27))
	var span := length / n
	g.use("steel")
	for i in n:
		var t := Vector3(3.86 + (i + 0.5) * span, 0.012, face.z)
		Wear.box(g, t, Vector3(span - 0.033, 0.024, 0.69), METAL if i % 3 else RUST)
		for z in [-0.29, 0.29]:
			Wear.box(g, t + Vector3(0, 0.012, z), Vector3(span - 0.034, 0.017, 0.063), LIP)
	var p := face - Vector3.RIGHT * 0.222
	Wear.pipe(g, p, p + Vector3.UP * 4.306, 0.142, RUST)
	Wear.pipe(g, p + Vector3.UP * 4.306, p + Vector3(-0.384, 4.306, 0), 0.147, METAL)
	for y in [0.291, 1.832, 3.513]:
		Wear.box(g, p + Vector3(0.103, y, 0), Vector3(0.31, 0.131, 0.455), INK)
		Wear.pipe(g, p + Vector3.UP * y, p + Vector3.UP * (y + 0.134), 0.197, LIP)


static func _pump_house(g) -> void:
	# Continue the tug's wear at the separate pump-house entrance. The
	# location search can put a ramp between these two parts of the yard.
	g.use("steel")
	for i in 7:
		var x := (i - 3) * 0.598
		Wear.box(g, Vector3(x, 0.009, 4.514), Vector3(0.58, 0.024, 0.97), METAL if i % 3 else RUST)
		for k in 5:
			g.quad(x - 0.223, 4.165 + k * 0.161, x + 0.223, 4.211 + k * 0.161, 0.028, INK)
	for s in [-1.0, 1.0]:
		var p := Vector3(s * 0.804, 0.03, 4.282)
		Wear.trail(g.use("concrete"), p, p + Vector3.BACK, p + Vector3(-0.071, 0, 2.272),
			p + Vector3(-0.827, 0, 3.726), 0.41, Color("2a2622"), Color("484039"), true)
		# Rain collects beneath the outer jambs. Leave the bare apron
		# legible even when the pump house is unavailable.
		var jamb := Vector3(s * 2.68, 0.012, 4.074)
		var oxide := Color("392923")
		var grit := Color("46403a")
		Wear.runoff(g, jamb, Vector2(0.733, 1.073 + s * 0.201), oxide, grit, s * 2.153)
		Wear.stain(g, jamb + Vector3(s * 0.276, 0.006, 0.146), Vector2(0.226, 0.738), INK, oxide, s * 1.24)
