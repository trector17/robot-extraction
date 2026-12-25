extends RefCounted
## Wear on the permanent service apron. The road frame faces the actual
## approach, while the removable terminal and crate clamp face west.
## No area, collision shape, light or signal is created here.
const Wear := preload("res://scripts/deploy/rustfield_yard_wear.gd")
const DARK := Color("332c25")
const RUBBER := Color("392f25")
const DIRT := Color("574430")
const SLAG := Color("603929")
const OXIDE := Color("79442a")
const IRON := Color("655c4c")
const GALV := Color("a29377")
const OCHRE := Color("b48a49")


static func _strip(g, t: Transform3D, x: float, z: float, w: float, depth: float, top: float, c: Color, yaw := 0.0) -> void:
	g.box(t.translated_local(Vector3(x, top - 0.05, z)).rotated_local(Vector3.UP, yaw),
		Vector3(w, 0.1, depth), c)


# Follow the last straight section of every service road into a pad.
# A truck turns into the channel, so the two tire paths share a tangent.
static func approach(g, t: Transform3D, r: float, id: String, length: float, secondary: bool,
		top := 0.065, width := 7.0) -> void:
	var freight := id in ["cargo_chute", "vault_hoist"]
	var beacon := id.ends_with("_beacon")
	var floor_color := DIRT if beacon or id in ["cargo_chute", "signal_relay"] else SLAG
	var bend := sin(t.origin.x * 0.093 + t.origin.z * 0.119) * 0.84
	var span := minf(length - 0.2, r + (11.6 if secondary else 12.0))
	var first := r + (2.01 if id == "redline_roof" else 0.99)
	if span - first < 2.2:
		return
	# Road surfaces top out at 65 mm. Keep the outer tire lugs below
	# the bolted covers at 85 mm, even where two approaches meet.
	g.use("dirt")
	for s: float in [-1.0, 1.0]:
		var z := first + (0.24 if s < 0 else 0.0)
		var x: float = s * (1.26 if beacon else 1.51)
		var h := top + (0.007 if secondary else 0.009)
		var a := t * Vector3(x, h, z)
		var b := t * Vector3(x, h, lerpf(z, span, 0.3))
		var c := t * Vector3(x + bend, h, lerpf(z, span, 0.67))
		var d := t * Vector3(x + bend * 0.38, h, span)
		Wear.trail(g, a, b, c, d, 0.47 if freight else 0.64, RUBBER.lerp(floor_color, 0.14), floor_color, beacon or freight, 16)
		if not secondary:
			# The scuffed stone showing through the leading edge of a rut.
			var lip: Vector3 = t.basis.x * (s * (0.213 if freight else 0.298)) + Vector3.UP * 0.004
			Wear.scrub(g, a + lip, b + lip, c + lip, d + lip, 0.095, GALV.lerp(DIRT, 0.38), floor_color, 10)
		_shoulder(g, t, width * 0.5, r, span, s, top, floor_color)
	for i in 5:
		var s := 1.0 if i % 2 == 0 else -1.0
		var z := lerpf(first, span, (i + 0.3) / 5.0)
		var p := t * Vector3(s * (2.32 + 0.51 * sin(i * 4.71 + t.origin.x)), top + 0.004, z)
		Wear.stain(g, p, Vector2(0.38 + 0.13 * sin(z), 0.55), floor_color.lerp(OXIDE, 0.38), floor_color, i)
		p.y = 0.068
		_grit(g, p, z, 3)


# Crumbling dirt over the vertical road edge. The outside skirt sinks into
# the flat exit clearing. It does not depend on which exit was rolled.
static func _shoulder(g, t: Transform3D, half: float, r: float, span: float, side: float,
		top: float, soil: Color) -> void:
	var previous := PackedVector3Array()
	for j in 15:
		var z := lerpf(r + 0.12, span + 0.6, j / 14.0)
		var phase := t.origin.z * 0.28 + j * 2.457 + side
		var width := 0.61 + 0.19 * sin(phase) + 0.14 * sin(phase * 0.37)
		var h := -0.012 if j == 0 or j == 14 else top + 0.009 + 0.008 * cos(phase)
		var row := PackedVector3Array([
			t * Vector3(side * (half - width * 0.69), top - 0.012, z),
			t * Vector3(side * (half + 0.074 * cos(phase)), h, z),
			t * Vector3(side * (half + width * 0.49), h * 0.59, z + 0.08),
			t * Vector3(side * (half + width), -0.012, z)])
		if j:
			for i in 3:
				var tint := soil.lerp(GALV, 0.12 + 0.056 * sin(i + phase))
				Wear._top(g, previous[i], previous[i + 1], row[i], tint)
				Wear._top(g, row[i], previous[i + 1], row[i + 1], tint.lerp(OXIDE, 0.13))
		previous = row
		if j % 3 == 2:
			var at := row[1]
			at.y = 0.068
			_grit(g, at, phase, 3)


# Trucks also turn in from the district across unpaved ground. Keep the
# marks just above the soil and let existing pavement hide them where it
# crosses this path. Neither heading depends on the player or camera.
static func dispatch(g, p: Vector3, id: String, r: float, districts: Array) -> void:
	var yards := {"town_beacon": "Rust Town", "port_beacon": "Container Port",
		"foundry_beacon": "Old Foundry"}
	if not yards.has(id):
		return
	for district in districts:
		if district.name != yards[id]:
			continue
		var axis := p.direction_to(district.center)
		var t := Transform3D(Basis(Vector3.UP, atan2(axis.x, axis.z)), p)
		g.use("dirt")
		for s: float in [-1.0, 1.0]:
			var x := 1.17 * s
			var y := 0.009
			var a := t * Vector3(x, y, r + 0.96)
			var b := t * Vector3(x, y, r + 5.14)
			var c := t * Vector3(x - 1.12, y, r + 7.22)
			var d := t * Vector3(x - 0.76, y, r + 12.23)
			Wear.trail(g, a, b, c, d, 0.527, DARK.lerp(DIRT, 0.26), DIRT, true, 21)
			var lip := t.basis.x * 0.298 * s + Vector3.UP * 0.004
			Wear.scrub(g, a + lip, b + lip, c + lip, d + lip, 0.097, GALV.lerp(DIRT, 0.36), DIRT, 13)
		break


static func _grit(g, p: Vector3, phase: float, count: int) -> void:
	for i in count:
		var a := phase + i * 2.4
		var pos := p + Vector3(cos(a) * 0.094 * i, -0.087, sin(a) * 0.117 * i)
		var tint := IRON.lerp(OXIDE if i % 3 == 0 else GALV, 0.34 + 0.25 * sin(a))
		Wear.chip(g, pos, Vector3(0.11 + 0.095 * cos(a), 0.102 + 0.009 * cos(2 * a), 0.13), tint, a)


# The wide sweep catches soil thrown off the approach and breaks the
# edge where a dirt road runs onto the existing concrete foundation.
static func _sweep(g, t: Transform3D, r: float, bearing: float, span: float, ink: Color, edge: Color, y: float) -> void:
	var f := t.rotated_local(Vector3.UP, bearing)
	var d := r * (4.0 / 3.0) * tan(span * 0.25)
	var a := f * Vector3(0, y, r)
	var b := a + f.basis.x * d
	var finish := f.rotated_local(Vector3.UP, span)
	var end := finish * Vector3(0, y, r)
	Wear.scrub(g, a, b, end - finish.basis.x * d, end, 0.58, ink, edge, 17)


static func _cable(g, t: Transform3D, r: float, near_side: float, relay: bool) -> void:
	var x := near_side * 2.55
	var z := r + 3.54
	# Cable leaves the end of the old vent, then runs in a segmented tray.
	g.use("steel")
	_strip(g, t, x, z + 2.04, 0.59, 3.62, 0.076, DARK)
	for side: float in [-1.0, 1.0]:
		_strip(g, t, x + side * 0.27, z + 2.08, 0.054, 3.63, 0.088, IRON)
		_strip(g, t, x + side * 0.096, z + 2.06, 0.104, 3.59, 0.085, OXIDE if side > 0 else RUBBER)
	for k in 8:
		var along := z + 0.595 + 0.426 * k
		if k in [0, 1, 4, 6, 7]:
			_strip(g, t, x, along, 0.624, 0.385, 0.091, IRON if k % 3 else OXIDE)
		else:
			_strip(g, t, x, along, 0.517, 0.078, 0.094, GALV)
	if not relay:
		return
	# The east mast is supplied through a covered feed. A matching
	# return runs toward the west inspection grate on the paved side.
	var plaza := Transform3D(Basis(Vector3.UP, -PI * 0.5), t.origin)
	var edge := r + 0.84
	_strip(g, plaza, 0, edge + 2.604, 0.697, 5.328, 0.073, DARK)
	for sign_x: float in [-1.0, 1.0]:
		_strip(g, plaza, sign_x * 0.316, edge + 2.625, 0.078, 5.25, 0.087, IRON)
		_strip(g, plaza, sign_x * 0.142, edge + 2.561, 0.121, 5.246, 0.082, OXIDE if sign_x < 0 else RUBBER)
	for i in 9:
		var plate := i in [0, 1, 3, 4, 5, 8]
		var ink := IRON if i % 3 else OXIDE
		_strip(g, plaza, 0, edge + 0.284 + i * 0.573, 0.734, 0.532 if plate else 0.11, 0.093, ink if plate else GALV)
	_strip(g, plaza, 0, edge + 5.692, 1.43, 1.061, 0.076, DARK)
	for i in 8:
		_strip(g, plaza, i * 0.177 - 0.619, edge + 5.692, 0.078, 1.036, 0.091, IRON if i % 4 else OXIDE)
	# The hack mast stands due east regardless of the incoming road.
	# A bolted inspection turn at the foot of its socket feeds both sides.
	var port := Transform3D(Basis.IDENTITY, t.origin + Vector3.RIGHT * (r + 0.91))
	for side: float in [-1.0, 1.0]:
		_strip(g, port, 0, side * 1.86, 0.55, 2.58, 0.082, DARK)
		for k in 4:
			_strip(g, port, 0, side * (0.94 + k * 0.57), 0.438, 0.519, 0.094, IRON if k != 1 else OCHRE)
		_strip(g, port, 0, side * 3.23, 0.82, 0.49, 0.092, OXIDE)


static func _cargo(g, hub: Transform3D, r: float, hoist: bool) -> void:
	# Both cradle models open onto their north/south lanes. Paired pallet
	# runners leave parallel grooves. The far marks are broken and tapered.
	for sign_z: float in [-1.0, 1.0]:
		var t := hub.rotated_local(Vector3.UP, PI if sign_z < 0 else 0.0)
		var base := r + 1.06
		g.use("steel")
		for sign_x: float in [-1.0, 1.0]:
			var x := sign_x * 0.88
			_strip(g, t, x, base + 1.19, 0.237, 2.54, 0.081, DARK)
			_strip(g, t, x, base + 1.22, 0.119, 2.41, 0.092, IRON)
			for k in 4:
				_strip(g, t, x, base + 0.11 + k * 0.71, 0.222, 0.084, 0.096, GALV)
			g.use("dirt")
			var b := Vector3(x, 0.011, base + 2.34)
			Wear.scrub(g, t * b, t * (b + Vector3.BACK * 1.6), t * (b + Vector3(0.21, 0, 3.52)),
				t * (b + Vector3(0.29, 0, 5.67)), 0.35, RUBBER, SLAG if hoist else DIRT, 14)
			g.use("steel")
		if hoist:
			# Alternating flat and edge-on links in a recessed chain return.
			_strip(g, t, 0, base + 2.111, 0.674, 4.311, 0.08, DARK)
			for s: float in [-1.0, 1.0]:
				_strip(g, t, s * 0.388, base + 2.126, 0.073, 4.269, 0.09, IRON)
				for k in 3:
					_strip(g, t, s * 0.367, base + 0.277 + k * 1.81, 0.123, 0.31, 0.095, OCHRE)
			for i in 8:
				var z := base + 0.21 + i * 0.51
				for s: float in [-1.0, 1.0]:
					_strip(g, t, 0.153 * s, z, 0.092, 0.275, 0.091, IRON)
					_strip(g, t, 0, z + 0.107 * s, 0.292, 0.072, 0.092, GALV)
				_strip(g, t, 0, z + 0.24, 0.078, 0.35, 0.097, OXIDE)
		else:
			# Three worn loading chevrons point to the crate cradle.
			for k in 3:
				for s: float in [-1.0, 1.0]:
					var col := OCHRE.lerp(IRON, 0.16 + 0.13 * k)
					_strip(g, t, s * 0.317, base + 0.44 + 0.69 * k, 0.704, 0.215, 0.095, col, -s * 0.48)


# Build the shoulder from under each wing to below the surrounding soil.
# The slope also covers the vertical edge when the adjacent road is low.
static func _bedding(g, base: Transform3D, side: int, half: float, length: float, shade: Color) -> void:
	var edge := base.rotated_local(Vector3.UP, side * PI * 0.5)
	var previous := PackedVector3Array()
	g.use("dirt")
	for j in 8:
		var x := lerpf(-half, half, j / 7.0)
		var wave := sin(j * 3.44 + side * 2.64 + base.origin.x)
		var width := 0.384 + wave * 0.171
		var row := PackedVector3Array([
			edge * Vector3(x, 0.042, length - 0.244),
			edge * Vector3(x * 1.02, 0.071 + 0.017 * wave, length - 0.011),
			edge * Vector3(x * 1.24, -0.018, length + width)])
		if j:
			for i in 2:
				var color := shade.lerp(IRON, 0.19 + 0.12 * wave)
				Wear._top(g, previous[i], row[i], row[i + 1], color)
				Wear._top(g, previous[i], row[i + 1], previous[i + 1], color)
		previous = row


# A second, narrow run of ash grates on either side of the old flue.
# Their burnt edge marks the duct under the pad without suggesting a
# second active ring or another point of interaction.
static func _ash_returns(g, t: Transform3D, r: float) -> void:
	for side: float in [-1.0, 1.0]:
		var grate := t.translated_local(Vector3(side * (r + 2.04), 0, -1.409))
		g.use("rust")
		_strip(g, grate, 0, 0, 1.382, 5.343, 0.076, IRON)
		g.use("steel")
		_strip(g, grate, 0, 0, 1.239, 5.204, 0.081, DARK)
		for i in 16:
			var z := 0.324 * (i - 7.5)
			if side > 0.0 and i in [3, 7, 8]:
				continue
			_strip(g, grate, 0, z, 1.237, 0.132, 0.094, IRON.lerp(OXIDE, 0.53 + 0.39 * cos(z * 2.74)))
		_strip(g, grate, 0.136, 0, 0.106, 5.278, 0.097, IRON)
		_bedding(g, grate, 1 if side > 0.0 else 3, 2.68, 0.69, DARK)


# A pair of roof exhausts on the two solid wings of the slab. The vanes
# show through the broken guard. The walkable surface remains at grade.
static func _roof_fans(g, t: Transform3D) -> void:
	for side: float in [-1.0, 1.0]:
		var base := t.translated_local(Vector3(side * 7.52, 0, side * 0.57))
		for i in 4:
			if i % 2 == 0:
				_bedding(g, base, i, 1.812, 1.948, SLAG)
			else:
				_bedding(g, base, i, 1.948, 1.812, SLAG)
		g.use("rust")
		_strip(g, base, 0, 0, 3.624, 3.895, 0.073, IRON)
		_strip(g, base, 0, 0, 3.408, 3.657, 0.078, OXIDE)
		g.use("steel")
		g.cyl(base.translated_local(Vector3(0, 0.033, 0)), 1.582, 1.53, 0.101, DARK, 18)
		for j in 7:
			var vane := base.rotated_local(Vector3.UP, j * TAU / 7.0 + side)
			_strip(g, vane, 0.124, 0.86, 0.314, 1.04, 0.088, IRON if j % 3 else OXIDE, 0.34)
		g.cyl(base.translated_local(Vector3(0, 0.03, 0)), 0.46, 0.419, 0.123, GALV.lerp(IRON, 0.61), 9)
		for j in range(-6, 7):
			if side < 0.0 and j in [-4, -3, 2]:
				continue
			var z := j * 0.233
			_strip(g, base, 0, z, sqrt(2.44 - z * z) * 2.0, 0.073, 0.096, IRON.lerp(GALV, 0.38 + 0.27 * sin(j)))
		for sign_z: float in [-1.0, 1.0]:
			_strip(g, base, 0.092, sign_z * 1.68, 2.91, 0.174, 0.087, DARK)
			g.use("paint")
			for j in 6:
				_strip(g, base, -1.185 + 0.472 * j, sign_z * 1.68, 0.236, 0.166, 0.094, OCHRE.lerp(OXIDE, 0.095 * j), -0.36)
			g.use("steel")


static func _lift(g, t: Transform3D, r: float, id: String) -> void:
	var roof := id == "redline_roof"
	if roof:
		_roof_fans(g, t)
	g.use("steel")
	for side: float in [-1.0, 1.0]:
		var x: float = side * 2.26
		for i in 4:
			_strip(g, t, x, r + 2.347 + 0.739 * i, 0.53, 0.69, 0.083, IRON if i % 2 else DARK)
			_strip(g, t, x, r + 2.331 + 0.739 * i, 0.136, 0.668, 0.094, OXIDE if i % 3 else GALV)
		if roof:
			# Keep the exit on its original grade. Folded seams and scuppers
			# continue the existing metal deck past the square vent panels.
			for j in 2:
				var z := (1.0 if j else -1.0) * 3.51
				_strip(g, t, side * 5.856, z, 0.372, 3.745, 0.077, DARK)
				for i in 9:
					_strip(g, t, side * 5.856, z + i * 0.419 - 1.668, 0.369, 0.117, 0.091, IRON)
			_strip(g, t, side * 5.372, 0, 0.179, 10.205, 0.096, GALV.lerp(OXIDE, 0.5))
		else:
			for k in 9:
				var f := t.rotated_local(Vector3.UP, side * (0.18 + 0.342 * k))
				_strip(g, f, 0, r + 1.092, 1.56, 0.195, 0.093, GALV if k % 3 else IRON)
				_strip(g, f, 0, r + 1.089, 0.147, 0.2, 0.097, DARK)
	if id == "smoke_stack":
		_ash_returns(g, t, r)
		g.use("dirt")
		var stack := t.translated_local(Vector3(0, 0, -6.82))
		for j in 5:
			var p := stack * Vector3(1.14 * sin(j * 4.3), 0.005 + 0.0008 * j, -1.065 - 0.7 * j)
			Wear.stain(g, p, Vector2(3.64 - 0.34 * j, 2.82), Color("312923"), SLAG, j * 0.79)
		# Soot swept past the vent and over the near shoulder.
		for i in 3:
			var stain := t * Vector3(-3.5 - 0.64 * i, 0.005 + 0.001 * i, r + 1.81 + 1.23 * i)
			Wear.stain(g, stain, Vector2(1.91 - 0.24 * i, 1.72), Color("362e28"), SLAG, i * 1.43)
		_sweep(g, t, r + 1.31, -0.1, 2.06, DARK, SLAG, 0.012)
		_sweep(g, t, r + 1.6, 0.69, -2.39, RUBBER, SLAG, 0.009)


static func decorate(g, t: Transform3D, id: String, r: float) -> void:
	var origin := Transform3D(Basis.IDENTITY, t.origin)
	var red := id in ["vault_lift", "redline_roof", "smoke_stack", "vault_hoist"]
	var floor_color := SLAG if red else DIRT
	g.use("dirt")
	var turn := 1.0 if t.origin.z < 0.0 else -1.0
	_sweep(g, t, r + 1.39, turn * 0.083, turn * 2.34, DARK, floor_color, 0.008)
	_sweep(g, t, r + 1.87, -turn * 0.19, -turn * 1.8, RUBBER, floor_color, 0.006)
	for i in 13:
		var f := t.rotated_local(Vector3.UP, i * 2.4)
		var p := f * Vector3(0, 0.068, r + 1.58 + 0.305 * cos(t.origin.x + i))
		_grit(g, p, i * 1.23, 3)
	if id in ["signal_relay", "foundry_beacon"]:
		var relay := id == "signal_relay"
		_cable(g, t, r, 1.0 if relay else -1.0, relay)
	elif id in ["vault_lift", "smoke_stack", "redline_roof"]:
		_lift(g, t, r, id)
	elif id == "cargo_chute" or id == "vault_hoist":
		_cargo(g, origin, r, id == "vault_hoist")
