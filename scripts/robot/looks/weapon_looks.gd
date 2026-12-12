extends RefCounted
## Signature weapon models (see PartLooks). Pivot is the shoulder mount,
## forward is -Z; build() returns the muzzle / striking-end z like
## RobotBuilder._build_weapon. Combat, AI and sfx still read "model".

const B := preload("res://scripts/robot/robot_builder.gd")

const FWD := Vector3(PI / 2, 0, 0)   # cylinder axis along Z
const LOOKS: Array[String] = [
	"spade_arm",         # Scrap claw -> a real digging spade (Spade Claw)
	"rivet_gatling",     # Standard chaingun -> belt-fed six-barrel rivet gatling with hopper (Rivet Storm)
	"harpoon_gun",       # Standard sniper -> barbed harpoon on a cable drum (Hook Harpoon)
	"vls_box",           # Refined missile pod -> vertical launch box with hatches (Hailstorm Pod)
	"thunder_twin",      # Legendary cannon: twin over-under barrels, drum magazine (Thunderclap)
	"headsman_axe",      # Legendary cleaver: long haft, crescent blade, back spike (Headsman Axe)
	"triple_bore",       # Legendary drill: three counter-rotating bits on a turret (Mantle Bore)
	"bucket_wheel",      # Legendary drill: excavator bucket wheel (Tunnelmouth Excavator)
	"siege_mortar",      # Legendary howitzer: stubby siege mortar on a recoil sled (Bunkerbuster Howitzer)
	"slag_lance",        # Legendary prism: jousting lance with molten channels (Molten Lance)
	"grandmother_saw",   # Mystic chainsaw: twin-bar saw with a V-twin engine (The Grandmother Engine)
	"kiln_flamer",       # Mystic flamer: brick kiln barrel with tanks and a dragon nozzle (The Kiln Mother)
	"gavel",             # Mystic hammer: monumental judge's gavel with rune bands (Warden's Gavel)
	"split_rail",        # Mystic railgun: open split rails with floating coil rings (The Last Argument)
	"halo_coil",         # Mystic tesla: nine orbiting coil rings round a lightning core (Ninefold Halo)
]


static func build(look: String, pv: Node3D, ctx: Dictionary) -> float:
	var col: Color = ctx["col"]
	var anim: RobotAnim = ctx.get("anim")
	match look:
		"spade_arm": return _spade(pv, col)
		"rivet_gatling": return _rivet_gatling(pv, col, anim)
		"harpoon_gun": return _harpoon(pv, col)
		"vls_box": return _vls(pv, col)
		"thunder_twin": return _thunder(pv, col)
		"headsman_axe": return _axe(pv, col)
		"triple_bore": return _triple_bore(pv, col, anim)
		"bucket_wheel": return _bucket_wheel(pv, col, anim)
		"siege_mortar": return _mortar(pv, col)
		"slag_lance": return _slag_lance(pv, col)
		"grandmother_saw": return _grandmother(pv, col)
		"kiln_flamer": return _kiln(pv, col)
		"gavel": return _gavel(pv, col)
		"split_rail": return _split_rail(pv, col, anim)
		"halo_coil": return _halo_coil(pv, col, anim)
	return -1.0


static func _spade(pv: Node3D, col: Color) -> float:
	B.add_plate(pv, Vector3(0.2, 0.2, 0.3), Vector3(0, 0, -0.25), col, "primary")
	B.add_rod(pv, 0.045, 0.9, Vector3(0, 0, -0.75), FWD, Color(0.45, 0.32, 0.2))   # wooden shaft
	B.add_plate(pv, Vector3(0.1, 0.1, 0.08), Vector3(0, 0, -1.18), B.DARK, "trim")   # socket
	# Blade: wide steel plate tapering to a point, footrest lip on top.
	# Blade face is vertical so it reads side-on: broad scoop with a pointed tip.
	B.add_plate(pv, Vector3(0.04, 0.5, 0.44), Vector3(0, -0.02, -1.42), B.STEEL, "none")
	B.add_cone(pv, 0.25, 0.0, 0.24, Vector3(0, -0.02, -1.75), Vector3(-PI / 2, 0, PI / 4), B.STEEL, false, 4)
	for sy in [-1.0, 1.0]:   # rolled side lips
		B.add_rod(pv, 0.03, 0.44, Vector3(0.03, sy * 0.25, -1.42), FWD, B.STEEL)
	B.add_plate(pv, Vector3(0.06, 0.52, 0.06), Vector3(0, -0.02, -1.2), col.darkened(0.3), "secondary")   # footrest
	B.add_plate(pv, Vector3(0.05, 0.2, 0.26), Vector3(0.02, -0.12, -1.48), Color(0.4, 0.3, 0.22), "none")   # dirt smear
	return -1.8


static func _rivet_gatling(pv: Node3D, col: Color, anim: RobotAnim) -> float:
	B.add_plate(pv, Vector3(0.36, 0.34, 0.5), Vector3(0, 0, -0.25), col, "primary")
	var spin := B._joint(pv, "barrels", Vector3(0, 0, -0.5))
	for k in 6:
		var a := TAU * k / 6.0
		B.add_rod(spin, 0.035, 0.85, Vector3(cos(a) * 0.1, sin(a) * 0.1, -0.42), FWD, B.DARK)
	for z in [-0.1, -0.5, -0.82]:
		B.add_cone(spin, 0.15, 0.15, 0.05, Vector3(0, 0, z), FWD, col.darkened(0.3))
	if anim:
		anim.spinners.append({"node": spin, "axis": Vector3.FORWARD, "speed": 6.0})
	# Rivet hopper on top and the feed chute.
	B.add_plate(pv, Vector3(0.3, 0.26, 0.3), Vector3(0, 0.32, -0.15), B.HAZARD, "none")
	B.add_cone(pv, 0.16, 0.08, 0.14, Vector3(0, 0.52, -0.15), Vector3.ZERO, B.DARK)
	for k in 5:
		B.add_rod(pv, 0.02, 0.06, Vector3(-0.08 + k * 0.04, 0.48, -0.15), Vector3.ZERO, B.COPPER)   # rivets poking out
	B.add_strut(pv, Vector3(0, 0.2, -0.3), Vector3(0, 0.12, -0.5), 0.08, B.DARK)
	return -1.35


static func _harpoon(pv: Node3D, col: Color) -> float:
	B.add_plate(pv, Vector3(0.22, 0.24, 0.5), Vector3(0, 0, -0.25), col, "primary")
	B.add_rod(pv, 0.08, 0.9, Vector3(0, 0, -0.85), FWD, col.darkened(0.3))   # launch tube
	# Barbed harpoon head poking out of the muzzle.
	B.add_rod(pv, 0.025, 0.5, Vector3(0, 0, -1.4), FWD, B.STEEL)
	B.add_cone(pv, 0.07, 0.0, 0.22, Vector3(0, 0, -1.74), Vector3(-PI / 2, 0, 0), B.STEEL, false, 4)
	for k in 4:
		var a := TAU * k / 4.0
		B.add_strut(pv, Vector3(0, 0, -1.6), Vector3(cos(a) * 0.1, sin(a) * 0.1, -1.5), 0.025, B.STEEL)
	# Cable drum on the side with a cable running to the head.
	B.add_cylinder(pv, 0.16, 0.12, Vector3(0.2, -0.05, -0.35), Vector3(0, 0, PI / 2), B.DARK)
	B.add_torus(pv, 0.08, 0.15, Vector3(0.27, -0.05, -0.35), Vector3(0, 0, PI / 2), Color(0.6, 0.5, 0.3))
	B.add_strut(pv, Vector3(0.22, 0.08, -0.35), Vector3(0.04, 0.05, -1.3), 0.015, Color(0.6, 0.5, 0.3))
	B.add_plate(pv, Vector3(0.05, 0.14, 0.12), Vector3(0, -0.18, -0.3), B.DARK, "trim")   # grip
	return -1.85


static func _vls(pv: Node3D, col: Color) -> float:
	B.add_plate(pv, Vector3(0.6, 0.5, 0.7), Vector3(0, 0.15, -0.35), col, "primary")
	# 3x2 grid of hatches on the top, two popped open with missile noses.
	for i in 3:
		for j in 2:
			var c := Vector3(-0.19 + i * 0.19, 0.41, -0.18 - j * 0.34)
			B.add_plate(pv, Vector3(0.16, 0.03, 0.28), c, B.DARK, "trim")
			if (i + j) % 2 == 0:
				B.add_plate(pv, Vector3(0.16, 0.2, 0.02), c + Vector3(0, 0.1, 0.15), col.darkened(0.3), "secondary", Vector3(-0.3, 0, 0))
				B.add_cone(pv, 0.06, 0.0, 0.18, c + Vector3(0, 0.1, 0), Vector3.ZERO, Color(0.9, 0.9, 0.9))
				B.add_glow(pv, Vector3(0.1, 0.01, 0.2), c + Vector3(0, 0.02, 0), B.GLOW_FIRE, 2.0)
	for sx in [-1.0, 1.0]:   # blast vents on the sides
		for k in 3:
			B.add_plate(pv, Vector3(0.02, 0.06, 0.5), Vector3(sx * 0.31, 0.05 + k * 0.1, -0.35), B.DARK, "trim")
	B.add_plate(pv, Vector3(0.2, 0.1, 0.02), Vector3(0, 0.2, -0.71), B.HAZARD, "none")
	return -0.75


static func _thunder(pv: Node3D, col: Color) -> float:
	B.add_plate(pv, Vector3(0.46, 0.6, 0.6), Vector3(0, 0.05, -0.25), col, "primary")
	for y in [0.2, -0.12]:
		B.add_rod(pv, 0.12, 1.35, Vector3(0, y, -1.05), FWD, Color(0.25, 0.25, 0.27))
		B.add_cone(pv, 0.19, 0.15, 0.3, Vector3(0, y, -1.75), FWD, B.DARK, false, 8)   # bell mouths
		for k in 3:
			B.add_torus(pv, 0.12, 0.15, Vector3(0, y, -0.75 - k * 0.3), FWD, B.GOLD)
	# Drum magazine on the side.
	B.add_cylinder(pv, 0.28, 0.2, Vector3(0.33, 0.04, -0.35), Vector3(0, 0, PI / 2), col.darkened(0.3))
	B.add_torus(pv, 0.2, 0.28, Vector3(0.44, 0.04, -0.35), Vector3(0, 0, PI / 2), B.GOLD)
	# Lightning-bolt fin on top.
	B.add_plate(pv, Vector3(0.04, 0.24, 0.3), Vector3(0, 0.45, -0.35), B.GOLD, "none", Vector3(0.6, 0, 0))
	B.add_plate(pv, Vector3(0.04, 0.2, 0.26), Vector3(0, 0.55, -0.55), B.GOLD, "none", Vector3(-0.6, 0, 0))
	return -1.9


static func _axe(pv: Node3D, col: Color) -> float:
	B.add_rod(pv, 0.05, 1.5, Vector3(0, 0, -0.85), FWD, Color(0.25, 0.18, 0.12))   # long haft
	for k in 5:
		B.add_torus(pv, 0.045, 0.065, Vector3(0, 0, -0.25 - k * 0.07), FWD, B.GOLD)   # grip bands
	# Crescent blade: a fan of broad plates hanging below the haft, steel edge on the rim.
	for k in 5:
		var a := -0.9 + k * 0.45
		var c := Vector3(0, -0.3 - cos(a) * 0.12, -1.35 + sin(a) * 0.36)
		B.add_plate(pv, Vector3(0.05, 0.42, 0.26), c, col if k % 2 == 0 else col.lightened(0.1), "primary", Vector3(a, 0, 0))
		B.add_plate(pv, Vector3(0.06, 0.06, 0.27), c + Vector3(0, -0.22, 0).rotated(Vector3.RIGHT, a), B.STEEL, "none", Vector3(a, 0, 0))
	B.add_plate(pv, Vector3(0.08, 0.2, 0.3), Vector3(0, -0.08, -1.35), B.GOLD, "none")   # collar
	B.add_cone(pv, 0.05, 0.0, 0.35, Vector3(0, 0.2, -1.35), Vector3.ZERO, B.DARK, false, 4)   # back spike
	B.add_cone(pv, 0.05, 0.0, 0.2, Vector3(0, 0, -1.7), Vector3(-PI / 2, 0, 0), B.STEEL, false, 4)   # top spike
	return -1.8


static func _triple_bore(pv: Node3D, col: Color, anim: RobotAnim) -> float:
	B.add_cylinder(pv, 0.3, 0.45, Vector3(0, 0, -0.35), FWD, col).set_meta("paint_role", "primary")
	B.add_torus(pv, 0.28, 0.33, Vector3(0, 0, -0.58), FWD, B.DARK)
	for k in 3:
		var a := TAU * k / 3.0 + PI / 2
		var c := Vector3(cos(a) * 0.17, sin(a) * 0.17, -1.0)
		var bit := B._joint(pv, "drill_bit", c)
		B.add_cone(bit, 0.13, 0.0, 0.75, Vector3.ZERO, Vector3(-PI / 2, 0, 0), B.STEEL)
		for j in 3:
			var fl := B.add_plate(bit, Vector3(0.03, 0.02, 0.12), Vector3(cos(j * 2.1) * (0.1 - j * 0.03), sin(j * 2.1) * (0.1 - j * 0.03), 0.2 - j * 0.18), Color(0.5, 0.5, 0.52), "none")
			fl.rotation.z = j * 2.1
		if anim:
			anim.spinners.append({"node": bit, "axis": Vector3.FORWARD, "speed": 4.0 * (1.0 if k % 2 == 0 else -1.0)})
	for k in 6:
		var a := TAU * k / 6.0
		B.add_plate(pv, Vector3(0.05, 0.05, 0.3), Vector3(cos(a) * 0.31, sin(a) * 0.31, -0.32), B.GOLD, "none")
	return -1.4


static func _bucket_wheel(pv: Node3D, col: Color, anim: RobotAnim) -> float:
	B.add_plate(pv, Vector3(0.18, 0.18, 1.0), Vector3(0, 0, -0.6), col, "primary")   # boom
	B.add_strut(pv, Vector3(0, 0.1, -0.2), Vector3(0, 0.3, -0.9), 0.06, B.DARK)
	var wheel := B._joint(pv, "bucket_wheel", Vector3(0, 0, -1.25))
	B.add_torus(wheel, 0.38, 0.44, Vector3.ZERO, Vector3(0, 0, PI / 2), col.darkened(0.2))
	B.add_rod(wheel, 0.08, 0.3, Vector3.ZERO, Vector3(0, 0, PI / 2), B.DARK)
	for k in 8:
		var a := TAU * k / 8.0
		var p := Vector3(0, sin(a) * 0.46, cos(a) * 0.46)
		B.add_strut(wheel, Vector3.ZERO, p * 0.8, 0.04, B.DARK)
		var bucket := B.add_plate(wheel, Vector3(0.26, 0.14, 0.18), p, B.HAZARD, "none")
		bucket.rotation = Vector3(-a, 0, 0)
		B.add_cone(wheel, 0.03, 0.0, 0.08, p * 1.18, Vector3(-a + PI / 2, 0, 0), B.STEEL, false, 4)   # teeth
	if anim:
		anim.spinners.append({"node": wheel, "axis": Vector3.RIGHT, "speed": -2.5})
	return -1.7


static func _mortar(pv: Node3D, col: Color) -> float:
	# Recoil sled with rails, a stubby fat tube angled up.
	B.add_plate(pv, Vector3(0.5, 0.14, 0.9), Vector3(0, -0.2, -0.5), B.DARK, "trim")
	for sx in [-1.0, 1.0]:
		B.add_rod(pv, 0.04, 0.9, Vector3(sx * 0.2, -0.1, -0.5), FWD, B.STEEL)
	var tube_c := Vector3(0, 0.12, -0.7)
	B.add_cylinder(pv, 0.3, 0.9, tube_c, Vector3(PI / 2 - 0.45, 0, 0), col).set_meta("paint_role", "primary")
	var axis := Vector3(0, sin(0.45), -cos(0.45))
	B.add_torus(pv, 0.3, 0.36, tube_c + axis * 0.45, Vector3(PI / 2 - 0.45, 0, 0), B.DARK)
	B.add_torus(pv, 0.3, 0.35, tube_c, Vector3(PI / 2 - 0.45, 0, 0), B.GOLD)
	B.add_cone(pv, 0.24, 0.24, 0.02, tube_c + axis * 0.46, Vector3(PI / 2 - 0.45, 0, 0), Color(0.05, 0.05, 0.05))
	for sx in [-1.0, 1.0]:   # trunnions and recoil springs
		B.add_rod(pv, 0.08, 0.1, tube_c + Vector3(sx * 0.33, 0, 0), Vector3(0, 0, PI / 2), B.DARK)
		B.add_rod(pv, 0.05, 0.45, Vector3(sx * 0.22, -0.05, -0.2), FWD, B.COPPER)
	B.add_plate(pv, Vector3(0.18, 0.18, 0.18), Vector3(0, 0.05, -0.15), B.HAZARD, "none")   # shell crate
	return -1.1


static func _slag_lance(pv: Node3D, col: Color) -> float:
	B.add_cone(pv, 0.3, 0.12, 0.3, Vector3(0, 0, -0.35), FWD, col)   # vamplate guard
	B.add_cone(pv, 0.2, 0.0, 1.5, Vector3(0, 0, -1.25), Vector3(-PI / 2, 0, 0), col.darkened(0.2), false, 8)
	for k in 4:   # molten channels spiralling down the lance
		var a := TAU * k / 4.0
		for j in 4:
			var t := 0.15 + j * 0.2
			var r := 0.2 * (1.0 - t) + 0.02
			B.add_glow(pv, Vector3(0.025, 0.025, 0.16), Vector3(cos(a + j * 0.5) * r, sin(a + j * 0.5) * r, -0.6 - t * 1.0), B.GLOW_FIRE, 3.0)
	B.add_sphere(pv, 0.06, Vector3(0, -0.1, -1.0), Color(1.0, 0.45, 0.1), true)   # drip
	B.add_torus(pv, 0.12, 0.15, Vector3(0, 0, -0.55), FWD, B.GOLD)
	return -2.0


static func _grandmother(pv: Node3D, col: Color) -> float:
	# V-twin engine block with two cylinders, exhausts, pull handles.
	B.add_plate(pv, Vector3(0.42, 0.4, 0.5), Vector3(0, 0, -0.3), col, "primary")
	for sx in [-1.0, 1.0]:
		B.add_cylinder(pv, 0.1, 0.3, Vector3(sx * 0.15, 0.3, -0.3), Vector3(0, 0, -sx * 0.5), B.DARK)
		for k in 4:
			B.add_torus(pv, 0.1, 0.14, Vector3(sx * (0.1 + k * 0.03), 0.22 + k * 0.05, -0.3), Vector3(0, 0, -sx * 0.5), B.DARK)
		B.add_rod(pv, 0.035, 0.3, Vector3(sx * 0.24, 0.12, 0.0), Vector3(0.4, 0, 0), B.STEEL)
	# Two parallel bars with teeth, splayed slightly.
	for sx in [-1.0, 1.0]:
		var x: float = sx * 0.12
		B.add_plate(pv, Vector3(0.04, 0.24, 1.4), Vector3(x, 0, -1.2), B.STEEL, "none", Vector3(0, sx * 0.04, 0))
		for ey in [-0.13, 0.13]:
			for k in 12:
				B.add_plate(pv, Vector3(0.06, 0.04, 0.04), Vector3(x - sx * k * 0.004, ey + signf(ey) * 0.03, -0.56 - k * 0.11), Color(0.6, 0.15, 0.15), "none")
	B.add_plate(pv, Vector3(0.36, 0.05, 0.08), Vector3(0, 0, -1.92), B.DARK, "trim")   # nose bridge
	B.add_sphere(pv, 0.05, Vector3(0, 0.3, -0.05), Color(1.0, 0.15, 0.2), true)   # ember eye
	return -1.95


static func _kiln(pv: Node3D, col: Color) -> float:
	# Squat brick kiln barrel with a fire window, two fuel tanks below.
	B.add_cylinder(pv, 0.26, 0.7, Vector3(0, 0, -0.5), FWD, col).set_meta("paint_role", "primary")
	for k in 4:
		for j in 6:
			var a := TAU * j / 6.0 + k * 0.5
			B.add_plate(pv, Vector3(0.1, 0.03, 0.15), Vector3(cos(a) * 0.27, sin(a) * 0.27, -0.25 - k * 0.17), col.darkened(0.3), "secondary",
				Vector3(0, 0, a + PI / 2))
	B.add_glow(pv, Vector3(0.18, 0.12, 0.02), Vector3(0, 0.1, -0.5 + 0.0) + Vector3(0, 0.15, 0), B.GLOW_FIRE, 3.5)   # fire window
	for sx in [-1.0, 1.0]:
		B.add_cylinder(pv, 0.09, 0.5, Vector3(sx * 0.17, -0.3, -0.35), FWD, Color(0.55, 0.15, 0.1))
		B.add_rod(pv, 0.03, 0.2, Vector3(sx * 0.17, -0.2, -0.1), Vector3.ZERO, B.COPPER)
	# Dragon-head nozzle: snout cone, jaw plates, horns.
	B.add_cone(pv, 0.2, 0.1, 0.35, Vector3(0, 0, -1.02), FWD, B.DARK, false, 6)
	B.add_plate(pv, Vector3(0.22, 0.05, 0.3), Vector3(0, -0.12, -1.12), B.DARK, "trim", Vector3(0.3, 0, 0))
	for sx in [-1.0, 1.0]:
		B.add_cone(pv, 0.04, 0.0, 0.3, Vector3(sx * 0.12, 0.16, -0.9), Vector3(0.9, 0, -sx * 0.4), B.GOLD)
		B.add_sphere(pv, 0.03, Vector3(sx * 0.09, 0.08, -1.08), Color(1.0, 0.2, 0.1), true)
	B.add_cone(pv, 0.06, 0.08, 0.04, Vector3(0, 0, -1.2), FWD, B.GLOW_FIRE, true)
	return -1.22


static func _gavel(pv: Node3D, col: Color) -> float:
	B.add_rod(pv, 0.06, 1.0, Vector3(0, 0, -0.6), FWD, Color(0.3, 0.18, 0.1))
	B.add_sphere(pv, 0.08, Vector3(0, 0, -0.12), B.GOLD)   # pommel
	# Barrel-shaped head, crossways, with rune bands and gold caps.
	var head_c := Vector3(0, 0, -1.25)
	B.add_cylinder(pv, 0.26, 0.9, head_c, Vector3(0, 0, PI / 2), col).set_meta("paint_role", "primary")
	for sx in [-1.0, 1.0]:
		B.add_cylinder(pv, 0.3, 0.08, head_c + Vector3(sx * 0.45, 0, 0), Vector3(0, 0, PI / 2), B.GOLD)
		B.add_cylinder(pv, 0.22, 0.04, head_c + Vector3(sx * 0.5, 0, 0), Vector3(0, 0, PI / 2), Color(0.95, 0.15, 0.2))
	for k in 3:
		B.add_torus(pv, 0.26, 0.28, head_c + Vector3(-0.2 + k * 0.2, 0, 0), Vector3(0, 0, PI / 2), Color(1.0, 0.2, 0.25), true)
	B.add_cone(pv, 0.1, 0.0, 0.25, head_c + Vector3(0, 0.3, 0), Vector3.ZERO, B.GOLD, false, 4)   # crown spike
	return -1.5


static func _split_rail(pv: Node3D, col: Color, anim: RobotAnim) -> float:
	B.add_plate(pv, Vector3(0.3, 0.34, 0.55), Vector3(0, 0, -0.25), col, "primary")
	# Two rails that fork apart toward the muzzle with a red arc between.
	for sx in [-1.0, 1.0]:
		B.add_plate(pv, Vector3(0.08, 0.22, 1.7), Vector3(sx * 0.14, 0, -1.25), col.darkened(0.25), "secondary", Vector3(0, -sx * 0.05, 0))
		B.add_plate(pv, Vector3(0.03, 0.26, 1.6), Vector3(sx * 0.1, 0, -1.25), B.STEEL, "none", Vector3(0, -sx * 0.05, 0))
	B.add_glow(pv, Vector3(0.05, 0.05, 1.6), Vector3(0, 0, -1.25), Color(1.0, 0.15, 0.2), 3.0)
	# Floating coil rings that spin, spaced along the rails.
	for k in 4:
		var ring := B._joint(pv, "coil", Vector3(0, 0, -0.7 - k * 0.38))
		B.add_torus(ring, 0.26 + k * 0.02, 0.3 + k * 0.02, Vector3.ZERO, FWD, Color(1.0, 0.2, 0.25), true)
		for j in 3:
			var a := TAU * j / 3.0
			B.add_plate(ring, Vector3(0.05, 0.05, 0.05), Vector3(cos(a) * 0.3, sin(a) * 0.3, 0), B.GOLD, "none")
		if anim:
			anim.spinners.append({"node": ring, "axis": Vector3.FORWARD, "speed": 2.0 * (1.0 if k % 2 == 0 else -1.0)})
	return -2.1


static func _halo_coil(pv: Node3D, col: Color, anim: RobotAnim) -> float:
	B.add_plate(pv, Vector3(0.26, 0.26, 0.35), Vector3(0, 0, -0.22), col, "primary")
	B.add_rod(pv, 0.05, 0.6, Vector3(0, 0, -0.7), FWD, B.DARK)
	var core := Vector3(0, 0, -1.1)
	B.add_sphere(pv, 0.13, core, Color(1.0, 0.35, 0.4), true)
	# Nine coil rings on three tilted orbits, three each, all spinning.
	for o in 3:
		var orbit := B._joint(pv, "orbit", core)
		orbit.rotation = Vector3(0.6 * o, 0.9 * o, 0)
		for k in 3:
			var a := TAU * k / 3.0
			var p := Vector3(cos(a) * 0.36, sin(a) * 0.36, 0)
			B.add_torus(orbit, 0.05, 0.08, p, Vector3(0, 0, a), B.COPPER)
			B.add_sphere(orbit, 0.03, p, Color(1.0, 0.3, 0.35), true)
		B.add_torus(orbit, 0.35, 0.365, Vector3.ZERO, Vector3.ZERO, Color(1.0, 0.25, 0.3), true)
		if anim:
			anim.spinners.append({"node": orbit, "axis": Vector3.UP, "speed": 1.5 + o * 0.7})
	for k in 4:   # arc spikes
		var a := TAU * k / 4.0
		B.add_glow(pv, Vector3(0.015, 0.015, 0.2), core + Vector3(cos(a) * 0.15, sin(a) * 0.15, 0.1), Color(1.0, 0.5, 0.55), 3.0)
	return -1.3
