extends RefCounted
## Surface pieces for the Fallen Titan. Work in the original local axes and
## keep the limb blocks, blockers, mission anchor and reactor lights intact.
const CARBON := Color("292722")
const BEARING := Color("716359")
const CORROSION := Color("764329")
const PLATE := Color("925839")
const RUB := Color("a58257")
const SAND := Color("785636")


static func _box(g, xf: Transform3D, p: Vector3, sz: Vector3, c: Color) -> void:
	g.box(xf.translated_local(p), sz, c, true)


static func _disc(g, xf: Transform3D, p: Vector3, axis: Vector3, r: float, h: float, c: Color, n := 12) -> void:
	g.cyl(xf * Transform3D(Basis(Quaternion(Vector3.UP, axis)), p), r, r, h, c, n)


## An inset pin surrounded by a bearing race. Two large bolt heads pick
## out the axis in silhouette, even in shadow on the back of an arm.
static func _bearing(g, xf: Transform3D, pos: Vector3, axis: Vector3, r: float) -> void:
	_disc(g, xf, pos, axis, r, 0.14, CARBON)
	_disc(g, xf, pos + axis * 0.082, axis, r * 0.81, 0.09, BEARING)
	_disc(g, xf, pos + axis * 0.137, axis, r * 0.51, 0.05, CARBON)
	_disc(g, xf, pos + axis * 0.17, axis, r * 0.31, 0.06, CORROSION, 8)
	for side in [-1, 1]:
		var bolt: Vector3 = pos + Vector3.RIGHT * (side * r * 0.66) + axis * 0.13
		_disc(g, xf, bolt, axis, r * 0.092, 0.056, RUB, 6)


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
	_bearing(g, joint, Vector3.UP * width * 0.55, Vector3.UP, width * 0.49)
	for k in 2:
		var cover := Vector3((float(k) - 0.5) * run * 0.44, side, 0)
		_box(g, xf, cover, Vector3(run * 0.425, 0.19, width * 0.87), shell.darkened(k * 0.17))
		var flank: float = 1.0 if k == 0 else -1.0
		_bearing(g, joint, Vector3.BACK * flank * width * 0.575, Vector3.BACK * flank, width * 0.41)


## Lapped armour on the long faces. An offset repair at the lower edge
## and rust-darkened seams interrupt the rectangular original silhouette.
static func casing(g, xf: Transform3D, size: Vector3, oxide: bool) -> void:
	var h := size * 0.5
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
	g.use("steel")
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
