extends RefCounted
## Close work at the starting pad and municipal water towers. All marks
## are anchored to existing geometry and consume no world generation rolls.
const COAL := Color("272827")
const IRON := Color("4d4840")
const SCALE := Color("7c432a")
const ASH := Color("826f58")
const CHALK := Color("a89472")
const STRIPE := Color("b18140")


static func _box(g, p: Vector3, size: Vector3, col: Color) -> void:
	g.box(Transform3D(Basis.IDENTITY, p), size, col)


static func _streak(g, p: Vector3, w: float, d: float, shift: float, ink: Color) -> void:
	# A ragged pair of tapers. Winding matches the ground quad.
	var a := p + Vector3(-w * 0.46, 0, d * 0.44)
	var b := p + Vector3(-w * 0.2 + shift, 0, -d * 0.5)
	var c := p + Vector3(w * 0.47 + shift, 0, -d * 0.35)
	var e := p + Vector3(w * 0.33, 0, d * 0.5)
	g._tri(a, b, c, Vector3.UP, ink)
	g._tri(a, c, e, Vector3.UP, ink.lightened(0.024))


static func launch(g, p: Vector3) -> void:
	_front_grate(g, p)
	# The pad surface is at 8 cm. Even the grate is lower than the
	# original maintenance rails, clear of the lit strips and chevrons.
	for s in [-1.0, 1.0]:
		g.use("steel")
		_box(g, p + Vector3(0, 0.05, s * 6.8), Vector3(11.32, 0.067, 0.34), COAL)
		for k in range(-3, 4):
			var x := k * 1.58
			var at := p + Vector3(x, 0.069, s * 6.8)
			if abs(k) == 2:
				for j in 12:
					_box(g, at + Vector3((j - 5.5) * 0.128, 0, 0), Vector3(0.068, 0.045, 0.306), IRON)
			else:
				_box(g, at, Vector3(1.532, 0.042, 0.278), IRON.lerp(SCALE, 0.12 * (k + 3)))
				for n in [-0.652, 0.652]:
					_box(g, at + Vector3(n, 0.024, 0), Vector3(0.092, 0.01, 0.094), COAL)
		# Turning treads thin out towards the roadway. Vary the edges and
		# length on each side so the two tracks do not have matching tears.
		g.use("concrete")
		for i in 14:
			var offset := sin(i * 4.91 + s) * 0.044
			var center := p + Vector3(s * 1.57 + offset, 0.083, -6.14 + i * 0.924)
			_streak(g, center, 0.55 + offset, 0.92 + offset, -offset, IRON.lerp(ASH, 0.37 + i * 0.026))
			if (i + int(s)) % 4 != 0:
				for j in 3:
					_streak(g, center + Vector3(offset, 0.003, j * 0.23 - 0.21), 0.43, 0.155 + offset, -0.068, IRON)
		g.use("asphalt")
		for i in 9:
			var x: float = s * 1.56 - 0.007 * i * i
			_streak(g, p + Vector3(x, 0.068, -7.48 - i * 0.985), 0.50 - i * 0.031, 0.91, -0.013 * i, IRON.lerp(ASH, 0.07 * i))
		# Short rusty drag marks around the outer pickup lanes.
		g.use("rust")
		for i in 10:
			var angle: float = s * 3.42 + i * 6.32
			var edge := p + Vector3(s * (3.27 + cos(i * 4.511) * 0.57), 0.084, sin(angle * 2.83) * 5.32)
			_streak(g, edge, 0.09 + (i % 3) * 0.068, 0.16 + (i % 4) * 0.26, 0.08 * s, SCALE.lerp(IRON, i * 0.08))


static func water_tower(g, p: Vector3, district: String) -> void:
	var accent := STRIPE
	if district == "Pike Street":
		accent = Color("46635d")
	elif district == "Redline Row":
		accent = Color("8b412d")
		_redline_loop(g, p)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var leg := p + Vector3(3.0 * sx, 0, 3.0 * sz)
			g.use("concrete")
			_box(g, leg + Vector3.UP * 0.037, Vector3(1.08, 0.183, 1.08), ASH)
			g.use("rust")
			_box(g, leg + Vector3.UP * 0.155, Vector3(0.87, 0.058, 0.87), SCALE)
			g.use("steel")
			_box(g, leg + Vector3.UP * 0.46, Vector3(0.498, 0.59, 0.498), IRON)
			_box(g, leg + Vector3.UP * 0.68, Vector3(0.51, 0.11, 0.51), accent)
			for bx in [-0.327, 0.327]:
				for bz in [-0.327, 0.327]:
					g.cyl(Transform3D(Basis.IDENTITY, leg + Vector3(bx, 0.216, bz)), 0.072, 0.061, 0.076, COAL, 6)
			g.use("concrete")
			_streak(g, leg + Vector3(sx * 0.16, 0.078, sz * 0.92), 0.47, 1.35, 0.21 * sx, ASH)
			_streak(g, leg + Vector3(sx * 0.18, 0.081, sz * 0.7), 0.24, 0.86, 0.17 * sx, CHALK)
	# The riser hugs the inner side of one existing leg. The outlet
	# goes underground right at the footing, leaving the lane open.
	var end := p + Vector3(-2.644, 0, 3.0)
	g.use("rust")
	g.cyl(Transform3D(Basis.IDENTITY, end + Vector3.UP * 7.55), 0.138, 0.138, 15.1, SCALE, 10)
	g.use("steel")
	for y in [0.41, 1.1, 1.75, 3.81, 6.5, 8.82, 11.6, 13.8]:
		g.cyl(Transform3D(Basis.IDENTITY, end + Vector3.UP * y), 0.182, 0.182, 0.16, IRON, 10)
		_box(g, end + Vector3(-0.118, y, 0), Vector3(0.29, 0.115, 0.195), IRON)
	var hub := end + Vector3(0, 1.41, 0)
	_box(g, hub + Vector3(0, 0, 0.119), Vector3(0.152, 0.152, 0.33), COAL)
	for i in 8:
		var axis := Basis(Vector3.BACK, TAU * i / 8.0)
		g.box(Transform3D(axis, hub + axis * Vector3(0, 0.186, 0.281)), Vector3(0.167, 0.045, 0.041), accent, true)
		if i % 2 == 0:
			g.box(Transform3D(axis, hub + axis * Vector3(0, 0.096, 0.281)), Vector3(0.044, 0.195, 0.04), accent, true)
	# Faded corners under the access ladder and the removable line cover.
	g.use("paint")
	for s in [-1.0, 1.0]:
		_box(g, p + Vector3(1.05 * s, 0.059, 5.18), Vector3(0.081, 0.04, 1.87), STRIPE)
		for x in [0.5, 0.902]:
			_box(g, p + Vector3(x * s, 0.063, 6.09), Vector3(0.31, 0.04, 0.067), STRIPE)
	g.use("steel")
	_box(g, end + Vector3(0, 0.061, 1.14), Vector3(0.79, 0.045, 1.13), COAL)
	for j in 9:
		_box(g, end + Vector3(0, 0.072, 0.68 + j * 0.114), Vector3(0.708, 0.045, 0.063), IRON)


## Clip-on parts for the wrecked saloons. Missing tires and broken lamps
## still follow the generated car. The arch pressing remains on the body
## even when the wheel underneath is absent.
static func wreck_trim() -> ArrayMesh:
	var g := WorldGen._Geo.new()
	_box(g, Vector3(-1.459, 1.562, 0), Vector3(0.052, 0.592, 1.632), COAL)
	_box(g, Vector3(-1.491, 1.572, 0), Vector3(0.026, 0.496, 1.529), Color("343837"))
	for i in 3:
		_box(g, Vector3(-1.508, 1.404 + i * 0.17, 0), Vector3(0.034, 0.027, 1.602), IRON)
	_box(g, Vector3(-1.546, 1.868, 0), Vector3(0.218, 0.062, 1.745), SCALE)
	_box(g, Vector3(-1.884, 1.207, 0), Vector3(0.052, 0.039, 1.951), IRON)
	_box(g, Vector3(-2.215, 0.879, 0), Vector3(0.062, 0.327, 0.766), COAL)
	_box(g, Vector3(-2.249, 0.847, 0), Vector3(0.028, 0.165, 0.461), ASH)
	_box(g, Vector3(-2.252, 0.997, 0), Vector3(0.056, 0.062, 0.219), IRON)
	for side in [-1.0, 1.0]:
		_box(g, Vector3(-2.264, 0.516, side * 0.539), Vector3(0.112, 0.26, 0.144), COAL)
		_box(g, Vector3(-2.221, 0.742, side * 0.72), Vector3(0.069, 0.078, 0.381), SCALE)
		_box(g, Vector3(-2.217, 1.066, side * 0.717), Vector3(0.057, 0.055, 0.409), IRON)
		_box(g, Vector3(-1.55, 1.278, side * 0.614), Vector3(0.21, 0.081, 0.18), IRON)
		_box(g, Vector3(0.0, 0.44, side * 1.012), Vector3(1.64, 0.237, 0.065), IRON)
		_box(g, Vector3(0.0, 1.238, side * 1.005), Vector3(2.64, 0.066, 0.074), SCALE)
		for end in [-1.0, 1.0]:
			for k in 5:
				var b := Basis(Vector3.BACK, PI * (float(k) - 2.0) / 5.0)
				var hub := Vector3(1.35 * end, 0.38, side * 1.01)
				g.box(Transform3D(b, hub + b.y * 0.435), Vector3(0.331, 0.154, 0.063), COAL, true)
				g.box(Transform3D(b, hub + b.y * 0.49), Vector3(0.318, 0.056, 0.13), SCALE if k == 3 else IRON, true)
	return g.to_mesh(SurfaceMats.family("steel", false))


## Footing and lifting magnet follow the generated crane, including the
## actual boom direction, cable drop and swing radius. No solid scrap pile
## is placed in an untested lane under a swinging magnet.
static func crane(g, p: Vector3, hook: Vector3, hy: float, stamp: int) -> void:
	g.use("rust")
	for i in 4:
		var side := Transform3D(Basis(Vector3.UP, i * PI * 0.5), p)
		g.box(side.translated_local(Vector3(0, 0.256, 2.012)), Vector3(4.082, 0.284, 0.116), IRON)
		g.box(side.translated_local(Vector3(0, 0.666, 2.01)), Vector3(1.804, 0.614, 0.074), COAL)
		for j in 8:
			g.box(side.translated_local(Vector3((j - 3.5) * 0.206, 0.698, 2.053)), Vector3(0.108, 0.409, 0.069),
				SCALE if (j + stamp) % 5 else ASH)
		var collar := side.translated_local(Vector3(0.9, 1.245, 0.9))
		g.box(collar, Vector3(0.693, 0.112, 0.693), IRON)
		g.box(collar.translated_local(Vector3.UP * 0.29), Vector3(0.31, 0.494, 0.31), SCALE)
		for s in [-1.0, 1.0]:
			g.box(side.translated_local(Vector3(1.617 * s, 0.617, 2.04)), Vector3(0.205, 1.184, 0.121), SCALE)
			g.box(side.translated_local(Vector3(1.617 * s, 0.921, 2.047)), Vector3(0.226, 0.141, 0.135), STRIPE)
			g.box(collar.translated_local(Vector3(0.249 * s, 0.08, 0.213)), Vector3(0.112, 0.127, 0.104), ASH)
	# Two flanges, braked cable drum and coils sit on the existing block.
	g.use("steel")
	var drum := Transform3D(Basis(Vector3.BACK, PI * 0.5), p + Vector3(0.0, 1.61, 1.471))
	g.cyl(drum, 0.256, 0.256, 1.336, COAL, 12)
	for n in 8:
		g.cyl(drum.translated_local(Vector3.UP * ((n - 3.5) * 0.135)), 0.301, 0.301, 0.093, IRON, 12)
	for s in [-1.0, 1.0]:
		g.cyl(drum.translated_local(Vector3.UP * (0.632 * s)), 0.423, 0.423, 0.103, SCALE, 12)
	var top := hook + Vector3.UP * hy
	g.cyl(Transform3D(Basis.IDENTITY, top + Vector3.UP * 0.068), 1.42, 1.004, 0.202, SCALE, 12)
	g.cyl(Transform3D(Basis.IDENTITY, top - Vector3.UP * 0.63), 1.347, 1.54, 0.121, IRON, 12)
	g.cyl(Transform3D(Basis.IDENTITY, top + Vector3.UP * 1.82), 0.193, 0.181, 0.43, IRON, 8)
	for j in 12:
		var foot := Transform3D(Basis(Vector3.UP, TAU * j / 12), top)
		g.box(foot.translated_local(Vector3(0, -0.249, 1.565)), Vector3(0.27, 0.302, 0.12), STRIPE if j % 3 else SCALE, true)
		if j % 3 == 0:
			var a := foot * Vector3(0, 0.12, 1.13)
			var b := top + Vector3.UP * 1.79
			var axis := Basis(Quaternion(Vector3.UP, a.direction_to(b)))
			g.cyl(Transform3D(axis, a.lerp(b, 0.5)), 0.051, 0.051, a.distance_to(b), IRON, 6)


## Scuffed maintenance covers cross the edge of the drop pad. Keep every
## plate inside the existing guiderails and below the yellow arrows.
static func _front_grate(g, p: Vector3) -> void:
	g.use("steel")
	for side in [-1.0, 1.0]:
		var foot := p + Vector3(1.46 * side, 0.075, -6.46)
		_box(g, foot, Vector3(0.96, 0.025, 0.46), COAL)
		for k in 7:
			_box(g, foot + Vector3((k - 3) * 0.125, 0.013, 0), Vector3(0.058, 0.016, 0.39), IRON if k % 3 else ASH)
		var patch := p + Vector3(1.54 * side, 0.084, -4.52)
		_box(g, patch, Vector3(0.814, 0.009, 2.94), SCALE.darkened(0.36))
		_box(g, patch + Vector3.UP * 0.005, Vector3(0.722, 0.009, 2.85), IRON)
		for k in 10:
			_streak(g, patch + Vector3(0.03 * sin(2.47 * k), 0.012, (k - 4.5) * 0.268),
				0.67, 0.206, side * 0.16, COAL.lerp(ASH, 0.18 * (k % 4)))


## Follow the broadest outgoing lane, ending before its first bend.
## Some layouts send both roads to the same corner of the landing.
static func rollout(g, p: Vector3, roads: Array) -> void:
	var mouth := p + Vector3.FORWARD * 6
	var forward := Vector3.ZERO
	var widest := 0.0
	var length := 0.0
	for road in roads:
		var a: Vector3 = road.from
		var b: Vector3 = road.to
		if minf(a.distance_to(mouth), b.distance_to(mouth)) > 0.05:
			continue
		if road.width > widest and a.distance_to(b) > 5.0:
			widest = road.width
			var far := a if a.distance_to(mouth) > b.distance_to(mouth) else b
			forward = mouth.direction_to(far)
			length = minf(12.5, mouth.distance_to(far) * 0.87)
	if widest < 6.0:
		return
	g.use("asphalt")
	var across := Vector3(forward.z, 0, -forward.x)
	for side in [-1.0, 1.0]:
		var old := []
		for i in 13:
			var u := i / 12.0
			var at: Vector3 = mouth + forward * (u * length) + across * (side * 1.38 + sin(u * PI) * 0.43)
			var width := 0.29 + 0.036 * cos(i + side)
			var a: Vector3 = at - across * width + Vector3.UP * 0.071
			var b: Vector3 = at + across * width + Vector3.UP * 0.071
			if i:
				var ink := COAL.lerp(ASH, 0.39 + u * 0.33 + 0.08 * sin(i * 5.41))
				g._tri(old[0], b, a, Vector3.UP, ink)
				g._tri(old[0], old[1], b, Vector3.UP, ink.lerp(IRON, 0.17))
			old = [a, b]


## The underside of the tower is visible from the road behind Redline
## Row. Trace the buried riser across the bay to a flush inspection hatch.
static func _redline_loop(g, p: Vector3) -> void:
	var line := p + Vector3(-2.21, 0, 0)
	g.use("concrete")
	_box(g, line + Vector3.UP * 0.021, Vector3(1.44, 0.106, 6.71), ASH)
	g.use("steel")
	for k in 6:
		var center := line + Vector3(0, 0.046, (k - 2.5) * 1.044)
		_box(g, center, Vector3(0.92, 0.076, 1.01), COAL)
		_box(g, center + Vector3.UP * 0.025, Vector3(0.821, 0.05, 0.935), IRON if k != 1 else SCALE)
		for d in [-1.0, 1.0]:
			_box(g, center + Vector3(d * 0.297, 0.037, 0.19), Vector3(0.041, 0.029, 0.409), COAL)
	var cover := line + Vector3(0, 0.048, -3.93)
	_box(g, cover, Vector3(1.56, 0.064, 1.23), COAL)
	for k in 11:
		_box(g, cover + Vector3((k - 5) * 0.134, 0.023, 0), Vector3(0.074, 0.04, 1.056), IRON.lerp(ASH, float(k % 4) * 0.19))
	g.use("paint")
	for side in [-1.0, 1.0]:
		for i in 5:
			var foot := p + Vector3(2.01 * side, 0.072, -4.9)
			_box(g, foot + Vector3(side * (i - 2) * 0.61, 0, 0), Vector3(0.58 - 0.13 * (i % 3), 0.019, 0.18), STRIPE)


## Use the existing rubber batch. The lip is buried on flat tires.
## A tipped tire needs the back annulus too, but never a solid end cap.
static func loose_tire(g, t: Transform3D) -> void:
	var upright := absf(t.basis.y.y) < 0.1
	var last := []
	var body := COAL.lerp(IRON, 0.21)
	for i in 9:
		var a := (i % 8) * PI * 0.25
		var ray := Vector3(cos(a), 0, sin(a))
		var edge := t * (ray * 0.5)
		var lip := t * (ray * 0.268)
		var dy := t.basis.y * 0.176
		var ring := [edge - dy, edge + dy, lip + dy, lip - dy]
		if i:
			var rub := body.lerp(ASH, 0.15 + 0.18 * sin(a + t.origin.x))
			for j in (4 if upright else 3):
				var k := (j + 1) % 4
				var n: Vector3 = (ring[k] - last[j]).cross(ring[j] - last[j]).normalized()
				var ink := COAL if j == 2 else rub if j != 0 else body
				g._tri(last[j], ring[j], ring[k], n, ink)
				g._tri(last[j], ring[k], last[k], n, ink)
		last = ring


## Low walls on the edge of the flyover catch the same run-off as its
## supports. Keep the treatment attached to the rolled cover on any seed.
static func retaining_wall(g, wall: Transform3D, length: float, tint: Color) -> void:
	for deck in g.info.get("decks", []):
		if deck["kind"] != "overpass" or is_nan(LevelFeatures._deck_y(deck, wall.origin, 3.2)):
			continue
		for angle in [0.0, PI]:
			var side := Transform3D(wall.basis * Basis(Vector3.UP, angle), wall.origin)
			var face := side.translated_local(Vector3(0, -0.8, 0.3))
			preload("res://scripts/deploy/rustfield_structures.gd").water_marks(g, face, length, 1.6, tint)
		return
