extends RefCounted
## Rustfield only. Gate trim is split by motion. All below-ground fittings
## go into the existing world batches and use the generated room frame.
const Plate := preload("res://scripts/deploy/rustfield_structures.gd")
const TAR := Color("282825")
const IRON := Color("56574e")
const STEEL := Color("817966")
const OXIDE := Color("83482e")
const DUST := Color("ac9972")
const OCHRE := Color("c29242")
const CONCRETE := Color("766c5b")
const BLUE := Color("46595a")


static func _part(m, f: Transform3D, p: Vector3, size: Vector3, c: Color) -> void:
	m.box(f.translated_local(p), size, c, true)


# A local cylinder with the given axis. Bands use the same alignment as the pipe.
static func _tube(m, f: Transform3D, p: Vector3, axis: Vector3, r: float, length: float, c: Color) -> void:
	m.cyl(f.translated_local(p).rotated_local(Vector3.FORWARD if axis == Vector3.RIGHT else Vector3.RIGHT,
		0.0 if axis == Vector3.UP else PI * 0.5), r, r, length, c, 8)


static func _mount(parent: Node3D, batch, name: String, moving: bool) -> void:
	var item := MeshInstance3D.new()
	item.name = name
	item.mesh = batch.to_mesh(func(f: String) -> Material: return SurfaceMats.family(f, moving))
	item.set_meta("no_auto_surface", true)
	item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	item.visibility_range_end = 104.0
	parent.add_child(item)


# Origin is the shutter plane, one metre south of the generated wall.
static func gate(root: Node3D, panel: Node3D, width: float, gate_x: float) -> void:
	var m := WorldGen._Geo.new().use("steel")
	var half := width * 0.5
	var f := Transform3D.IDENTITY
	var centre := is_zero_approx(gate_x)
	for s in [-1.0, 1.0]:
		var leg := f.translated_local(Vector3(s * (half + 0.9), 0, 0))
		# Guides sit on the original piers, outside the full width of the opening.
		_part(m.use("concrete"), leg, Vector3(0.09 * s, 0.31, 0.31), Vector3(1.92, 0.76, 0.92), CONCRETE)
		_part(m.use("steel"), leg, Vector3(0.09 * s, 0.73, 0.32), Vector3(1.91, 0.12, 0.84), OXIDE)
		_part(m, leg, Vector3(-0.58 * s, 4.96, 0.29), Vector3(0.52, 8.46, 0.26), TAR)
		_part(m, leg, Vector3(-0.68 * s, 4.96, 0.44), Vector3(0.12, 8.46, 0.11), STEEL)
		_part(m, leg, Vector3(0.73 * s, 5.05, 0.28), Vector3(0.22, 8.74, 0.24), OXIDE)
		for y in [1.18, 3.45, 5.5, 7.38, 9.26]:
			_part(m, leg, Vector3(0, y, 0.4), Vector3(1.74, 0.2, 0.24), IRON)
			for j in [-0.68, 0.68]:
				Plate._bolt(m, leg, Vector3(j, y, 0.522), 0.067)
		# Signal shroud and mechanical roller drive. Leave both lights exposed.
		_part(m, leg, Vector3(0, 6.38, 0.37), Vector3(0.72, 0.11, 0.44), STEEL)
		_part(m, leg, Vector3(0, 8.26, 0.38), Vector3(1.02, 1.02, 0.43), IRON)
		_tube(m, leg, Vector3(0, 8.26, 0.63), Vector3.BACK, 0.38, 0.14, OXIDE)
		_tube(m, leg, Vector3(0, 8.26, 0.73), Vector3.BACK, 0.21, 0.12, TAR)
		_part(m, leg, Vector3(-s * 1.95, 7.7, 0.57), Vector3(3.3, 0.18, 0.206), IRON)
		# Plated seams and a low weather line on the previously unbroken wall.
		_part(m, leg, Vector3(5.72 * s, 0.41, -0.35), Vector3(9.64, 0.84, 0.16), IRON)
		for k in 3:
			_part(m, leg, Vector3(s * (1.22 + k * 4.53), 3.41, -0.34), Vector3(0.23, 6.8, 0.24), OXIDE)
	# Inset threshold below the moving seal. The hazard paint peaks at 9 cm.
	_part(m, f, Vector3(0, 0.042, 0.28), Vector3(width, 0.104, 0.82), TAR)
	for z in [-0.07, 0.21, 0.64]:
		_part(m, f, Vector3(0, 0.091, z), Vector3(width, 0.025, 0.083), STEEL)
	if gate_x > 0:
		_switchgear(m, f.translated_local(Vector3(half + 3.25, 0, -0.4)))
	_approach(m, root, centre)
	_mount(root, m, "GateWorks", false)
	# Only the rolling hardware travels. Both original labels remain in front
	# of the centre plate (+/- 0.45 m) and the beacon stays on the fixed beam.
	m = WorldGen._Geo.new().use("steel")
	for i in 7:
		var slat := f.translated_local(Vector3(0, i + 0.5, 0))
		_part(m, slat, Vector3(0, -0.408, 0.18), Vector3(width, 0.095, 0.096), IRON)
		for k in 7:
			var x := (k - 3.0) * width / 7.0
			Plate._paint(m, slat, Vector3(x, -0.29, 0.184), 0.51 + 0.22 * ((i + k * 3) % 5),
				0.051 + 0.023 * ((i * 5 + k) % 4), OXIDE if i % 2 == 0 else IRON)
	var face := width * 0.74
	_part(m, f, Vector3(0, 4, 0.238), Vector3(face, 2.09, 0.096), TAR)
	for s in [-1.0, 1.0]:
		_part(m, f, Vector3(0, 4 + s, 0.3), Vector3(face, 0.088, 0.065), OXIDE)
		var hinge := f.translated_local(Vector3(s * (half - 0.77), 0, 0))
		_part(m, hinge, Vector3(0, 3.5, 0.233), Vector3(0.35, 6.87, 0.12), IRON)
		for y in [1.0, 3.0, 5.0, 6.0]:
			_part(m, hinge, Vector3(0.11 * s, y, 0.307), Vector3(1.06, 0.28, 0.08), OXIDE)
			_tube(m, hinge, Vector3(0, y, 0.352), Vector3.RIGHT, 0.087, 0.42, STEEL)
			Plate._bolt(m, hinge, Vector3(-s * 0.32, y, 0.348), 0.061)
	_mount(panel, m, "Rollers", true)


static func _switchgear(m, f: Transform3D) -> void:
	# East gate has a pair of feeds from the flyover side, turning down
	# into the wall cable chase. All low hardware hugs the solid wall.
	for i in 2:
		var y := 3.27 - i * 0.38
		var x := 8.11 - i * 0.39
		_tube(m, f, Vector3(x * 0.5, y, 0.31), Vector3.RIGHT, 0.13, x, STEEL if i == 0 else OXIDE)
		_tube(m, f, Vector3(x, y * 0.5, 0.31), Vector3.UP, 0.13, y, STEEL if i == 0 else OXIDE)
		_part(m, f, Vector3(x, y, 0.31), Vector3.ONE * 0.36, IRON)
	for i in 3:
		_part(m, f, Vector3(1.6 + 2.68 * i, 3.07, 0.23), Vector3(0.14, 0.91, 0.52), IRON)
	_part(m, f, Vector3(0, 2.67, 0.26), Vector3(2.16, 2.85, 0.58), TAR)
	_part(m, f, Vector3(0, 2.67, 0.56), Vector3(1.94, 2.65, 0.1), BLUE)
	_part(m, f, Vector3(0, 4.15, 0.32), Vector3(2.38, 0.14, 0.84), OXIDE)
	for y in [1.81, 3.54]:
		_tube(m, f, Vector3(0.98, y, 0.65), Vector3.UP, 0.088, 0.43, STEEL)
	for i in 5:
		_part(m, f, Vector3(0, 1.73 + i * 0.156, 0.64), Vector3(1.29, 0.086, 0.132), TAR)
	Plate._marker(m, f.translated_local(Vector3(0, 3.27, 0.584)).scaled_local(Vector3(1.96, 1.94, 1)), 3)


static func _approach(m, root: Node3D, centre: bool) -> void:
	# The through road is 9 m wide. Back all stop marks down into the
	# different overlapping road heights. No raised centre islands.
	var f := Transform3D.IDENTITY
	for s in [-1.0, 1.0]:
		var board := root.get_node("WarningSign" if s > 0 else "ManifestBoard") as Node3D
		for j in [-1.0, 1.0]:
			var foot := board.transform.translated_local(Vector3(j * (1.6 if s > 0 else 2.05), 0, 0 if s > 0 else -0.25))
			_part(m.use("concrete"), foot, Vector3(0, 0.114, 0), Vector3(1.04, 0.34, 0.96), CONCRETE)
			_part(m.use("steel"), foot, Vector3(0, 0.31, 0), Vector3(0.78, 0.105, 0.74), OXIDE)
			_part(m, foot, Vector3(0, 0.58, 0), Vector3(0.43, 0.5, 0.41), IRON)
			_part(m, foot, Vector3(0, 0.83, 0), Vector3(0.48, 0.11, 0.46), OCHRE)
		for k in 6:
			var p := Vector3(s * (0.46 + k * 0.61), 0.046, 5.58 + 0.034 * (k % 3))
			_part(m.use("paint"), f, p, Vector3(0.539 + 0.03 * (k % 3), 0.082, 0.45 - 0.047 * (k % 4)), DUST if k % 3 == 1 else OCHRE)
			if centre:
				_part(m, f, p + Vector3.BACK * 9.98, Vector3(0.578, 0.08, 0.25), DUST)
				_part(m, f, Vector3(s * 3.75, 0.044, 6.32 + k * 1.68), Vector3(0.16, 0.083, 1.32), OCHRE)
				_part(m, f, Vector3(s * (4.76 + k * 0.53), 0.036, 15.58), Vector3(0.41, 0.096, 0.23), DUST)
		for k in 8:
			# Irregular, feathered braking marks running across the stop line.
			var x: float = s * (1.72 + 0.006 * k * k)
			var z: float = 4.1 + 0.71 * k + 0.25 * s
			_part(m.use("asphalt"), f, Vector3(x, 0.056, z), Vector3(0.25 + 0.062 * (k % 4), 0.071, 0.69), TAR.lerp(IRON, 0.055 * k))
			_part(m, f, Vector3(x + s * 0.291, 0.055, z - 0.06), Vector3(0.071, 0.07, 0.4 + 0.046 * (k % 5)), TAR)


# Each stair keeps a full-width contrasting nosing. Exposed steel shows
# through the centre, with ochre ends and an intact stripe every fifth step.
static func nosing(m, xf: Transform3D, size: Vector3, i: int, count: int) -> void:
	if i % 5 == 0 or i == count - 1:
		m.use("paint").box(xf, size, OCHRE)
		return
	m.use("steel").box(xf, size, IRON if i % 2 else Color("696354"))
	for s in [-1.0, 1.0]:
		var length := 1.19 + 0.19 * ((i * 7 + int(s)) % 4)
		var p := Vector3(0, size.y * 0.5 + 0.003, s * (size.z - length) * 0.5)
		Plate._paint(m, xf.translated_local(p).rotated_local(Vector3.RIGHT, -PI * 0.5), Vector3.ZERO, size.x, length, OCHRE)


static func hangar(m, room: Transform3D, width: float, depth: float, drop: float,
		run: float, pillars: Array, carrier: Vector2, vault: bool) -> void:
	var floor_xf := room.translated_local(Vector3.DOWN * drop)
	var rear := floor_xf.translated_local(Vector3.FORWARD * depth * 0.5)
	var mouth := room.translated_local(Vector3.BACK * depth * 0.5)
	_entrance(m.use("steel"), mouth, run, drop, vault)
	_columns(m.use("steel"), floor_xf, pillars, drop)
	_carrier(m.use("steel"), floor_xf.translated_local(Vector3(carrier.x, 0, carrier.y)))
	if vault:
		_hoist(m.use("steel"), rear, width, depth, drop)
	else:
		_return_line(m.use("steel"), rear, width, depth, drop)


static func _entrance(m, f: Transform3D, run: float, drop: float, vault: bool) -> void:
	# Local Z goes up the approach. The trench walls start one metre up
	# from the chamber floor. The first and last station share the real slope.
	var slope := f.translated_local(Vector3.DOWN * drop).rotated_local(Vector3.RIGHT, -atan2(drop, run))
	var length := Vector2(run, drop).length()
	var trim := BLUE if vault else OXIDE
	var lintel := f.translated_local(Vector3(0, -1.4, 1.0))
	_part(m, lintel, Vector3(0, 0.12, 0.063), Vector3(10, 1.36, 0.17), trim)
	for y in [-0.5, 0.71]:
		_part(m, lintel, Vector3(0, y, 0.17), Vector3(10, 0.14, 0.21), STEEL)
	for i in 9:
		_part(m, lintel, Vector3((i - 4) * 1.18, 0.11, 0.158), Vector3(0.12, 1.14, 0.12), IRON)
	if vault:
		Plate._marker(m, lintel.translated_local(Vector3(0, 0.09, 0.182)).scaled_local(Vector3(2.94, 2.32, 1)), 8)
	for s in [-1.0, 1.0]:
		# Sign feet realign the existing sign with the lintel, leaving the
		# lettering and the full 10 m clear opening untouched.
		_part(m.use("steel"), f, Vector3(s * 4.54, 0.32, 0.82), Vector3(0.38, 0.66, 0.32), IRON)
		_part(m, f, Vector3(s * 4.54, 0.108, 0.82), Vector3(0.78, 0.154, 0.59), OXIDE)
		_part(m, f, Vector3(s * 5.11, (0.86 - drop) * 0.5, 1.04), Vector3(0.43, drop + 0.86, 0.37), trim)
		# Recessed cable line rising along the brick, protected at the top.
		var rail := slope.translated_local(Vector3(s * 4.974, 0.96, length * 0.5 + 0.53))
		_part(m, rail, Vector3.ZERO, Vector3(0.112, 0.28, length - 1.36), trim)
		_part(m, rail, Vector3(0, 0.122, 0), Vector3(0.152, 0.046, length - 1.36), STEEL)
		for k in 8:
			var z := (k - 3.5) * (length - 2.0) / 7
			_part(m, rail, Vector3(0, 0, z), Vector3(0.21, 0.44, 0.165), IRON)
		var corner := f.translated_local(Vector3(s * 5.5, 0, run - 0.4))
		_part(m, corner, Vector3(0, 0.45, 0.39), Vector3(1.035, 0.99, 0.13), trim)
		_part(m, corner, Vector3(0, 0.952, 0), Vector3(1.07, 0.096, 0.83), STEEL)
		if vault:
			_lamp_guard(m, corner)
			# Repeat the same worn bay number on the inner brick returns.
			var wall := f.translated_local(Vector3(s * 5, -drop * 0.3, run * 0.32)).rotated_local(Vector3.UP, -s * PI * 0.5)
			_part(m, wall, Vector3.ZERO, Vector3(3.55, 1.95, 0.049), BLUE)
			Plate._marker(m, wall.scaled_local(Vector3(4.45, 3.37, 1)), 8)
			for k in 3:
				var box := f.translated_local(Vector3(s * 5, -0.67, 3.6 + k * 8.9)).rotated_local(Vector3.UP, -s * PI * 0.5)
				_part(m, box, Vector3.ZERO, Vector3(1.68, 0.46, 0.17), TAR)
				_part(m, box, Vector3(0, 0, 0.088), Vector3(1.47, 0.21, 0.08), Color("c4b899"))
				for x in [-0.59, -0.19, 0.19, 0.59]:
					_part(m, box, Vector3(x, 0, 0.112), Vector3(0.054, 0.39, 0.087), IRON)
		else:
			_ramp_drain(m, slope, s, length)
			_scuff_guards(m, slope, s, length)


static func _lamp_guard(m, corner: Transform3D) -> void:
	# Clips around the existing warning lamp, no additional light or emission.
	for s in [-1.0, 1.0]:
		_part(m, corner, Vector3(0.19 * s, 1.12, 0), Vector3(0.048, 0.05, 0.648), IRON)
		for z in [-0.303, 0.303]:
			_part(m, corner, Vector3(0.19 * s, 1.13, z), Vector3(0.048, 0.35, 0.048), IRON)
	_part(m, corner, Vector3(0, 1.29, 0), Vector3(0.62, 0.085, 0.69), OXIDE)


static func _ramp_drain(m, slope: Transform3D, s: float, length: float) -> void:
	# Leave the existing 9.2 m tread bars exposed. The channel occupies
	# 32 cm of the remaining 40 cm along each edge.
	var drain := slope.translated_local(Vector3(s * 4.79, 0.009, length * 0.5))
	_part(m.use("steel"), drain, Vector3.ZERO, Vector3(0.32, 0.024, length), TAR)
	for x in [-0.15, 0.15]:
		_part(m, drain, Vector3(x, 0.012, 0), Vector3(0.04, 0.035, length), OXIDE if x * s > 0 else STEEL)
	for i in 7:
		for k in 5:
			var z := (i - 3.0) * (length - 2.1) / 6.0 + 0.148 * (k - 2)
			_part(m, drain, Vector3(0, 0.018, z), Vector3(0.28, 0.019, 0.065), IRON if k % 2 else STEEL)
	# Road grime carried down by wheels, with broken ends and narrower streaks.
	m.use("concrete")
	for k in 6:
		var x := s * (1.94 + 0.103 * k + (0.99 if k >= 3 else 0.0))
		var z := length - 0.16 * ((k + int(s) + 1) % 4)
		var reach := 4.34 + 1.528 * ((k * 7 + int(s) + 2) % 5)
		var w := 0.026 + 0.02 * ((k + 1) % 3)
		Plate._sheet(m, slope * Vector3(x - w, 0.012, z), slope * Vector3(x - 0.094, 0.012, z - reach),
			slope * Vector3(x - 0.064, 0.012, z - reach * 0.87), slope * Vector3(x + w, 0.012, z), Color("615443") if k % 2 else Color("493e32"))


# A low ragged mineral stain, attached to a drain or a concrete foot.
static func _damp(m, f: Transform3D, size: Vector2, seed_value: int) -> void:
	var p := f.origin + Vector3.UP * 0.009
	var a := p + f.basis.x * size.x
	for i in 12:
		var angle := TAU * (i + 1) / 12
		var r := 1.0 if i == 11 else 0.55 + 0.055 * ((i * 7 + seed_value) % 9)
		var b := p + r * (f.basis.x * cos(angle) * size.x + f.basis.z * sin(angle) * size.y)
		Plate._tri(m, p, a, b, Color("30332c") if i % 4 else Color("34352c"))
		a = b


static func _columns(m, room: Transform3D, pillars: Array, drop: float) -> void:
	for i in pillars.size():
		var p: Vector2 = pillars[i]
		var post := room.translated_local(Vector3(p.x, 0, p.y))
		# Preserve the yellow boots. Narrow iron collars and drip tracks
		# tie the columns to the ceiling beams and the floor.
		_part(m, post, Vector3(0, 0.105, 0), Vector3(1.43, 0.21, 1.43), IRON)
		_part(m, post, Vector3(0, 1.22, 0), Vector3(1.39, 0.126, 1.39), OXIDE)
		_part(m, post, Vector3(0, drop - 1.69, 0), Vector3(1.49, 0.27, 1.49), IRON)
		for s in [-1.0, 1.0]:
			var face := post.rotated_local(Vector3.UP, 0 if s > 0 else PI)
			for k in 3:
				var h := 0.115 + 0.062 * ((k * 5 + i) % 7)
				Plate._paint(m, face, Vector3(0.34 * (k - 1), 1.162 - h * 0.5, 0.675), 0.127, h, Color("79502c"))
		if absf(p.x) > 7.0:
			_damp(m, post, Vector2(1.66, 1.72 + 0.3 * (i % 3)), i)


static func _carrier(m, f: Transform3D) -> void:
	# The existing carrier is solid cover. Skin only its two long faces.
	for s in [-1.0, 1.0]:
		var flank := f.rotated_local(Vector3.UP, 0 if s > 0 else PI)
		_part(m, flank, Vector3(0, 1.51, 2.026), Vector3(7.94, 0.19, 0.11), OXIDE)
		_part(m, flank, Vector3(0, 2.735, 2.014), Vector3(7.95, 0.124, 0.125), STEEL)
		for k in 3:
			var x := (k - 1.0) * 3.0
			_tube(m, flank, Vector3(x, 0.7, 2.352), Vector3.BACK, 0.397, 0.072, IRON)
			_tube(m, flank, Vector3(x, 0.7, 2.386), Vector3.BACK, 0.187, 0.093, OXIDE)
			_part(m, flank, Vector3(x + 0.81 * s, 2.14, 2.032), Vector3(0.117, 1.18, 0.145), STEEL)
		_part(m, flank, Vector3(s * 2.85, 2.23, 2.018), Vector3(1.49, 0.72, 0.066), TAR)
		_part(m, flank, Vector3(s * 2.85, 2.26, 2.061), Vector3(1.28, 0.54, 0.038), BLUE)
		for k in 4:
			_part(m, flank, Vector3(-2.69 * s, 1.84 + k * 0.21, 2.052), Vector3(1.87, 0.09, 0.14), IRON)
		Plate._marker(m, flank.translated_local(Vector3(0, 2.194, 1.975)).scaled_local(Vector3(1.9, 1.76, 1)), 14)


# Rear frame is floor level at the back wall. Local positive Z points
# into the room. The insulated line wraps the left corner, then falls
# into a wall-mounted service manifold above the drainage channel.
static func _return_line(m, rear: Transform3D, width: float, depth: float, drop: float) -> void:
	var corner := rear.translated_local(Vector3(-width * 0.5, 0, 0))
	var side := corner.rotated_local(Vector3.UP, PI * 0.5)
	var y := drop - 2.78
	var end := depth * 0.71
	var span := width * 0.48
	for i in 2:
		var wall := corner if i == 0 else side
		var length := span if i == 0 else end
		var sign_x := 1.0 if i == 0 else -1.0
		_tube(m, wall, Vector3(sign_x * length * 0.5, y, 0.51), Vector3.RIGHT, 0.43, length, DUST)
		_tube(m, wall, Vector3(sign_x * length * 0.5, y - 0.94, 0.24), Vector3.RIGHT, 0.16, length, OXIDE)
		for k in 8:
			var x := sign_x * (0.78 + k * (length - 1.36) / 7)
			_tube(m, wall, Vector3(x, y, 0.51), Vector3.RIGHT, 0.472, 0.152, IRON if k % 3 != 0 else OXIDE)
			if k % 2 == 0:
				_part(m, wall, Vector3(x, y - 0.63, 0.36), Vector3(0.144, 0.126, 0.92), STEEL)
				_part(m, wall, Vector3(x, y - 0.57, 0.062), Vector3(0.248, 1.6, 0.18), IRON)
	# The return terminates against the wall, well behind the playable bay.
	_part(m, corner, Vector3(span, y - 0.39, 0.42), Vector3(0.96, 1.89, 0.94), IRON)
	_part(m, corner, Vector3(span, y, 0.88), Vector3(1.17, 0.31, 0.15), OXIDE)
	var riser := side.translated_local(Vector3(-end, 0, 0))
	_part(m, riser, Vector3(0, y, 0.51), Vector3(0.94, 0.92, 0.96), OXIDE)
	_tube(m, riser, Vector3(0, y * 0.5, 0.34), Vector3.UP, 0.302, y, IRON)
	for h in [0.16, 1.38, 3.61, y - 0.61]:
		_tube(m, riser, Vector3(0, h, 0.34), Vector3.UP, 0.367, 0.163, STEEL)
	var port := side.translated_local(Vector3(-depth * 0.47, 0, 0))
	_part(m, port, Vector3(0, 2.04, 0.109), Vector3(4.32, 3.29, 0.27), IRON)
	_part(m, port, Vector3(0, 2.03, 0.25), Vector3(3.92, 2.95, 0.11), TAR)
	for k in 7:
		_part(m, port, Vector3(0, 0.85 + k * 0.26, 0.301), Vector3(3.53, 0.143, 0.158), STEEL if k % 3 else OXIDE)
	_part(m, port, Vector3(0, 3.72, 0.24), Vector3(4.69, 0.17, 0.54), OXIDE)
	Plate._marker(m, port.translated_local(Vector3(0, 2.96, 0.279)).scaled_local(Vector3(1.96, 1.68, 1)), 4)
	_drain(m, rear.translated_local(Vector3(-width * 0.25 + 0.991, 0, depth * 0.49)), depth * 0.85)


static func _drain(m, f: Transform3D, length: float) -> void:
	_part(m, f, Vector3(0, 0.008, 0), Vector3(0.42, 0.023, length), TAR)
	for s in [-1.0, 1.0]:
		_part(m, f, Vector3(s * 0.201, 0.017, 0), Vector3(0.049, 0.025, length), STEEL)
	var n := ceili(length / 2.68)
	for i in n:
		var z := length * ((i + 0.5) / n - 0.5)
		for k in 5:
			_part(m, f, Vector3(0, 0.023, z + 0.172 * (k - 2)), Vector3(0.374, 0.013, 0.096), IRON if k % 2 else OXIDE)


# Decommissioned hoist in the right-hand service bay. The hanging gear is
# parked against the rear wall, with the boom above head and vehicle height.
static func _hoist(m, rear: Transform3D, width: float, depth: float, drop: float) -> void:
	var f := rear.translated_local(Vector3(width * 0.219, 0, 0))
	var y := drop - 2.15
	_part(m, f, Vector3(0, y * 0.5, 0.081), Vector3(7.38, y, 0.192), BLUE)
	for k in 9:
		_part(m, f, Vector3(0, 0.53 + k * 0.5, 0.185), Vector3(6.73, 0.115, 0.121), IRON)
	for s in [-1.0, 1.0]:
		var jamb := f.translated_local(Vector3(s * 3.41, 0, 0))
		_part(m, jamb, Vector3(0, y * 0.5, 0.194), Vector3(0.49, y, 0.46), OXIDE)
		_part(m, jamb, Vector3(0, 0.34, 0.22), Vector3(0.7, 0.69, 0.56), IRON)
		_part(m, jamb, Vector3(0, y - 1.26, 0.43), Vector3(0.32, 2.45, 0.078), STEEL)
		# A battered pair of guide shoes on either side of the hoist.
		# Keep both inside the original rear frame, away from the loot.
		m.use("paint")
		_part(m, jamb, Vector3(0, 0.127, 0.282), Vector3(0.842, 0.225, 0.684), OXIDE)
		_part(m, jamb, Vector3(0, 0.681, 0.255), Vector3(0.776, 0.116, 0.589), DUST)
		_part(m, jamb, Vector3(-s * 0.14, 2.082, 0.426), Vector3(0.145, 2.756, 0.094), DUST)
		for i in 4:
			var h := 0.926 + i * 0.694
			_part(m, jamb, Vector3(s * 0.094, h, 0.451), Vector3(0.312, 0.269, 0.103), IRON)
			Plate._bolt(m, jamb, Vector3(s * 0.094, h, 0.503), 0.08)
		for j in 3:
			var stripe := jamb.translated_local(Vector3((j - 1) * 0.207, 0.435, 0.506))
			Plate._paint(m, stripe.rotated_local(Vector3.BACK, -0.32), Vector3.ZERO, 0.109, 0.342, OCHRE)
		var brace := jamb.translated_local(Vector3(-s * 0.78, y - 0.88, 0.28))
		_part(m, brace.rotated_local(Vector3.BACK, s * PI * 0.25), Vector3.ZERO, Vector3(0.242, 2.26, 0.236), OCHRE)
		# Recessed rail pair, continuous concrete support and inset dogs.
		var length := depth * 0.62
		var rail := f.translated_local(Vector3(s * 2.24, 0, length * 0.5))
		_part(m.use("concrete"), rail, Vector3(0, 0, 0), Vector3(0.67, 0.026, length), CONCRETE)
		_part(m.use("steel"), rail, Vector3(0, 0.016, 0), Vector3(0.37, 0.016, length), TAR)
		_part(m, rail, Vector3(0, 0.023, 0), Vector3(0.151, 0.019, length), DUST)
		for k in 12:
			_part(m, rail, Vector3(0, 0.022, length * ((k + 0.5) / 12 - 0.5)), Vector3(0.528, 0.014, 0.18), OXIDE)
		# Wear runs from the channel to the back stop. The rail edge is
		# metal, the oxide and grit fade back to the colour of the slab.
		for j in 7:
			var z := length * ((j + 0.5) / 7 - 0.5)
			var worn := DUST.lerp(OXIDE, 0.124 * (j % 4))
			_part(m, rail, Vector3(s * 0.246, 0.021, z), Vector3(0.109, 0.023, length / 7 - 0.091), worn)
			_part(m, rail, Vector3(-s * 0.428, 0.017, z), Vector3(0.138, 0.018, length / 7 - 0.236), IRON)
	_part(m, f, Vector3(0, 0.356, 0.281), Vector3(6.074, 0.272, 0.135), IRON)
	_part(m.use("paint"), f, Vector3(0, 0.469, 0.351), Vector3(6.146, 0.082, 0.065), DUST)
	_part(m, f, Vector3(0, 0.011, 0.816), Vector3(6.163, 0.023, 1.178), IRON)
	for i in 11:
		var shoe := f.translated_local(Vector3(0.547 * (i - 5), 0.026, 1.21))
		_part(m, shoe, Vector3.ZERO, Vector3(0.524, 0.022, 0.413), DUST.darkened(0.092 * (i % 3)))
		_part(m, shoe, Vector3(0.002, 0.004, 0), Vector3(0.199, 0.018, 0.416), OXIDE)
	_part(m, f, Vector3(0, y, 0.41), Vector3(8.36, 0.68, 0.91), OCHRE)
	_part(m, f, Vector3(0, y + 0.31, 0.43), Vector3(8.52, 0.13, 0.98), IRON)
	_part(m, f, Vector3(0, y - 0.31, 0.43), Vector3(8.52, 0.13, 0.98), OXIDE)
	Plate._marker(m, f.translated_local(Vector3(2.35, y, 0.833)).scaled_local(Vector3(1.82, 1.32, 1)), 8)
	var trolley := f.translated_local(Vector3(-0.72, y, 0.64))
	_part(m, trolley, Vector3(0, -0.22, 0.26), Vector3(2.18, 1.42, 0.78), OXIDE)
	_tube(m, trolley, Vector3(0, -0.23, 0.652), Vector3.RIGHT, 0.368, 1.36, IRON)
	for i in 7:
		_tube(m, trolley, Vector3((i - 3) * 0.164, -0.23, 0.652), Vector3.RIGHT, 0.388, 0.098, DUST)
	for s in [-1.0, 1.0]:
		_tube(m, trolley, Vector3(s * 0.69, -0.23, 0.652), Vector3.RIGHT, 0.46, 0.163, OCHRE)
		_part(m, trolley, Vector3(0.224 * s, -1.95, 0), Vector3(0.097, 2.27, 0.105), DUST)
		_part(m, trolley, Vector3(0.224 * s, -2.63, 0), Vector3(0.164, 0.237, 0.191), OXIDE)
	_tube(m, trolley, Vector3(0, -3.03, 0), Vector3.BACK, 0.356, 0.354, OCHRE)
	_tube(m, trolley, Vector3(0, -3.03, 0.18), Vector3.BACK, 0.176, 0.086, TAR)
	_part(m, trolley, Vector3(0, -3.52, 0), Vector3(0.205, 0.453, 0.149), IRON)
	_part(m, trolley, Vector3(0.117, -3.731, 0), Vector3(0.439, 0.148, 0.154), STEEL)
	_part(m, trolley, Vector3(0.309, -3.646, 0), Vector3(0.127, 0.235, 0.147), STEEL)
	var sump := f.translated_local(Vector3(0, 0, depth * 0.53))
	_damp(m, sump, Vector2(2.13, 2.75), 7)
	_drain(m, sump.rotated_local(Vector3.UP, PI * 0.5), 3.96)


## No protruding guard in the vehicle lane. These sections wrap the
## existing handrail on the two sloping faces of the brick trench.
static func _scuff_guards(m, slope: Transform3D, s: float, span: float) -> void:
	m.use("steel")
	for k in 3:
		# In slope coordinates, 0.96 is the existing service rail.
		# Follow its lower edge towards the last open tread.
		var p := slope.translated_local(Vector3(4.982 * s, 0.466, span * (0.26 + k * 0.271)))
		_part(m, p, Vector3.ZERO, Vector3(0.086, 0.64, 5.34), IRON if k == 1 else OXIDE)
		_part(m, p, Vector3(-0.051 * s, 0.125, 0), Vector3(0.04, 0.069, 5.13), STEEL)
		for z in [-2.51, 2.51]:
			_part(m, p, Vector3(-0.041 * s, 0, z), Vector3(0.112, 0.663, 0.095), TAR)
		for j in 2:
			var chip := p.translated_local(Vector3(-0.062 * s, -0.093, -1.92 + j * 0.46))
			_part(m, chip.rotated_local(Vector3.RIGHT, -0.38), Vector3.ZERO, Vector3(0.053, 0.35, 0.212), OCHRE)
