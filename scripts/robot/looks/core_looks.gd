extends RefCounted
## Signature power-core housings (see PartLooks). The core pivot sits on the
## robot's back, the outward face is +Z (flank a bot to hit it). Keep inside
## roughly 0.7 m so the core hitbox (r 0.4) still fits. "glow" is the part's
## data colour; anim pulses / spins what should move.

const B := preload("res://scripts/robot/robot_builder.gd")

const FWD := Vector3(PI / 2, 0, 0)
const LOOKS: Array[String] = [
	"cellpack",       # Junk/Scrap: bundle of battery cells, cable loom (Junk Cell, Battery Core)
	"dynamo",         # Scrap: copper-wound drum, spinning armature (Dynamo Cell)
	"engine_block",   # Scrap: little petrol engine with pull cord (Scrapheap Generator)
	"tin_can",        # Scrap: dented drum with a glowing seam lid (Tin Can Reactor)
	"ion_tower",      # Standard: column inside four glowing rods (Reactor Core)
	"firebox",        # Standard: stove with a glowing grate door (Furnace Heart)
	"smelter",        # Standard: tilted slag crucible in a cradle (Slag Furnace)
	"turbo",          # Refined: turbocharger snail with a spinning impeller (Overclock Core)
	"lattice",        # Refined: open cube lattice round a floating cell (Ion Lattice Core)
	"cryo",           # Refined: frosted cryo tank with window and fins (Glacier Core)
	"dish",           # Refined: emitter dish with a pulsing horn (Signal Heart)
	"storm_globe",    # Legendary: glass storm globe with lightning (Stormheart)
	"magma_heart",    # Legendary: cracked magma rock in a gold claw clamp (Molten Core)
	"gimbal_star",    # Mystic: spiked star in three spinning gimbal rings (The Sunken Star)
	"cauldron",       # Mystic: three-legged cauldron pouring slag (Crucible Heart)
]


static func build(look: String, pv: Node3D, ctx: Dictionary) -> float:
	var col: Color = ctx["col"]
	var gc: Color = ctx["glow"]
	var anim: RobotAnim = ctx["anim"]
	B.add_plate(pv, Vector3(0.56, 0.56, 0.1), Vector3(0, 0, -0.1), col.darkened(0.35), "secondary")   # mount plate
	match look:
		"cellpack": _cellpack(pv, col, gc, anim)
		"dynamo": _dynamo(pv, col, gc, anim)
		"engine_block": _engine(pv, col, gc, anim)
		"tin_can": _tin_can(pv, col, gc, anim)
		"ion_tower": _ion_tower(pv, col, gc, anim)
		"firebox": _firebox(pv, col, gc, anim)
		"smelter": _smelter(pv, col, gc, anim)
		"turbo": _turbo(pv, col, gc, anim)
		"lattice": _lattice(pv, col, gc, anim)
		"cryo": _cryo(pv, col, gc, anim)
		"dish": _dish(pv, col, gc, anim)
		"storm_globe": _storm(pv, col, gc, anim)
		"magma_heart": _magma(pv, col, gc, anim)
		"gimbal_star": _gimbal(pv, col, gc, anim)
		"cauldron": _cauldron(pv, col, gc, anim)
	return 0.0


static func _pulse(anim: RobotAnim, mi: MeshInstance3D) -> void:
	if anim and mi:
		anim.pulses.append(mi)


static func _spin(anim: RobotAnim, n: Node3D, axis: Vector3, speed: float) -> void:
	if anim and n:
		anim.spinners.append({"node": n, "axis": axis, "speed": speed})


static func _cellpack(pv: Node3D, col: Color, gc: Color, anim: RobotAnim) -> void:
	for i in 3:
		for j in 2:
			var c := Vector3(-0.17 + i * 0.17, -0.1 + j * 0.2, 0.08)
			B.add_cylinder(pv, 0.075, 0.18, c, Vector3.ZERO, col if (i + j) % 2 == 0 else col.darkened(0.2))
			B.add_rod(pv, 0.03, 0.03, c + Vector3(0, 0.1, 0), Vector3.ZERO, B.STEEL)
	B.add_plate(pv, Vector3(0.54, 0.04, 0.2), Vector3(0, 0.0, 0.08), B.DARK, "trim")   # strap
	B.add_strut(pv, Vector3(-0.2, 0.2, 0.14), Vector3(0.2, 0.22, 0.18), 0.03, Color(0.8, 0.15, 0.1))   # cables
	B.add_strut(pv, Vector3(-0.2, -0.0, 0.16), Vector3(0.22, 0.2, 0.14), 0.03, B.DARK)
	_pulse(anim, B.add_glow(pv, Vector3(0.12, 0.04, 0.02), Vector3(0.16, -0.24, 0.18), gc, 2.6))


static func _dynamo(pv: Node3D, col: Color, gc: Color, anim: RobotAnim) -> void:
	B.add_cylinder(pv, 0.2, 0.46, Vector3(0, 0, 0.1), Vector3(0, 0, PI / 2), col)
	for k in 7:
		B.add_torus(pv, 0.19, 0.23, Vector3(-0.18 + k * 0.06, 0, 0.1), Vector3(0, 0, PI / 2), B.COPPER)
	var arm := B._joint(pv, "armature", Vector3(0.26, 0, 0.1))
	for k in 4:
		B.add_plate(arm, Vector3(0.03, 0.28, 0.05), Vector3.ZERO, B.STEEL, "none", Vector3(TAU * k / 8.0, 0, 0))
	_spin(anim, arm, Vector3.RIGHT, 8.0)
	_pulse(anim, B.add_sphere(pv, 0.06, Vector3(-0.27, 0, 0.1), gc, true))


static func _engine(pv: Node3D, col: Color, gc: Color, anim: RobotAnim) -> void:
	B.add_plate(pv, Vector3(0.38, 0.3, 0.26), Vector3(0, -0.05, 0.1), col, "primary")
	for k in 4:   # cooling fins on the cylinder head
		B.add_plate(pv, Vector3(0.26, 0.02, 0.2), Vector3(0, 0.14 + k * 0.035, 0.1), B.DARK, "trim")
	B.add_cylinder(pv, 0.1, 0.06, Vector3(-0.2, -0.05, 0.12), Vector3(0, 0, PI / 2), B.DARK)   # recoil starter
	B.add_strut(pv, Vector3(-0.23, -0.05, 0.12), Vector3(-0.28, 0.1, 0.2), 0.02, B.DARK)
	B.add_plate(pv, Vector3(0.1, 0.03, 0.04), Vector3(-0.28, 0.11, 0.2), Color(0.8, 0.15, 0.1), "none")   # pull handle
	B.add_rod(pv, 0.04, 0.24, Vector3(0.18, 0.18, 0.14), Vector3.ZERO, B.DARK)   # exhaust
	B.add_cylinder(pv, 0.06, 0.04, Vector3(0.05, 0.05, 0.24), FWD, B.HAZARD)   # fuel cap
	_pulse(anim, B.add_glow(pv, Vector3(0.06, 0.06, 0.02), Vector3(0.12, -0.12, 0.24), gc, 2.4))


static func _tin_can(pv: Node3D, col: Color, gc: Color, anim: RobotAnim) -> void:
	var can := B.add_cylinder(pv, 0.22, 0.34, Vector3(0, 0, 0.12), FWD, col.lightened(0.1))
	can.rotation.z = 0.08   # dented and crooked
	for z in [0.0, 0.2]:
		B.add_torus(pv, 0.21, 0.24, Vector3(0, 0, z), FWD, col.darkened(0.3))
	B.add_cylinder(pv, 0.23, 0.03, Vector3(0, 0, 0.3), FWD, B.STEEL)   # lid
	_pulse(anim, B.add_torus(pv, 0.2, 0.22, Vector3(0, 0, 0.31), FWD, gc, true))   # glowing seam
	B.add_plate(pv, Vector3(0.18, 0.12, 0.02), Vector3(0, -0.05, 0.33), B.HAZARD, "none")   # warning label
	B.add_plate(pv, Vector3(0.07, 0.07, 0.03), Vector3(0.0, -0.05, 0.34), B.DARK, "none", Vector3(0, 0, PI / 4))


static func _ion_tower(pv: Node3D, col: Color, gc: Color, anim: RobotAnim) -> void:
	B.add_cylinder(pv, 0.08, 0.6, Vector3(0, 0, 0.12), Vector3.ZERO, B.DARK)
	for y in [-0.3, 0.3]:
		B.add_cylinder(pv, 0.22, 0.05, Vector3(0, y, 0.12), Vector3.ZERO, col)
	for k in 4:
		var a := TAU * k / 4.0 + PI / 4
		_pulse(anim, B.add_cone(pv, 0.03, 0.03, 0.55, Vector3(cos(a) * 0.16, 0, 0.12 + sin(a) * 0.16), Vector3.ZERO, gc, true, 8))
	var ring := B._joint(pv, "ring", Vector3(0, 0, 0.12))
	B.add_torus(ring, 0.2, 0.23, Vector3.ZERO, Vector3.ZERO, B.STEEL)
	_spin(anim, ring, Vector3.UP, 1.5)


static func _firebox(pv: Node3D, col: Color, gc: Color, anim: RobotAnim) -> void:
	B.add_plate(pv, Vector3(0.46, 0.46, 0.26), Vector3(0, 0, 0.1), col, "primary")
	B.add_plate(pv, Vector3(0.3, 0.24, 0.03), Vector3(0, -0.04, 0.24), B.DARK, "trim")   # door frame
	_pulse(anim, B.add_glow(pv, Vector3(0.24, 0.18, 0.02), Vector3(0, -0.04, 0.245), gc, 3.2))
	for k in 5:   # grate bars
		B.add_plate(pv, Vector3(0.025, 0.2, 0.02), Vector3(-0.1 + k * 0.05, -0.04, 0.26), B.DARK, "none")
	B.add_rod(pv, 0.025, 0.1, Vector3(0.18, -0.04, 0.27), Vector3.ZERO, B.STEEL)   # latch
	for sx in [-1.0, 1.0]:   # chimney stubs
		B.add_rod(pv, 0.05, 0.16, Vector3(sx * 0.14, 0.3, 0.06), Vector3.ZERO, B.DARK)
	B.add_plate(pv, Vector3(0.5, 0.04, 0.3), Vector3(0, 0.24, 0.1), col.darkened(0.3), "secondary")


static func _smelter(pv: Node3D, col: Color, gc: Color, anim: RobotAnim) -> void:
	for sx in [-1.0, 1.0]:   # cradle arms
		B.add_strut(pv, Vector3(sx * 0.24, -0.25, 0.0), Vector3(sx * 0.24, 0.05, 0.12), 0.06, B.DARK)
	var pot := B._joint(pv, "pot", Vector3(0, 0.02, 0.14))
	pot.rotation = Vector3(0.5, 0, 0)
	B.add_cone(pot, 0.14, 0.22, 0.32, Vector3.ZERO, Vector3.ZERO, col.darkened(0.2))
	B.add_torus(pot, 0.2, 0.24, Vector3(0, 0.16, 0), Vector3.ZERO, col)
	_pulse(anim, B.add_cone(pot, 0.19, 0.19, 0.02, Vector3(0, 0.15, 0), Vector3.ZERO, gc, true, 16))
	B.add_cone(pot, 0.05, 0.0, 0.1, Vector3(0, 0.12, 0.22), Vector3(PI / 2, 0, 0), col.darkened(0.2))   # pour lip
	B.add_rod(pv, 0.03, 0.56, Vector3(0, 0.02, 0.14), Vector3(0, 0, PI / 2), B.STEEL)   # trunnion bar


static func _turbo(pv: Node3D, col: Color, gc: Color, anim: RobotAnim) -> void:
	# Snail housing: a fat disc with an outlet pipe curling off.
	B.add_cylinder(pv, 0.24, 0.16, Vector3(0, 0, 0.08), FWD, col)
	B.add_torus(pv, 0.2, 0.26, Vector3(0, 0, 0.08), FWD, col.darkened(0.25))
	B.add_cylinder(pv, 0.08, 0.26, Vector3(0.24, 0.12, 0.08), Vector3(0, 0, PI / 2), col.darkened(0.15))
	B.add_cone(pv, 0.1, 0.13, 0.08, Vector3(0.38, 0.12, 0.08), Vector3(0, 0, PI / 2), B.DARK)
	var fan := B._joint(pv, "impeller", Vector3(0, 0, 0.17))
	for k in 7:
		B.add_plate(fan, Vector3(0.02, 0.17, 0.05), Vector3(0, 0.09, 0).rotated(Vector3.FORWARD, TAU * k / 7.0), B.STEEL, "none",
			Vector3(0, 0.4, TAU * k / 7.0))
	_spin(anim, fan, Vector3.BACK, 18.0)
	B.add_torus(pv, 0.17, 0.2, Vector3(0, 0, 0.18), FWD, B.DARK)
	_pulse(anim, B.add_sphere(pv, 0.045, Vector3(0, 0, 0.19), gc, true))


static func _lattice(pv: Node3D, col: Color, gc: Color, anim: RobotAnim) -> void:
	var s := 0.21
	var c := Vector3(0, 0, 0.14)
	var corners: Array[Vector3] = []
	for x in [-1.0, 1.0]:
		for y in [-1.0, 1.0]:
			for z in [-1.0, 1.0]:
				corners.append(c + Vector3(x, y, z) * s)
	for i in corners.size():
		for j in range(i + 1, corners.size()):
			if (corners[i] - corners[j]).length() < s * 2.1:
				B.add_strut(pv, corners[i], corners[j], 0.03, col)
		B.add_sphere(pv, 0.035, corners[i], gc, true)
	var cell := B._joint(pv, "cell", c)
	cell.rotation = Vector3(0.6, 0.6, 0)
	_pulse(anim, B.add_plate(cell, Vector3(0.16, 0.16, 0.16), Vector3.ZERO, gc, "glow"))
	_spin(anim, cell, Vector3.UP, 1.2)


static func _cryo(pv: Node3D, col: Color, gc: Color, anim: RobotAnim) -> void:
	B.add_cylinder(pv, 0.17, 0.56, Vector3(0, 0, 0.12), Vector3.ZERO, Color(0.85, 0.9, 0.95))
	for y in [-0.28, 0.28]:
		B.add_cylinder(pv, 0.19, 0.06, Vector3(0, y, 0.12), Vector3.ZERO, col)
	_pulse(anim, B.add_glow(pv, Vector3(0.1, 0.34, 0.02), Vector3(0, 0, 0.29), gc, 2.6))   # window
	for k in 5:   # frost fins
		var a := -0.9 + k * 0.45
		B.add_plate(pv, Vector3(0.02, 0.44, 0.1), Vector3(sin(a) * 0.2, 0, 0.12 + cos(a) * 0.2 - 0.2), Color(0.7, 0.85, 0.95), "none", Vector3(0, a, 0))
	for k in 4:   # icicles
		B.add_cone(pv, 0.025, 0.0, 0.1, Vector3(-0.12 + k * 0.08, -0.36, 0.2), Vector3(PI, 0, 0), Color(0.8, 0.95, 1.0), true, 6)


static func _dish(pv: Node3D, col: Color, gc: Color, anim: RobotAnim) -> void:
	var dish := B._joint(pv, "dish", Vector3(0, 0, 0.05))
	B.add_cone(dish, 0.08, 0.3, 0.12, Vector3(0, 0, 0.06), FWD, col, false, 20)
	B.add_torus(dish, 0.28, 0.31, Vector3(0, 0, 0.12), FWD, col.darkened(0.3))
	for k in 3:
		var a := TAU * k / 3.0
		B.add_strut(dish, Vector3(cos(a) * 0.26, sin(a) * 0.26, 0.12), Vector3(0, 0, 0.32), 0.02, B.DARK)
	_pulse(anim, B.add_sphere(dish, 0.06, Vector3(0, 0, 0.34), gc, true))
	B.add_torus(dish, 0.08, 0.1, Vector3(0, 0, 0.3), FWD, B.GOLD)
	_spin(anim, dish, Vector3.BACK, 0.8)


static func _storm(pv: Node3D, col: Color, gc: Color, anim: RobotAnim) -> void:
	B.add_cylinder(pv, 0.22, 0.08, Vector3(0, -0.22, 0.12), Vector3.ZERO, col)   # base
	B.add_torus(pv, 0.2, 0.24, Vector3(0, -0.18, 0.12), Vector3.ZERO, B.GOLD)
	var glass := B.add_sphere(pv, 0.24, Vector3(0, 0.06, 0.12), Color(0.75, 0.8, 1.0))
	var m := glass.material_override as StandardMaterial3D
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color.a = 0.3
	glass.set_meta("paint_role", "none")
	_pulse(anim, B.add_sphere(pv, 0.07, Vector3(0, 0.06, 0.12), gc, true))
	var bolts := B._joint(pv, "bolts", Vector3(0, 0.06, 0.12))
	for k in 5:   # lightning forks from core to glass
		var a := TAU * k / 5.0
		var mid := Vector3(cos(a) * 0.1, sin(a * 2.0) * 0.08, sin(a) * 0.1)
		B.add_strut(bolts, Vector3.ZERO, mid, 0.015, gc.lightened(0.4)).set_meta("paint_role", "none")
		B.add_strut(bolts, mid, mid * 2.1 + Vector3(0, 0.03, 0), 0.012, gc.lightened(0.4)).set_meta("paint_role", "none")
	_spin(anim, bolts, Vector3.UP, 3.0)
	B.add_cone(pv, 0.04, 0.0, 0.12, Vector3(0, 0.34, 0.12), Vector3.ZERO, B.GOLD)   # lightning rod tip


static func _magma(pv: Node3D, col: Color, gc: Color, anim: RobotAnim) -> void:
	var rock := B.add_sphere(pv, 0.22, Vector3(0, 0, 0.14), Color(0.16, 0.1, 0.08))
	rock.scale = Vector3(1.0, 0.85, 0.95)
	rock.set_meta("paint_role", "none")
	for k in 6:   # glowing cracks
		var a := TAU * k / 6.0
		_pulse(anim, B.add_glow(pv, Vector3(0.025, 0.2, 0.025), Vector3(cos(a) * 0.15, sin(a) * 0.12, 0.14 + 0.13), gc, 3.4))
	for k in 4:   # gold claw prongs gripping the rock
		var a := TAU * k / 4.0 + PI / 4
		var base := Vector3(cos(a) * 0.28, sin(a) * 0.28, -0.02)
		var tip := Vector3(cos(a) * 0.18, sin(a) * 0.18, 0.3)
		B.add_strut(pv, base, base * 0.95 + Vector3(0, 0, 0.18), 0.05, B.GOLD)
		B.add_strut(pv, base * 0.95 + Vector3(0, 0, 0.18), tip, 0.04, B.GOLD)
	B.add_torus(pv, 0.24, 0.3, Vector3(0, 0, -0.02), FWD, col)


static func _gimbal(pv: Node3D, col: Color, gc: Color, anim: RobotAnim) -> void:
	var c := Vector3(0, 0, 0.16)
	_pulse(anim, B.add_sphere(pv, 0.08, c, gc, true))
	for k in 8:   # star spikes
		var dir := Vector3(cos(TAU * k / 8.0), sin(TAU * k / 8.0), 0.0) if k < 6 else Vector3(0, 0, 1.0 if k == 6 else -1.0)
		B.add_strut(pv, c, c + dir * 0.18, 0.04, gc.lightened(0.3)).set_meta("paint_role", "none")
	var rot := [Vector3(PI / 2, 0, 0), Vector3(0, 0, PI / 2), Vector3(0.6, 0.6, 0)]
	for k in 3:
		var g := B._joint(pv, "gimbal", c)
		g.rotation = rot[k]
		var r := 0.22 + k * 0.04
		B.add_torus(g, r, r + 0.025, Vector3.ZERO, Vector3.ZERO, B.GOLD if k != 1 else col)
		B.add_sphere(g, 0.025, Vector3(r, 0, 0), gc, true)
		_spin(anim, g, Vector3.UP, 0.8 + k * 0.6)


static func _cauldron(pv: Node3D, col: Color, gc: Color, anim: RobotAnim) -> void:
	var c := Vector3(0, 0.02, 0.14)
	var pot := B.add_sphere(pv, 0.21, c, col.darkened(0.3))
	pot.scale = Vector3(1.0, 0.8, 1.0)
	B.add_torus(pv, 0.17, 0.21, c + Vector3(0, 0.15, 0), Vector3.ZERO, B.GOLD)   # rim
	_pulse(anim, B.add_cone(pv, 0.17, 0.17, 0.02, c + Vector3(0, 0.14, 0), Vector3.ZERO, gc, true, 16))
	for k in 3:   # legs
		var a := TAU * k / 3.0 + PI / 2
		B.add_strut(pv, c + Vector3(cos(a) * 0.14, -0.1, sin(a) * 0.14), c + Vector3(cos(a) * 0.2, -0.3, sin(a) * 0.2), 0.04, B.DARK)
	# Slag pouring over the lip into a glowing puddle.
	B.add_strut(pv, c + Vector3(0.15, 0.14, 0.05), c + Vector3(0.24, -0.25, 0.08), 0.05, gc).set_meta("paint_role", "none")
	B.add_cone(pv, 0.09, 0.11, 0.02, c + Vector3(0.24, -0.3, 0.08), Vector3.ZERO, gc, true)
	for k in 3:   # bubbles
		B.add_sphere(pv, 0.03, c + Vector3(-0.06 + k * 0.06, 0.17, 0.04 * k), gc.lightened(0.3), true)
	for sx in [-1.0, 1.0]:   # ring handles
		B.add_torus(pv, 0.04, 0.06, c + Vector3(sx * 0.22, 0.08, 0), Vector3(0, 0, PI / 2), B.GOLD)
