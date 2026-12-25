extends RefCounted
## Use the tower's own storey mesh so walls, trim and furniture disappear
## together when the next storey is hidden. The west wall has no door.
const Entry := preload("res://scripts/deploy/rustfield_entries.gd")
const Work := preload("res://scripts/deploy/rustfield_workshops.gd")
const Plate := preload("res://scripts/deploy/rustfield_structures.gd")
const Wear := preload("res://scripts/deploy/rustfield_yard_wear.gd")
const IRON := Color("625342")
const GRIME := Color("312e2a")
const FLUE := Color("824730")
const OLIVE := Color("6c664c")
const DUST := Color("b39871")
const SLATE := Color("4f5a55")
const EDGE := Color("a87a43")


static func _box(g, t: Transform3D, p: Vector3, size: Vector3, c: Color) -> void:
	g.box(t.translated_local(p), size, c, true)


static func _plate(g, parent: Node3D, t: Transform3D, width: float, h: float, text: String, col: Color) -> void:
	g.use("paint")
	_box(g, t, Vector3.ZERO, Vector3(width, h, 0.08), GRIME)
	_box(g, t, Vector3(0, 0, 0.038), Vector3(width - 0.10, h - 0.08, 0.056), col)
	var sign := SignKit.on_board(parent, t, Vector2(width - 0.20, h - 0.09), 0.14, text,
			{"name": "DoorPlate", "pixel": 0.008, "font_size": 74, "outline": 3,
			"color": DUST, "outline_color": Color("2a211b")})
	sign.visibility_range_end = 68.0
	sign.visibility_range_end_margin = 6.0


## Both sides of the entry have a reserved jamb in the original wall.
## The old striped awning is below the plate, at y = 4.3.
static func _door(g, parent: Node3D, t: Transform3D, title: String, framed: bool) -> void:
	var accent := OLIVE if title in ["CANTEEN", "WARDEN HOUSE"] else SLATE if title in ["COIL WORKS", "HAB BLOCK 7"] else FLUE
	_plate(g, parent, t.translated_local(Vector3(0, 5.17, 0.21)), 4.92, 0.79, title, accent)
	g.use("steel")
	for side in [-1, 1]:
		_box(g, t, Vector3(side * 2.64, 5.17, 0.14), Vector3(0.29, 0.72, 0.31), IRON)
		if not framed:
			_box(g, t, Vector3(side * 2.52, 2.39, 0.05), Vector3(0.35, 4.78, 0.27), GRIME)
			_box(g, t, Vector3(side * 2.55, 2.44, 0.18), Vector3(0.18, 4.6, 0.08), FLUE)
			_box(g, t, Vector3(side * 2.52, 0.39, 0.10), Vector3(0.38, 0.78, 0.43), IRON)
		if title in ["ANVIL COURT", "WARDEN HOUSE"]:
			for j in 6:
				_box(g, t, Vector3(side * 2.55, 0.52 + j * 0.62, 0.25), Vector3(0.13, 0.13, 0.16), DUST)
	if not framed:
		_box(g, t, Vector3(0, 0.036, 0.64), Vector3(4.58, 0.077, 1.53), IRON)
		for i in 4:
			_box(g, t, Vector3(0, 0.076, 0.31 + i * 0.29), Vector3(4.37, 0.016, 0.049), GRIME)
	if title == "HAB BLOCK 7":
		_plate(g, parent, t.translated_local(Vector3(-3.5, 3.93, 0.16)), 1.34, 1.08, "07", SLATE)
	elif title == "CANTEEN":
		for i in 3:
			_box(g, t, Vector3(-3.21 - i * 0.87, 0.075, 0.33), Vector3(0.41, 0.15, 0.69), GRIME)
			_box(g, t, Vector3(-3.21 - i * 0.87, 0.152, 0.37), Vector3(0.17, 0.032, 0.35), FLUE)
	elif title == "COIL WORKS":
		# Bring both unequal feeds to a single, recessed breaker panel.
		# Its red handle and two vents face out from the right jamb.
		for j in 2:
			var x := 3.21 + 0.53 * j
			_box(g, t, Vector3(x, 2.2, 0.11), Vector3(0.19, 4.4, 0.19), FLUE if j == 0 else IRON)
			for y in [0.43, 2.67, 3.81]:
				_box(g, t, Vector3(x, y, 0.13), Vector3(0.26, 0.096, 0.25), EDGE)
		var panel := t.translated_local(Vector3(3.47, 1.61, 0.165))
		_box(g, panel, Vector3.ZERO, Vector3(1.43, 1.79, 0.37), GRIME)
		_box(g, panel, Vector3(0, 0, 0.19), Vector3(1.29, 1.62, 0.091), SLATE)
		_box(g, panel, Vector3(0, 0.92, 0.057), Vector3(1.52, 0.093, 0.49), EDGE)
		_box(g, panel, Vector3(0.41, -0.03, 0.249), Vector3(0.15, 0.56, 0.084), GRIME)
		_box(g, panel, Vector3(0.41, 0.11, 0.3), Vector3(0.23, 0.14, 0.11), FLUE.lightened(0.07))
		for y in [-0.54, 0.5]:
			for k in 3:
				_box(g, panel, Vector3(-0.16, y + k * 0.092, 0.241), Vector3(0.69, 0.055, 0.066), GRIME)
		for i in 6:
			_box(g, t, Vector3(2.67 + i * 0.274, 0.033, 0.56), Vector3(0.154, 0.079, 0.89), IRON if i % 3 else EDGE)


static func _lockers(g, t: Transform3D) -> void:
	g.use("steel")
	_box(g, t, Vector3(0, 1.63, 0.04), Vector3(5.34, 3.18, 0.23), GRIME)
	for i in 6:
		var x := (i - 2.5) * 0.85
		_box(g, t, Vector3(x, 1.61, 0.18), Vector3(0.81, 2.9, 0.12), [OLIVE, SLATE, IRON, OLIVE, FLUE, OLIVE][i])
		_box(g, t, Vector3(x + 0.24, 1.54, 0.25), Vector3(0.11, 0.41, 0.1), GRIME)
		_box(g, t, Vector3(x, 2.17, 0.253), Vector3(0.28, 0.14, 0.038), DUST)
		for j in 3:
			_box(g, t, Vector3(x, 2.53 + 0.127 * j, 0.254), Vector3(0.54, 0.056, 0.062), GRIME)
	_radiator(g, t)
	_box(g, t, Vector3(-2.78, 0.063, 2.15), Vector3(0.12, 0.012, 4.34), GRIME)


# Supply rises from the return on the heater's left. The exposed ends
# of the cast fins catch the same work light as the locker handles.
static func _radiator(g, t: Transform3D) -> void:
	g.use("paint")
	_box(g, t, Vector3(-4.57, 0.922, 0.081), Vector3(3.33, 1.477, 0.162), GRIME)
	for i in 12:
		var x := -6.003 + i * 0.261
		var col := Color("948976") if i % 7 else FLUE
		_box(g, t, Vector3(x, 0.943, 0.342), Vector3(0.159, 1.376, 0.374), col)
		_box(g, t, Vector3(x, 1.189 - 0.13 * (i % 3), 0.529), Vector3(0.103, 0.528, 0.036),
			Color("c7b28d") if i != 5 else EDGE)
	for h in [0.314, 1.621]:
		Work._pipe(g, t, Vector3(-6.504, h, 0.31), Vector3(-2.897, h, 0.31), 0.133, DUST)
		Work._pipe(g, t, Vector3(-6.385, h, 0.31), Vector3(-6.209, h, 0.31), 0.173, FLUE)
	Work._pipe(g, t, Vector3(-6.462, 1.621, 0.31), Vector3(-6.462, 4.594, 0.31), 0.123, Color("b28f60"))
	Work._pipe(g, t, Vector3(-6.462, 0.31, 0.31), Vector3(-6.462, 0.31, 0), 0.192, FLUE)
	for h in [1.821, 3.219, 4.497]:
		_box(g, t, Vector3(-6.462, h, 0.122), Vector3(0.468, 0.234, 0.244), GRIME)
		Work._pipe(g, t, Vector3(-6.462, h - 0.063, 0.31), Vector3(-6.462, h + 0.063, 0.31), 0.17, FLUE)
	var tap := t.translated_local(Vector3(-6.459, 2.238, 0.315))
	Work._pipe(g, tap, Vector3.ZERO, Vector3.BACK * 0.243, 0.094, IRON)
	_box(g, tap.rotated_local(Vector3.BACK, 0.438), Vector3(0, 0, 0.254), Vector3(0.73, 0.118, 0.115), EDGE)


# The upper run already crosses this entire wall. Turn a paired line
# down into the isolator, then follow the armoured leads to the watch desk.
static func _isolator(g, t: Transform3D) -> void:
	g.use("paint")
	for i in 2:
		var x := -8.371 + 0.423 * i
		var y := 2.44 - 0.411 * i
		var elbow := Vector3(x, y, 0.245)
		var color := Color("af9566") if i == 0 else Color("8c6651")
		Work._pipe(g, t, Vector3(x, 4.61, 0.245), elbow, 0.109, color)
		Work._pipe(g, t, elbow, Vector3(-5.82, y, 0.245), 0.109, color)
		Work._pipe(g, t, Vector3(-3.645, y - 0.756, 0.224), Vector3(-2.24, y - 0.756, 0.224), 0.091, color)
	for y in [2.909, 4.104]:
		_box(g, t, Vector3(-8.167, y, 0.113), Vector3(1.135, 0.253, 0.216), GRIME)
		_box(g, t, Vector3(-8.167, y, 0.287), Vector3(0.89, 0.113, 0.202), FLUE)
	var unit := t.translated_local(Vector3(-4.633, 2.033, 0))
	_box(g, unit, Vector3(0, 0, 0.151), Vector3(2.79, 2.194, 0.323), GRIME)
	_box(g, unit, Vector3(0, 0, 0.284), Vector3(2.614, 2.06, 0.268), SLATE)
	_box(g, unit, Vector3(0, 1.069, 0.264), Vector3(2.964, 0.123, 0.544), DUST)
	for x in [-0.838, -0.266, 0.303]:
		_box(g, unit, Vector3(x, 0.082, 0.438), Vector3(0.489, 1.296, 0.101), IRON)
		_box(g, unit, Vector3(x, 0.087, 0.494), Vector3(0.292, 0.325, 0.102), DUST)
		_box(g, unit, Vector3(x, 0.38, 0.475), Vector3(0.119, 0.176, 0.085), GRIME)
	_box(g, unit, Vector3(0.874, 0, 0.426), Vector3(0.406, 1.519, 0.139), GRIME)
	_box(g, unit, Vector3(0.874, 0.264, 0.544), Vector3(0.547, 0.213, 0.151), Color("ad5532"))
	for x in [-1.18, 1.18]:
		for y in [-0.892, 0.892]:
			Plate._bolt(g, unit, Vector3(x, y, 0.419), 0.064)


# Shallow bench bolted to the west wall. Leave the upper firing line
# open above the 1.5 m window sill and keep the ends off the ramp.
static func _vise(g, t: Transform3D) -> void:
	g.use("paint")
	# A dark shield behind the jaws leaves their open mouth visible
	# against the patches of brick under the sill.
	_box(g, t, Vector3(0.124, 0.962, 0.047), Vector3(3.681, 1.026, 0.119), Color("343936"))
	_box(g, t, Vector3(0, 0.463, 0.278), Vector3(4.369, 0.206, 0.587), IRON)
	_box(g, t, Vector3(0, 0.527, 0.549), Vector3(4.407, 0.113, 0.104), DUST)
	for x in [-1.728, 0.243, 1.567]:
		_box(g, t, Vector3(x, 0.208, 0.272), Vector3(0.282, 0.414, 0.514), GRIME)
		_box(g, t, Vector3(x, 0.064, 0.293), Vector3(0.48, 0.127, 0.597), FLUE)
	Work._pipe(g, t, Vector3(-1.378, 0.795, 0.317), Vector3(1.569, 0.795, 0.317), 0.122, DUST)
	for i in 5:
		var x := 0.121 * (i - 2) + 0.154
		Work._pipe(g, t, Vector3(x - 0.028, 0.795, 0.317), Vector3(x + 0.028, 0.795, 0.317), 0.142, IRON)
	for s in [-1.0, 1.0]:
		var jaw := t.translated_local(Vector3(s * 0.911 + 0.161, 0, 0))
		_box(g, jaw, Vector3(0, 0.772, 0.302), Vector3(1.094, 0.411, 0.56), Color("ac5933"))
		_box(g, jaw, Vector3(-s * 0.241, 1.164, 0.318), Vector3(0.528, 0.521, 0.456), Color("c38442"))
		_box(g, jaw, Vector3(-s * 0.235, 1.357, 0.324), Vector3(0.685, 0.244, 0.571), Color("ebd4a1"))
		_box(g, jaw, Vector3(-s * 0.55, 1.333, 0.325), Vector3(0.099, 0.241, 0.58), GRIME)
		for x in [-0.311, 0.311]:
			Plate._bolt(g, jaw, Vector3(x, 0.806, 0.583), 0.072)
	var nut := Vector3(-1.294, 0.795, 0.317)
	Work._pipe(g, t, nut, nut - Vector3.RIGHT * 0.352, 0.188, SLATE)
	var spindle := nut - Vector3.RIGHT * 0.614
	Work._pipe(g, t, nut, spindle, 0.089, DUST)
	Work._pipe(g, t, spindle - Vector3.UP * 0.094, spindle + Vector3.UP * 0.494, 0.07, DUST)
	Work._pipe(g, t, spindle + Vector3.UP * 0.442, spindle + Vector3.UP * 0.603, 0.112, FLUE)


# A worn work area and wheel scuffs where a shop cart turns away from
# the bench. Stay under the grate and in front of the open stairwell.
static func _vise_floor(g, t: Transform3D) -> void:
	var concrete := Color(0.46, 0.45, 0.42)
	g.use("concrete")
	var face := t * Vector3(-0.31, 0.013, 1.893)
	Wear.stain(g, face, Vector2(1.84, 3.29), Color("4b3c30"), concrete, 3.28)
	for i in 3:
		var p := t * Vector3(-1.293 + i * 1.375, 0.015, 0.658 + 0.176 * i)
		Wear.stain(g, p, Vector2(0.573, 0.715), GRIME, Color("605349"), i * 1.731)
	# Old yellow paint at the front of the press, rubbed away near the jaws.
	g.use("paint")
	for i in 15:
		var x := (i - 7) * 0.331
		var wear := absf(sin(i * 2.32)) * 0.34 + 0.43 * smoothstep(0.211, 1.56, absf(x))
		if wear < 0.23:
			continue
		var stripe := t.translated_local(Vector3(x, 0.016, 3.018)).rotated_local(Vector3.UP, -0.527)
		_box(g, stripe, Vector3.ZERO, Vector3(0.16, 0.004, 0.617 * wear), IRON.lerp(EDGE, wear))
	g.use("concrete")
	for s in [-1.0, 1.0]:
		var x: float = s * 0.766
		var a := t * Vector3(x, 0.018, 2.737)
		var b := t * Vector3(x, 0.018, 6.941 + x)
		var c := t * Vector3(-5.108 + x, 0.012, 7.031 + x)
		var d := t * Vector3(-6.332 + x, 0.006, 14.793)
		Wear.scrub(g, a, b, c, d, 0.641, Color("443b32"), concrete, 25)
	for i in 5:
		var p := t * Vector3(-3.137 + 1.112 * sin(3.39 * i), 0.007, 6.212 + i * 1.956)
		Wear.stain(g, p, Vector2(1.56, 0.753), Color("6f5c47"), concrete, i * 1.273)


static func _watch(g, t: Transform3D, title: String) -> void:
	g.use("steel")
	_box(g, t, Vector3(0, 2.16, 0.07), Vector3(4.78, 2.15, 0.17), GRIME)
	_box(g, t, Vector3(0, 2.18, 0.171), Vector3(4.54, 1.83, 0.12), OLIVE)
	# A key board at the watch desk or the shift board in the meeting room.
	for j in 7:
		var x := 0.55 * (j - 3)
		var h := 0.48 + (j % 3) * 0.16
		_box(g, t, Vector3(x, 2.7 - h * 0.5, 0.238), Vector3(0.44, h, 0.03), DUST.darkened(0.06 * (j % 4)))
		_box(g, t, Vector3(x, 2.67, 0.26), Vector3(0.15, 0.075, 0.044), FLUE)
	_box(g, t, Vector3(0, 1.14, 0.18), Vector3(5.08, 0.14, 0.47), IRON)
	for side in [-1, 1]:
		_box(g, t, Vector3(side * 1.78, 0.56, 0.08), Vector3(1.07, 1.01, 0.3), GRIME)
		for row in 3:
			_box(g, t, Vector3(side * 1.78, row * 0.29 + 0.26, 0.23), Vector3(0.96, 0.25, 0.14), SLATE)
	if title == "WARDEN HOUSE":
		_isolator(g, t)
		for j in 4:
			_box(g, t, Vector3(3.67, 0.35 + j * 0.73, 0.11), Vector3(1.76, 0.09, 0.35), IRON)
			_box(g, t, Vector3(3.48 + (j % 2) * 0.38, 0.612 + j * 0.73, 0.095), Vector3(0.89, 0.44, 0.26), FLUE)


static func _lamp(g, parent: Node3D, t: Transform3D, y: float, wall_wash := false) -> void:
	# One short-range cone directed into the room, away from the wall.
	# No added shadow maps or visible light beyond the local service area.
	var mount := t.translated_local(Vector3(0, y, 0.24))
	g.use("steel")
	_box(g, mount, Vector3.ZERO, Vector3(2.66, 0.22, 0.55), GRIME)
	_box(g, mount, Vector3(0, -0.13, 0.055), Vector3(2.29, 0.085, 0.32), Color("d3b279"))
	if wall_wash:
		_light(parent, mount.translated_local(Vector3(0, -0.24, 0.682)), Vector3(-0.069, -1, -0.142), 4.8)
	else:
		_light(parent, mount.translated_local(Vector3(0, -0.24, 0.27)), Vector3(0, -1, 0.29), 4.6)


static func _light(parent: Node3D, mount: Transform3D, aim: Vector3, power: float) -> void:
	if PostFX.detail_textures():
		var lamp := SpotLight3D.new()
		lamp.name = "ServiceLight"
		lamp.light_color = Color("ffdaaa")
		lamp.light_energy = power
		lamp.spot_range = 8.2
		lamp.spot_angle = 66
		lamp.spot_attenuation = 0.94
		lamp.light_specular = 0.12
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 28.0
		lamp.distance_fade_length = 10.0
		lamp.transform = mount * Transform3D(Basis.looking_at(aim.normalized(), Vector3.BACK), Vector3.ZERO)
		parent.add_child(lamp)


# These panels sit below the window sill. The front opening on the ground
# floor and both ramp strips on the back half stay clear.
static func _infill(g, w: float, d: float, level: int, wall: float, title: String) -> void:
	var hw := w * 0.5 - wall * 0.5
	var hd := d * 0.5 - wall * 0.5
	var base := 0.06 if level == 0 else 0.0
	var pad := Transform3D(Basis.IDENTITY, Vector3.UP * base)
	var paint := (SLATE if title == "HAB BLOCK 7" else OLIVE if title == "WARDEN HOUSE" else FLUE)
	var first := -hw + 0.21
	var length := w * 0.72 - 3.06 if level == 0 else hw * 2.0 - 0.42
	var run := length / 7.0
	g.use("steel")
	for i in 7:
		var mid := Vector3(first + (i + 0.5) * run, 0.59, hd - 0.026)
		_box(g, pad, mid, Vector3(run - 0.045, 1.18, 0.086), paint.darkened((i % 3) * 0.12))
		_box(g, pad, mid + Vector3(-run * 0.5, 0.038, -0.052), Vector3(0.075, 1.238, 0.14), IRON)
	_box(g, pad, Vector3(first + length * 0.5, 1.19, hd - 0.057), Vector3(length, 0.115, 0.16), GRIME)
	_box(g, pad, Vector3(first + length * 0.5, 0.17, hd - 0.07), Vector3(length, 0.23, 0.173), IRON)
	var rear := Transform3D(Basis.IDENTITY, Vector3(-hw, 0.0, -hd))
	# An overhead return and brackets sit above the windows and ramp.
	# On the bottom storey the west end is the foot of the first ramp.
	if level == 0:
		_box(g, rear, Vector3(0.19, 4.89, hd), Vector3(0.28, 0.18, d - wall), IRON)
		_box(g, rear, Vector3(0.147, 4.61, hd), Vector3(0.17, 0.17, d - wall), FLUE)
		for j in 5:
			_box(g, rear, Vector3(0.12, 4.74, 1.0 + j * hd * 0.44), Vector3(0.58, 0.66, 0.125), GRIME)
		_box(g, rear, Vector3(hw, 1.26, 0.042), Vector3(2 * hw, 0.21, 0.144), paint)
		for j in 4:
			_box(g, rear, Vector3(0.62 + j * 0.42, 2.37, 0.048), Vector3(0.12, 4.74, 0.187), FLUE if j == 2 else IRON)
	# A patched crossing from the entrance to the work bay. The lower
	# floor starts 6 cm above grade, upper storeys are flush at 0.
	var z := d * 0.12
	var end := w * 0.22 + 1.59
	var step := (end + hw - 0.58) / 9.0
	g.use("concrete")
	for i in 9:
		var x := -hw + 0.58 + (i + 0.5) * step
		var old := IRON.lerp(SLATE if title == "HAB BLOCK 7" else DUST, 0.21 + 0.065 * (i % 4))
		_box(g, pad, Vector3(x, -0.012, z), Vector3(step - 0.04, 0.037, 3.26), old)
		for side in [-1.0, 1.0]:
			_box(g, pad, Vector3(x, 0.003, z + side * 1.05), Vector3(step - 0.13, 0.016, 0.286), old.darkened(0.16))
			_box(g, pad, Vector3(x, 0.003, z + side * 1.454), Vector3(step - 0.08 - 0.22 * (i % 3), 0.016, 0.08),
				EDGE.lerp(old, (i % 5) * 0.14))
	# Grated drain on the landing side of the work lane. No raised cover.
	var drain_x := -hw + 4.08
	g.use("steel")
	_box(g, pad, Vector3(drain_x, 0.008, z), Vector3(0.49, 0.014, 3.48), GRIME)
	for j in 19:
		_box(g, pad, Vector3(drain_x, 0.013, z + (j - 9) * 0.175), Vector3(0.388, 0.016, 0.083), IRON if j % 5 else FLUE)
	if title != "ANVIL COURT":
		# Short worn strips mark the foot of the ramp.
		g.use("paint")
		for i in 7:
			_box(g, pad, Vector3(-hw + 3.52 + (i - 3) * 0.41, -0.02, -hd + 2.55),
				Vector3(0.232, 0.049, 3.7), EDGE.darkened((i % 3) * 0.14))


static func build(g, parent: Node3D, title: String, w: float, d: float, level: int, wall: float, framed: bool) -> void:
	if (level == 0 and title in ["HAB BLOCK 7", "WARDEN HOUSE"]) or (level == 1 and title == "ANVIL COURT"):
		_infill(g, w, d, level, wall, title)
	var west := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-w * 0.5 + wall * 0.5, 0, -d * 0.20))
	if level == 0 and title == "WARDEN HOUSE":
		_lamp(g, parent, west.translated_local(Vector3(-5.183, 0, 0)), 3.87, true)
	if level == 0:
		var door := Transform3D(Basis(), Vector3(w * 0.22, 0, (d + wall) * 0.5))
		_door(g, parent, door, title, framed)
		Entry.facade(g, door, title, w)
		if title == "RIVET TOWER":
			var mount := door.translated_local(Vector3(2.564, 3.746, 1.151))
			_box(g.use("steel"), mount, Vector3.ZERO, Vector3(0.331, 0.152, 0.319), IRON)
			_box(g, mount, Vector3(-0.146, -0.069, 0), Vector3(0.101, 0.124, 0.27), Color("d3b279"))
			_light(parent, mount.translated_local(Vector3(-0.244, -0.111, 0)), Vector3(-1, -0.641, -0.382), 3.24)
		if title == "HAB BLOCK 7":
			_lockers(g, west)
			_lamp(g, parent, west.translated_local(Vector3.LEFT * 2.716), 3.84, true)
		elif title in ["WARDEN HOUSE", "UNION HALL"]:
			_watch(g, west, title)
			_lamp(g, parent, west, 3.82)
		elif title == "CANTEEN":
			g.use("steel")
			_box(g, west, Vector3(0, 2.3, 0.05), Vector3(4.6, 2.2, 0.19), GRIME)
			_box(g, west, Vector3(0, 1.24, 0.13), Vector3(4.9, 0.15, 0.47), IRON)
			for slot in 7:
				_box(g, west, Vector3(0, 2.09 + slot * 0.19, 0.15), Vector3(4.43, 0.162, 0.086), OLIVE)
			_lamp(g, parent, west, 3.79)
	elif level == 1 and title == "ANVIL COURT":
		# Below the lowest sill. Leave the ramp well and firing line free.
		g.use("steel")
		_box(g, west, Vector3(0, 0.66, 0.064), Vector3(5.13, 1.21, 0.21), GRIME)
		for j in 6:
			_box(g, west, Vector3((j - 2.5) * 0.77, 0.64, 0.15), Vector3(0.72, 0.94, 0.21), FLUE if j % 2 else IRON)
			_box(g, west, Vector3((j - 2.5) * 0.77, 0.88, 0.262), Vector3(0.38, 0.09, 0.053), DUST)
		_box(g, west, Vector3(0, 1.28, 0.14), Vector3(5.26, 0.14, 0.46), OLIVE)
		var bench := west.translated_local(Vector3.LEFT * 4.905)
		_vise_floor(g, bench)
		_vise(g, bench)
		var mount := west.translated_local(Vector3(-2.496, 1.256, 0.438))
		_box(g, mount, Vector3.ZERO, Vector3(0.229, 0.134, 0.288), IRON)
		_box(g, mount, Vector3(-0.098, 0, 0), Vector3(0.122, 0.093, 0.257), Color("caa36f"))
		_light(parent, mount.translated_local(Vector3(-0.243, 0.121, 0.678)), Vector3(-1, -0.221, -0.276), 2.84)
