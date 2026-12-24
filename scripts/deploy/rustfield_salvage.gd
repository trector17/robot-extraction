extends RefCounted
## Surface pieces for the Fallen Titan. Work in the original local axes and
## keep the limb blocks, blockers, mission anchor and reactor lights intact.
const Wear := preload("res://scripts/deploy/rustfield_yard_wear.gd")
const Plate := preload("res://scripts/deploy/rustfield_structures.gd")
const CARBON := Color("292722")
const GRIT := Color("a08059")
const BEARING := Color("716359")
const CORROSION := Color("764329")
const PLATE := Color("925839")
const RUB := Color("a58257")
const SAND := Color("785636")


static func _box(g, xf: Transform3D, p: Vector3, sz: Vector3, c: Color) -> void:
	g.box(xf.translated_local(p), sz, c, true)


static func _disc(g, xf: Transform3D, p: Vector3, axis: Vector3, r: float, h: float, c: Color, n := 12) -> void:
	g.cyl(xf * Transform3D(Basis(Quaternion(Vector3.UP, axis)), p), r, r, h, c, n)


# A single stepped casting replaces four overlapping solid cylinders.
# The light catches its scoured bevel. Grease remains in the pin recess.
static func _bearing(g, xf: Transform3D, pos: Vector3, axis: Vector3, r: float, spacer := 0.0) -> void:
	# A cast sleeve at the elbow clears the end of the other arm block.
	# Keep the shadowed rim legible without a polished metal highlight.
	g.use("rust")
	pos += axis * spacer
	var up := axis.cross(Vector3.RIGHT)
	var last := PackedVector3Array()
	var profile := [Vector2(1, -0.018 - spacer), Vector2(0.98, 0.068), Vector2(0.86, 0.133),
		Vector2(0.55, 0.133), Vector2(0.47, 0.075), Vector2(0.301, 0.075)]
	for i in 13:
		var angle := TAU * (i % 12) / 12.0
		var dir := Vector3.RIGHT * cos(angle) + up * sin(angle)
		var row := PackedVector3Array()
		for step in profile:
			row.append(xf * (pos + dir * (step.x * r) + axis * step.y))
		if i > 0:
			var wear := 0.53 + 0.45 * cos(3.53 * i + pos.z)
			var shades := [CARBON, RUB.lerp(CARBON, 0.16 + wear * 0.51),
				BEARING.lerp(GRIT, 0.18 + 0.37 * wear), CORROSION, CARBON]
			# Leave corrosion at the step, not a continuous orange film
			# over the ring. The packing and pin recess trap dark grease.
			for k in 5:
				g.use("rubber" if k in [0, 4] else "steel" if k == 2 else "rust")
				Plate._sheet(g, last[k], last[k + 1], row[k + 1], row[k], shades[k])
		last = row
	g.use("rust")
	_disc(g, xf, pos + axis * 0.126, axis, r * 0.319, 0.13, CORROSION, 8)
	g.use("steel")
	for side in [-1, 1]:
		var bolt: Vector3 = pos + Vector3.RIGHT * (side * r * 0.703) + axis * 0.146
		_disc(g, xf, bolt, axis, r * 0.104, 0.087, GRIT, 6)
	g.use("rust")


# The ground under the Titan is reserved and flat. Press soil up at the
# joint and fan it into shallow parallel scrapes along the front of the arm.
static func _impact(g, joint: Transform3D, width: float, length: float, hand := false) -> void:
	var steps := 10 if hand else 14
	var t := joint
	t.origin.y = 0.0
	g.use("dirt")
	for side in [-1.0, 1.0]:
		var last := PackedVector3Array()
		var x0 := -width * 0.688
		for i in steps + 1:
			var u := i / float(steps)
			var x := lerpf(x0, length * 0.746, u)
			var k := sin(x * 2.89 + side)
			var ridge := exp(-0.136 * x * x) * smoothstep(0.0, 0.123, u)
			var z := width * (0.496 if hand else lerpf(0.559, 0.494, smoothstep(0.36, 0.71, u)))
			var lift := (0.46 + 0.112 * k) * ridge * (0.69 if hand else 1.0)
			var wash := (0.44 + 0.94 * ridge) * (1.0 - smoothstep(0.83, 1.11, u))
			var row := PackedVector3Array([t * Vector3(x, -0.02, (z - 0.316) * side),
				t * Vector3(x, lift + 0.018, (z + 0.08 * k) * side),
				t * Vector3(x, lift * 0.39 + 0.039, (z + wash * 0.46) * side),
				t * Vector3(x, 0.019, (z + wash * (0.731 + 0.054 * k)) * side),
				t * Vector3(x, -0.024, (z + wash * (1.15 - 0.18 * k)) * side)])
			if i:
				var colors := [SAND.darkened(0.34), SAND.lerp(GRIT, 0.64 + 0.16 * k),
					CARBON.lerp(SAND, 0.49 + 0.12 * k), SAND]
				for j in 4:
					Wear._top(g, last[j], row[j], row[j + 1], colors[j])
					Wear._top(g, last[j], row[j + 1], last[j + 1], colors[j])
			if i > 1 and i < (6 if hand else 10):
				var q := row[2].lerp(row[4], 0.4 + 0.298 * k)
				q.y = -0.032
				var size := Vector3(0.38 + 0.19 * k, 0.137 + lift * 0.38, 0.29)
				Wear.flake(g, q, size, GRIT if i % 3 else BEARING, 1.58 * i)
			last = row
	# Paint is worn through along the bottom of the joint box.
	g.use("rust")
	var drop := joint.origin.y - 0.25 if hand else width * 0.484
	var z_edge := 0.501 if hand else 0.575
	for side in [-1.0, 1.0]:
		var skin := joint.translated_local(Vector3(0, -drop, width * z_edge * side))
		if side < 0:
			skin = skin.rotated_local(Vector3.UP, PI)
		for i in 6:
			var x := width * (i - 2.5) * 0.181
			var high := 0.077 + 0.032 * sin(i * 4.82)
			Plate._paint(g, skin, Vector3(x, 0, 0.009), width * 0.176, high, RUB.lerp(SAND, 0.16 * i))


## Fit the near arm, shin and thigh sleeves to the same yaw and height
## as their backing block. Local +X follows the existing segment.
static func limb(g, xf: Transform3D, pivot: Vector3, length: float, width: float, oxide: bool) -> void:
	var side := width * 0.5
	var half_span := length * 0.5
	var run := length * 0.58
	var shell := PLATE if oxide else BEARING
	g.use("steel")
	for end in [-1, 1]:
		var x: float = end * (half_span - width * 0.25)
		_box(g, xf, Vector3(x, 0, 0), Vector3(0.16 * width, width + 0.16, width + 0.18), CARBON)
		_box(g, xf, Vector3(x - end * 0.07, 0, 0), Vector3(0.21, width + 0.21, width + 0.21), CORROSION)
	for sign_z in [-1, 1]:
		var z: float = side * sign_z
		_box(g, xf, Vector3(0, 0, z), Vector3(run, width * 0.58, 0.07), CARBON)
		# Linear ram, socket and exposed piston, pinned between both collars.
		var cylinder := Vector3(-run * 0.18, 0, z)
		_disc(g, xf, cylinder, Vector3.RIGHT, width * 0.108, run * 0.66, BEARING, 8)
		_disc(g, xf, Vector3(run * 0.16, 0, z), Vector3.RIGHT, width * 0.132, 0.28, CORROSION, 8)
		_disc(g, xf, Vector3(run * 0.35, 0, z), Vector3.RIGHT, width * 0.061, run * 0.36, RUB, 8)
		_box(g, xf, Vector3(-run * 0.035, side * 0.64, z), Vector3(run * 0.85, width * 0.22, 0.19), shell)
		_box(g, xf, Vector3(run * 0.04, -side * 0.54, z), Vector3(run * 0.83, width * 0.13, 0.16), CORROSION)
	var joint := Transform3D(xf.basis, pivot)
	var elbow := oxide and width < 4.0
	_bearing(g, joint, Vector3.UP * width * 0.55, Vector3.UP, width * 0.49)
	for k in 2:
		var cover := Vector3((float(k) - 0.5) * run * 0.44, side, 0)
		_box(g, xf, cover, Vector3(run * 0.425, 0.19, width * 0.87), shell.darkened(k * 0.17))
		var flank: float = 1.0 if k == 0 else -1.0
		_bearing(g, joint, Vector3.BACK * flank * width * 0.575, Vector3.BACK * flank, width * 0.41, 0.205 if elbow else 0.0)
	if elbow:
		_impact(g, joint, width, length)


# The long shoulder yoke runs across the body. The left guard is sprung,
# the other side folds over the damaged corner and back down the cheek.
static func _shoulder(g, xf: Transform3D, h: Vector3) -> void:
	var deck := xf.translated_local(Vector3.UP * h.y)
	g.use("rust")
	for side in [-1.0, 1.0]:
		var old := PackedVector3Array()
		for i in 9:
			var u := i / 8.0
			var fold := sin(i * 1.91 + side)
			var z: float = side * (1.38 + u * (h.z - 1.44))
			var lip := (0.51 + 0.14 * fold) if side > 0 else 0.77 - 0.54 * u + 0.19 * fold
			var corner := (0.08 + 0.072 * fold) if side > 0 else 0.31 * sin(5.73 * u) + 0.27
			var row := PackedVector3Array([deck * Vector3(-h.x + 0.31, -0.044, z),
				deck * Vector3(-h.x + 0.73, lip * 0.66, z),
				deck * Vector3(h.x - (0.668 + corner), lip, z),
				deck * Vector3(h.x + corner, 0.106, z),
				deck * Vector3(h.x + 0.193 + corner, -1.428 - 0.611 * fold, z),
				deck * Vector3(h.x - 0.14, -2.023 - 0.583 * fold, z)])
			var plate := BEARING.lerp(CORROSION, 0.147) if side > 0 else PLATE
			var colors := [CARBON, plate.lerp(RUB, 0.19 + fold * 0.16), RUB,
				plate.darkened(0.12 + 0.09 * fold), CORROSION]
			if i:
				for j in 5:
					if side > 0:
						Plate._sheet(g, old[j], old[j + 1], row[j + 1], row[j], colors[j])
					else:
						Plate._sheet(g, row[j], row[j + 1], old[j + 1], old[j], colors[j])
			if i in [0, 8]:
				var inside := deck * Vector3(h.x - 0.37, -0.141, z)
				for j in 5:
					if (i == 8) == (side > 0):
						Plate._tri(g, inside, row[j], row[j + 1], CARBON)
					else:
						Plate._tri(g, inside, row[j + 1], row[j], CARBON)
			old = row
	# Buckled metal bands pin the skins to the original cross member.
	for i in 5:
		var z: float = [-10.13, -5.04, 2.02, 6.33, 11.43][i]
		var tilt := -0.079 if i == 1 else 0.024 * sin(z)
		var band := deck.translated_local(Vector3(-0.018, 0.36, z)).rotated_local(Vector3.BACK, tilt)
		_box(g, band, Vector3.ZERO, Vector3(h.x * 2.06, 0.793, 0.42), CARBON)
		_box(g, band, Vector3.UP * 0.414, Vector3(h.x * 2.08, 0.082, 0.487), RUB if i == 0 else BEARING)
		_box(g, band, Vector3(h.x + 0.16, -1.71, 0), Vector3(0.353, 3.96, 0.403), BEARING)
		for x in [-1.97, 1.97]:
			_disc(g, band, Vector3(x, 0.486, 0), Vector3.UP, 0.119, 0.104, CORROSION, 6)


## Lapped armour on the long faces. An offset repair at the lower edge
## and rust-darkened seams interrupt the rectangular original silhouette.
static func casing(g, xf: Transform3D, size: Vector3, oxide: bool) -> void:
	var h := size * 0.5
	if size.z > 3.0 * size.x:
		_shoulder(g, xf, h)
	var count := 3 if size.x >= 9.0 else 2
	var span := size.x / float(count)
	var shell := CORROSION if oxide else BEARING
	g.use("rust")
	for side in [-1, 1]:
		var z: float = side * h.z
		for i in count:
			var x := (i + 0.5) * span - h.x
			var p := Vector3(x, h.y * 0.04, z)
			_box(g, xf, p, Vector3(span - 0.12, h.y * 1.68, 0.16), CARBON)
			_box(g, xf, p + Vector3.UP * 0.16, Vector3(span - 0.32, h.y * 1.29, 0.32), shell.lightened(0.03 * ((i + side + 1) % 3)))
			for bolt_x in [-1, 1]:
				var at := p + Vector3((span * 0.5 - 0.38) * bolt_x, h.y * 0.49, 0.16 * side)
				_disc(g, xf, at, Vector3.BACK * side, 0.105, 0.08, RUB, 6)
		_box(g, xf, Vector3(0, -h.y * 0.63, z), Vector3(size.x * 0.75, 0.33, 0.44), PLATE)
		# Grilles on each end, including the face seen along the road.
		var end := Vector3(side * h.x, 0.12, 0)
		_box(g, xf, end, Vector3(0.14, h.y * 1.44, h.z * 1.57), CARBON)
		for j in 6:
			var center := end + Vector3(0.079 * side, (float(j) - 2.5) * h.y * 0.214, 0)
			_box(g, xf, center, Vector3(0.19, 0.24, h.z * 1.39), shell.lightened(0.055))
		# Top return. Keep the original chest ribs, core and visor uncovered.
		_box(g, xf, Vector3(0, h.y, h.z * side * 0.88), Vector3(size.x * 0.94, 0.19, h.z * 0.11), shell)


static func hand(g, xf: Transform3D, size: Vector3) -> void:
	_impact(g, xf, size.z, size.x, true)
	g.use("rust")
	for j in 3:
		var z := (float(j) - 1) * size.z * 0.30
		_box(g, xf, Vector3(0, size.y * 0.5, z), Vector3(size.x * 0.87, 0.21, size.z * 0.265), CORROSION if j == 2 else BEARING)
		_box(g, xf, Vector3(-size.x * 0.5, 0, z), Vector3(0.27, size.y * 0.73, size.z * 0.27), CARBON)
	for side in [-1, 1]:
		_bearing(g, xf, Vector3.BACK * size.z * 0.5 * side, Vector3.BACK * side, size.y * 0.38)


static func foot(g, xf: Transform3D, size: Vector3) -> void:
	var h := size * 0.5
	g.use("rust")
	_box(g, xf, Vector3(-h.x, 0, 0), Vector3(0.15, size.y * 0.91, size.z * 0.89), CORROSION)
	for row in 6:
		var y := h.y * (float(row) - 2.5) * 0.296
		_box(g, xf, Vector3(-h.x - 0.08, y, 0), Vector3(0.2, size.y * 0.094, size.z * 0.76), BEARING if row != 3 else CARBON)
	for side in [-1, 1]:
		var z: float = h.z * side
		_box(g, xf, Vector3(0, 0, z), Vector3(size.x * 0.72, size.y * 0.78, 0.18), BEARING)
		_bearing(g, xf, Vector3(0, h.y * 0.41, z + 0.09 * side), Vector3.BACK * side, h.x * 0.69)
		_box(g, xf, Vector3(0, -h.y * 0.72, z), Vector3(size.x * 0.95, 0.29, 0.33), PLATE)
	# The original feet meet flat, reserved ground at y = 0.
	g.use("rock")
	for i in 7:
		var q := Vector3(-h.x - 0.24 - sin(4.2 * i) * 0.16, -h.y, h.z * (i - 3) * 0.32)
		g.cyl(xf.translated_local(q), 0.77, 0.31, 0.21 + 0.19 * absf(sin(1.3 * i)), SAND.darkened(0.032 * i), 5)
