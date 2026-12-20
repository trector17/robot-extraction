extends RefCounted
## Signature torsos (see PartLooks). Same contract as RobotStyles.torso:
## build into the chassis pivot, w/h/d is the chassis size, forward is -Z.
## RobotBuilder adds pauldrons, head, back vents and tier/family dressing.
## The first mesh is the primary chest plate (the paint system reads it).

const B := preload("res://scripts/robot/robot_builder.gd")

const LOOKS: Array[String] = [
	"rollcage",    # Scrap: open tube roll cage round an exposed engine block (Scrapper Cage)
	"carapace",    # Refined: overlapping slag-cast beetle shell plates (Slag Bulwark)
	"citadel",     # Legendary: castle keep with crenellated battlements and arrow slits (Bastion Hull)
	"spearhead",   # Legendary: glacis ram prow, swept canards, twin intakes (Vanguard Shell)
	"vault",       # Mystic: walk-in vault door torso with a spinning locking wheel (Warden's Aegis)
	"hollow_obelisk",   # Mystic: four tapering pillars round an empty middle with a floating eye-core (The Hollow Monolith)
	# More Parts (2026-12-19):
	"gantry",      # Standard: open crane-gantry truss round a slim spine (Gantry Frame)
	"bunker",      # Refined: sandbagged concrete pillbox with a gun slit (Bunker Crate)
	"reliquary",   # Elite: gothic shrine with a pointed-arch window and pinnacles (Reliquary Frame)
	"hornet",      # Elite: striped wasp abdomen with stub wings (Hornet Hull)
	"thornback",   # Legendary: hunched shell bristling with spikes (Thornback)
	"cathedral",   # Mystic: tall nave with flying buttresses and a rose window (The Iron Choir)
	# Elite variety (2026-12-20):
	"pagoda",      # Elite: three stacked tiered roofs with lanterns and upturned eaves (Pagoda Frame)
	"ribcage",     # Elite: arched ribs round a glowing spine (Ribcage Hull)
]


static func build(look: String, pv: Node3D, ctx: Dictionary) -> float:
	var w: float = ctx["w"]
	var h: float = ctx["h"]
	var d: float = ctx["d"]
	var col: Color = ctx["col"]
	var eye: Color = ctx["eye"]
	match look:
		"rollcage": _rollcage(pv, w, h, d, col, eye)
		"carapace": _carapace(pv, w, h, d, col, eye)
		"citadel": _citadel(pv, w, h, d, col, eye)
		"spearhead": _spearhead(pv, w, h, d, col, eye)
		"vault": _vault(pv, w, h, d, col, eye)
		"hollow_obelisk": _hollow(pv, w, h, d, col, eye)
		"gantry": _gantry(pv, w, h, d, col, eye)
		"bunker": _bunker(pv, w, h, d, col, eye)
		"reliquary": _reliquary(pv, w, h, d, col, eye)
		"hornet": _hornet(pv, w, h, d, col, eye)
		"thornback": _thornback(pv, w, h, d, col, eye)
		"cathedral": _cathedral(pv, w, h, d, col, eye)
		"pagoda": _pagoda(pv, w, h, d, col, eye)
		"ribcage": _ribcage(pv, w, h, d, col, eye)
	return 0.0


static func _rollcage(pv: Node3D, w: float, h: float, d: float, col: Color, eye: Color) -> void:
	B.add_plate(pv, Vector3(w * 0.5, h * 0.3, 0.08), Vector3(0, h * 0.2, -d * 0.4), col, "primary")   # number plate
	# Engine block inside the cage.
	B.add_plate(pv, Vector3(w * 0.5, h * 0.5, d * 0.55), Vector3(0, -h * 0.05, 0.05), col.darkened(0.45), "trim")
	for k in 4:
		B.add_rod(pv, 0.05, 0.18, Vector3(-w * 0.15 + k * w * 0.1, h * 0.26, 0.05), Vector3.ZERO, B.STEEL)   # spark plug stubs
	B.add_rod(pv, 0.06, d * 0.8, Vector3(w * 0.12, h * 0.36, 0.2), Vector3(PI / 2, 0, 0), B.DARK)   # exhaust
	B.add_glow(pv, Vector3(0.05, 0.05, 0.05), Vector3(w * 0.12, h * 0.36, 0.2 + d * 0.4), B.GLOW_FIRE, 2.0)
	# Tube cage: four uprights, top and bottom hoops, diagonals.
	var c := col.lightened(0.05)
	var cx := w * 0.44
	var cz := d * 0.42
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			B.add_rod(pv, 0.05, h * 0.95, Vector3(sx * cx, 0, sz * cz), Vector3.ZERO, c)
		B.add_rod(pv, 0.045, d * 0.84, Vector3(sx * cx, h * 0.46, 0), Vector3(PI / 2, 0, 0), c)
		B.add_rod(pv, 0.045, d * 0.84, Vector3(sx * cx, -h * 0.46, 0), Vector3(PI / 2, 0, 0), c)
		B.add_strut(pv, Vector3(sx * cx, -h * 0.45, -cz), Vector3(sx * cx, h * 0.45, cz), 0.06, c)
	for sz in [-1.0, 1.0]:
		B.add_rod(pv, 0.045, w * 0.88, Vector3(0, h * 0.46, sz * cz), Vector3(0, 0, PI / 2), c)
	# Mesh side panels, one hanging loose.
	B.add_plate(pv, Vector3(0.02, h * 0.5, d * 0.6), Vector3(-cx - 0.03, -h * 0.05, 0), Color(0.3, 0.29, 0.27), "none")
	B.add_plate(pv, Vector3(0.02, h * 0.45, d * 0.5), Vector3(cx + 0.06, -h * 0.12, 0.05), Color(0.36, 0.32, 0.27), "none", Vector3(0.2, 0, 0.25))
	B.add_glow(pv, Vector3(0.12, 0.05, 0.02), Vector3(0, h * 0.32, -d * 0.45), eye, 2.0)


static func _carapace(pv: Node3D, w: float, h: float, d: float, col: Color, eye: Color) -> void:
	var shell := B.add_sphere(pv, 0.5, Vector3(0, h * 0.02, 0.05), col)
	shell.scale = Vector3(w * 1.0, h * 0.85, d * 1.1)
	shell.set_meta("paint_role", "primary")
	# Overlapping plates down the back, each a squashed half-shell.
	for k in 4:
		var pl := B.add_sphere(pv, 0.5, Vector3(0, h * (0.36 - k * 0.1), -d * 0.1 + k * d * 0.17), col.darkened(0.1 + k * 0.06))
		pl.scale = Vector3(w * (0.86 - k * 0.06), h * 0.28, d * 0.4)
	# Centre ridge and a split line like beetle wing cases.
	B.add_plate(pv, Vector3(0.08, 0.1, d * 0.95), Vector3(0, h * 0.42, 0.05), col.darkened(0.5), "trim")
	# Slag cracks glowing between plates.
	for k in 3:
		B.add_glow(pv, Vector3(w * (0.6 - k * 0.1), 0.02, 0.03), Vector3(0, h * (0.3 - k * 0.1), -d * 0.02 + k * d * 0.17), B.GLOW_FIRE, 2.4)
	# Mandible bumpers at the front.
	for sx in [-1.0, 1.0]:
		B.add_cone(pv, 0.09, 0.0, d * 0.5, Vector3(sx * w * 0.22, -h * 0.25, -d * 0.62), Vector3(-PI / 2, sx * 0.35, 0), col.darkened(0.3))
	B.add_plate(pv, Vector3(w * 0.5, h * 0.18, 0.12), Vector3(0, -h * 0.2, -d * 0.48), col.darkened(0.35), "secondary")
	for sx in [-1.0, 1.0]:
		B.add_sphere(pv, 0.05, Vector3(sx * w * 0.14, h * 0.05, -d * 0.52), eye, true)


static func _citadel(pv: Node3D, w: float, h: float, d: float, col: Color, eye: Color) -> void:
	# Keep: tall block with a stone-banded base and battlements.
	B.add_plate(pv, Vector3(w * 0.8, h * 0.82, d * 0.8), Vector3(0, h * 0.02, 0), col, "primary")
	B.add_plate(pv, Vector3(w * 0.92, h * 0.2, d * 0.9), Vector3(0, -h * 0.36, 0), col.darkened(0.3), "secondary")
	B.add_plate(pv, Vector3(w * 0.86, 0.08, d * 0.86), Vector3(0, h * 0.44, 0), col.darkened(0.45), "trim")
	# Crenellations round the top edge.
	var n := 5
	for i in n:
		var t := -0.5 + (i + 0.5) / n
		for sz in [-1.0, 1.0]:
			B.add_plate(pv, Vector3(w * 0.12, h * 0.16, 0.12), Vector3(t * w * 0.82, h * 0.55, sz * d * 0.4), col.lightened(0.04), "primary")
		for sx in [-1.0, 1.0]:
			B.add_plate(pv, Vector3(0.12, h * 0.16, d * 0.12), Vector3(sx * w * 0.4, h * 0.55, t * d * 0.82), col.lightened(0.04), "primary")
	# Corner turrets with cone roofs.
	for sx in [-1.0, 1.0]:
		var tp := Vector3(sx * w * 0.46, h * 0.1, -d * 0.44)
		B.add_cylinder(pv, 0.17, h * 0.95, tp, Vector3.ZERO, col.darkened(0.1)).set_meta("paint_role", "primary")
		B.add_cone(pv, 0.22, 0.0, 0.32, tp + Vector3(0, h * 0.62, 0), Vector3.ZERO, B.GOLD)
		B.add_glow(pv, Vector3(0.04, 0.14, 0.02), tp + Vector3(0, h * 0.2, -0.17), eye, 2.6)   # arrow slit
	# Gate arch on the chest with a portcullis grille.
	B.add_plate(pv, Vector3(w * 0.34, h * 0.42, 0.06), Vector3(0, -h * 0.12, -d * 0.42), B.DARK, "trim")
	for k in 4:
		B.add_plate(pv, Vector3(0.025, h * 0.4, 0.03), Vector3(-w * 0.12 + k * w * 0.08, -h * 0.12, -d * 0.45), B.GOLD, "none")
	B.add_glow(pv, Vector3(w * 0.3, 0.03, 0.02), Vector3(0, h * 0.1, -d * 0.44), eye, 2.4)
	# Banner hanging off the back.
	B.add_rod(pv, 0.02, w * 0.5, Vector3(0, h * 0.4, d * 0.44), Vector3(0, 0, PI / 2), B.GOLD)
	B.add_plate(pv, Vector3(w * 0.42, h * 0.6, 0.02), Vector3(0, h * 0.08, d * 0.45), Color(0.6, 0.12, 0.1), "none")


static func _spearhead(pv: Node3D, w: float, h: float, d: float, col: Color, eye: Color) -> void:
	B.add_plate(pv, Vector3(w * 0.62, h * 0.6, d * 0.78), Vector3(0, 0, d * 0.08), col, "primary")
	# Ram prow: a flat glacis plate sloping forward and down, capped by a steel ram bar.
	B.add_plate(pv, Vector3(w * 0.56, 0.08, d * 0.6), Vector3(0, h * 0.05, -d * 0.5), col.lightened(0.08), "secondary", Vector3(-0.45, 0, 0))
	B.add_plate(pv, Vector3(w * 0.6, h * 0.1, 0.1), Vector3(0, h * 0.05 - d * 0.13, -d * 0.78), B.STEEL, "none")
	B.add_plate(pv, Vector3(0.04, h * 0.3, d * 0.9), Vector3(0, h * 0.25, -d * 0.4), col.darkened(0.45), "trim", Vector3(-0.28, 0, 0))   # spine fin
	# Swept canards.
	for sx in [-1.0, 1.0]:
		B.add_plate(pv, Vector3(w * 0.42, 0.05, d * 0.32), Vector3(sx * w * 0.42, h * 0.05, -d * 0.36), col.darkened(0.15), "secondary",
			Vector3(0, sx * 0.55, sx * 0.12))
		# Twin intakes with glowing throats.
		var ip := Vector3(sx * w * 0.3, -h * 0.18, -d * 0.28)
		B.add_cone(pv, 0.13, 0.16, 0.3, ip, Vector3(PI / 2, 0, 0), B.DARK)
		B.add_cone(pv, 0.11, 0.11, 0.02, ip + Vector3(0, 0, -0.1), Vector3(PI / 2, 0, 0), eye, true)
	# Cockpit glass slit.
	B.add_glow(pv, Vector3(w * 0.32, 0.06, 0.06), Vector3(0, h * 0.2, -d * 0.32), eye, 2.6)
	# Rear thruster bells.
	for sx in [-1.0, 1.0]:
		B.add_cone(pv, 0.14, 0.2, 0.22, Vector3(sx * w * 0.16, 0, d * 0.55), Vector3(PI / 2, 0, 0), B.DARK)
		B.add_cone(pv, 0.12, 0.12, 0.02, Vector3(sx * w * 0.16, 0, d * 0.66), Vector3(PI / 2, 0, 0), B.GLOW_FIRE, true)


static func _vault(pv: Node3D, w: float, h: float, d: float, col: Color, eye: Color) -> void:
	# Armoured strongbox body.
	B.add_plate(pv, Vector3(w * 0.86, h * 0.9, d * 0.8), Vector3(0, 0, 0.04), col, "primary")
	B.add_plate(pv, Vector3(w * 0.9, 0.1, d * 0.84), Vector3(0, h * 0.46, 0.04), col.darkened(0.45), "trim")
	B.add_plate(pv, Vector3(w * 0.9, 0.1, d * 0.84), Vector3(0, -h * 0.46, 0.04), col.darkened(0.45), "trim")
	# Round vault door on the chest.
	var door := Vector3(0, 0, -d * 0.38)
	var r := minf(w, h) * 0.4
	B.add_cylinder(pv, r, 0.12, door, Vector3(PI / 2, 0, 0), col.darkened(0.15)).set_meta("paint_role", "secondary")
	B.add_torus(pv, r * 0.92, r * 1.05, door + Vector3(0, 0, -0.07), Vector3(PI / 2, 0, 0), B.GOLD)
	for k in 12:   # locking bolts round the rim
		var a := TAU * k / 12.0
		B.add_rod(pv, 0.035, 0.08, door + Vector3(cos(a) * r * 0.82, sin(a) * r * 0.82, -0.09), Vector3(PI / 2, 0, 0), B.STEEL)
	# Locking wheel: hub + four spokes with red energy tips.
	var wheel := B._joint(pv, "vault_wheel", door + Vector3(0, 0, -0.14))
	B.add_rod(wheel, r * 0.18, 0.1, Vector3.ZERO, Vector3(PI / 2, 0, 0), B.DARK)
	for k in 4:
		var a := TAU * k / 4.0 + PI / 4
		var tip := Vector3(cos(a) * r * 0.6, sin(a) * r * 0.6, 0)
		B.add_strut(wheel, Vector3.ZERO, tip, 0.05, B.STEEL)
		B.add_sphere(wheel, 0.045, tip, eye, true)
	B.add_torus(wheel, r * 0.55, r * 0.62, Vector3.ZERO, Vector3(PI / 2, 0, 0), B.DARK)
	# Massive hinges on one side, keypad on the other.
	for k in 2:
		B.add_rod(pv, 0.07, h * 0.24, Vector3(-r - 0.08, h * (0.2 - k * 0.4), -d * 0.4), Vector3.ZERO, B.DARK)
	B.add_plate(pv, Vector3(0.16, 0.22, 0.04), Vector3(r + 0.14, 0, -d * 0.42), B.DARK, "trim")
	for k in 6:
		B.add_glow(pv, Vector3(0.035, 0.03, 0.01), Vector3(r + 0.1 + (k % 2) * 0.07, 0.06 - (k / 2) * 0.05, -d * 0.445), eye, 2.0)
	# Rune bands on the flanks.
	for sx in [-1.0, 1.0]:
		for k in 3:
			B.add_glow(pv, Vector3(0.02, 0.04, d * 0.5), Vector3(sx * w * 0.435, h * (0.25 - k * 0.22), 0.04), eye, 2.2)


static func _hollow(pv: Node3D, w: float, h: float, d: float, col: Color, eye: Color) -> void:
	B.add_plate(pv, Vector3(w * 0.5, h * 0.16, 0.1), Vector3(0, -h * 0.32, -d * 0.42), col, "primary")   # chest lintel
	# Base slab and capstone.
	B.add_plate(pv, Vector3(w * 0.95, h * 0.16, d * 0.9), Vector3(0, -h * 0.44, 0), col.darkened(0.3), "secondary")
	B.add_cone(pv, w * 0.42, 0.0, h * 0.45, Vector3(0, h * 0.62, 0), Vector3(0, PI / 4, 0), col.darkened(0.15), false, 4)
	# Four tapering corner pillars leaning in toward the cap: the middle is empty.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var a := Vector3(sx * w * 0.4, -h * 0.38, sz * d * 0.36)
			var b := Vector3(sx * w * 0.26, h * 0.42, sz * d * 0.24)
			B.add_strut(pv, a, b, 0.16, col)
			B.add_glow(pv, Vector3(0.02, h * 0.5, 0.02), (a + b) * 0.5 + Vector3(-sx * 0.09, 0, -sz * 0.09), eye, 2.4)
	# The hollow: a floating eye-core with two rings and orbiting shards.
	var c := Vector3(0, h * 0.02, 0)
	B.add_sphere(pv, minf(w, h) * 0.17, c, eye, true)
	B.add_torus(pv, minf(w, h) * 0.24, minf(w, h) * 0.27, c, Vector3(PI / 2, 0, 0), B.GOLD)
	B.add_torus(pv, minf(w, h) * 0.3, minf(w, h) * 0.32, c, Vector3(0.4, 0, PI / 2), eye, true)
	for k in 5:
		var ang := TAU * k / 5.0
		B.add_cone(pv, 0.05, 0.0, 0.22, c + Vector3(cos(ang) * w * 0.3, sin(ang * 2.0) * 0.1, sin(ang) * d * 0.26), Vector3(0.3, ang, 0), eye, true, 4)
	# Rune ring on the floor of the hollow.
	B.add_torus(pv, w * 0.2, w * 0.23, Vector3(0, -h * 0.35, 0), Vector3.ZERO, eye, true)


# ------------------------------------------------- More Parts (2026-12-19)
static func _gantry(pv: Node3D, w: float, h: float, d: float, col: Color, eye: Color) -> void:
	B.add_plate(pv, Vector3(w * 0.3, h * 0.8, d * 0.3), Vector3(0, 0, 0), col.darkened(0.3), "secondary")   # spine
	var c := col.lightened(0.05)
	for sx in [-1.0, 1.0]:
		B.add_plate(pv, Vector3(0.08, h * 0.9, 0.08), Vector3(sx * w * 0.42, 0, -d * 0.35), c, "primary")
		B.add_plate(pv, Vector3(0.08, h * 0.9, 0.08), Vector3(sx * w * 0.42, 0, d * 0.35), c, "primary")
		for k in 3:   # lattice cross-bracing on the sides
			var y0 := -h * 0.45 + k * h * 0.3
			B.add_strut(pv, Vector3(sx * w * 0.42, y0, -d * 0.35), Vector3(sx * w * 0.42, y0 + h * 0.3, d * 0.35), 0.035, B.HAZARD)
	B.add_plate(pv, Vector3(w * 0.95, 0.1, d * 0.8), Vector3(0, h * 0.46, 0), c, "primary")   # top beam
	B.add_plate(pv, Vector3(0.12, 0.25, 0.12), Vector3(w * 0.2, h * 0.3, 0), B.DARK, "trim")   # trolley
	B.add_strut(pv, Vector3(w * 0.2, h * 0.2, 0), Vector3(w * 0.2, -h * 0.1, 0), 0.015, B.STEEL)   # hook cable
	B.add_glow(pv, Vector3(w * 0.24, 0.06, 0.02), Vector3(0, h * 0.2, -d * 0.16), eye, 2.4)


static func _bunker(pv: Node3D, w: float, h: float, d: float, col: Color, eye: Color) -> void:
	var concrete := col.lerp(Color(0.6, 0.6, 0.57), 0.6)
	B.add_plate(pv, Vector3(w * 0.9, h * 0.8, d * 0.86), Vector3(0, -h * 0.05, 0), concrete, "primary")
	B.add_plate(pv, Vector3(w * 1.0, h * 0.14, d * 0.96), Vector3(0, h * 0.4, 0), concrete.darkened(0.2), "secondary")   # roof slab
	B.add_plate(pv, Vector3(w * 0.6, h * 0.08, 0.06), Vector3(0, h * 0.15, -d * 0.44), Color(0.05, 0.05, 0.05), "none")   # gun slit
	B.add_glow(pv, Vector3(w * 0.5, h * 0.03, 0.02), Vector3(0, h * 0.15, -d * 0.47), eye, 2.4)
	var bag := Color(0.55, 0.48, 0.32)
	for row in 2:   # sandbags stacked round the base
		for k in 5:
			var x := -w * 0.4 + k * w * 0.2 + (w * 0.1 if row == 1 else 0.0)
			if absf(x) > w * 0.46:
				continue
			var sb := B.add_sphere(pv, 0.12, Vector3(x, -h * 0.35 + row * 0.16, -d * 0.5), bag)
			sb.scale = Vector3(1.6, 0.7, 1.0)
	for sx in [-1.0, 1.0]:
		B.add_plate(pv, Vector3(0.04, h * 0.5, d * 0.4), Vector3(sx * w * 0.46, -h * 0.1, 0), B.DARK, "trim")   # rebar ribs


static func _reliquary(pv: Node3D, w: float, h: float, d: float, col: Color, eye: Color) -> void:
	B.add_plate(pv, Vector3(w * 0.8, h * 0.7, d * 0.8), Vector3(0, -h * 0.08, 0), col, "primary")
	B.add_cone(pv, w * 0.5, 0.0, h * 0.4, Vector3(0, h * 0.45, 0), Vector3(0, PI / 4, 0), col.darkened(0.25), false, 4)   # pitched roof
	# Pointed-arch window on the front.
	B.add_plate(pv, Vector3(w * 0.26, h * 0.34, 0.04), Vector3(0, h * 0.0, -d * 0.41), Color(0.08, 0.04, 0.12), "none")
	B.add_cone(pv, w * 0.13, 0.0, h * 0.18, Vector3(0, h * 0.26, -d * 0.41), Vector3.ZERO, Color(0.08, 0.04, 0.12), false, 3)
	B.add_glow(pv, Vector3(w * 0.18, h * 0.26, 0.02), Vector3(0, h * 0.0, -d * 0.43), Color(0.75, 0.45, 1.0), 2.6)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:   # corner pinnacles
			B.add_cone(pv, 0.09, 0.0, h * 0.5, Vector3(sx * w * 0.42, h * 0.45, sz * d * 0.42), Vector3.ZERO, B.GOLD, false, 6)
	B.add_torus(pv, 0.08, 0.12, Vector3(0, h * 0.72, 0), Vector3(PI / 2, 0, 0), B.GOLD)
	B.add_glow(pv, Vector3(0.1, 0.06, 0.02), Vector3(0, h * 0.25, -d * 0.43), eye, 2.0)


static func _hornet(pv: Node3D, w: float, h: float, d: float, col: Color, eye: Color) -> void:
	var yellow := col.lerp(Color(0.95, 0.75, 0.1), 0.6)
	var thorax := B.add_sphere(pv, 0.5, Vector3(0, h * 0.05, -d * 0.2), col.darkened(0.3))
	thorax.scale = Vector3(w * 0.7, h * 0.7, d * 0.6)
	for k in 4:   # striped abdomen tapering back
		var seg := B.add_sphere(pv, 0.5, Vector3(0, h * (0.02 - k * 0.05), d * (0.12 + k * 0.14)), yellow if k % 2 == 0 else B.DARK)
		seg.scale = Vector3(w * (0.8 - k * 0.14), h * (0.6 - k * 0.08), d * 0.25)
	B.add_cone(pv, 0.06, 0.0, 0.3, Vector3(0, -h * 0.2, d * 0.75), Vector3(PI / 2 + 0.3, 0, 0), B.DARK)   # stinger
	for sx in [-1.0, 1.0]:   # stub wings
		B.add_plate(pv, Vector3(w * 0.5, 0.02, d * 0.3), Vector3(sx * w * 0.4, h * 0.38, -d * 0.05), Color(0.8, 0.9, 1.0, 0.6), "none", Vector3(0, sx * 0.3, sx * 0.25))
		B.add_glow(pv, Vector3(0.1, 0.08, 0.03), Vector3(sx * w * 0.15, h * 0.15, -d * 0.48), eye, 2.6)


static func _thornback(pv: Node3D, w: float, h: float, d: float, col: Color, eye: Color) -> void:
	var shell := B.add_sphere(pv, 0.5, Vector3(0, -h * 0.02, 0.05), col)
	shell.scale = Vector3(w * 1.05, h * 0.95, d * 1.05)
	shell.set_meta("paint_role", "primary")
	B.add_plate(pv, Vector3(w * 0.7, h * 0.3, 0.1), Vector3(0, -h * 0.15, -d * 0.48), col.darkened(0.4), "trim")   # face plate
	B.add_glow(pv, Vector3(w * 0.4, 0.05, 0.02), Vector3(0, -h * 0.1, -d * 0.54), eye, 2.6)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7171
	for k in 22:   # spikes over the shell
		var a := rng.randf_range(-PI * 0.85, PI * 0.85)
		var b := rng.randf_range(0.15, PI * 0.5)
		var n := Vector3(sin(a) * cos(b), sin(b), cos(a) * cos(b) * 0.9 + 0.1).normalized()
		var pos := Vector3(n.x * w * 0.5, n.y * h * 0.46, n.z * d * 0.5)
		B.add_cone(pv, 0.05, 0.0, 0.22 + rng.randf() * 0.12, pos, B._cone_rot(n), B.DARK if k % 3 != 0 else B.STEEL, false, 5)


static func _cathedral(pv: Node3D, w: float, h: float, d: float, col: Color, eye: Color) -> void:
	var stone := col.lerp(Color(0.55, 0.52, 0.5), 0.4)
	B.add_plate(pv, Vector3(w * 0.6, h * 1.0, d * 0.9), Vector3(0, h * 0.05, 0), stone, "primary")   # nave
	B.add_cone(pv, w * 0.42, 0.0, h * 0.35, Vector3(0, h * 0.72, 0), Vector3(0, PI / 4, 0), stone.darkened(0.3), false, 4)
	B.add_cone(pv, 0.08, 0.0, h * 0.7, Vector3(0, h * 0.95, d * 0.3), Vector3.ZERO, B.GOLD, false, 6)   # spire
	# Rose window.
	B.add_cylinder(pv, w * 0.18, 0.05, Vector3(0, h * 0.3, -d * 0.46), Vector3(PI / 2, 0, 0), Color(0.05, 0.03, 0.06))
	for k in 8:
		var a := TAU * k / 8.0
		var pane := B.add_glow(pv, Vector3(0.04, w * 0.16, 0.02), Vector3(cos(a) * w * 0.08, h * 0.3 + sin(a) * w * 0.08, -d * 0.49), Color(1.0, 0.2, 0.3), 2.2)
		pane.rotation = Vector3(0, 0, a + PI / 2)
	B.add_glow(pv, Vector3(0.07, 0.07, 0.02), Vector3(0, h * 0.3, -d * 0.5), eye, 3.0)
	for sx in [-1.0, 1.0]:   # flying buttresses
		for k in 3:
			var z := -d * 0.3 + k * d * 0.3
			B.add_plate(pv, Vector3(0.1, h * 0.6, 0.1), Vector3(sx * w * 0.52, -h * 0.15, z), stone.darkened(0.15), "secondary")
			B.add_strut(pv, Vector3(sx * w * 0.52, h * 0.15, z), Vector3(sx * w * 0.3, h * 0.42, z), 0.07, stone.darkened(0.15))
			B.add_cone(pv, 0.05, 0.0, 0.2, Vector3(sx * w * 0.52, h * 0.24, z), Vector3.ZERO, B.GOLD, false, 4)


# Stacked tiered roofs with upturned eaves and a lantern on every tier.
static func _pagoda(pv: Node3D, w: float, h: float, d: float, col: Color, eye: Color) -> void:
	B.add_plate(pv, Vector3(w * 0.78, h * 0.34, d * 0.78), Vector3(0, -h * 0.3, 0), col, "primary")   # base hall
	var lac := Color(0.55, 0.12, 0.14)
	for k in 3:   # three tiers: narrower, higher, each with a roof slab and lantern glow
		var y := -h * 0.08 + k * h * 0.3
		var s := 1.0 - k * 0.24
		B.add_plate(pv, Vector3(w * 0.5 * s, h * 0.2, d * 0.5 * s), Vector3(0, y, 0), lac, "secondary")
		var roof := B.add_plate(pv, Vector3(w * 0.98 * s, 0.05, d * 0.98 * s), Vector3(0, y + h * 0.13, 0), col.darkened(0.3), "trim")
		roof.set_meta("paint_role", "trim")
		for sx in [-1.0, 1.0]:   # upturned eave tips
			for sz in [-1.0, 1.0]:
				B.add_cone(pv, 0.05, 0.0, 0.16, Vector3(sx * w * 0.48 * s, y + h * 0.17, sz * d * 0.48 * s), Vector3.ZERO, B.GOLD, false, 4)
		B.add_glow(pv, Vector3(w * 0.3 * s, h * 0.08, 0.02), Vector3(0, y, -d * 0.26 * s - 0.01), eye, 2.4)
	B.add_cone(pv, 0.07, 0.0, h * 0.45, Vector3(0, h * 0.95, 0), Vector3.ZERO, B.GOLD, false, 6)   # finial


# Arched ribs round a glowing spine: a skeletal, airy frame.
static func _ribcage(pv: Node3D, w: float, h: float, d: float, col: Color, eye: Color) -> void:
	B.add_rod(pv, 0.07, d * 0.9, Vector3(0, -h * 0.28, 0), Vector3(PI / 2, 0, 0), col.darkened(0.3))   # spine
	B.add_glow(pv, Vector3(0.06, 0.06, d * 0.8), Vector3(0, -h * 0.28, 0), eye, 2.6)
	B.add_plate(pv, Vector3(w * 0.35, h * 0.4, d * 0.3), Vector3(0, -h * 0.05, 0), col, "primary")   # breastbone block
	for k in 5:   # five paired ribs arching over the spine
		var z := -d * 0.38 + k * d * 0.19
		var spread := 1.0 - absf(k - 2) * 0.14
		for sx in [-1.0, 1.0]:
			var prev := Vector3(0, -h * 0.28, z)
			for seg in 5:   # U-shaped arch: out and up from the spine
				var a := (seg + 1) / 5.0 * PI * 0.5
				var nxt := Vector3(sx * sin(a) * w * 0.5 * spread, -h * 0.28 + (1.0 - cos(a)) * h * 0.85 * spread, z)
				B.add_strut(pv, prev, nxt, 0.045, col.lightened(0.1))
				prev = nxt
			B.add_sphere(pv, 0.05, prev, B.STEEL)
	B.add_glow(pv, Vector3(w * 0.28, 0.03, 0.02), Vector3(0, h * 0.02, -d * 0.43), eye, 3.0)
