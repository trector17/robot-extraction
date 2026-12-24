extends RefCounted
## The service wall sits between the two rear posts. Keep the equipment shallow
## enough that the pilot can reach the wall, and leave all station footprints free.

const Finish := preload("res://scripts/hub/visual/hub_finish.gd")
const FRAME := Color("283138")
const EDGE := Color("80858a")
const INSET := Color("11171d")
const ENAMEL := Color("316271")
const OCHRE := Color("ca8b2f")
const CORD := Color("c35c29")


static func build(room: Node3D) -> void:
	var f := Finish.new()
	_drawers(f)
	_air_station(f)
	_wall_services(f)
	_lane_wear(f)
	f.build(room, "ServiceWall")
	_ceiling(room)


static func _drawers(f: Finish) -> void:
	# The lip of the recess projects past the tool faces. No standing furniture.
	f.box(Vector3(3.32, 2.41, 0.08), Vector3(-24, 1.54, 35.63), INSET)
	for x in [-25.67, -22.33]:
		f.box(Vector3(0.1, 2.52, 0.17), Vector3(x, 1.55, 35.58), FRAME)
		f.box(Vector3(0.04, 2.4, 0.024), Vector3(x, 1.55, 35.48), EDGE)
	for y in [0.34, 1.18, 2.75]:
		f.box(Vector3(3.46, 0.1, 0.2), Vector3(-24, y, 35.55), FRAME)
		f.box(Vector3(3.39, 0.042, 0.025), Vector3(-24, y + 0.02, 35.44), EDGE)
	for col in 4:
		var x := -25.2 + col * 0.8
		for row in 3:
			var y := 0.51 + row * 0.25
			f.box(Vector3(0.765, 0.225, 0.075), Vector3(x, y, 35.55), ENAMEL if col != 1 else FRAME)
			f.box(Vector3(0.53, 0.032, 0.036), Vector3(x, y + 0.05, 35.5), EDGE)
			f.box(Vector3(0.09, 0.035, 0.01), Vector3(x + 0.27, y - 0.05, 35.5), OCHRE)
	for i in 6:
		var x := -25.36 + i * 0.22
		var h := 0.35 + i * 0.095
		f.box(Vector3(0.056, h, 0.046), Vector3(x, 2.36 - h / 2, 35.545), EDGE)
		for side in [-1.0, 1.0]:
			f.box(Vector3(0.044, 0.13, 0.046), Vector3(x + side * 0.05, 2.37, 35.545), EDGE)
		f.box(Vector3(0.068, 0.16, 0.052), Vector3(x, 2.4 - h, 35.54), CORD if i % 2 else OCHRE)
	# Task lamp and a perforated drip tray just below the reel.
	f.box(Vector3(1.93, 0.055, 0.07), Vector3(-24.59, 2.68, 35.49), Color("e0c593"), Vector3.ZERO, "lamp")
	f.box(Vector3(0.94, 0.055, 0.2), Vector3(-22.98, 1.27, 35.53), INSET)
	for i in 10:
		f.box(Vector3(0.044, 0.016, 0.18), Vector3(-23.39 + 0.09 * i, 1.303, 35.53), EDGE)


static func _air_station(f: Finish) -> void:
	var axis := Vector3(PI / 2, 0, 0)
	var center := Vector3(-23.1, 2.0, 35.545)
	f.cyl(0.479, 0.075, center, FRAME, axis)
	f.cyl(0.14, 0.146, center, EDGE, axis)
	f.cyl(0.093, 0.16, center, INSET, axis)
	# Wind one continuous hose around the spool before dropping to its clip.
	var p := center + Vector3(0.19, 0, -0.062)
	for i in range(1, 65):
		var t := float(i) / 64
		var next := center + Vector3(cos(TAU * 4 * t), sin(TAU * 4 * t), 0) * (0.19 + t * 0.22)
		next.z -= 0.062
		f.beam(p, next, 0.046, CORD, "rubber")
		p = next
	f.beam(p, p + Vector3.DOWN * 0.56, 0.046, CORD, "rubber")
	f.cyl(0.043, 0.15, p + Vector3.DOWN * 0.56, EDGE)
	f.box(Vector3(0.14, 0.07, 0.1), p + Vector3(0, -0.48, 0.02), OCHRE)


static func _wall_services(f: Finish) -> void:
	# The existing tray carries a supply line past the service wall. Use the
	# unused upper bays for a filter bank, including on the reverse view.
	for z in [12.34, 35.66]:
		var face := 1.0 if z < 24.0 else -1.0
		for x in [-28.0, -20.0]:
			f.box(Vector3(2.92, 1.24, 0.13), Vector3(x, 4.09, z), FRAME)
			for bay in [-0.68, 0.68]:
				f.box(Vector3(1.25, 1.05, 0.05), Vector3(x + bay, 4.09, z + face * 0.077), INSET)
				for i in 6:
					f.box(Vector3(1.16, 0.055, 0.085), Vector3(x + bay, 3.69 + i * 0.16, z + face * 0.124),
							EDGE, Vector3(face * 0.44, 0, 0), "steel")
			f.box(Vector3(0.18, 0.07, 0.016), Vector3(x, 3.54, z + face * 0.079), OCHRE)
	for x in [-25.36, -25.24]:
		f.beam(Vector3(x, 5.2, 35.48), Vector3(x, 2.77, 35.48), 0.053, EDGE)
	for y in [3.13, 3.74, 4.96]:
		f.box(Vector3(0.29, 0.08, 0.19), Vector3(-25.3, y, 35.55), FRAME)


static func _lane_wear(f: Finish) -> void:
	# Short wheel marks feather off the yellow edges. No random number stream.
	for x in [-27.25, -20.75]:
		for i in 14:
			var z := 21.65 + i * 0.43
			var offset := 0.054 * sin(i * 5 + x)
			f.paving(Rect2(x - 0.044 + offset, z, 0.056, 0.036 + (i % 5) * 0.028), 0.039, FRAME, "rubber")
			if i % 4 == 0:
				f.paving(Rect2(x + 0.18, z, 0.068, 0.52), 0.033, Color("37383c"), "rubber")


static func _ceiling(room: Node3D) -> void:
	var f := Finish.new()
	# Split each glaring strip into lensed fixtures. The two existing room
	# lights continue to do the illumination, including on the low preset.
	for x in [-31.0, -26.0, -21.0, -16.5]:
		for i in 6:
			var z := 14.65 + 3.72 * i
			f.box(Vector3(0.44, 0.1, 3.46), Vector3(x, 6.412, z), FRAME)
			f.box(Vector3(0.235, 0.02, 3.17), Vector3(x, 6.352, z), Color("cbd7de"), Vector3.ZERO, "lamp")
			for side in [-1.0, 1.0]:
				f.box(Vector3(0.034, 0.13, 3.42), Vector3(x + side * 0.19, 6.4, z), EDGE)
				f.box(Vector3(0.32, 0.04, 0.044), Vector3(x, 6.34, z + side * 1.12), FRAME)
	f.build(room, "GantryLights")
