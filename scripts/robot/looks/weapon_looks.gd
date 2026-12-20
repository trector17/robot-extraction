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
	# More Parts (2026-12-19), one per new weapon:
	"burst_carbine",     # Scrap burst: stubby receiver, side drum, twin stacked barrels (Bolt Burster)
	"pipe_bundle",       # Scrap scatter: five taped drainpipes (Pipe Scatter)
	"flak_tube",         # Standard flak: fat finned tube with a shell hopper (Flak Tosser)
	"winch_hook",        # Standard grapple: three-prong hook on a winch drum (Winch Grapple)
	"triplet_barrels",   # Standard burst: three barrels in a triangle shroud (Triplet Carbine)
	"focus_rings",       # Refined focus beam: rod with shrinking lens rings (Focus Lance)
	"riot_drum",         # Refined scatter: flared bell muzzle over a drum magazine (Riot Scattercannon)
	"quad_flak",         # Refined flak: four short barrels on a pivot block behind a shield (Skyburst Quad)
	"harrier_bullpup",   # Elite burst: long bullpup, scope, swept muzzle brake (Harrier Burst Rifle)
	"maw_jaws",          # Elite scatter: muzzle like an open toothed jaw (Maw Scattercannon)
	"kingfisher_spear",  # Elite grapple: long beak spearhead and folded cable wings (Kingfisher Grapple)
	"searchlight",       # Elite focus beam: big lamp housing, lens disc, fins (Searchlight Focus)
	"orb_lobber",        # Elite plasma: glass orb in a rail cradle with a priming coil (Wisp Lobber)
	"piston_maul",       # Elite hammer: piston haft and a glowing strike plate (Nightfall Maul)
	"spindle_coil",      # Elite tesla: slim spindle of copper rings and an arc fork (Stormcaller Spindle)
	"lmg_bipod",         # Elite chaingun: belt-fed LMG with perforated shroud, box magazine and bipod (Nightwatch LMG)
	"rocket_tube",       # Elite rocket launcher: fat single tube, flared rear venturi, warhead tip (Skyhammer Launcher)
	"veil_sniper",       # Elite sniper: suppressed long rifle, big violet scope, thumbhole stock (Veilpiercer Rifle)
	"hive_launcher",     # Legendary flak: hexagonal honeycomb launcher (Vespa Flak Hive)
	"sun_disc",          # Legendary focus beam: spear barrel through a spinning ray disc (Sunspear)
	"leech_saw",         # Legendary chainsaw: crescent bar feeding a blood-red reservoir (Bloodletter)
	"anchor_chain",      # Mystic grapple: ship's anchor on heavy chain links (The Undertow)
	"organ_pipes",       # Mystic burst: bank of gilded organ pipes (Requiem)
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
		"burst_carbine": return _burst_carbine(pv, col)
		"pipe_bundle": return _pipe_bundle(pv, col)
		"flak_tube": return _flak_tube(pv, col)
		"winch_hook": return _winch_hook(pv, col, anim)
		"triplet_barrels": return _triplet(pv, col)
		"focus_rings": return _focus_rings(pv, col)
		"riot_drum": return _riot_drum(pv, col)
		"quad_flak": return _quad_flak(pv, col)
		"harrier_bullpup": return _harrier(pv, col)
		"maw_jaws": return _maw(pv, col)
		"kingfisher_spear": return _kingfisher(pv, col)
		"searchlight": return _searchlight(pv, col, anim)
		"orb_lobber": return _orb_lobber(pv, col, anim)
		"piston_maul": return _piston_maul(pv, col)
		"spindle_coil": return _spindle_coil(pv, col, anim)
		"lmg_bipod": return _lmg(pv, col, anim)
		"rocket_tube": return _rocket_tube(pv, col, anim)
		"veil_sniper": return _veil_sniper(pv, col, anim)
		"hive_launcher": return _hive(pv, col)
		"sun_disc": return _sun_disc(pv, col, anim)
		"leech_saw": return _leech_saw(pv, col, anim)
		"anchor_chain": return _anchor(pv, col)
		"organ_pipes": return _organ(pv, col)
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


# ------------------------------------------------- More Parts (2026-12-19)
static func _burst_carbine(pv: Node3D, col: Color) -> float:
	B.add_plate(pv, Vector3(0.22, 0.26, 0.55), Vector3(0, 0, -0.28), col, "primary")
	for y in [0.06, -0.06]:   # twin stacked barrels
		B.add_rod(pv, 0.035, 0.6, Vector3(0, y, -0.82), FWD, B.DARK)
	B.add_plate(pv, Vector3(0.12, 0.22, 0.06), Vector3(0, 0, -1.1), col.darkened(0.4), "trim")   # muzzle block
	B.add_cylinder(pv, 0.13, 0.08, Vector3(0.16, -0.05, -0.3), Vector3(0, 0, PI / 2), B.DARK)   # side drum
	B.add_plate(pv, Vector3(0.04, 0.04, 0.4), Vector3(0, 0.15, -0.35), B.STEEL, "none")   # top rail
	B.add_plate(pv, Vector3(0.06, 0.16, 0.1), Vector3(0, -0.18, -0.2), B.DARK, "trim")   # grip
	return -1.15


static func _pipe_bundle(pv: Node3D, col: Color) -> float:
	B.add_plate(pv, Vector3(0.24, 0.24, 0.36), Vector3(0, 0, -0.18), col, "primary")
	var offs := [Vector2(0, 0), Vector2(0.09, 0.06), Vector2(-0.09, 0.06), Vector2(0.06, -0.09), Vector2(-0.06, -0.09)]
	for o in offs:
		B.add_rod(pv, 0.05, 0.75, Vector3(o.x, o.y, -0.7), FWD, Color(0.45, 0.42, 0.38))
	for z in [-0.5, -0.85]:   # tape bands
		B.add_torus(pv, 0.15, 0.19, Vector3(0, 0, z), FWD, Color(0.75, 0.7, 0.55))
	B.add_plate(pv, Vector3(0.05, 0.18, 0.1), Vector3(0, -0.2, -0.15), B.DARK, "trim")
	return -1.08


static func _flak_tube(pv: Node3D, col: Color) -> float:
	B.add_plate(pv, Vector3(0.3, 0.3, 0.4), Vector3(0, 0, -0.2), col, "primary")
	B.add_cylinder(pv, 0.17, 0.75, Vector3(0, 0.02, -0.7), FWD, col.darkened(0.3))
	B.add_torus(pv, 0.15, 0.21, Vector3(0, 0.02, -1.06), FWD, B.DARK)
	for k in 4:   # stabiliser fins round the tube
		var a := TAU * k / 4.0 + PI / 4
		B.add_plate(pv, Vector3(0.02, 0.14, 0.3), Vector3(cos(a) * 0.22, 0.02 + sin(a) * 0.22, -0.5), B.DARK, "trim", Vector3(0, 0, a))
	B.add_plate(pv, Vector3(0.2, 0.22, 0.24), Vector3(0, 0.27, -0.25), B.HAZARD, "none")   # shell hopper
	B.add_cone(pv, 0.06, 0.0, 0.12, Vector3(0, 0.44, -0.25), Vector3.ZERO, B.COPPER)
	return -1.1


static func _winch_hook(pv: Node3D, col: Color, anim: RobotAnim) -> float:
	B.add_plate(pv, Vector3(0.24, 0.26, 0.5), Vector3(0, 0, -0.25), col, "primary")
	var drum := B._joint(pv, "winch", Vector3(0, 0.22, -0.25))
	B.add_cylinder(drum, 0.13, 0.3, Vector3.ZERO, Vector3(0, 0, PI / 2), B.DARK)
	B.add_torus(drum, 0.1, 0.15, Vector3.ZERO, Vector3(0, 0, PI / 2), Color(0.6, 0.5, 0.3))
	if anim:
		anim.spinners.append({"node": drum, "axis": Vector3.RIGHT, "speed": 1.5})
	B.add_rod(pv, 0.05, 0.6, Vector3(0, 0, -0.8), FWD, B.STEEL)
	B.add_sphere(pv, 0.07, Vector3(0, 0, -1.12), B.DARK)
	for k in 3:   # three curved prongs
		var a := TAU * k / 3.0
		var tip := Vector3(cos(a) * 0.2, sin(a) * 0.2, -1.2)
		B.add_strut(pv, Vector3(0, 0, -1.12), tip, 0.04, B.STEEL)
		B.add_cone(pv, 0.03, 0.0, 0.12, tip + Vector3(-cos(a) * 0.03, -sin(a) * 0.03, 0.06), Vector3(PI / 2, 0, 0), B.STEEL)
	return -1.25


static func _triplet(pv: Node3D, col: Color) -> float:
	B.add_plate(pv, Vector3(0.26, 0.28, 0.5), Vector3(0, 0, -0.25), col, "primary")
	B.add_cone(pv, 0.18, 0.15, 0.55, Vector3(0, 0, -0.75), FWD, col.darkened(0.25), false, 3)   # triangular shroud
	for k in 3:
		var a := TAU * k / 3.0 + PI / 2
		B.add_rod(pv, 0.035, 0.75, Vector3(cos(a) * 0.08, sin(a) * 0.08, -0.85), FWD, B.DARK)
	B.add_plate(pv, Vector3(0.05, 0.08, 0.22), Vector3(0, 0.2, -0.3), B.STEEL, "none")   # iron sight block
	B.add_plate(pv, Vector3(0.14, 0.26, 0.12), Vector3(0, -0.24, -0.35), B.DARK, "trim")   # mag
	return -1.24


static func _focus_rings(pv: Node3D, col: Color) -> float:
	B.add_plate(pv, Vector3(0.24, 0.24, 0.45), Vector3(0, 0, -0.22), col, "primary")
	B.add_rod(pv, 0.05, 1.0, Vector3(0, 0, -0.9), FWD, B.DARK)
	for k in 5:   # lens rings shrinking toward the muzzle
		var r := 0.2 - k * 0.025
		B.add_torus(pv, r - 0.03, r, Vector3(0, 0, -0.55 - k * 0.18), FWD, B.STEEL)
		B.add_glow(pv, Vector3(r * 1.1, r * 1.1, 0.01), Vector3(0, 0, -0.55 - k * 0.18), B.GLOW_LASER, 1.2)
	B.add_sphere(pv, 0.06, Vector3(0, 0, -1.4), B.GLOW_LASER, true)
	return -1.42


static func _riot_drum(pv: Node3D, col: Color) -> float:
	B.add_plate(pv, Vector3(0.3, 0.3, 0.5), Vector3(0, 0.03, -0.25), col, "primary")
	B.add_rod(pv, 0.09, 0.5, Vector3(0, 0.05, -0.7), FWD, B.DARK)
	B.add_cone(pv, 0.09, 0.22, 0.25, Vector3(0, 0.05, -1.05), Vector3(-PI / 2, 0, 0), col.darkened(0.3))   # flared bell
	B.add_cylinder(pv, 0.2, 0.14, Vector3(0, -0.22, -0.4), Vector3.ZERO, B.DARK)   # drum magazine
	B.add_torus(pv, 0.18, 0.22, Vector3(0, -0.22, -0.4), Vector3.ZERO, B.HAZARD)
	for sx in [-1.0, 1.0]:
		B.add_plate(pv, Vector3(0.03, 0.2, 0.36), Vector3(sx * 0.17, 0.05, -0.3), col.darkened(0.4), "trim")
	return -1.18


static func _quad_flak(pv: Node3D, col: Color) -> float:
	B.add_plate(pv, Vector3(0.4, 0.4, 0.4), Vector3(0, 0, -0.2), col, "primary")
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			B.add_rod(pv, 0.06, 0.55, Vector3(sx * 0.11, sy * 0.11, -0.65), FWD, B.DARK)
			B.add_torus(pv, 0.05, 0.08, Vector3(sx * 0.11, sy * 0.11, -0.93), FWD, B.STEEL)
	B.add_plate(pv, Vector3(0.62, 0.5, 0.04), Vector3(0, 0.02, -0.44), col.darkened(0.2), "secondary", Vector3(-0.15, 0, 0))   # gun shield
	B.add_plate(pv, Vector3(0.3, 0.04, 0.04), Vector3(0, 0.29, -0.46), B.HAZARD, "none")
	return -0.96


static func _harrier(pv: Node3D, col: Color) -> float:
	B.add_plate(pv, Vector3(0.22, 0.3, 0.8), Vector3(0, 0, -0.35), col, "primary")
	B.add_plate(pv, Vector3(0.24, 0.12, 0.2), Vector3(0, -0.17, 0.0), B.DARK, "trim")   # bullpup magazine behind the grip
	B.add_rod(pv, 0.04, 0.7, Vector3(0, 0.04, -1.1), FWD, B.DARK)
	B.add_cylinder(pv, 0.05, 0.3, Vector3(0, 0.24, -0.4), FWD, B.DARK)   # scope
	B.add_glow(pv, Vector3(0.06, 0.06, 0.01), Vector3(0, 0.24, -0.56), B.GLOW_LASER, 2.0)
	for sx in [-1.0, 1.0]:   # swept muzzle brake
		B.add_plate(pv, Vector3(0.14, 0.03, 0.1), Vector3(sx * 0.08, 0.04, -1.42), B.STEEL, "none", Vector3(0, sx * 0.5, 0))
		B.add_plate(pv, Vector3(0.02, 0.18, 0.4), Vector3(sx * 0.12, 0.05, -0.55), col.darkened(0.35), "trim", Vector3(0, sx * 0.12, 0))   # side fins
	return -1.48


static func _maw(pv: Node3D, col: Color) -> float:
	B.add_plate(pv, Vector3(0.36, 0.36, 0.5), Vector3(0, 0, -0.25), col, "primary")
	B.add_rod(pv, 0.12, 0.4, Vector3(0, 0, -0.65), FWD, B.DARK)
	for sy in [-1.0, 1.0]:   # upper and lower jaw plates, opened wide
		var jaw := B.add_plate(pv, Vector3(0.42, 0.06, 0.5), Vector3(0, sy * 0.17, -0.98), col.darkened(0.2), "secondary", Vector3(sy * 0.38, 0, 0))
		jaw.set_meta("paint_role", "secondary")
		for k in 5:   # teeth
			B.add_cone(pv, 0.03, 0.0, 0.09, Vector3(-0.16 + k * 0.08, sy * 0.13, -1.12 - absf(k - 2) * 0.02), Vector3(PI if sy > 0 else 0.0, 0, 0), B.STEEL, false, 4)
	B.add_glow(pv, Vector3(0.18, 0.12, 0.02), Vector3(0, 0, -0.86), B.GLOW_FIRE, 2.5)   # throat glow
	return -1.25


static func _kingfisher(pv: Node3D, col: Color) -> float:
	B.add_plate(pv, Vector3(0.24, 0.26, 0.55), Vector3(0, 0, -0.27), col, "primary")
	B.add_rod(pv, 0.06, 0.65, Vector3(0, 0.02, -0.85), FWD, col.darkened(0.3))
	B.add_cone(pv, 0.08, 0.0, 0.55, Vector3(0, 0.02, -1.45), Vector3(-PI / 2, 0, 0), Color(0.2, 0.5, 0.75), false, 4)   # long beak head
	B.add_plate(pv, Vector3(0.02, 0.1, 0.3), Vector3(0, 0.1, -1.3), B.GOLD, "trim")
	for sx in [-1.0, 1.0]:   # folded cable wings
		B.add_plate(pv, Vector3(0.36, 0.03, 0.22), Vector3(sx * 0.26, 0.08, -0.3), Color(0.2, 0.5, 0.75), "secondary", Vector3(0, sx * 0.35, sx * 0.2))
		B.add_strut(pv, Vector3(sx * 0.1, 0.0, -0.4), Vector3(sx * 0.04, 0.02, -1.2), 0.012, Color(0.6, 0.5, 0.3))
	return -1.72


static func _searchlight(pv: Node3D, col: Color, anim: RobotAnim) -> float:
	B.add_plate(pv, Vector3(0.22, 0.22, 0.35), Vector3(0, 0, -0.18), col.darkened(0.3), "secondary")
	B.add_cylinder(pv, 0.3, 0.5, Vector3(0, 0.04, -0.6), FWD, col)   # lamp drum
	B.add_torus(pv, 0.27, 0.33, Vector3(0, 0.04, -0.86), FWD, B.STEEL)
	var lens := B.add_cylinder(pv, 0.27, 0.02, Vector3(0, 0.04, -0.87), FWD, B.GLOW_LASER)
	lens.material_override = B.make_mat(B.GLOW_LASER, true, 2.5)
	if anim:
		anim.pulses.append(lens)
	for k in 6:   # cooling fins on the back of the drum
		B.add_plate(pv, Vector3(0.66, 0.02, 0.2), Vector3(0, -0.2 + k * 0.08, -0.38), B.DARK, "trim")
	B.add_rod(pv, 0.03, 0.5, Vector3(0, 0.38, -0.6), FWD, B.STEEL)   # carry handle
	return -0.9


static func _hive(pv: Node3D, col: Color) -> float:
	B.add_plate(pv, Vector3(0.3, 0.3, 0.35), Vector3(0, 0, -0.18), col.darkened(0.3), "secondary")
	B.add_cone(pv, 0.36, 0.36, 0.5, Vector3(0, 0.05, -0.6), FWD, Color(0.95, 0.75, 0.15), false, 6)   # hex body
	var cells := [Vector2(0, 0), Vector2(0.2, 0), Vector2(-0.2, 0), Vector2(0.1, 0.17), Vector2(-0.1, 0.17), Vector2(0.1, -0.17), Vector2(-0.1, -0.17)]
	for c in cells:
		B.add_cone(pv, 0.08, 0.08, 0.06, Vector3(c.x, 0.05 + c.y, -0.86), FWD, B.DARK, false, 6)
		B.add_glow(pv, Vector3(0.06, 0.06, 0.01), Vector3(c.x, 0.05 + c.y, -0.9), B.GLOW_FIRE, 1.8)
	for k in 3:   # black wasp stripes
		B.add_torus(pv, 0.33, 0.38, Vector3(0, 0.05, -0.45 - k * 0.14), FWD, B.DARK)
	return -0.92


static func _sun_disc(pv: Node3D, col: Color, anim: RobotAnim) -> float:
	B.add_plate(pv, Vector3(0.24, 0.24, 0.5), Vector3(0, 0, -0.25), col, "primary")
	B.add_rod(pv, 0.045, 1.2, Vector3(0, 0, -1.0), FWD, B.GOLD)
	B.add_cone(pv, 0.07, 0.0, 0.3, Vector3(0, 0, -1.72), Vector3(-PI / 2, 0, 0), B.GOLD, false, 6)
	var disc := B._joint(pv, "sun", Vector3(0, 0, -0.7))
	B.add_torus(disc, 0.22, 0.27, Vector3.ZERO, FWD, B.GOLD, true)
	for k in 12:   # sun rays
		var a := TAU * k / 12.0
		B.add_cone(disc, 0.03, 0.0, 0.2 if k % 2 == 0 else 0.13, Vector3(cos(a) * 0.36, sin(a) * 0.36, 0), Vector3(0, 0, a - PI / 2), B.GLOW_FIRE, true, 4)
	if anim:
		anim.spinners.append({"node": disc, "axis": Vector3.FORWARD, "speed": 1.2})
	return -1.86


static func _leech_saw(pv: Node3D, col: Color, anim: RobotAnim) -> float:
	B.add_plate(pv, Vector3(0.32, 0.32, 0.45), Vector3(0, 0, -0.22), col, "primary")
	# Crescent bar: three angled segments curving down then forward.
	var pts := [Vector3(0, 0, -0.45), Vector3(0, -0.08, -0.85), Vector3(0, -0.02, -1.25), Vector3(0, 0.12, -1.55)]
	for k in 3:
		B.add_strut(pv, pts[k], pts[k + 1], 0.1, B.STEEL)
	var chain := B._joint(pv, "teeth", Vector3.ZERO)
	for k in 9:
		var t := float(k) / 8.0
		var i := mini(2, int(t * 3.0))
		var pt: Vector3 = (pts[i] as Vector3).lerp(pts[i + 1], t * 3.0 - i)
		B.add_cone(chain, 0.03, 0.0, 0.08, pt + Vector3(0, 0.08, 0), Vector3.ZERO, Color(0.55, 0.05, 0.08), false, 4)
	if anim:
		anim.pulses.append(B.add_glow(pv, Vector3(0.05, 0.05, 0.9), Vector3(0, -0.05, -1.0), Color(0.9, 0.1, 0.15), 1.6))
	# Glass reservoir of red coolant on top, with feed tubes to the bar.
	B.add_cylinder(pv, 0.12, 0.3, Vector3(0, 0.3, -0.15), Vector3.ZERO, Color(0.7, 0.05, 0.1))
	B.add_torus(pv, 0.11, 0.14, Vector3(0, 0.45, -0.15), Vector3.ZERO, B.STEEL)
	for sx in [-1.0, 1.0]:
		B.add_strut(pv, Vector3(sx * 0.08, 0.2, -0.2), Vector3(sx * 0.05, -0.02, -0.8), 0.03, Color(0.6, 0.05, 0.1))
	return -1.6


static func _anchor(pv: Node3D, col: Color) -> float:
	B.add_plate(pv, Vector3(0.34, 0.34, 0.5), Vector3(0, 0, -0.25), col, "primary")
	for k in 5:   # chain links, alternating planes
		B.add_torus(pv, 0.05, 0.09, Vector3(0, 0, -0.55 - k * 0.13), Vector3(0, PI / 2 if k % 2 == 0 else 0.0, PI / 2 if k % 2 == 0 else 0.0), B.DARK)
	B.add_rod(pv, 0.05, 0.5, Vector3(0, 0, -1.38), FWD, Color(0.25, 0.3, 0.32))   # shank
	B.add_torus(pv, 0.07, 0.11, Vector3(0, 0, -1.12), Vector3(0, PI / 2, PI / 2), B.GOLD)   # ring
	B.add_rod(pv, 0.03, 0.4, Vector3(0, 0, -1.2), Vector3(0, 0, PI / 2), Color(0.25, 0.3, 0.32))   # stock bar
	for sx in [-1.0, 1.0]:   # curved arms and flukes
		B.add_strut(pv, Vector3(0, 0, -1.62), Vector3(sx * 0.28, 0, -1.45), 0.06, Color(0.25, 0.3, 0.32))
		B.add_cone(pv, 0.09, 0.0, 0.18, Vector3(sx * 0.32, 0, -1.38), Vector3(PI / 2, 0, 0), B.GOLD, false, 3)
	B.add_glow(pv, Vector3(0.08, 0.08, 0.08), Vector3(0, 0, -1.62), Color(0.3, 0.9, 1.0), 2.5)
	return -1.7


static func _organ(pv: Node3D, col: Color) -> float:
	B.add_plate(pv, Vector3(0.5, 0.36, 0.4), Vector3(0, 0, -0.2), col, "primary")
	B.add_plate(pv, Vector3(0.56, 0.08, 0.44), Vector3(0, 0.22, -0.2), B.GOLD, "trim")
	var lens := [0.7, 0.95, 1.15, 0.95, 0.7]
	for k in 5:   # five pipes, longest in the middle
		var x := -0.2 + k * 0.1
		var l: float = lens[k]
		B.add_rod(pv, 0.045, l, Vector3(x, 0.02, -0.4 - l * 0.5), FWD, Color(0.85, 0.82, 0.75))
		B.add_torus(pv, 0.04, 0.06, Vector3(x, 0.02, -0.4 - l), FWD, B.GOLD)
		B.add_plate(pv, Vector3(0.05, 0.02, 0.06), Vector3(x, 0.07, -0.55), B.DARK, "trim")   # pipe mouth
	B.add_glow(pv, Vector3(0.4, 0.04, 0.02), Vector3(0, -0.12, -0.41), Color(1.0, 0.25, 0.3), 2.6)
	return -1.58


# Glass plasma orb held in a rail cradle with a bronze priming coil.
static func _orb_lobber(pv: Node3D, col: Color, anim: RobotAnim) -> float:
	B.add_plate(pv, Vector3(0.22, 0.22, 0.4), Vector3(0, 0, -0.2), col, "primary")
	for sx in [-1.0, 1.0]:   # cradle rails
		B.add_rod(pv, 0.03, 0.6, Vector3(sx * 0.14, 0.1, -0.7), FWD, B.STEEL)
		B.add_strut(pv, Vector3(sx * 0.14, 0.1, -0.45), Vector3(sx * 0.08, -0.04, -0.3), 0.03, B.STEEL)
	var orb := B.add_sphere(pv, 0.2, Vector3(0, 0.1, -0.78), Color(0.7, 0.45, 1.0), true)
	if anim:
		anim.pulses.append(orb)
	B.add_torus(pv, 0.22, 0.26, Vector3(0, 0.1, -0.78), Vector3.ZERO, B.GOLD)
	for k in 4:   # bronze priming coil winding back along the rails
		B.add_torus(pv, 0.07, 0.1, Vector3(0, 0.1, -0.4 - k * 0.07), FWD, B.COPPER)
	return -1.05


# Maul with a hydraulic piston haft and a flat, glowing striking face.
static func _piston_maul(pv: Node3D, col: Color) -> float:
	B.add_rod(pv, 0.06, 0.9, Vector3(0, 0, -0.5), FWD, B.DARK)   # haft
	B.add_cylinder(pv, 0.1, 0.4, Vector3(0, 0, -0.35), FWD, col.darkened(0.2))   # piston sleeve
	B.add_rod(pv, 0.05, 0.3, Vector3(0, 0, -0.75), FWD, B.STEEL)   # exposed ram
	var head := B.add_plate(pv, Vector3(0.62, 0.34, 0.36), Vector3(0, 0, -1.05), col, "primary")
	head.set_meta("paint_role", "primary")
	B.add_plate(pv, Vector3(0.66, 0.38, 0.05), Vector3(0, 0, -1.25), B.DARK, "trim")   # strike plate
	B.add_glow(pv, Vector3(0.4, 0.08, 0.02), Vector3(0, 0, -1.28), Color(0.75, 0.45, 1.0), 2.6)
	for sx in [-1.0, 1.0]:
		B.add_plate(pv, Vector3(0.06, 0.4, 0.3), Vector3(sx * 0.34, 0, -1.05), B.STEEL, "none")   # side braces
	return -1.3


# Slim spindle of stacked copper rings crowned by a violet arc gap.
static func _spindle_coil(pv: Node3D, col: Color, anim: RobotAnim) -> float:
	B.add_plate(pv, Vector3(0.2, 0.2, 0.4), Vector3(0, 0, -0.2), col, "primary")
	B.add_rod(pv, 0.04, 0.9, Vector3(0, 0.02, -0.75), FWD, B.DARK)   # core spindle
	for k in 6:   # rings shrink toward the tip
		B.add_torus(pv, 0.07, 0.15 - k * 0.018, Vector3(0, 0.02, -0.42 - k * 0.12), FWD, B.COPPER if k % 2 == 0 else col)
	for sx in [-1.0, 1.0]:   # forked arc prongs
		B.add_cone(pv, 0.02, 0.0, 0.2, Vector3(sx * 0.06, 0.02, -1.28), Vector3(-PI / 2, 0, -sx * 0.2), B.STEEL, false, 4)
	var spark := B.add_sphere(pv, 0.05, Vector3(0, 0.02, -1.26), Color(0.75, 0.6, 1.0), true)
	if anim:
		anim.pulses.append(spark)
	return -1.4


# Belt-fed light machine gun: ventilated barrel shroud, drum-and-belt box
# magazine, carry handle and a folded bipod under the muzzle.
static func _lmg(pv: Node3D, col: Color, anim: RobotAnim) -> float:
	B.add_plate(pv, Vector3(0.26, 0.3, 0.7), Vector3(0, 0, -0.35), col, "primary")   # receiver
	B.add_plate(pv, Vector3(0.18, 0.2, 0.22), Vector3(0, -0.12, 0.0), col.darkened(0.3), "secondary")   # stock block
	B.add_rod(pv, 0.07, 0.9, Vector3(0, 0.02, -1.15), FWD, col.darkened(0.25))   # barrel shroud
	for k in 5:   # vent rings along the shroud, glowing violet
		B.add_torus(pv, 0.065, 0.1, Vector3(0, 0.02, -0.85 - k * 0.14), FWD, B.DARK)
		B.add_glow(pv, Vector3(0.14, 0.02, 0.03), Vector3(0, 0.02, -0.92 - k * 0.14), Color(0.7, 0.4, 1.0), 1.6)
	B.add_rod(pv, 0.03, 0.3, Vector3(0, 0.02, -1.75), FWD, B.STEEL)   # bare muzzle
	B.add_cone(pv, 0.06, 0.04, 0.08, Vector3(0, 0.02, -1.92), FWD, B.DARK)   # flash hider
	# Box magazine slung on the left with an ammo belt looping into the feed.
	B.add_plate(pv, Vector3(0.22, 0.26, 0.3), Vector3(-0.24, -0.16, -0.4), col.darkened(0.35), "trim")
	for k in 6:
		var t := k / 5.0
		B.add_rod(pv, 0.025, 0.07, Vector3(-0.2 + t * 0.14, -0.05 + sin(t * PI) * 0.06, -0.42), Vector3(0, 0, PI / 2), B.COPPER)
	B.add_rod(pv, 0.025, 0.4, Vector3(0, 0.22, -0.4), FWD, B.STEEL)   # carry handle
	B.add_strut(pv, Vector3(0, 0.15, -0.2), Vector3(0, 0.22, -0.2), 0.03, B.STEEL)
	B.add_strut(pv, Vector3(0, 0.15, -0.6), Vector3(0, 0.22, -0.6), 0.03, B.STEEL)
	# Folded bipod hanging off the shroud.
	var bi := B._joint(pv, "bipod", Vector3(0, -0.05, -1.3))
	for sx in [-1.0, 1.0]:
		B.add_strut(bi, Vector3.ZERO, Vector3(sx * 0.09, -0.04, 0.3), 0.025, B.STEEL)
		B.add_sphere(bi, 0.03, Vector3(sx * 0.09, -0.04, 0.3), B.DARK)
	return -1.97


# Shoulder rocket launcher: one fat tube, a flared rear venturi, the warhead
# nose just showing, a top sight and a folding foregrip.
static func _rocket_tube(pv: Node3D, col: Color, anim: RobotAnim) -> float:
	B.add_cylinder(pv, 0.17, 1.2, Vector3(0, 0.02, -0.6), FWD, col).set_meta("paint_role", "primary")   # main tube
	B.add_cone(pv, 0.27, 0.17, 0.3, Vector3(0, 0.02, 0.1), FWD, col.darkened(0.3), false, 14)   # rear venturi flare
	var blast := B.add_cylinder(pv, 0.2, 0.02, Vector3(0, 0.02, 0.26), FWD, Color(1.0, 0.55, 0.2))
	blast.material_override = B.make_mat(Color(1.0, 0.55, 0.2), true, 2.0)
	for z in [-0.3, -0.7, -1.05]:   # reinforcing bands
		B.add_torus(pv, 0.17, 0.2, Vector3(0, 0.02, z), FWD, B.DARK)
	B.add_cone(pv, 0.13, 0.0, 0.3, Vector3(0, 0.02, -1.35), Vector3(-PI / 2, 0, 0), Color(0.75, 0.45, 1.0), false, 10)   # warhead nose
	B.add_torus(pv, 0.13, 0.17, Vector3(0, 0.02, -1.22), FWD, B.GOLD)
	B.add_plate(pv, Vector3(0.1, 0.1, 0.3), Vector3(0, 0.25, -0.55), B.DARK, "trim")   # sight block
	B.add_glow(pv, Vector3(0.06, 0.06, 0.02), Vector3(0, 0.3, -0.7), Color(0.7, 0.4, 1.0), 2.2)
	B.add_strut(pv, Vector3(0, -0.12, -0.75), Vector3(0, -0.34, -0.8), 0.05, B.STEEL)   # foregrip
	B.add_plate(pv, Vector3(0.08, 0.08, 0.16), Vector3(0, -0.37, -0.8), B.DARK, "none")
	return -1.5


# Suppressed long rifle: slim barrel in a fat can, a big violet-lens scope,
# thumbhole stock and a long box magazine.
static func _veil_sniper(pv: Node3D, col: Color, anim: RobotAnim) -> float:
	B.add_plate(pv, Vector3(0.18, 0.24, 0.55), Vector3(0, 0, -0.25), col, "primary")   # receiver
	B.add_plate(pv, Vector3(0.16, 0.3, 0.4), Vector3(0, -0.06, 0.2), col.darkened(0.25), "secondary", Vector3(0.12, 0, 0))   # thumbhole stock
	B.add_plate(pv, Vector3(0.18, 0.06, 0.2), Vector3(0, 0.15, 0.22), B.DARK, "trim")   # cheek rest
	B.add_rod(pv, 0.03, 1.3, Vector3(0, 0.03, -1.2), FWD, B.DARK)   # slim barrel
	B.add_cylinder(pv, 0.07, 0.5, Vector3(0, 0.03, -1.75), FWD, col.darkened(0.35))   # suppressor can
	for k in 3:
		B.add_torus(pv, 0.06, 0.085, Vector3(0, 0.03, -1.6 - k * 0.14), FWD, B.STEEL)
	# Scope: tube, bell, glowing lens, two mounts.
	B.add_cylinder(pv, 0.06, 0.55, Vector3(0, 0.26, -0.3), FWD, B.DARK)
	B.add_cone(pv, 0.09, 0.06, 0.12, Vector3(0, 0.26, -0.62), FWD, col.darkened(0.2), false, 10)
	var lens := B.add_cylinder(pv, 0.085, 0.015, Vector3(0, 0.26, -0.69), FWD, Color(0.75, 0.45, 1.0))
	lens.material_override = B.make_mat(Color(0.75, 0.45, 1.0), true, 2.4)
	if anim:
		anim.pulses.append(lens)
	for z in [-0.15, -0.45]:
		B.add_plate(pv, Vector3(0.05, 0.12, 0.06), Vector3(0, 0.18, z), B.STEEL, "none")
	B.add_plate(pv, Vector3(0.1, 0.3, 0.1), Vector3(0, -0.2, -0.3), B.DARK, "trim", Vector3(0.1, 0, 0))   # long magazine
	return -2.0
