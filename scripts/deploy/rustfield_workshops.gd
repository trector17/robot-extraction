extends RefCounted
## Details follow each generated wall, including blank sides and the backs
## of shops. Everything goes into the existing shell or street chunk.
## The local frame starts at the left edge of the outer skin, +Z out.
const Plate := preload("res://scripts/deploy/rustfield_structures.gd")
const IRON := Color("51483e")
const OXIDE := Color("77432b")
const SOOT := Color("292a27")
const CEMENT := Color("837664")
const DUST := Color("ac976a")
const OLIVE := Color("666349")


static func _box(g, base: Transform3D, offset: Vector3, size: Vector3, col: Color, pitch := 0.0) -> void:
	g.box(base * Transform3D(Basis(Vector3.RIGHT, pitch), offset), size, col, true)


static func _pipe(g, base: Transform3D, a: Vector3, b: Vector3, radius: float, col: Color) -> void:
	var axis := Basis(Quaternion(Vector3.UP, (b - a).normalized()))
	g.cyl(base * Transform3D(axis, (a + b) * 0.5), radius, radius, a.distance_to(b), col, 8)


# Existing doors, windows, conduits and air conditioning all reserve
# intervals in busy. Take only full bays in the land that remains.
static func available(width: float, busy: Array) -> Array[Vector2]:
	var spans: Array[Vector2] = []
	var cuts := busy.duplicate()
	cuts.sort_custom(func(a, b): return a[0] < b[0])
	var x := 0.68
	for cut in cuts:
		if cut[0] - x >= 2.55:
			spans.append(Vector2(x, cut[0]))
		x = maxf(x, cut[1])
	if width - 0.68 - x >= 2.55:
		spans.append(Vector2(x, width - 0.68))
	spans.sort_custom(func(a, b): return a.y - a.x > b.y - b.x)
	return spans


static func wall(g, face: Transform3D, width: float, h: float, gaps: Array, busy: Array,
		footing: Array, kind: String, side: String, district: String, variant: int, col: Color) -> void:
	var mill := district in ["Old Foundry", "Vault Works"]
	var pike := district == "Pike Street"
	var shutter := district in ["Rust Town", "Redline Row"]
	if not mill and not pike and not shutter:
		return
	# Keep the low courses in separate pours with a grime strip under
	# their steel caps. The footing list is already split round walk gaps.
	g.use("concrete")
	for run in footing:
		var length: float = run[1] - run[0]
		if length < 0.3:
			continue
		var n := maxi(1, roundi(length / 4.1))
		var step := length / n
		for i in n:
			var x: float = run[0] + (i + 0.5) * step
			var cap := CEMENT.lerp(col, 0.25).darkened(0.09 * ((variant + i) % 3))
			_box(g, face, Vector3(x, 0.31, 0.06), Vector3(step - 0.03, 0.62, 0.2), cap)
		var at: float = run[0] + length * 0.5
		_box(g, face, Vector3(at, 0.108, 0.145), Vector3(length, 0.21, 0.075), IRON)
		_box(g, face, Vector3(at, 0.628, 0.09), Vector3(length, 0.08, 0.24), CEMENT)
	for gap in gaps:
		if gap[2] == 0 and kind != "house":
			_loading_door(g, face.translated_local(Vector3.RIGHT * (width * 0.5 + gap[0])),
				gap[1], gap[3], kind == "shed", district == "Redline Row")
	var spans := available(width, busy)
	if pike:
		_water_wall(g, face, width, h, gaps, spans, kind, side, variant, col)
		return
	if spans.is_empty():
		return
	# One secondary bay on most elevations. Wide factory walls can
	# take a pair. Domestic frontages keep their original proportions.
	if kind == "house" and (side == "front" or (side != "back" and not gaps.is_empty())):
		return
	var span := spans[0]
	var extent := span.y - span.x
	var count := 2 if extent > 10.5 and kind != "house" else 1
	var step := extent / count
	for i in count:
		var x := span.x + step * (i + 0.5)
		var bay := face.translated_local(Vector3.RIGHT * x)
		var w := minf(step - 0.25, 5.3 if kind == "shed" else 4.1)
		var large := kind != "house"
		if kind == "house" and (side == "left" or (side == "back" and variant % 3 != 1)):
			_switchboard(g, bay, h, variant)
		elif kind != "house" and w > 3.2 and (shutter or i == 1 or variant % 3 == 1):
			_shutter(g, bay, w, h, col, variant + i)
		else:
			_intake(g, bay, w if large else minf(w, 2.25), h, false, large, col)


# Water service buildings share a pipe colour. The size and use of each
# panel come from the gaps on that face, including on the back streets.
static func _water_wall(g, face: Transform3D, width: float, h: float, gaps: Array,
		spans: Array[Vector2], kind: String, side: String, variant: int, col: Color) -> void:
	var version := variant + ["front", "left", "back", "right"].find(side)
	var finish: Color = [OLIVE, OXIDE, Color("4e6764"), CEMENT][version % 4]
	# A sloping weather hood sits above the existing window frame.
	# Its two braces stay outside the entire clear opening.
	for gap in gaps:
		if gap[2] == 0 or gap[3] + 0.81 > h or (side == "front" and kind == "shop"):
			continue
		var top := face.translated_local(Vector3(width * 0.5 + gap[0], gap[3], 0))
		var span: float = gap[1] + 0.87
		var reach := 0.87 if version % 2 else 0.58
		g.use("steel")
		_box(g, top, Vector3(0, 0.457, reach * 0.5), Vector3(span, 0.105, reach + 0.12), finish, 0.288)
		_box(g, top, Vector3(0, 0.43 - 0.148 * reach, reach), Vector3(span, 0.147, 0.082), DUST)
		for s in [-1.0, 1.0]:
			var x: float = s * (gap[1] * 0.5 + 0.29)
			_box(g, top, Vector3(x, -0.47, 0.086), Vector3(0.129, 1.934, 0.169), finish)
			_box(g, top, Vector3(x, -0.061, reach * 0.5), Vector3(0.088, 0.085, reach * 1.39), IRON, -0.728)
	if spans.is_empty():
		return
	var free := spans[0]
	var span := free.y - free.x
	var bay := face.translated_local(Vector3.RIGHT * (free.x + free.y) * 0.5)
	# Leave the shop sign and striped awning above the main door alone.
	if side == "front" and kind == "shop":
		return
	if span < 3.48:
		if version % 2:
			_riser(g, bay, h, finish)
		else:
			_switchboard(g, bay, h, variant)
		return
	var style := version % 3
	if style == 0:
		_cooler(g, bay, minf(span - 0.29, 5.72), h, finish)
	elif style == 1:
		_water_main(g, bay, minf(span - 0.25, 8.73), h, finish)
	else:
		var w := minf(span - 0.45, 4.1)
		_intake(g, bay, w, h, true, true, col)
		if span > w + 1.85:
			_riser(g, face.translated_local(Vector3.RIGHT * (free.x + 0.34)), h, finish)


# Closed cooling fan. The curved blades and worn steel cage are recessed
# in the panel so the grate never protrudes past the cast sill.
static func _cooler(g, bay: Transform3D, width: float, h: float, finish: Color) -> void:
	var at := bay.translated_local(Vector3(0, h - 2.57, 0))
	var radius := minf(1.14, width * 0.31)
	g.use("steel")
	_box(g, at, Vector3(0, 0, 0.104), Vector3(width, 2.97, 0.23), IRON)
	_box(g, at, Vector3(0, 0, 0.226), Vector3(width - 0.19, 2.779, 0.087), finish)
	_box(g, at, Vector3(0, 1.507, 0.298), Vector3(width + 0.2, 0.112, 0.74), OXIDE, 0.19)
	_box(g, at, Vector3(0, -1.426, 0.252), Vector3(width + 0.08, 0.164, 0.573), CEMENT)
	var disc := at.translated_local(Vector3(0, 0, 0.218)).rotated_local(Vector3.RIGHT, PI * 0.5)
	g.cyl(disc, radius + 0.147, radius + 0.126, 0.167, DUST, 16)
	g.cyl(disc.translated_local(Vector3.UP * 0.071), radius, radius, 0.061, SOOT, 16)
	for i in 6:
		var blade := at.rotated_local(Vector3.BACK, i * PI / 3.0)
		_vane(g, blade, radius, CEMENT if i != 2 else CEMENT.lerp(OXIDE, 0.27))
		var anchor := Vector3(0, radius + 0.053, 0.409)
		_box(g, blade, anchor, Vector3(0.147, 0.114, 0.236), OXIDE)
		Plate._bolt(g, blade, anchor + Vector3.BACK * 0.119, 0.045)
	_pipe(g, at, Vector3(0, 0, 0.304), Vector3(0, 0, 0.527), 0.206, OXIDE)
	Plate._bolt(g, at, Vector3(0, 0, 0.528), 0.109)
	for i in 3:
		var bar := at.rotated_local(Vector3.BACK, PI * i / 3.0)
		_box(g, bar, Vector3(0, 0, 0.487), Vector3(0.066, radius * 2.09, 0.065), IRON)
	if width > 4.22:
		for s in [-1.0, 1.0]:
			var x: float = s * (width * 0.25 + 0.621)
			_box(g, at, Vector3(x, 0, 0.303), Vector3(width * 0.5 - 1.427, 2.46, 0.077), SOOT)
			for j in 6:
				_box(g, at, Vector3(x, 0.379 * (j - 2.5), 0.35), Vector3(width * 0.5 - 1.46, 0.224, 0.12),
					OXIDE if j == 4 else CEMENT, 0.308)


# The two edges of the blade twist away from the axle. Close the outside
# and the folds. The inner end disappears into the cast hub.
static func _vane(g, blade: Transform3D, radius: float, color: Color) -> void:
	const LOWER := [Vector2(0.112, -0.065), Vector2(0.437, -0.163), Vector2(0.838, -0.079), Vector2(0.939, 0.109)]
	const UPPER := [Vector2(0.117, 0.087), Vector2(0.371, 0.153), Vector2(0.583, 0.39), Vector2(0.789, 0.49)]
	var lip := blade.basis.z * 0.016
	var low := Vector3.ZERO
	var high := Vector3.ZERO
	for i in LOWER.size():
		var a := blade * Vector3(LOWER[i].x * radius, LOWER[i].y * radius, 0.41 + 0.009 * i)
		var b := blade * Vector3(UPPER[i].x * radius, UPPER[i].y * radius, 0.373 - 0.009 * i)
		if i > 0:
			Plate._sheet(g, low, high, b, a, color)
			Plate._sheet(g, low - lip, a - lip, b - lip, high - lip, IRON)
			Plate._sheet(g, low, a, a - lip, low - lip, IRON)
			Plate._sheet(g, high, high - lip, b - lip, b, DUST)
		low = a
		high = b
	Plate._sheet(g, low, high, high - lip, low - lip, IRON)


static func _water_main(g, bay: Transform3D, width: float, h: float, finish: Color) -> void:
	var x := width * 0.5 - 0.41
	var high := h - 1.69
	g.use("steel")
	_box(g, bay, Vector3(0, high - 0.62, 0.068), Vector3(width, 2.42, 0.158), finish.darkened(0.29))
	for i in 3:
		_box(g, bay, Vector3(x * (i - 1), high - 0.62, 0.15), Vector3(0.32, 2.52, 0.197), IRON)
		_box(g, bay, Vector3(x * (i - 1), high - 1.58, 0.343), Vector3(0.221, 0.11, 0.67), CEMENT)
	for i in 2:
		var y := high - i * 0.95
		var r := 0.251 if i == 0 else 0.176
		var col := Color("ac9e79") if i == 0 else Color("a35a38")
		var start := Vector3(-x, y, 0.402)
		var end := Vector3(x, y, 0.402)
		_pipe(g, bay, start - Vector3.BACK * 0.412, start, r + 0.06, finish)
		_pipe(g, bay, start, end, r, col)
		var outlet := end - (Vector3.UP * y if i == 1 else Vector3.BACK * 0.418)
		_pipe(g, bay, end, outlet, r + 0.056, finish)
		for u in [0.118, 0.5, 0.882]:
			var p := start.lerp(end, u)
			_pipe(g, bay, p - Vector3.RIGHT * 0.079, p + Vector3.RIGHT * 0.079, r + 0.061, IRON)
	_box(g, bay, Vector3(x, 0.341, 0.374), Vector3(0.605, 0.682, 0.571), OXIDE)


# Small unlit service panels and twin rigid feeds on residential
# side walls. These use the same clearances as the alternative vents.
static func _switchboard(g, bay: Transform3D, h: float, variant: int) -> void:
	g.use("steel")
	var color := OLIVE if variant % 2 else IRON
	_box(g, bay, Vector3(0, 2.16, 0.143), Vector3(1.739, 1.962, 0.268), SOOT)
	_box(g, bay, Vector3(0, 3.249, 0.235), Vector3(1.939, 0.136, 0.593), OXIDE, 0.13)
	for s in [-1.0, 1.0]:
		_box(g, bay, Vector3(0.412 * s, 2.163, 0.311), Vector3(0.772, 1.779, 0.11), color)
		_box(g, bay, Vector3(0.116 * s, 2.111, 0.387), Vector3(0.051, 0.239, 0.081), CEMENT)
		_box(g, bay, Vector3(0.416 * s, 2.682, 0.378), Vector3(0.377, 0.196, 0.037), SOOT)
		_box(g, bay, Vector3(0.25 * s, (h + 2.652) * 0.5, 0.127), Vector3(0.092, h - 3.447, 0.12), IRON)
		_box(g, bay, Vector3(0.25 * s, 0.91, 0.225), Vector3(0.098, 0.613, 0.115), OXIDE)
	_box(g, bay, Vector3(0, h - 0.936, 0.11), Vector3(0.882, 0.183, 0.237), CEMENT)


static func _loading_door(g, door: Transform3D, w: float, height: float, shed: bool, inspection: bool) -> void:
	# The floor is at +6 cm inside, 0 outside. Roll a slightly pitched
	# steel sill over that joint. The guides sit outside the clear opening.
	g.use("concrete")
	for i in 3:
		var sw := (w + 0.82) / 3.0
		_box(g, door, Vector3(sw * (i - 1), 0.004, 1.06), Vector3(sw - 0.04, 0.049, 2.38),
			CEMENT.lerp(IRON, 0.19 + 0.14 * (i % 2)))
	g.use("steel")
	_box(g, door, Vector3(0, 0.038, 0.08), Vector3(w + 0.12, 0.039, 0.81), IRON, 0.048)
	_box(g, door, Vector3(0, 0.033, 1.94), Vector3(w + 0.05, 0.012, 0.16), SOOT)
	for s in [-1.0, 1.0]:
		var x: float = (w * 0.5 + 0.227) * s
		_box(g, door, Vector3(x, height * 0.5, 0.106), Vector3(0.37, height, 0.17), SOOT)
		_box(g, door, Vector3(x, height * 0.5, 0.203), Vector3(0.115, height, 0.067), OXIDE)
		_box(g, door, Vector3(x, 0.49, 0.177), Vector3(0.42, 0.98, 0.309), IRON)
		_box(g, door, Vector3(x, 0.81, 0.337), Vector3(0.36, 0.12, 0.028), OXIDE if inspection else DUST)
		if shed:
			for i in 4:
				_box(g, door, Vector3(x, 1.47 + 0.87 * i, 0.236), Vector3(0.31, 0.15, 0.06), DUST)
	if shed:
		_box(g, door, Vector3(0, height + 0.43, 0.414), Vector3(w + 1.31, 0.12, 1.147), IRON, 0.15)
		_box(g, door, Vector3(0, height + 0.298, 0.961), Vector3(w + 1.31, 0.17, 0.097), OXIDE)


# Closed receiving hatch, raised sill and buffers. The crossbar and high
# concrete kick plate distinguish it from the actual enterable doors.
static func _shutter(g, bay: Transform3D, w: float, h: float, col: Color, variant: int) -> void:
	var top := h - 1.42
	var sill := 0.76
	var tall := top - sill
	var center := (sill + top) * 0.5
	var skin := col.lerp(IRON if variant % 2 else OLIVE, 0.63)
	g.use("steel")
	_box(g, bay, Vector3(0, center, 0.088), Vector3(w, tall + 0.23, 0.084), SOOT)
	_box(g, bay, Vector3(0, center, 0.14), Vector3(w - 0.44, tall, 0.086), skin)
	# Rough, oxidised shutter edges avoid broad specular stripes in sun.
	g.use("rust")
	for i in range(1, 8):
		_box(g, bay, Vector3(0, sill + i * tall / 8, 0.191), Vector3(w - 0.40, 0.075, 0.09),
			skin.darkened(0.3 if i % 3 else 0.17), -0.42)
	for s in [-1.0, 1.0]:
		_box(g, bay, Vector3(s * (w * 0.5 - 0.1), top * 0.5, 0.18), Vector3(0.213, top, 0.36), IRON)
		_box(g, bay, Vector3(s * (w * 0.5 - 0.315), 0.81, 0.39), Vector3(0.46, 0.73, 0.24), SOOT)
		_box(g, bay, Vector3(s * (w * 0.5 - 0.313), 1.08, 0.52), Vector3(0.42, 0.092, 0.04), DUST)
	_box(g, bay, Vector3(0, top + 0.217, 0.455), Vector3(w + 0.24, 0.146, 1.06), OXIDE, 0.204)
	_box(g, bay, Vector3(0, top + 0.095, 0.958), Vector3(w + 0.24, 0.16, 0.103), IRON)
	_box(g, bay, Vector3(0, 1.42, 0.282), Vector3(w - 0.05, 0.142, 0.131), IRON)
	_box(g, bay, Vector3(-0.19, 1.391, 0.37), Vector3(0.28, 0.27, 0.099), OXIDE)
	g.use("concrete")
	_box(g, bay, Vector3(0, 0.365, 0.197), Vector3(w - 0.3, 0.73, 0.36), CEMENT.darkened(0.24))


static func _intake(g, bay: Transform3D, w: float, h: float, pike: bool, large: bool, col: Color) -> void:
	var tall := 2.34 if large else 1.05
	var y := h - tall * 0.5 - 1.37
	var frame := OLIVE if pike else IRON
	var fins := frame.lerp(col, 0.38)
	g.use("steel")
	_box(g, bay, Vector3(0, y, 0.11), Vector3(w, tall, 0.1), SOOT)
	var n := 7 if large else 4
	g.use("rust")
	for i in n:
		_box(g, bay, Vector3(0, y - tall * 0.5 + tall * (i + 0.48) / n, 0.292),
			Vector3(w - 0.198, 0.065, 0.37), fins.darkened(0.045 * (i % 3)), 0.51)
	for s in [-1.0, 1.0]:
		_box(g, bay, Vector3(s * (w * 0.5 - 0.05), y, 0.22), Vector3(0.145, tall + 0.19, 0.43), frame)
		_box(g, bay, Vector3(0, y + s * (tall * 0.5 + 0.058), 0.26), Vector3(w + 0.2, 0.12, 0.61), frame)
	if large:
		_box(g, bay, Vector3(0, y, 0.437), Vector3(0.09, tall, 0.11), frame)
		_box(g, bay, Vector3(0, y + tall * 0.5 + 0.146, 0.353), Vector3(w + 0.39, 0.097, 0.86), OXIDE, 0.16)


static func _riser(g, anchor: Transform3D, h: float, col: Color) -> void:
	g.use("steel")
	_pipe(g, anchor, Vector3(0, 0, 0.37), Vector3(0, h - 0.91, 0.37), 0.174, col)
	_pipe(g, anchor, Vector3(0, h - 0.96, 0.39), Vector3(0, h - 0.96, 0), 0.185, col)
	for y in [0.38, 1.72, h - 1.42]:
		_box(g, anchor, Vector3(0, y, 0.17), Vector3(0.49, 0.25, 0.31), SOOT)
		_pipe(g, anchor, Vector3(0, y - 0.069, 0.37), Vector3(0, y + 0.069, 0.37), 0.214, OXIDE)


# Storey-local sections disappear with the matching floor when the player
# is inside. The stack runs up a pier between the front windows, away
# from the roof sign and the side catwalk.
static func tower(g, name: String, w: float, d: float, level: int, levels: int, h: float, walls: Dictionary, mill := false) -> void:
	var front := Transform3D(Basis(), Vector3(0, 0, d * 0.5 + 0.2))
	g.use("steel")
	if name == "CANTEEN":
		var spacing := w / floorf(w / 5.0)
		var riser := front.translated_local(Vector3.RIGHT * (-w * 0.5 + spacing * 2.0))
		var bottom := 4.97 if level == 0 else 0.0
		var top := h if level < levels else 3.8
		_box(g, riser, Vector3(0, (bottom + top) * 0.5, 0.72), Vector3(0.95, top - bottom, 0.88), CEMENT)
		if level == 0:
			var span := spacing * 2.0 - 1.52
			_box(g, riser, Vector3(-span * 0.5, 5.01, 0.72), Vector3(span + 0.94, 0.87, 0.89), CEMENT)
			_box(g, riser, Vector3(-span, 4.98, 0.23), Vector3(1.27, 1.22, 0.44), SOOT)
			for i in 4:
				_box(g, riser, Vector3(-span * (i + 0.5) / 4.0, 5.01, 0.72), Vector3(0.14, 0.96, 0.99), OXIDE)
		for i in 3:
			var y := (i + 0.5) * top / 3.0
			if y > bottom:
				_box(g, riser, Vector3(0, y, 0.24), Vector3(1.38, 0.24, 0.48), SOOT)
				_box(g, riser, Vector3(0, y, 0.72), Vector3(1.08, 0.15, 1.05), IRON)
		if level == levels:
			_box(g, riser, Vector3(0, 3.99, 0.72), Vector3(1.08, 0.42, 1.06), SOOT)
			_box(g, riser, Vector3(0, 4.27, 0.72), Vector3(1.51, 0.21, 1.36), OXIDE, 0.08)
	elif (name == "HAB BLOCK 7" or mill) and level > 0 and level < levels:
		for key in ["front", "back", "left", "right"]:
			var edge: Dictionary = walls[key]
			var a: Vector2 = edge.a
			var b: Vector2 = edge.b
			var center := (a + b) * 0.5
			var basis := Basis(Vector3.UP, -(b - a).angle())
			var face := Transform3D(basis, Vector3(center.x, 0, center.y) + basis.z * 0.2)
			for i in edge.gaps.size():
				var gap: Array = edge.gaps[i]
				var top := face.translated_local(Vector3(gap[0], gap[3] + 0.32, 0))
				var color := OLIVE if (i + level) % 3 else OXIDE
				if mill:
					# Repairs vary between windows but leave the sightlines
					# and shoot-through area of every opening intact.
					var x: float = (gap[1] * 0.5 + 0.285) * (-1 if i % 2 else 1)
					if (i + level) % 3 == 0:
						_box(g, top, Vector3(x, -1.779, 0.137), Vector3(0.412, 3.431, 0.235), color)
						_box(g, top, Vector3(0, -3.442, 0.214), Vector3(gap[1] + 1.071, 0.221, 0.481), IRON)
						continue
					if (i + level) % 3 == 1:
						_box(g, top, Vector3(0, -0.067, 0.166), Vector3(gap[1] + 0.807, 0.33, 0.359), color)
						continue
				_box(g, top, Vector3(0, 0, 0.58), Vector3(gap[1] + 0.83, 0.116, 1.32), color, 0.234)
				_box(g, top, Vector3(0, -0.21, 1.19), Vector3(gap[1] + 0.83, 0.16, 0.1), IRON)
				for s in [-1.0, 1.0]:
					_box(g, top, Vector3(s * (gap[1] * 0.5 + 0.27), -0.54, 0.46),
						Vector3(0.086, 0.12, 1.21), IRON, -0.645)


# The large solid hall has a single shutter on +Z. Use the actual
# generated width/depth, keeping this first bay free on every seed.
static func hall(g, center: Vector3, hw: float, hd: float, vault := false) -> void:
	var opening := 4.428 if vault else 4.29
	for side in 4:
		var basis := Basis(Vector3.UP, side * PI * 0.5)
		var face := Transform3D(basis, center + basis.z * (hd if side % 2 == 0 else hw))
		var half := hw if side % 2 == 0 else hd
		var variant := side + (1 if vault else 0)
		if side == 0:
			for s in [-1.0, 1.0]:
				var bay := face.translated_local(Vector3.RIGHT * s * (half + opening) * 0.5)
				_hall_run(g, bay, half - opening, 2, variant)
			g.use("steel")
			_box(g, face, Vector3(0, 6.25, 0.253), Vector3(8.92, 0.414, 0.526), OXIDE)
			if vault:
				# Keep the full 8 m by 6 m shutter accessible to the eye.
				for s in [-1.0, 1.0]:
					_box(g, face, Vector3(s * 4.146, 2.988, 0.293), Vector3(0.139, 5.976, 0.185), IRON)
					for y in [1.12, 1.52, 1.92]:
						_box(g, face, Vector3(s * 4.146, y, 0.389), Vector3(0.146, 0.154, 0.034), DUST)
				_box(g, face, Vector3(0, 9.293, 0.043), Vector3(8.412, 3.61, 0.139), SOOT)
				for i in 7:
					var patch := OLIVE if i == 2 else Color("474d48").darkened(0.083 * (i % 3))
					_box(g, face, Vector3((i - 3) * 1.179, 9.296, 0.155), Vector3(1.059, 3.211, 0.097), patch)
				_box(g, face, Vector3(0, 9.826, 0.239), Vector3(8.456, 0.153, 0.089), IRON)
			else:
				_box(g, face, Vector3(0, 2.478, 0.182), Vector3(8.17, 0.31, 0.143), SOOT)
				_box(g, face, Vector3(0, 4.372, 0.182), Vector3(8.17, 0.22, 0.143), IRON)
		else:
			_hall_run(g, face, half * 2.0, roundi(half / 2.806), variant)


static func _hall_run(g, face: Transform3D, length: float, bays: int, side: int) -> void:
	var w := length / bays
	var left := -length * 0.5
	g.use("steel")
	_box(g, face, Vector3(0, 11.465, 0.142), Vector3(length, 0.44, 0.316), IRON)
	_box(g, face, Vector3(0, 6.643, 0.151), Vector3(length, 0.26, 0.311), SOOT)
	# Two sizes of steam main share a wall rack. The ends return into the
	# hall rather than extending into the adjacent yard or pump house.
	for i in 2:
		var y := 4.306 + i * 0.69
		var r := 0.219 - i * 0.064
		var pipe_col := OXIDE if i == 0 else CEMENT.darkened(0.167)
		_pipe(g, face, Vector3(left + 0.71, y, 0.559), Vector3(-left - 0.71, y, 0.559), r, pipe_col)
		for s in [-1.0, 1.0]:
			var x: float = (left + 0.713) * s
			_pipe(g, face, Vector3(x, y, 0), Vector3(x, y, 0.66), r + 0.041, IRON)
			_pipe(g, face, Vector3(x, y, 0.054), Vector3(x, y, 0.154), r + 0.173, OXIDE)
	for i in bays + 1:
		var x := left + i * w
		g.use("steel")
		_box(g, face, Vector3(x, 5.922, 0.126), Vector3(0.383, 11.838, 0.28), IRON)
		_box(g, face, Vector3(x, 5.86, 0.285), Vector3(0.217, 11.72, 0.119), OXIDE)
		g.use("concrete")
		_box(g, face, Vector3(x, 0.989, 0.186), Vector3(0.692, 1.98, 0.41), CEMENT.darkened(0.137))
		if i == bays:
			continue
		var bay := face.translated_local(Vector3.RIGHT * (x + w * 0.5))
		var flavor := (i + side) % 3
		var patch := CEMENT.darkened(0.052 + flavor * 0.112)
		_box(g, bay, Vector3(0, 0.606, 0.11), Vector3(w - 0.58, 1.21, 0.237), patch)
		_box(g, bay, Vector3(0, 0.121, 0.256), Vector3(w - 0.674, 0.239, 0.104), IRON)
		_box(g, bay, Vector3(0, 1.249, 0.143), Vector3(w - 0.571, 0.141, 0.291), CEMENT)
		g.use("steel")
		_box(g, bay, Vector3(0, 3.977, 0.445), Vector3(0.237, 0.164, 0.972), IRON)
		_box(g, bay, Vector3(0, 3.656, 0.411), Vector3(0.157, 0.161, 0.995), OXIDE, -0.622)
		_box(g, bay, Vector3(0, 5.29, 0.419), Vector3(0.189, 0.141, 0.921), IRON)
		_box(g, bay, Vector3(0, 4.627, 0.831), Vector3(0.155, 1.433, 0.086), IRON)
		_pipe(g, bay, Vector3(0.757, 4.306, 0.559), Vector3(0.961, 4.306, 0.559), 0.29, CEMENT)
		if flavor == 0:
			# Set the sill into the wall so it stays within the marked
			# half-metre solid apron, even on a minimum-width hall.
			_intake(g, bay.translated_local(Vector3(0, 0.064, -0.079)), w - 0.889, 4.416, false, false, IRON)
		else:
			g.use("corrugated")
			_box(g, bay, Vector3(0, 2.434, 0.073), Vector3(w - 0.694, 2.048, 0.151),
				OLIVE if flavor == 2 else OXIDE)
			g.use("steel")
			for y in [1.54, 3.294]:
				_box(g, bay, Vector3(0, y, 0.146), Vector3(w - 0.545, 0.09, 0.101), IRON)
		# Clerestory of soot-blackened panes, broken up by sheet repairs.
		g.use("steel")
		_box(g, bay, Vector3(0, 8.854, 0.073), Vector3(w - 0.631, 3.065, 0.165), SOOT)
		_box(g, bay, Vector3(0, 7.284, 0.17), Vector3(w - 0.526, 0.173, 0.389), patch)
		var pane := (w - 0.915) / 4.0
		for j in 4:
			var sealed := j == 2 and flavor == 1
			g.use("corrugated" if sealed else "steel")
			_box(g, bay, Vector3((j - 1.5) * pane, 8.858, 0.17), Vector3(pane - 0.083, 2.748, 0.067),
				OXIDE if sealed else Color("474d48").darkened(0.135 * ((j + flavor) % 3)))
		g.use("steel")
		_box(g, bay, Vector3(0, 9.359, 0.231), Vector3(w - 0.665, 0.119, 0.098), IRON)


# The original base of the smokestack is a solid 7 m square. Tie the
# brick shaft into it, add bolted corners and cleanout covers on its plinth.
static func stack(g, p: Vector3, vault := false) -> void:
	g.use("steel")
	g.cyl(Transform3D(Basis.IDENTITY, p + Vector3.UP * 5.105), 3.026, 2.94, 0.242, IRON, 16)
	g.cyl(Transform3D(Basis.IDENTITY, p + Vector3.UP * 5.311), 2.84, 2.73, 0.211, OXIDE, 16)
	for i in 4:
		var basis := Basis(Vector3.UP, i * PI * 0.5)
		var face := Transform3D(basis, p + basis.z * 3.5)
		g.use("concrete")
		_box(g, face, Vector3(0, 0.276, 0.089), Vector3(7.297, 0.556, 0.209), IRON)
		_box(g, face, Vector3(0, 4.737, 0.128), Vector3(7.311, 0.391, 0.297), CEMENT.darkened(0.153))
		g.use("steel")
		for s in [-1.0, 1.0]:
			_box(g, face, Vector3(s * 3.058, 2.548, 0.075), Vector3(0.28, 4.196, 0.187), IRON)
			for y in [0.913, 2.53, 4.167]:
				_box(g, face, Vector3(s * 3.058, y, 0.173), Vector3(0.396, 0.222, 0.114), OXIDE)
		_box(g, face, Vector3(0, 1.903, 0.051), Vector3(2.7, 1.91, 0.179), SOOT)
		var hatch := OXIDE.lerp(DUST, 0.36) if vault else OXIDE
		_box(g, face, Vector3(0, 1.903, 0.127), Vector3(2.394, 1.663, 0.153), hatch)
		_box(g, face, Vector3(0, 1.903, 0.225), Vector3(2.659, 0.238, 0.152), IRON)
		for s in [-1.0, 1.0]:
			_box(g, face, Vector3(s * 0.916, 1.903, 0.273), Vector3(0.198, 0.476, 0.16), CEMENT.darkened(0.12))


# Parked utility trucks. Same footprint as the old collider, with a real
# empty bed, raked windscreen, open arches and separate steel tailgate.
# Wrecks retain their own missing-wheel and body-tilt generation.
static func pickup(g, frame: Transform3D, original: Color) -> void:
	var coat := original.lerp(Color("805539"), 0.33).darkened(0.055)
	var faded := coat.lerp(CEMENT, 0.24)
	var black := Color("191a18")
	g.use("steel")
	_box(g, frame, Vector3(0, 0.532, 0), Vector3(4.29, 0.56, 1.43), SOOT)
	g.use("paint")
	_box(g, frame, Vector3(0, 0.81, 0), Vector3(4.35, 0.18, 1.89), coat.darkened(0.19))
	_box(g, frame, Vector3(0.85, 0.981, 0), Vector3(2.63, 0.35, 1.93), coat)
	_box(g, frame, Vector3(1.46, 1.143, 0), Vector3(1.33, 0.12, 1.92), faded)
	_box(g, frame, Vector3(0.066, 1.863, 0), Vector3(1.286, 0.115, 1.865), faded)
	_box(g, frame, Vector3(-0.542, 1.39, 0), Vector3(0.09, 0.862, 1.798), coat)
	_box(g, frame, Vector3(-2.127, 0.93, 0), Vector3(0.143, 0.59, 1.787), coat.darkened(0.12))
	g.use("glass")
	_box(g, frame, Vector3(-0.59, 1.513, 0), Vector3(0.044, 0.458, 1.501), SOOT)
	# Tilt in the horizontal travel direction, around local Z.
	var slant := frame * Transform3D(Basis(Vector3.BACK, 0.443), Vector3(0.782, 1.491, 0))
	_box(g, slant, Vector3.ZERO, Vector3(0.05, 0.729, 1.75), Color("34383a"))
	for s in [-1.0, 1.0]:
		g.use("glass")
		_box(g, frame, Vector3(0.047, 1.484, s * 0.88), Vector3(1.126, 0.665, 0.038), Color("292d2d"))
		var a := frame * Vector3(0.593, 1.182, s * 0.881)
		var b := frame * Vector3(0.939, 1.182, s * 0.881)
		var c := frame * Vector3(0.593, 1.815, s * 0.881)
		if s > 0:
			g._tri(a, c, b, frame.basis.z, Color("292d2d"))
		else:
			g._tri(a, b, c, -frame.basis.z, Color("292d2d"))
		g.use("paint")
		_box(g, slant, Vector3(0, 0, s * 0.874), Vector3(0.118, 0.744, 0.09), coat)
		_box(g, frame, Vector3(-1.331, 1.057, s * 0.915), Vector3(1.68, 0.328, 0.117), coat)
		_box(g, frame, Vector3(0, 0.606, s * 0.835), Vector3(1.69, 0.472, 0.264), coat)
		_box(g, frame, Vector3(0.148, 0.76, s * 0.972), Vector3(1.274, 0.735, 0.042), faded)
		_box(g, frame, Vector3(2.011 * s, 0.575, 0), Vector3(0.311, 0.27, 1.888), coat)
		g.use("steel")
		_box(g, frame, Vector3(-1.337, 1.243, s * 0.912), Vector3(1.702, 0.062, 0.132), IRON)
		_box(g, frame, Vector3(0, 0.326, s * 0.97), Vector3(1.566, 0.109, 0.263), OXIDE)
		_box(g, frame, Vector3(-0.293, 1.022, s * 1.004), Vector3(0.214, 0.052, 0.045), IRON)
		_box(g, frame, Vector3(0.693, 1.267, s * 1.011), Vector3(0.139, 0.146, 0.296), IRON)
		_box(g, frame, Vector3(2.223 * s, 0.445, 0), Vector3(0.146, 0.203, 2.015), IRON)
		_box(g, frame, Vector3(-2.213, 0.942, s * 0.743), Vector3(0.054, 0.521, 0.043), black)
		_box(g, frame, Vector3(-2.223, 1.036, s * 0.866), Vector3(0.083, 0.297, 0.14), Color("813122"))
		_box(g, frame, Vector3(2.179, 0.922, s * 0.759), Vector3(0.068, 0.209, 0.326), DUST)
		for x in [-1.35, 1.35]:
			var axle := frame * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(x, 0.39, s * 0.906))
			g.use("rubber").cyl(axle, 0.39, 0.39, 0.312, black, 12)
			g.use("steel").cyl(axle.translated_local(Vector3(0, s * 0.164, 0)), 0.238, 0.239, 0.047, CEMENT, 10)
			g.cyl(axle.translated_local(Vector3(0, s * 0.21, 0)), 0.137, 0.119, 0.072, OXIDE, 8)
			for i in 6:
				var angle := PI * (i + 0.5) / 6.0
				var p := Vector3(x + cos(angle) * 0.492, 0.397 + sin(angle) * 0.492, s * 0.911)
				g.box(frame * Transform3D(Basis(Vector3.BACK, angle), p), Vector3(0.124, 0.282, 0.34), IRON, true)
	g.use("steel")
	_box(g, frame, Vector3(-2.206, 0.679, 0), Vector3(0.052, 0.051, 1.55), black)
	_box(g, frame, Vector3(-2.234, 1.11, 0), Vector3(0.076, 0.112, 0.37), IRON)
	_box(g, frame, Vector3(2.193, 0.86, 0), Vector3(0.082, 0.473, 1.173), SOOT)
	for i in 3:
		_box(g, frame, Vector3(2.24, 0.712 + i * 0.142, 0), Vector3(0.034, 0.046, 1.191), IRON)


## Small districts share a low roof profile. Pick up the cabinet pipes on
## the parapet with a different exhaust for the wet and dry workshops.
## Keep the sign on the front, the hatch in the middle and the rear
## corner behind this fitting clear. Nothing overhangs a doorway.
static func roof_return(g, district: String, kind: String, w: float, d: float, h: float, variant: int) -> void:
	var water := district == "Pike Street"
	if not water and district != "Rust Town":
		return
	if minf(w, d) < 7.9:
		return
	_coping(g, w, d, h, variant)
	if variant % 5 == 4 or w < 9.2 or (not water and kind == "shop"):
		return
	var side := -1.0 if variant % 2 else 1.0
	var frame := Transform3D(Basis(Vector3.UP, side * PI / 2),
		Vector3(side * (w * 0.5 + 0.096), h + 0.8, -d * 0.5 + 2.075))
	# The box foot seats 3 cm into the existing 30 cm wide edge.
	g.use("steel")
	var panel := OLIVE if water else OXIDE
	_box(g, frame, Vector3(0, 0.052, 0), Vector3(3.18, 0.164, 0.433), IRON)
	if kind == "house":
		_header(g, frame, water, variant)
		return
	var height := 1.78 + 0.249 * ((variant >> 1) % 3)
	if kind != "shed":
		height *= 0.75
	if water:
		height += 0.619 * (variant % 4)
	var tint := OXIDE if variant % 3 == 0 else IRON
	var offset := -0.84 if variant % 3 else 0.84
	# One main pipe, a capped return and a horizontal connection. Collars
	# bridge the cuts. The vent caps have a shadow below the rain shield.
	for i in 2:
		var x := offset if i == 0 else -offset
		var y := height if i == 0 else height * 0.58
		var r := 0.303 if i == 0 else 0.209
		_pipe(g, frame, Vector3(x, 0.084, 0), Vector3(x, y, 0), r, tint if i == 0 else panel)
		for level in [0.212, y - 0.162]:
			_pipe(g, frame, Vector3(x, level, 0), Vector3(x, level + 0.088, 0), r + 0.072, IRON)
		if water:
			_pipe(g, frame, Vector3(x, y - 0.021, 0), Vector3(x, y + 0.223, 0), r * 0.86, SOOT)
			g.cyl(frame.translated_local(Vector3(x, y + 0.268, 0)), r + 0.151, r * 0.59, 0.186, panel, 8)
			_pipe(g, frame, Vector3(x, y - 0.28, 0), Vector3(x, y - 0.17, 0), r + 0.012, DUST.darkened(0.19))
		else:
			_box(g, frame, Vector3(x, y + 0.082, 0), Vector3(0.8, 0.441, 0.71), panel)
			for z in [-0.36, 0.36]:
				for j in 3:
					_box(g, frame, Vector3(x, y - 0.04 + j * 0.119, z), Vector3(0.658, 0.069, 0.064), SOOT, -z)
	var joint := height * 0.37
	_pipe(g, frame, Vector3(-0.84, joint, 0), Vector3(0.84, joint, 0), 0.118, panel)
	_pipe(g, frame, Vector3(0.081, joint, 0), Vector3(0.245, joint, 0), 0.16, IRON)


# The shorter residential buildings get a gravity header on saddles or a
# slatted cooler. The chimney remains on the roof.
static func _header(g, frame: Transform3D, wet: bool, variant: int) -> void:
	var color: Color = [OLIVE, OXIDE, CEMENT, IRON][variant % 4]
	# Taller header tanks have strap braces down to the rim. Both
	# saddles still meet the bottom of the tank on the short houses.
	var lift := 0.623 * (variant % 4) if wet else 0.0
	for x in [-0.797, 0.797]:
		_box(g, frame, Vector3(x, 0.282 + lift * 0.5, 0), Vector3(0.174, 0.392 + lift, 0.39), SOOT)
		_box(g, frame, Vector3(x, 0.431 + lift, 0), Vector3(0.294, 0.194, 0.837), IRON)
		if lift > 0.0:
			var strap := frame.rotated_local(Vector3.BACK, atan2(2.0 * x, lift))
			var span := Vector2(2.0 * x, lift).length()
			for z in [-0.179, 0.179]:
				var center := Vector3(0, 0.214 + lift * 0.5, z + signf(x) * 0.034)
				g.box(Transform3D(strap.basis, frame * center), Vector3(0.102, span, 0.058), OXIDE, true)
	if wet:
		var high := 0.893 + lift + (0.127 if variant % 2 else 0.0)
		var at := Vector3(0, high, 0)
		_pipe(g, frame, at - Vector3.RIGHT * 1.206, at + Vector3.RIGHT * 1.206, 0.522, color)
		for x in [-1.202, -0.793, 0.793, 1.202]:
			_pipe(g, frame, at + Vector3.RIGHT * (x - 0.052), at + Vector3.RIGHT * (x + 0.052), 0.564, IRON)
		_pipe(g, frame, at + Vector3.UP * 0.462, at + Vector3.UP * 0.598, 0.239, OXIDE)
		_pipe(g, frame, at + Vector3.RIGHT * 1.221, at + Vector3.RIGHT * 1.414, 0.112, OXIDE)
		_pipe(g, frame, Vector3(1.357, 0.09, 0), at + Vector3.RIGHT * 1.357, 0.093, IRON)
		if lift > 0.0:
			_pipe(g, frame, at - Vector3.RIGHT * 1.21, at - Vector3.RIGHT * 1.298, 0.328, CEMENT)
			_pipe(g, frame, Vector3(1.357, 0.26, 0), Vector3(1.357, 0.39, 0), 0.137, OXIDE)
	else:
		_box(g, frame, Vector3(0, 1.003, 0), Vector3(2.57, 1.082, 0.708), color)
		_box(g, frame, Vector3(0, 1.556, 0), Vector3(2.812, 0.134, 1.013), IRON, 0.084)
		for z in [-1.0, 1.0]:
			_box(g, frame, Vector3(0, 1.002, z * 0.361), Vector3(2.27, 0.878, 0.033), SOOT)
			for i in 4:
				_box(g, frame, Vector3(0, 0.731 + i * 0.196, z * 0.414), Vector3(2.173, 0.081, 0.273),
					color.lerp(CEMENT, 0.216), z * 0.34)
			_box(g, frame, Vector3(0.318, 1.023, z * 0.494), Vector3(0.123, 1.0, 0.144), OXIDE)


# Return the roof flashing over the exposed strips of masonry. Plates
# are high on the parapet, never on a doorway, air unit or sign.
static func _coping(g, w: float, d: float, h: float, variant: int) -> void:
	g.use("steel")
	for side in [-1.0, 1.0]:
		var face := Transform3D(Basis(Vector3.UP, side * PI / 2), Vector3(side * (w * 0.5 + 0.25), h, 0))
		var n := maxi(2, roundi(d / 3.7))
		var width := d / n
		_box(g, face, Vector3(0, 0.412, 0.039), Vector3(d + 0.38, 0.154, 0.198), SOOT)
		for i in n:
			var tint := OXIDE.lerp(IRON, 0.194 * ((variant + i * 3) % 6))
			var x := -d * 0.5 + width * (i + 0.5)
			_box(g, face, Vector3(x, 0.671, 0.038), Vector3(width - 0.051, 0.289, 0.127), tint)
			_box(g, face, Vector3(x + width * 0.323, 0.596, 0.116), Vector3(0.136, 0.441, 0.104), IRON)
	_box(g, Transform3D.IDENTITY, Vector3(0, h + 0.414, -d * 0.5 - 0.289), Vector3(w + 0.415, 0.164, 0.17), IRON)
