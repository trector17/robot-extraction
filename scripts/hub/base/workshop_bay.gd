extends RefCounted
## South wall services between the workbench (ends at x 8.8) and the bed
## (starts at x 11.9). Leave the entire opening and the Wanted notice faces
## free. The housing does not own or reposition any district model.

const Finish := preload("res://scripts/hub/visual/hub_finish.gd")
const CENTER := 10.35
# Rear of the tool cabinet, 1 mm clear of the slotted rails below.
const CASE_MOUNT := Vector3(CENTER, 1.12, 35.789)
const FRAME := Color("435064")
const CORE := Color("202735")
const METAL := Color("99a1a9")
const CYAN := Color("77c2d2")
const AMBER := Color("e59a43")
const FRONT := Vector3(PI / 2, 0, 0)


static func build(parent: Node3D) -> void:
	_frame(parent)
	_mat(parent)
	_board_surround(parent)
	_service_courses(parent)
	_terminal_panels(parent)


static func _frame(parent: Node3D) -> void:
	var f := Finish.new()
	# The mounting plane sits behind the 2.783 m x 1.732 m case envelope.
	# A dark back and flush slotted strips are visible if it is unoccupied.
	f.box(Vector3(2.844, 1.852, 0.005), Vector3(0, 1.985, 35.797), FRAME, Vector3.ZERO, "corrugated")
	for y in [1.337, 1.943, 2.542]:
		f.box(Vector3(2.818, 0.112, 0.003), Vector3(0, y, 35.793), METAL)
		for j in 15:
			f.box(Vector3(0.122, 0.052, 0.002), Vector3(-1.261 + j * 0.18, y, 35.791), CORE)
	# The two uprights fit the narrow bay. Keep the cyan floor strip visible.
	for x in [-1.476, 1.476]:
		f.box(Vector3(0.116, 3.735, 0.29), Vector3(x, 2.054, 35.664), FRAME)
		f.box(Vector3(0.041, 2.267, 0.043), Vector3(x, 1.989, 35.502), AMBER)
		for y in [0.313, 0.941, 3.064, 3.78]:
			f.cyl(0.043, 0.053, Vector3(x, y, 35.512), METAL, FRONT)
	f.box(Vector3(2.871, 0.783, 0.263), Vector3(0, 0.608, 35.662), CORE)
	for i in 5:
		var x := (i - 2) * 0.555
		f.box(Vector3(0.513, 0.574, 0.17), Vector3(x, 0.609, 35.498), FRAME.lightened(0.034 * (i % 3)))
		f.box(Vector3(0.315, 0.104, 0.023), Vector3(x, 0.742, 35.406), CORE)
		f.box(Vector3(0.246, 0.035, 0.052), Vector3(x, 0.74, 35.376), METAL)
		f.box(Vector3(0.162, 0.061, 0.028), Vector3(x + 0.115, 0.447, 35.396),
			AMBER if i % 2 else CYAN, Vector3.ZERO, "lamp")
	f.box(Vector3(2.92, 0.097, 0.493), Vector3(0, 1.004, 35.55), METAL)
	f.box(Vector3(2.91, 0.032, 0.041), Vector3(0, 0.998, 35.291), AMBER)
	# Steel header, fume grille, twin dials and a diffuse task strip.
	f.box(Vector3(2.87, 0.984, 0.25), Vector3(0, 3.429, 35.664), CORE)
	for i in 6:
		f.box(Vector3(1.417, 0.049, 0.114), Vector3(-0.55, 3.289 + 0.088 * i, 35.483),
			METAL, Vector3(-0.36, 0, 0))
	for x in [0.597, 1.087]:
		f.cyl(0.212, 0.089, Vector3(x, 3.519, 35.498), METAL, FRONT)
		f.cyl(0.17, 0.05, Vector3(x, 3.519, 35.442), Color("acd6d4"), FRONT, "lamp")
		f.box(Vector3(0.025, 0.137, 0.035), Vector3(x + 0.021, 3.567, 35.406),
			CORE, Vector3(0, 0, x * 1.85 - 1.62))
	f.box(Vector3(2.945, 0.171, 0.49), Vector3(0, 3.079, 35.549), FRAME)
	f.box(Vector3(2.649, 0.064, 0.083), Vector3(0, 3.029, 35.294), CYAN, Vector3.ZERO, "lamp")
	f.build(parent, "WorkshopServiceBay").position.x = CENTER
	# The task strip also lights the slotted back if the case is absent.
	var task := Hub.light(parent, Vector3(CENTER, 2.76, 34.64), Color("fff0d6"), 0.96, 3.35)
	task.name = "ServiceTaskLamp"
	task.light_specular = 0.015
	task.shadow_enabled = false


static func _mat(parent: Node3D) -> void:
	var f := Finish.new()
	# A ribbed, scuffed mat over the high-gloss floor, stopping before
	# the station footprints and the optional home planner rugs.
	f.paving(Rect2(4.57, 32.366, 7.106, 2.106), 0.04, CORE, "rubber")
	for i in 5:
		var x := 4.651 + i * 1.395
		f.paving(Rect2(x, 32.45, 1.351, 1.92), 0.044, FRAME, "rubber")
		for j in 11:
			var wear := ((i * 3 + j) % 5) * 0.07
			var tint := CORE.lerp(METAL, 0.095 + 0.17 * wear)
			f.paving(Rect2(x + 0.048 + wear, 32.562 + j * 0.159, 1.208 - wear, 0.064), 0.049, tint, "rubber")
	for z in [32.458, 34.268]:
		for i in 24:
			if i == 7 or i == 16:
				continue
			f.paving(Rect2(4.698 + i * 0.287, z, 0.261 - i % 4 * 0.02, 0.066), 0.048,
				AMBER.darkened(0.079 * ((3 * i) % 5)), "paint")
	f.build(parent, "WorkshopMat")


static func _board_surround(parent: Node3D) -> void:
	# Outside the full 7.6 m notice area and its raised header. No geometry
	# touches the three posters, the centre text, or the nearby poster socket.
	var f := Finish.new()
	for x in [-3.898, 3.898]:
		f.box(Vector3(0.152, 4.24, 0.165), Vector3(x, 2.785, 35.702), FRAME)
		for y in [0.834, 1.812, 3.392, 4.213, 4.764]:
			f.cyl(0.053, 0.047, Vector3(x, y, 35.602), METAL, FRONT)
	f.box(Vector3(7.96, 0.14, 0.23), Vector3(0, 0.698, 35.681), FRAME)
	f.box(Vector3(7.96, 0.18, 0.18), Vector3(0, 4.992, 35.696), FRAME)
	for x in [-2.944, 2.944]:
		f.box(Vector3(1.362, 0.029, 0.021), Vector3(x, 0.709, 35.561), AMBER, Vector3.ZERO, "lamp")
	f.build(parent, "NoticeSurround")


## Shallow courses sit behind the workbench, desk and bed envelopes and
## terminate before the mirror, north window and notice board. Clamped
## conduits only cross the high strip of wall above the fixtures.
static func _service_courses(parent: Node3D) -> void:
	var f := Finish.new()
	for part in [Vector2(4.16, 8.786), Vector2(11.915, 13.629)]:
		var count := maxi(1, roundi((part.y - part.x) / 1.52))
		var width: float = (part.y - part.x) / count
		for col in count:
			var x: float = part.x + (col + 0.5) * width
			for row in 3:
				var y := 0.86 + 1.337 * row
				var color := FRAME.lightened(0.102 + 0.042 * ((row * 2 + col) % 3))
				f.box(Vector3(width - 0.043, 1.292, 0.024), Vector3(x, y, 35.782), color, Vector3.ZERO, "concrete")
				for dx in [-1, 1]:
					var pin := Vector3(x + dx * (width * 0.5 - 0.108), y + 0.54, 35.766)
					f.cyl(0.034, 0.012, pin, METAL, FRONT)
			f.box(Vector3(width - 0.15, 0.1, 0.032), Vector3(x, 3.262, 35.773), CORE)
	# These sit above the built-in cabinets, clear of the trophy display
	# and the opening onto the Plaza, on both sides of the room.
	for z in [35.65, 12.35]:
		var press: float = -1 if z > 24 else 1
		f.box(Vector3(9.53, 0.762, 0.202), Vector3(8.892, 4.694, z), CORE)
		for i in 3:
			f.cyl(0.079, 9.314, Vector3(8.892, 4.488 + 0.207 * i, z + press * 0.141),
				METAL if i != 1 else AMBER.darkened(0.27), Vector3(0, 0, PI * 0.5))
		for i in 7:
			f.box(Vector3(0.141, 0.643, 0.12), Vector3(4.423 + i * 1.479, 4.699, z + press * 0.208), FRAME.lightened(0.185))
		f.box(Vector3(9.54, 0.096, 0.39), Vector3(8.892, 4.273, z), METAL)
	f.build(parent, "WorkshopCourses")


static func _terminal_panels(parent: Node3D) -> void:
	var f := Finish.new()
	# Two panel courses stop short of the rig and turntable rings. The
	# center strip of floor stays open and accepts all planner rug options.
	for center in [Vector2(-6, 26), Vector2(5, 25)]:
		for i in 4:
			for j in 4:
				if i in [1, 2] and j in [1, 2]:
					continue
				var p: Vector2 = center + Vector2(i - 2, j - 2) * 1.217
				var rect := Rect2(p, Vector2.ONE * 1.217).grow(-0.016)
				var tint := FRAME.darkened(0.052 * ((i + j * 3) % 4))
				f.paving(rect, 0.033, tint, "concrete")
				if (i == 0 or i == 3) and (j == 0 or j == 3):
					var x: float = rect.position.x + (0.111 if i == 0 else 0.808)
					var z: float = rect.position.y + (0.122 if j == 0 else 1.011)
					f.paving(Rect2(x, z, 0.264, 0.055), 0.037, CYAN if center.x < 0 else AMBER, "paint")
	f.build(parent, "TerminalPanels")
