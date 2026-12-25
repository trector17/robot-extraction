extends RefCounted
## Ground-floor fittings for Rustfield's taller workshops. The origin
## of the local frame is the outside face of the front doorway.
const Plate := preload("res://scripts/deploy/rustfield_structures.gd")
const Work := preload("res://scripts/deploy/rustfield_workshops.gd")
const Wear := preload("res://scripts/deploy/rustfield_yard_wear.gd")
const IRON := Color("635c4d")
const STAIN := Color("413a31")
const OXIDE := Color("8e492e")
const GASKET := Color("272624")
const BLUE := Color("415b61")
const STRAW := Color("c59d60")
const EDGE := Color("d1ba91")


# Pick a clear strip beside the jamb. Some towers already have a shutter
# or air unit in the first position. Sample the actual dressed wall once,
# before adding the new hardware. Skip the fitting if no strip is clear.
static func _slot(g, door: Transform3D, width: float, span: float, centers: Array) -> Transform3D:
	var occupied: Array[Vector2] = []
	var old: String = g.fam
	for family in ["steel", "paint", "rust"]:
		var points: PackedVector3Array = g.use(family).v
		for i in range(0, points.size(), 3):
			var a := points[i] - door.origin
			var b := points[i + 1] - door.origin
			var c := points[i + 2] - door.origin
			if maxf(a.z, maxf(b.z, c.z)) <= 0.101 or maxf(a.y, maxf(b.y, c.y)) < 0.71 or minf(a.y, minf(b.y, c.y)) > 5.21:
				continue
			occupied.append(Vector2(minf(a.x, minf(b.x, c.x)), maxf(a.x, maxf(b.x, c.x))))
	g.use(old)
	for x in centers:
		var lo: float = x - 0.5 * span - 0.09
		var hi: float = x + 0.5 * span + 0.09
		# Window, striped awning and far corner drain.
		if lo < -width * 0.47 + 2.03 or hi > width * 0.28 - 0.61 or (hi > -3.15 and lo < 3.15):
			continue
		var clear := true
		for cut in occupied:
			if lo < cut.y and hi > cut.x:
				clear = false
				break
		if clear:
			return door.translated_local(Vector3.RIGHT * x)
	return Transform3D.IDENTITY


static func facade(g, door: Transform3D, title: String, width: float) -> void:
	match title:
		"CANTEEN":
			var vent := _slot(g, door, width, 4.18, [-5.84, -6.74, -7.78, -8.87, 5.41])
			if vent != Transform3D.IDENTITY:
				_kitchen(g, vent)
			else:
				var slim := _slot(g, door, width, 2.36, [4.63, -4.62, -6.04, -7.44, -9.12, 5.91])
				if slim != Transform3D.IDENTITY:
					_wall_vent(g, slim)
		"HAB BLOCK 7":
			var riser := _slot(g, door, width, 2.21, [-5.81, -7.39, -8.55, 4.65, 6.06])
			if riser != Transform3D.IDENTITY:
				_riser(g, riser)
			_runner(g, door)
		"UNION HALL":
			var notice := _slot(g, door, width, 2.14, [-4.45, -4.33, 4.93, -6.51, 6.24, -8.65])
			if notice != Transform3D.IDENTITY:
				_notices(g, notice)
		"RIVET TOWER":
			_brackets(g, door)
		"ANVIL COURT":
			_loading(g, door)


# Narrow workshops can exhaust directly through the wall. Keep this
# version clear of the existing shutter, window and drain.
static func _wall_vent(g, t: Transform3D) -> void:
	g.use("steel")
	Work._box(g, t, Vector3(0, 2.842, 0.061), Vector3(2.31, 2.164, 0.152), GASKET)
	g.use("paint")
	for i in 5:
		Work._box(g, t, Vector3(0, 2.119 + i * 0.254, 0.231), Vector3(2.144, 0.109, 0.378),
			IRON if i == 1 else Color("818075"), 0.41)
	for x in [-1.078, 0.173, 1.078]:
		Work._box(g, t, Vector3(x, 2.629, 0.391), Vector3(0.092, 1.547, 0.09), OXIDE)
	Work._box(g, t, Vector3(0, 3.571, 0.275), Vector3(2.353, 0.132, 0.681), STAIN, 0.47)
	Work._box(g, t, Vector3(0, 3.424, 0.562), Vector3(2.305, 0.126, 0.078), STRAW)


# Stepped grease hood with a side return through the brick, a dark
# exhaust mark on the back plate and a pale lip above the slots.
static func _kitchen(g, t: Transform3D) -> void:
	g.use("steel")
	Work._box(g, t, Vector3(0, 2.939, 0.047), Vector3(4.05, 3.49, 0.123), IRON)
	Work._box(g, t, Vector3(-0.51, 2.48, 0.151), Vector3(2.76, 1.59, 0.19), GASKET)
	g.use("paint")
	for i in 6:
		Work._box(g, t, Vector3(-0.51, 1.84 + i * 0.245, 0.281), Vector3(2.612, 0.127, 0.491),
			IRON if i == 3 else Color("818075"), 0.38)
	for x in [-1.89, -0.68, 0.86]:
		Work._box(g, t, Vector3(x, 2.51, 0.47), Vector3(0.103, 1.644, 0.12), OXIDE)
	Work._box(g, t, Vector3(-0.506, 1.669, 0.282), Vector3(3.015, 0.132, 0.545), STRAW)
	Work._box(g, t, Vector3(-0.507, 3.54, 0.37), Vector3(3.017, 0.172, 0.86), Color("8f7254"), 0.559)
	Work._box(g, t, Vector3(-0.507, 3.328, 0.728), Vector3(3.077, 0.159, 0.124), EDGE)
	# Exhaust spreads above the hood and thins out towards the upper seam.
	for i in 11:
		var x := (i - 5) * 0.243 - 0.51
		var height := (1.23 - absf(i - 5) * 0.163) * (0.84 + 0.14 * sin(i * 3.79))
		var bottom := Vector3(x - 0.122, 3.46, 0.114)
		var top := bottom + Vector3(-0.154, height, 0)
		var width := Vector3.RIGHT * 0.243
		Plate._tri(g, t * bottom, t * top, t * (top + width), IRON)
		g.c[-3] = GASKET
		Plate._tri(g, t * bottom, t * (top + width), t * (bottom + width), GASKET)
		g.c[-2] = IRON
	Work._box(g, t, Vector3(1.507, 2.7, 0.34), Vector3(0.75, 3.36, 0.51), Color("88836d"))
	Work._box(g, t, Vector3(1.506, 1.108, 0.134), Vector3(0.952, 0.704, 0.372), STAIN)
	Work._box(g, t, Vector3(0.855, 4.237, 0.337), Vector3(2.214, 0.559, 0.528), Color("88836d"))
	Work._box(g, t, Vector3(-0.121, 4.243, 0.269), Vector3(0.68, 0.803, 0.615), STAIN)
	for y in [1.31, 2.57, 3.876]:
		Work._box(g, t, Vector3(1.507, y, 0.324), Vector3(0.859, 0.126, 0.646), OXIDE)
		for s in [-1.0, 1.0]:
			Plate._bolt(g, t, Vector3(1.507 + 0.29 * s, y, 0.649), 0.048)


# Two insulated pipes and a shutoff on a common wall rail.
static func _riser(g, t: Transform3D) -> void:
	g.use("steel")
	Work._box(g, t, Vector3(0, 2.511, 0.073), Vector3(1.96, 4.07, 0.13), STAIN)
	for y in [0.783, 2.837, 4.245]:
		Work._box(g, t, Vector3(0, y, 0.144), Vector3(2.18, 0.229, 0.148), IRON)
	g.use("paint")
	for i in 2:
		var x := -0.494 + 0.852 * i
		var radius := 0.243 if i == 0 else 0.141
		var y := 4.842 - 0.981 * i
		var crown := Vector3(x, y, 0.419)
		Work._pipe(g, t, Vector3(x, -0.029, 0.419), crown, radius, Color("88886d") if i == 0 else OXIDE)
		Work._pipe(g, t, crown, Vector3(x, y, 0), radius + 0.065, IRON)
		Work._pipe(g, t, Vector3(x, -0.024, 0.419), Vector3(x, 0.143, 0.419), radius + 0.095, IRON)
		for h in [0.27, 0.785, 2.853, y - 0.534]:
			Work._pipe(g, t, Vector3(x, h - 0.088, 0.419), Vector3(x, h + 0.088, 0.419),
				radius + 0.057, OXIDE if i == 0 and h < 2 else STRAW)
	var spindle := Vector3(-0.494, 1.881, 0.718)
	Work._pipe(g, t, spindle - Vector3.BACK * 0.386, spindle + Vector3.BACK * 0.099, 0.101, STAIN)
	for i in 10:
		var a := Vector3.UP.rotated(Vector3.BACK, i * TAU / 10) * 0.378
		var b := a.rotated(Vector3.BACK, TAU / 10)
		# Join each open section inside the next on this closed wheel.
		var arc := Transform3D(Basis(Quaternion(Vector3.UP, a.direction_to(b))), spindle + (a + b) * 0.5)
		g.cyl(t * arc, 0.048, 0.048, a.distance_to(b) + 0.039, Color("ac502d"), 6, false)
		if i % 2 == 0:
			var spoke := Transform3D(Basis(Quaternion(Vector3.UP, a.normalized())), spindle + a * 0.5)
			g.cyl(t * spoke, 0.031, 0.031, a.length(), STRAW, 6, false)
	Work._box(g, t, Vector3(0.471, 1.628, 0.349), Vector3(0.76, 0.926, 0.631), BLUE)
	Work._box(g, t, Vector3(0.471, 1.891, 0.668), Vector3(0.537, 0.212, 0.064), GASKET)
	for j in 4:
		Work._box(g, t, Vector3(0.294 + 0.12 * j, 1.886, 0.706), Vector3(0.068, 0.117, 0.038), EDGE)


static func _runner(g, t: Transform3D) -> void:
	# The two wheel lanes have worn through the brass nosing.
	g.use("steel")
	for i in 19:
		var x := (i - 9) * 0.233
		var wear := 1.0 - smoothstep(0.16, 0.54, absf(absf(x) - 0.94))
		var depth := 0.226 - 0.147 * wear + 0.035 * cos(i * 2.44)
		Work._box(g, t, Vector3(x, 0.077, 1.396 - depth * 0.5), Vector3(0.227, 0.014, depth), STRAW.lerp(IRON, wear))
		if i % 3 == 0:
			Plate._bolt(g, t.rotated_local(Vector3.RIGHT, -PI * 0.5), Vector3(x, -1.346, 0.084), 0.029)


# A raised, chipped gear with two crossed hammers over pinned shift sheets.
static func _notices(g, t: Transform3D) -> void:
	g.use("steel")
	Work._box(g, t, Vector3(0, 2.606, 0.118), Vector3(2.092, 3.94, 0.231), STAIN)
	Work._box(g, t, Vector3(0, 4.627, 0.206), Vector3(2.116, 0.13, 0.537), OXIDE, 0.202)
	g.use("paint")
	Work._box(g, t, Vector3(0, 3.423, 0.256), Vector3(1.918, 2.039, 0.11), OXIDE)
	var hub := t.translated_local(Vector3(0, 3.45, 0.337))
	var axle := hub.rotated_local(Vector3.RIGHT, PI * 0.5)
	g.cyl(axle, 0.773, 0.764, 0.078, EDGE, 18)
	g.cyl(axle.translated_local(Vector3.UP * 0.052), 0.61, 0.61, 0.042, BLUE, 18)
	for i in 12:
		var tooth := hub.rotated_local(Vector3.BACK, i * TAU / 12)
		Work._box(g, tooth, Vector3(0, 0.791, 0), Vector3(0.214, 0.192, 0.075), EDGE if i % 5 else STRAW)
	for s in [-1.0, 1.0]:
		var hammer := hub.rotated_local(Vector3.BACK, 0.837 * s)
		Work._box(g, hammer, Vector3(0, -0.079, 0.102), Vector3(0.102, 0.891, 0.082), EDGE)
		Work._box(g, hammer, Vector3(0, 0.362, 0.109), Vector3(0.369, 0.17, 0.092), EDGE)
	Work._box(g, t, Vector3(0, 1.502, 0.229), Vector3(1.921, 1.512, 0.11), IRON)
	for j in 3:
		var sheet := t.translated_local(Vector3(0.559 * (j - 1), 1.52 + 0.093 * cos(3.91 * j), 0.297))
		sheet = sheet.rotated_local(Vector3.BACK, 0.111 * cos(j * 2.859))
		Plate._paint(g, sheet, Vector3.ZERO, 0.49, 1.012, EDGE if j != 2 else STRAW)
		Plate._bolt(g, sheet, Vector3(0, 0.412, 0.001), 0.047)
		for k in 4:
			Plate._paint(g, sheet, Vector3(-0.029, 0.25 - 0.126 * k, 0.005),
				0.342 - 0.088 * ((j + k) % 3), 0.039, STAIN if k else OXIDE)


static func _brackets(g, t: Transform3D) -> void:
	g.use("paint")
	for s in [-1.0, 1.0]:
		var frame := t.translated_local(Vector3.RIGHT * (2.566 * s))
		Work._box(g, frame, Vector3(0, 2.314, 0.326), Vector3(0.304, 4.537, 0.082), BLUE)
		Work._box(g, frame, Vector3(-0.113 * s, 2.298, 0.364), Vector3(0.061, 4.541, 0.089), EDGE)
		Work._box(g, frame, Vector3(0, 0.423, 0.267), Vector3(0.43, 0.786, 0.369), IRON)
		Work._box(g, frame, Vector3(0, 0.812, 0.351), Vector3(0.385, 0.118, 0.248), STRAW)
		for j in 5:
			var p := Vector3(0.034 * s, 1.132 + 0.621 * j, 0.398)
			var washer := frame.translated_local(p - Vector3.BACK * 0.014).rotated_local(Vector3.RIGHT, PI * 0.5)
			g.cyl(washer, 0.104, 0.104, 0.031, EDGE if j % 2 else STRAW, 8)
			Plate._bolt(g, frame, p + Vector3.BACK * 0.003, 0.069)
			Plate._paint(g, frame, p - Vector3(0.141 * s, 0.132, -0.014), 0.062, 0.104 + 0.091 * sin(j * 7.71), STAIN)
		# Diagonal angle iron underneath the blue awning.
		Work._box(g, frame, Vector3(0, 3.48, 0.819), Vector3(0.157, 0.136, 1.188), STRAW, -0.631)
		Work._box(g, frame, Vector3(0, 3.932, 0.791), Vector3(0.198, 0.157, 1.215), BLUE, 0.417)


static func _loading(g, t: Transform3D) -> void:
	# A single turn from each wheel on the three-part sill into the
	# alley. The end fades away where it runs into the opposite shadow.
	g.use("concrete")
	var inverse := t.affine_inverse()
	for s in [-1.0, 1.0]:
		var x: float = s * 0.857
		var z: float = 2.873 + x
		var a := t * Vector3(x, 0.061, 0.142)
		var b := t * Vector3(x, 0.046, z * 1.195)
		var c := t * Vector3(-1.496, 0.02, z * 1.09)
		var d := t * Vector3(-12.487, 0.011, z - 0.318)
		var first: int = g.v.size()
		var edge := Color("69645c")
		Wear.scrub(g, a, b, c, d, 0.701, Color("453a2f"), edge, 34)
		for i in range(first, g.v.size()):
			var p: Vector3 = inverse * g.v[i]
			# Keep the old lip visible and carry the dust down to the
			# lower grade outside the poured slabs.
			var leave := maxf(smoothstep(2.23, 2.53, p.z), smoothstep(2.69, 2.94, -p.x))
			var height := lerpf(0.033, 0.009, leave)
			p.y = maxf(height, p.y * (1.0 - leave))
			g.v[i] = t * p
			var fade := smoothstep(4.1, 10.689, -p.x)
			var dust := Color("967952").lerp(edge, fade)
			var strength := smoothstep(0.27, 0.41, g.c[i].r)
			g.c[i] = g.c[i].lerp(dust, strength * (0.65 - 0.39 * leave))
