extends RefCounted
## Signature locomotion models (see PartLooks). Pivot origin is at ground
## level under the chassis, forward is -Z; the chassis sits at leg_h.
## Joints are registered with RobotAnim so they still walk / spin / bob.

const B := preload("res://scripts/robot/robot_builder.gd")

const LOOKS: Array[String] = [
	"rover_bogies",   # Scrap wheels: six small wheels on rocker bogies (Cartwheel Bogies)
	"stompers",       # Standard biped: stubby elephant legs, round stump feet (Slag Walkers)
	"digitigrade",    # Refined biped: reverse-jointed runner legs with toe claws (Lynx Runners)
	"drift_pods",     # Legendary hover: four ring-thruster pods on outriggers (Drift Lifter)
	"ghost_skids",    # Legendary hover: twin blade runners over light sheets (Phantom Skids)
	"aurora_rings",   # Mystic hover: floating counter-spun light rings round a spindle (Aurora Glide)
	"titan_hooves",   # Mystic quad: armoured reverse-knee quad with hoof plates and horns (Titan Stride)
	# More Parts (2026-12-19):
	"inline_skates",  # Scrap wheels: two long skate rails, four inline wheels each (Skate Casters)
	"pogo_springs",   # Standard biped: straight struts in fat coil springs on round pads (Pogo Struts)
	"centipede",      # Refined spider: segmented belly on eight short legs (Centipede Rig)
	"grasshopper",    # Elite jets: huge folded hind jumping legs, small forelegs (Grasshopper Jacks)
	"dozer_blade",    # Elite treads: wide twin tracks pushing a front dozer blade (Bulldozer Tracks)
	"mantis",         # Legendary spider: four stilt legs and two raised scythe forearms (Mantis Stalkers)
	"maglev",         # Legendary hover: flat sled over glowing magnet rails (Maglev Sled)
	"colossus",       # Mystic quad: four temple-pillar legs with spiked feet (Colossus Walker)
	"seraph_wings",   # Mystic jets: swept feather wings each tipped with a thruster (Seraph Jets)
	# Elite variety (2026-12-20):
	"gyro_monowheel", # Elite wheels: one huge gyro wheel in a fork on four outrigger casters (Gyro Monowheel)
	"razor_rims",     # Elite wheels: four saw-toothed wheels under swept fenders (Razorrim Wheels)
	"tripod_float",   # Elite hover: three glowing float-orbs on slanted struts (Wisp Tripod)
]


static func build(look: String, pv: Node3D, ctx: Dictionary) -> float:
	var cs: Vector3 = ctx["csize"]
	var lh: float = ctx["leg_h"]
	var col: Color = ctx["col"]
	var anim: RobotAnim = ctx["anim"]
	match look:
		"rover_bogies": _rover(pv, cs, lh, col, anim)
		"stompers": _stompers(pv, cs, lh, col, anim)
		"digitigrade": _digitigrade(pv, cs, lh, col, anim)
		"drift_pods": _drift_pods(pv, cs, lh, col, anim)
		"ghost_skids": _ghost_skids(pv, cs, lh, col, anim)
		"aurora_rings": _aurora(pv, cs, lh, col, anim)
		"titan_hooves": _titan(pv, cs, lh, col, anim)
		"inline_skates": _skates(pv, cs, lh, col, anim)
		"pogo_springs": _pogo(pv, cs, lh, col, anim)
		"centipede": _centipede(pv, cs, lh, col, anim)
		"grasshopper": _grasshopper(pv, cs, lh, col, anim)
		"dozer_blade": _dozer(pv, cs, lh, col, anim)
		"mantis": _mantis(pv, cs, lh, col, anim)
		"maglev": _maglev(pv, cs, lh, col, anim)
		"colossus": _colossus(pv, cs, lh, col, anim)
		"seraph_wings": _seraph(pv, cs, lh, col, anim)
		"gyro_monowheel": _monowheel(pv, cs, lh, col, anim)
		"razor_rims": _razor_rims(pv, cs, lh, col, anim)
		"tripod_float": _tripod_float(pv, cs, lh, col, anim)
	return 0.0


static func _wheel(parent: Node3D, pos: Vector3, r: float, width: float, col: Color, anim: RobotAnim) -> Node3D:
	var wheel := B._joint(parent, "wheel", pos)
	B.add_cylinder(wheel, r, width, Vector3.ZERO, Vector3(0, 0, PI / 2), B.RUBBER).set_meta("paint_role", "none")
	B.add_cylinder(wheel, r * 0.55, width + 0.02, Vector3.ZERO, Vector3(0, 0, PI / 2), col)
	B.add_rod(wheel, r * 0.18, width + 0.06, Vector3.ZERO, Vector3(0, 0, PI / 2), B.STEEL)
	for k in 8:
		var a := TAU * k / 8.0
		var lug := B.add_plate(wheel, Vector3(width + 0.01, 0.04, 0.06), Vector3(0, sin(a) * r, cos(a) * r), B.RUBBER, "none")
		lug.rotation = Vector3(-a, 0, 0)
	if anim:
		anim.wheels.append({"node": wheel, "radius": r})
	return wheel


# Six small wheels on rocker-bogie arms, like a planetary rover.
static func _rover(pv: Node3D, cs: Vector3, lh: float, col: Color, anim: RobotAnim) -> void:
	var r := 0.17
	B.add_plate(pv, Vector3(cs.x * 0.6, 0.14, cs.z * 0.7), Vector3(0, lh - 0.07, 0), col.darkened(0.4), "trim")
	B.add_rod(pv, 0.05, cs.x + 0.2, Vector3(0, lh - 0.18, 0), Vector3(0, 0, PI / 2), B.DARK)   # differential bar
	for sx in [-1.0, 1.0]:
		var x: float = sx * (cs.x * 0.5 + 0.08)
		var pivot := Vector3(x, lh - 0.18, 0.0)
		var zs := [-cs.z * 0.55, 0.0, cs.z * 0.55]
		B.add_sphere(pv, 0.07, pivot, B.DARK)
		# Rocker to the front wheel, bogie to the middle and rear.
		var bogie := Vector3(x, r + 0.16, cs.z * 0.28)
		B.add_strut(pv, pivot, Vector3(x, r, zs[0]), 0.07, col)
		B.add_strut(pv, pivot, bogie, 0.07, col)
		B.add_strut(pv, bogie, Vector3(x, r, zs[1]), 0.06, col.darkened(0.2))
		B.add_strut(pv, bogie, Vector3(x, r, zs[2]), 0.06, col.darkened(0.2))
		B.add_sphere(pv, 0.05, bogie, B.DARK)
		for z in zs:
			_wheel(pv, Vector3(x + sx * 0.06, r, z), r, 0.14, col, anim)
		# Antenna mast and a hazard flag on one side, battery box on the other.
		if sx < 0:
			B.add_rod(pv, 0.012, 0.5, Vector3(x, lh + 0.1, cs.z * 0.4), Vector3.ZERO, B.STEEL)
			B.add_plate(pv, Vector3(0.01, 0.08, 0.12), Vector3(x, lh + 0.3, cs.z * 0.46), B.HAZARD, "none")
		else:
			B.add_plate(pv, Vector3(0.14, 0.12, 0.24), Vector3(x - 0.08, lh - 0.12, -cs.z * 0.15), B.HAZARD, "none")


# Stubby, heavy elephant legs: cylinder thighs, knee caps, round stump feet.
static func _stompers(pv: Node3D, cs: Vector3, lh: float, col: Color, anim: RobotAnim) -> void:
	B.add_plate(pv, Vector3(cs.x * 0.75, 0.26, cs.z * 0.6), Vector3(0, lh - 0.08, 0), col.darkened(0.4), "trim")
	for i in 2:
		var sx := -1.0 if i == 0 else 1.0
		var hip := B._joint(pv, "hip", Vector3(sx * cs.x * 0.34, lh - 0.1, 0))
		B.add_sphere(hip, 0.2, Vector3.ZERO, B.DARK)
		var up := lh * 0.48
		B.add_cylinder(hip, 0.22, up, Vector3(0, -up * 0.5, 0), Vector3.ZERO, col).set_meta("paint_role", "primary")
		for k in 3:   # banded armour rings
			B.add_torus(hip, 0.2, 0.25, Vector3(0, -up * (0.25 + k * 0.25), 0), Vector3.ZERO, col.darkened(0.35))
		var knee := B._joint(hip, "knee", Vector3(0, -up, 0))
		B.add_sphere(knee, 0.19, Vector3.ZERO, col.darkened(0.25))
		B.add_plate(knee, Vector3(0.3, 0.22, 0.12), Vector3(0, 0, -0.2), col.lightened(0.08), "primary", Vector3(0.2, 0, 0))
		var lo := lh - up - 0.18
		B.add_cone(knee, 0.2, 0.26, lo, Vector3(0, -lo * 0.5, 0), Vector3.ZERO, col.darkened(0.15))
		var foot := B._joint(knee, "foot", Vector3(0, -lo, 0))
		B.add_cone(foot, 0.36, 0.3, 0.16, Vector3(0, -0.04, 0), Vector3.ZERO, B.DARK, false, 12)
		for k in 4:   # toe nails
			var a := -PI * 0.5 + (k - 1.5) * 0.45
			B.add_plate(foot, Vector3(0.1, 0.08, 0.08), Vector3(cos(a) * 0.33, -0.06, sin(a) * 0.33), B.STEEL, "none")
		# Glowing slag drip line down the shin.
		B.add_glow(knee, Vector3(0.03, lo * 0.7, 0.03), Vector3(sx * 0.2, -lo * 0.45, -0.1), B.GLOW_FIRE, 2.2)
		if anim:
			anim.hips.append({"hip": hip, "knee": knee, "foot": foot, "phase": PI * i, "kind": "biped"})


# Reverse-jointed runner legs: thigh forward, long shin back, raised heel, toe claws.
static func _digitigrade(pv: Node3D, cs: Vector3, lh: float, col: Color, anim: RobotAnim) -> void:
	B.add_plate(pv, Vector3(cs.x * 0.5, 0.2, cs.z * 0.45), Vector3(0, lh - 0.05, 0.05), col.darkened(0.4), "trim")
	B.add_plate(pv, Vector3(0.08, 0.08, 0.5), Vector3(0, lh - 0.05, 0.42), col.darkened(0.2), "secondary", Vector3(-0.5, 0, 0))   # tail strut
	for i in 2:
		var sx := -1.0 if i == 0 else 1.0
		var hip := B._joint(pv, "hip", Vector3(sx * cs.x * 0.28, lh - 0.05, 0))
		B.add_sphere(hip, 0.13, Vector3.ZERO, B.DARK)
		var knee_p := Vector3(0, -lh * 0.36, -0.32)
		B.add_strut(hip, Vector3.ZERO, knee_p, 0.2, col).set_meta("paint_role", "primary")
		B.add_plate(hip, Vector3(0.05, 0.3, 0.3), knee_p * 0.5 + Vector3(sx * 0.1, 0, 0), col.lightened(0.1), "primary")
		var knee := B._joint(hip, "knee", knee_p)
		B.add_sphere(knee, 0.1, Vector3.ZERO, B.DARK)
		var heel := Vector3(0, -lh * 0.4, 0.3)
		B.add_strut(knee, Vector3.ZERO, heel, 0.13, col.darkened(0.15))
		B.add_rod(knee, 0.025, lh * 0.4, heel * 0.5 + Vector3(sx * 0.08, 0, 0), Vector3(-0.64, 0, 0), B.STEEL)   # tendon
		var foot := B._joint(knee, "foot", heel)
		B.add_sphere(foot, 0.07, Vector3.ZERO, B.DARK)
		var toe := Vector3(0, -(lh - lh * 0.36 - lh * 0.4) + 0.05, -0.18)
		B.add_strut(foot, Vector3.ZERO, toe, 0.09, col.darkened(0.3))
		for k in 3:   # three toe claws
			var tx := (k - 1) * 0.08
			B.add_strut(foot, toe, toe + Vector3(tx, -0.04, -0.2), 0.045, col.darkened(0.3))
			B.add_cone(foot, 0.025, 0.0, 0.1, toe + Vector3(tx * 1.4, -0.05, -0.32), Vector3(-PI / 2, 0, 0), B.STEEL)
		B.add_glow(hip, Vector3(0.02, 0.02, 0.3), knee_p * 0.5 + Vector3(-sx * 0.11, 0.0, 0.0), B.GLOW_HOVER, 2.4)
		if anim:
			anim.hips.append({"hip": hip, "knee": knee, "foot": foot, "phase": PI * i, "kind": "biped"})


# Four separate ring-thruster pods on outrigger arms.
static func _drift_pods(pv: Node3D, cs: Vector3, lh: float, col: Color, anim: RobotAnim) -> void:
	var bob := B._joint(pv, "bob", Vector3.ZERO)
	if anim:
		anim.bobbers.append(bob)
	B.add_plate(bob, Vector3(cs.x * 0.5, 0.24, cs.z * 0.5), Vector3(0, lh - 0.12, 0), col.darkened(0.35), "trim")
	B.add_cone(bob, 0.22, 0.1, 0.2, Vector3(0, lh - 0.34, 0), Vector3.ZERO, B.DARK)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var c := Vector3(sx * (cs.x * 0.55 + 0.1), lh * 0.5, sz * (cs.z * 0.5 + 0.05))
			B.add_strut(bob, Vector3(sx * cs.x * 0.2, lh - 0.15, sz * cs.z * 0.15), c + Vector3(0, 0.1, 0), 0.08, col)
			B.add_torus(bob, 0.2, 0.3, c, Vector3.ZERO, col).set_meta("paint_role", "primary")
			B.add_torus(bob, 0.26, 0.31, c + Vector3(0, 0.06, 0), Vector3.ZERO, col.darkened(0.45))
			B.add_cone(bob, 0.19, 0.19, 0.03, c + Vector3(0, -0.05, 0), Vector3.ZERO, B.GLOW_HOVER, true, 20)
			var fan := B._joint(bob, "fan", c + Vector3(0, 0.02, 0))
			for k in 4:
				B.add_plate(fan, Vector3(0.36, 0.015, 0.06), Vector3.ZERO, B.STEEL, "none", Vector3(0, TAU * k / 8.0, 0.3))
			if anim:
				anim.spinners.append({"node": fan, "axis": Vector3.UP, "speed": 16.0 * sx})
			var jet := B.add_cone(bob, 0.17, 0.03, 0.34, c + Vector3(0, -0.24, 0), Vector3(PI, 0, 0), B.GLOW_HOVER, true, 12)
			if anim:
				anim.flames.append(jet)
			# Fin on each pod.
			B.add_plate(bob, Vector3(0.03, 0.2, 0.22), c + Vector3(sx * 0.32, 0.08, 0), col.lightened(0.1), "primary")


# Twin sled runners with blade fins hovering over glowing light sheets.
static func _ghost_skids(pv: Node3D, cs: Vector3, lh: float, col: Color, anim: RobotAnim) -> void:
	var bob := B._joint(pv, "bob", Vector3.ZERO)
	if anim:
		anim.bobbers.append(bob)
	B.add_plate(bob, Vector3(cs.x * 0.7, 0.16, cs.z * 0.55), Vector3(0, lh - 0.1, 0), col.darkened(0.35), "trim")
	var length := cs.z * 1.7
	for sx in [-1.0, 1.0]:
		var x: float = sx * cs.x * 0.42
		var y := lh * 0.38
		# Runner: long hull with an upswept nose.
		B.add_plate(bob, Vector3(0.22, 0.14, length), Vector3(x, y, 0.05), col, "primary")
		B.add_plate(bob, Vector3(0.2, 0.12, 0.4), Vector3(x, y + 0.1, -length * 0.5 - 0.05), col.lightened(0.08), "primary", Vector3(-0.5, 0, 0))
		B.add_plate(bob, Vector3(0.24, 0.04, length * 0.9), Vector3(x, y + 0.09, 0.05), col.darkened(0.4), "trim")
		# Blade fins rising to the deck.
		for k in 3:
			var z := -length * 0.25 + k * length * 0.28
			B.add_strut(bob, Vector3(x, y + 0.06, z), Vector3(x * 0.55, lh - 0.12, z * 0.6), 0.05, col.darkened(0.2))
			B.add_plate(bob, Vector3(0.02, 0.26, 0.16), Vector3(x + sx * 0.12, y + 0.14, z), B.STEEL, "none", Vector3(0.4, 0, 0))
		# Ghost light sheets under the runner.
		B.add_glow(bob, Vector3(0.3, 0.02, length * 0.95), Vector3(x, y - 0.1, 0.05), Color(0.75, 0.95, 1.0), 2.6)
		var sheet := B.add_glow(bob, Vector3(0.24, y - 0.15, length * 0.6), Vector3(x, (y - 0.15) * 0.5, 0.05), Color(0.55, 0.85, 1.0), 0.9)
		var m := sheet.material_override as StandardMaterial3D
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color.a = 0.25
		if anim:
			anim.flames.append(sheet)


# Spindle with three floating, counter-spinning light rings and ribbon fins.
static func _aurora(pv: Node3D, cs: Vector3, lh: float, col: Color, anim: RobotAnim) -> void:
	var bob := B._joint(pv, "bob", Vector3.ZERO)
	if anim:
		anim.bobbers.append(bob)
	B.add_cone(bob, 0.36, 0.12, 0.3, Vector3(0, lh - 0.15, 0), Vector3.ZERO, col.darkened(0.3))
	B.add_rod(bob, 0.07, lh * 0.8, Vector3(0, lh * 0.5, 0), Vector3.ZERO, B.DARK)
	B.add_cone(bob, 0.12, 0.0, 0.3, Vector3(0, 0.12, 0), Vector3(PI, 0, 0), col)
	var hues := [Color(1.0, 0.25, 0.4), Color(1.0, 0.5, 0.75), Color(0.75, 0.45, 1.0)]
	for k in 3:
		var y := lh * (0.72 - k * 0.24)
		var r := maxf(cs.x, cs.z) * (0.62 - k * 0.12)
		var ring := B._joint(bob, "aurora_ring", Vector3(0, y, 0))
		ring.rotation = Vector3(0.12 * (k - 1), 0, 0.1 * (1 - k))
		B.add_torus(ring, r - 0.05, r, Vector3.ZERO, Vector3.ZERO, hues[k], true)
		for j in 6:   # ribbon fins riding each ring
			var a := TAU * j / 6.0
			B.add_plate(ring, Vector3(0.03, 0.18, 0.2), Vector3(cos(a) * r, 0.04, sin(a) * r), col.lightened(0.1), "primary",
				Vector3(0, -a, 0.3))
		if anim:
			anim.spinners.append({"node": ring, "axis": Vector3.UP, "speed": 1.6 * (1.0 if k % 2 == 0 else -1.0) * (1.0 + k * 0.4)})
	var glow := B.add_cone(bob, 0.5, 0.0, 0.25, Vector3(0, -0.02, 0), Vector3(PI, 0, 0), Color(1.0, 0.3, 0.45), true, 24)
	if anim:
		anim.flames.append(glow)
	for k in 4:   # floating crystal motes
		var a := TAU * k / 4.0 + 0.4
		B.add_cone(bob, 0.06, 0.0, 0.2, Vector3(cos(a) * 0.3, lh * 0.35, sin(a) * 0.3), Vector3.ZERO, Color(1.0, 0.4, 0.55), true, 4)


# Armoured quad with reverse knees, hoof plates, knee horns and a pelvis shield.
static func _titan(pv: Node3D, cs: Vector3, lh: float, col: Color, anim: RobotAnim) -> void:
	B.add_plate(pv, Vector3(cs.x * 1.0, 0.32, cs.z * 1.0), Vector3(0, lh - 0.14, 0), col.darkened(0.35), "trim")
	B.add_plate(pv, Vector3(cs.x * 0.8, 0.1, 0.3), Vector3(0, lh - 0.12, -cs.z * 0.55), col.lightened(0.06), "primary", Vector3(0.5, 0, 0))
	var idx := 0
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var hip := B._joint(pv, "hip", Vector3(sx * cs.x * 0.48, lh - 0.14, sz * cs.z * 0.42))
			B.add_sphere(hip, 0.2, Vector3.ZERO, B.DARK)
			# Thigh angles out and down, knee bends backwards (reverse joint).
			var knee := Vector3(sx * 0.34, -lh * 0.42, sz * 0.22 - 0.12)
			var ankle := Vector3(sx * 0.3, -lh * 0.78, sz * 0.22 + 0.1)
			var foot := Vector3(sx * 0.3, 0.1 - (lh - 0.14), sz * 0.22 + 0.02)
			B.add_strut(hip, Vector3.ZERO, knee, 0.32, col).set_meta("paint_role", "primary")
			B.add_strut(hip, knee, ankle, 0.22, col.darkened(0.2))
			B.add_strut(hip, ankle, foot, 0.16, col.darkened(0.3))
			B.add_sphere(hip, 0.17, knee, B.DARK)
			B.add_cone(hip, 0.08, 0.0, 0.32, knee + Vector3(sx * 0.12, 0.12, -0.12), Vector3(-0.6, 0, -sx * 0.7), B.GOLD)   # knee horn
			B.add_rod(hip, 0.045, lh * 0.36, (knee + ankle) * 0.5 + Vector3(0, 0, 0.12), Vector3(0.2, 0, 0), B.STEEL)
			# Split hoof.
			for k in [-1.0, 1.0]:
				B.add_plate(hip, Vector3(0.2, 0.14, 0.36), foot + Vector3(k * 0.11, -0.04, -0.06), B.DARK, "trim", Vector3(0, k * 0.12, 0))
			B.add_plate(hip, Vector3(0.44, 0.04, 0.42), foot + Vector3(0, 0.05, -0.04), col.darkened(0.45), "secondary")
			if anim:
				anim.hips.append({"hip": hip, "phase": PI * float((idx + (1 if sz > 0 else 0)) % 2), "kind": "quad"})
			idx += 1


# ------------------------------------------------- More Parts (2026-12-19)
# Two long skate rails, each with four small inline wheels.
static func _skates(pv: Node3D, cs: Vector3, lh: float, col: Color, anim: RobotAnim) -> void:
	B.add_plate(pv, Vector3(cs.x * 0.55, 0.16, cs.z * 0.5), Vector3(0, lh - 0.08, 0), col.darkened(0.4), "trim")
	var r := 0.11
	for sx in [-1.0, 1.0]:
		var x: float = sx * cs.x * 0.36
		B.add_strut(pv, Vector3(x * 0.6, lh - 0.12, 0), Vector3(x, r * 2.2, 0), 0.12, col)
		B.add_plate(pv, Vector3(0.1, 0.1, cs.z * 1.25), Vector3(x, r * 2.0, 0), col, "primary")   # boot rail
		for k in 4:
			var z: float = -cs.z * 0.5 + k * cs.z / 3.0
			var wheel := B._joint(pv, "wheel", Vector3(x, r, z))
			B.add_cylinder(wheel, r, 0.06, Vector3.ZERO, Vector3(0, 0, PI / 2), Color(0.95, 0.85, 0.2)).set_meta("paint_role", "none")
			B.add_rod(wheel, 0.03, 0.09, Vector3.ZERO, Vector3(0, 0, PI / 2), B.STEEL)
			if anim:
				anim.wheels.append({"node": wheel, "radius": r})
		B.add_plate(pv, Vector3(0.12, 0.08, 0.1), Vector3(x, r * 0.8, -cs.z * 0.68), Color(0.8, 0.15, 0.1), "none")   # toe brake


# Straight struts sheathed in fat coil springs, standing on round pads.
static func _pogo(pv: Node3D, cs: Vector3, lh: float, col: Color, anim: RobotAnim) -> void:
	B.add_plate(pv, Vector3(cs.x * 0.6, 0.2, cs.z * 0.5), Vector3(0, lh - 0.08, 0), col.darkened(0.4), "trim")
	for i in 2:
		var sx := -1.0 if i == 0 else 1.0
		var hip := B._joint(pv, "hip", Vector3(sx * cs.x * 0.3, lh - 0.12, 0))
		B.add_sphere(hip, 0.12, Vector3.ZERO, B.DARK)
		var up := lh * 0.45
		B.add_rod(hip, 0.07, up, Vector3(0, -up * 0.5, 0), Vector3.ZERO, col).set_meta("paint_role", "primary")
		var knee := B._joint(hip, "knee", Vector3(0, -up, 0))
		var lo := lh - up - 0.2
		B.add_rod(knee, 0.04, lo, Vector3(0, -lo * 0.5, 0), Vector3.ZERO, B.STEEL)
		for k in 6:   # coil spring
			B.add_torus(knee, 0.08, 0.12, Vector3(0, -lo * (0.1 + k * 0.14), 0), Vector3(0.15, 0, 0), B.HAZARD)
		var foot := B._joint(knee, "foot", Vector3(0, -lo, 0))
		B.add_cylinder(foot, 0.2, 0.08, Vector3(0, -0.06, 0), Vector3.ZERO, B.RUBBER).set_meta("paint_role", "none")
		B.add_cylinder(foot, 0.12, 0.06, Vector3(0, 0.0, 0), Vector3.ZERO, col.darkened(0.3))
		if anim:
			anim.hips.append({"hip": hip, "knee": knee, "foot": foot, "phase": PI * i, "kind": "biped"})


# Long segmented belly on eight short legs.
static func _centipede(pv: Node3D, cs: Vector3, lh: float, col: Color, anim: RobotAnim) -> void:
	for k in 5:   # belly segments
		var z := -cs.z * 0.6 + k * cs.z * 0.3
		var seg := B.add_sphere(pv, 0.3, Vector3(0, lh - 0.15, z), col if k % 2 == 0 else col.darkened(0.25))
		seg.scale = Vector3(cs.x * 1.6, 0.8, 1.1)
	B.add_cone(pv, 0.05, 0.0, 0.3, Vector3(0, lh - 0.1, -cs.z * 0.85), Vector3(-PI / 2, 0, 0), B.DARK)   # feeler
	var idx := 0
	for sx in [-1.0, 1.0]:
		for k in 4:
			var z := -cs.z * 0.45 + k * cs.z * 0.3
			var hip := B._joint(pv, "hip", Vector3(sx * cs.x * 0.36, lh - 0.18, z))
			var knee := Vector3(sx * 0.32, 0.12, 0)
			var foot := Vector3(sx * 0.5, 0.08 - (lh - 0.18), 0)
			B.add_strut(hip, Vector3.ZERO, knee, 0.08, col.darkened(0.2))
			B.add_strut(hip, knee, foot, 0.06, B.DARK)
			B.add_sphere(hip, 0.06, knee, B.STEEL)
			if anim:
				anim.hips.append({"hip": hip, "phase": PI * float((idx + k) % 2), "kind": "spider"})
			idx += 1


# Grasshopper: huge folded hind jumping legs, small forelegs, belly thruster.
static func _grasshopper(pv: Node3D, cs: Vector3, lh: float, col: Color, anim: RobotAnim) -> void:
	var green := col.lerp(Color(0.35, 0.75, 0.25), 0.5)
	B.add_plate(pv, Vector3(cs.x * 0.55, 0.26, cs.z * 0.8), Vector3(0, lh - 0.12, 0), col.darkened(0.35), "trim")
	for sx in [-1.0, 1.0]:
		# Hind leg: long femur sweeping up and back, shin folded down under it.
		var hip := Vector3(sx * cs.x * 0.34, lh - 0.1, cs.z * 0.2)
		var knee := Vector3(sx * cs.x * 0.42, lh + 0.45, cs.z * 0.75)
		var heel := Vector3(sx * cs.x * 0.42, 0.12, cs.z * 0.35)
		B.add_strut(pv, hip, knee, 0.2, green).set_meta("paint_role", "primary")
		B.add_strut(pv, knee, heel, 0.1, col.darkened(0.2))
		B.add_sphere(pv, 0.11, knee, B.DARK)
		B.add_plate(pv, Vector3(0.14, 0.06, 0.4), heel + Vector3(0, -0.05, -0.1), B.DARK, "trim")
		for k in 3:   # shin spurs
			B.add_cone(pv, 0.025, 0.0, 0.1, knee.lerp(heel, 0.3 + k * 0.2) + Vector3(sx * 0.06, 0, 0.05), Vector3(0, 0, -sx * PI / 2), B.STEEL)
		# Small foreleg.
		var fh := Vector3(sx * cs.x * 0.3, lh - 0.15, -cs.z * 0.3)
		B.add_strut(pv, fh, Vector3(sx * cs.x * 0.42, lh * 0.45, -cs.z * 0.5), 0.07, col.darkened(0.2))
		B.add_strut(pv, Vector3(sx * cs.x * 0.42, lh * 0.45, -cs.z * 0.5), Vector3(sx * cs.x * 0.4, 0.05, -cs.z * 0.45), 0.05, B.DARK)
	var jet := B.add_cone(pv, 0.18, 0.08, 0.3, Vector3(0, lh - 0.4, 0.1), Vector3(PI, 0, 0), B.GLOW_FIRE, true)
	if anim:
		anim.flames.append(jet)


# Wide twin tracks pushing a curved dozer blade.
static func _dozer(pv: Node3D, cs: Vector3, lh: float, col: Color, anim: RobotAnim) -> void:
	B.add_plate(pv, Vector3(cs.x * 0.8, 0.24, cs.z * 0.8), Vector3(0, lh - 0.1, 0), col.darkened(0.35), "trim")
	for sx in [-1.0, 1.0]:
		var x: float = sx * (cs.x * 0.5 + 0.12)
		B.add_plate(pv, Vector3(0.42, lh * 0.8, cs.z * 1.25), Vector3(x, lh * 0.42, 0), B.RUBBER, "none")
		B.add_plate(pv, Vector3(0.36, lh * 0.5, cs.z * 1.1), Vector3(x, lh * 0.42, 0), col, "primary")
		for k in 4:
			var wheel := B._joint(pv, "wheel", Vector3(x + sx * 0.2, lh * 0.3, -cs.z * 0.45 + k * cs.z * 0.3))
			B.add_cylinder(wheel, lh * 0.22, 0.05, Vector3.ZERO, Vector3(0, 0, PI / 2), B.DARK)
			if anim:
				anim.wheels.append({"node": wheel, "radius": lh * 0.42})
		B.add_strut(pv, Vector3(x, lh * 0.4, -cs.z * 0.3), Vector3(sx * cs.x * 0.45, lh * 0.35, -cs.z * 0.85), 0.1, B.HAZARD)   # push arms
	# Curved blade: three tilted plates across the front.
	for k in 3:
		B.add_plate(pv, Vector3(cs.x * 1.5, lh * 0.26, 0.06), Vector3(0, 0.12 + k * lh * 0.22, -cs.z * 0.9 - (0.08 if k != 1 else 0.0)),
			B.HAZARD if k != 1 else col.darkened(0.2), "secondary", Vector3(0.35 - k * 0.35, 0, 0))
	B.add_plate(pv, Vector3(cs.x * 1.5, 0.05, 0.1), Vector3(0, 0.04, -cs.z * 0.95), B.STEEL, "none")   # cutting edge


# Mantis: four tall stilt legs and two raised scythe forearms.
static func _mantis(pv: Node3D, cs: Vector3, lh: float, col: Color, anim: RobotAnim) -> void:
	var green := col.lerp(Color(0.5, 0.85, 0.35), 0.45)
	B.add_plate(pv, Vector3(cs.x * 0.45, 0.24, cs.z * 1.1), Vector3(0, lh - 0.1, 0.1), col.darkened(0.35), "trim")
	var idx := 0
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var hip := B._joint(pv, "hip", Vector3(sx * cs.x * 0.26, lh - 0.12, sz * cs.z * 0.3 + 0.15))
			var knee := Vector3(sx * 0.55, 0.45, sz * 0.25)
			var foot := Vector3(sx * 0.8, 0.06 - (lh - 0.12), sz * 0.45)
			B.add_strut(hip, Vector3.ZERO, knee, 0.07, green).set_meta("paint_role", "primary")
			B.add_strut(hip, knee, foot, 0.05, col.darkened(0.3))
			B.add_sphere(hip, 0.06, knee, B.DARK)
			if anim:
				anim.hips.append({"hip": hip, "phase": PI * float((idx + (1 if sz > 0 else 0)) % 2), "kind": "spider"})
			idx += 1
		# Raised scythe forearm in front.
		var sh := Vector3(sx * cs.x * 0.24, lh - 0.05, -cs.z * 0.45)
		var el := sh + Vector3(sx * 0.12, 0.45, -0.25)
		B.add_strut(pv, sh, el, 0.08, green)
		B.add_sphere(pv, 0.07, el, B.DARK)
		B.add_cone(pv, 0.07, 0.0, 0.6, el + Vector3(0, -0.18, -0.2), Vector3(-2.3, 0, 0), B.STEEL, false, 3)   # blade
		for k in 3:
			B.add_cone(pv, 0.02, 0.0, 0.06, el + Vector3(0, -0.1 - k * 0.1, -0.12 - k * 0.07), Vector3(-PI / 2, 0, 0), B.STEEL, false, 4)


# Flat sled over glowing magnet rails.
static func _maglev(pv: Node3D, cs: Vector3, lh: float, col: Color, anim: RobotAnim) -> void:
	var bob := B._joint(pv, "bob", Vector3.ZERO)
	if anim:
		anim.bobbers.append(bob)
	B.add_plate(bob, Vector3(cs.x * 0.55, lh * 0.5, cs.z * 0.55), Vector3(0, lh * 0.7, 0), col.darkened(0.35), "trim")
	B.add_plate(bob, Vector3(cs.x * 1.2, 0.1, cs.z * 1.4), Vector3(0, lh * 0.38, 0), col, "primary")   # sled deck
	B.add_plate(bob, Vector3(cs.x * 1.0, 0.06, 0.2), Vector3(0, lh * 0.42, -cs.z * 0.72), col.lightened(0.1), "secondary", Vector3(0.4, 0, 0))   # nose lip
	for sx in [-1.0, 1.0]:
		var x: float = sx * cs.x * 0.45
		B.add_plate(bob, Vector3(0.18, 0.12, cs.z * 1.3), Vector3(x, lh * 0.27, 0), B.DARK, "trim")
		for k in 5:   # coil blocks along each rail
			B.add_torus(bob, 0.07, 0.11, Vector3(x, lh * 0.27, -cs.z * 0.5 + k * cs.z * 0.25), Vector3(PI / 2, 0, 0), B.COPPER)
		var glow := B.add_glow(bob, Vector3(0.14, 0.02, cs.z * 1.25), Vector3(x, lh * 0.18, 0), Color(0.75, 0.35, 1.0), 3.0)
		if anim:
			anim.pulses.append(glow)


# Four temple-pillar legs with capitals, gold bands and spiked feet.
static func _colossus(pv: Node3D, cs: Vector3, lh: float, col: Color, anim: RobotAnim) -> void:
	var stone := col.lerp(Color(0.8, 0.78, 0.72), 0.55)
	B.add_plate(pv, Vector3(cs.x * 1.15, 0.3, cs.z * 1.15), Vector3(0, lh - 0.15, 0), stone.darkened(0.2), "trim")   # lintel
	var idx := 0
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var hip := B._joint(pv, "hip", Vector3(sx * cs.x * 0.46, lh - 0.3, sz * cs.z * 0.42))
			B.add_plate(hip, Vector3(0.44, 0.12, 0.44), Vector3(0, 0, 0), stone, "primary")   # capital
			var h := lh - 0.4
			B.add_cylinder(hip, 0.15, h, Vector3(0, -h * 0.5 - 0.05, 0), Vector3.ZERO, stone).set_meta("paint_role", "primary")
			for k in 6:   # fluting
				var a := TAU * k / 6.0
				B.add_plate(hip, Vector3(0.03, h * 0.9, 0.03), Vector3(cos(a) * 0.15, -h * 0.5 - 0.05, sin(a) * 0.15), stone.darkened(0.3), "none")
			B.add_torus(hip, 0.15, 0.2, Vector3(0, -h * 0.5, 0), Vector3.ZERO, B.GOLD)
			B.add_plate(hip, Vector3(0.42, 0.1, 0.42), Vector3(0, -h - 0.05, 0), stone.darkened(0.15), "secondary")   # plinth
			for k in 4:   # spiked feet
				var a := TAU * k / 4.0 + PI / 4
				B.add_cone(hip, 0.05, 0.0, 0.18, Vector3(cos(a) * 0.24, -h - 0.08, sin(a) * 0.24), Vector3(0, 0, PI / 2 * signf(cos(a))), B.DARK, false, 4)
			if anim:
				anim.hips.append({"hip": hip, "phase": PI * float((idx + (1 if sz > 0 else 0)) % 2), "kind": "quad"})
			idx += 1
	B.add_glow(pv, Vector3(cs.x * 0.6, 0.04, 0.04), Vector3(0, lh - 0.15, -cs.z * 0.58), Color(1.0, 0.25, 0.3), 2.5)   # rune line


# Swept feather wings low on each side, each tipped with a thruster.
static func _seraph(pv: Node3D, cs: Vector3, lh: float, col: Color, anim: RobotAnim) -> void:
	B.add_plate(pv, Vector3(cs.x * 0.45, 0.3, cs.z * 0.7), Vector3(0, lh - 0.15, 0), col.darkened(0.3), "trim")
	B.add_cone(pv, 0.2, 0.0, 0.5, Vector3(0, lh - 0.5, 0), Vector3(PI, 0, 0), B.GOLD, false, 6)   # keel spike
	for sx in [-1.0, 1.0]:
		var root := Vector3(sx * cs.x * 0.25, lh - 0.2, 0.1)
		for k in 4:   # four feathers fanning out and back
			var tip := root + Vector3(sx * (0.6 + k * 0.18), 0.2 - k * 0.15, 0.25 + k * 0.18)
			B.add_strut(pv, root, tip, 0.06, Color(0.95, 0.93, 0.88) if k % 2 == 0 else B.GOLD)
		var noz := root + Vector3(sx * 0.95, -0.3, 0.7)
		B.add_cone(pv, 0.13, 0.09, 0.3, noz, Vector3(-0.4, 0, 0), col, false, 12).set_meta("paint_role", "primary")
		var flame := B.add_cone(pv, 0.0, 0.11, 0.35, noz + Vector3(0, -0.24, 0.1), Vector3(-0.4, 0, 0), Color(1.0, 0.4, 0.5), true)
		if anim:
			anim.flames.append(flame)
	B.add_torus(pv, 0.28, 0.32, Vector3(0, lh + 0.05, 0.35), Vector3(0.3, 0, 0), B.GOLD, true)   # halo ring


# One huge gyro wheel in a fork, with four outrigger casters.
static func _monowheel(pv: Node3D, cs: Vector3, lh: float, col: Color, anim: RobotAnim) -> void:
	var r := lh * 0.56
	var wheel := _wheel(pv, Vector3(0, r, 0), r, 0.3, col, anim)
	var gyro := B.add_torus(wheel, r * 0.5, r * 0.62, Vector3.ZERO, Vector3(0, 0, PI / 2), Color(0.7, 0.4, 1.0), true)
	gyro.set_meta("paint_role", "none")
	for sx in [-1.0, 1.0]:   # fork arms from the hub up to the hull
		B.add_strut(pv, Vector3(sx * 0.22, r, 0), Vector3(sx * cs.x * 0.3, lh - 0.05, 0), 0.07, col.darkened(0.2))
		B.add_sphere(pv, 0.09, Vector3(sx * 0.22, r, 0), B.DARK)
	B.add_plate(pv, Vector3(cs.x * 0.7, 0.14, cs.z * 0.5), Vector3(0, lh - 0.07, 0), col.darkened(0.4), "trim")
	B.add_torus(pv, 0.2, 0.26, Vector3(0, lh + 0.02, 0), Vector3.ZERO, Color(0.7, 0.4, 1.0), true)   # gyro cowl ring
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:   # outrigger casters, never quite touching
			var foot := Vector3(sx * cs.x * 0.5, 0.1, sz * cs.z * 0.42)
			B.add_strut(pv, Vector3(sx * cs.x * 0.25, lh - 0.1, sz * cs.z * 0.15), foot + Vector3(0, 0.08, 0), 0.04, B.STEEL)
			B.add_sphere(pv, 0.08, foot, B.DARK)


# Four bladed wheels under swept fenders, edged like saw blades.
static func _razor_rims(pv: Node3D, cs: Vector3, lh: float, col: Color, anim: RobotAnim) -> void:
	var r := lh * 0.42
	B.add_plate(pv, Vector3(cs.x * 0.6, 0.14, cs.z * 0.8), Vector3(0, lh - 0.07, 0), col.darkened(0.4), "trim")
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var x: float = sx * (cs.x * 0.5 + 0.12)
			var z: float = sz * cs.z * 0.36
			var wheel := _wheel(pv, Vector3(x, r, z), r, 0.16, col, anim)
			for k in 10:   # saw teeth round the rim
				var a := TAU * k / 10.0
				var tooth := B.add_cone(wheel, 0.05, 0.0, 0.14, Vector3(0.0, sin(a) * (r + 0.05), cos(a) * (r + 0.05)), Vector3(PI / 2 - a, 0, 0), B.STEEL, false, 4)
				tooth.set_meta("paint_role", "none")
			B.add_strut(pv, Vector3(x, r, z), Vector3(sx * cs.x * 0.3, lh - 0.1, z), 0.06, col.darkened(0.2))
			B.add_plate(pv, Vector3(0.05, 0.1, r * 1.5), Vector3(x + sx * 0.1, r * 2.0 + 0.04, z), col, "primary", Vector3(0.15, 0, 0))   # fender
	B.add_glow(pv, Vector3(cs.x * 0.8, 0.03, 0.03), Vector3(0, lh - 0.16, -cs.z * 0.46), Color(0.7, 0.4, 1.0), 2.4)


# Three glowing float-orbs on slanted struts, hovering with a slow bob.
static func _tripod_float(pv: Node3D, cs: Vector3, lh: float, col: Color, anim: RobotAnim) -> void:
	var bob := B._joint(pv, "bob", Vector3.ZERO)
	if anim:
		anim.bobbers.append(bob)
	B.add_plate(bob, Vector3(cs.x * 0.5, 0.12, cs.z * 0.5), Vector3(0, lh - 0.06, 0), col.darkened(0.4), "trim")
	var spots := [Vector3(0, 0, -cs.z * 0.55), Vector3(-cs.x * 0.55, 0, cs.z * 0.4), Vector3(cs.x * 0.55, 0, cs.z * 0.4)]
	for sp in spots:
		var orb := Vector3(sp.x, lh * 0.38, sp.z)
		B.add_strut(bob, Vector3(sp.x * 0.35, lh - 0.1, sp.z * 0.35), orb + Vector3(0, 0.12, 0), 0.05, col)
		var glow := B.add_sphere(bob, 0.17, orb, Color(0.7, 0.45, 1.0), true)
		if anim:
			anim.pulses.append(glow)
		B.add_torus(bob, 0.2, 0.25, orb + Vector3(0, 0.02, 0), Vector3.ZERO, B.STEEL)
		var jet := B.add_cone(bob, 0.12, 0.0, 0.28, orb + Vector3(0, -0.22, 0), Vector3(PI, 0, 0), Color(0.55, 0.4, 1.0), true)
		if anim:
			anim.flames.append(jet)
