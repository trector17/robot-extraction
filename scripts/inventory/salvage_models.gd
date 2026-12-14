class_name SalvageModels
extends RefCounted
## C80: 3D models for typed salvage (stash grid art, ItemModels routes
## type "salvage" here). One look per family, built from varied
## materials: chrome rods with brass collars, a copper-wound Ion coil, an
## Arc capacitor can, blued fin stacks, a hank of mismatched wire, a lens
## in a steel ring, a cast billet with a molten seam, a relay board.

const B := preload("res://scripts/robot/robot_builder.gd")
const CHROME := Color(0.86, 0.88, 0.92)
const GUNMETAL := Color(0.22, 0.23, 0.26)
const BRASS := Color(0.82, 0.62, 0.3)


static func build(p: Node3D, id: String) -> void:
	var c := Salvage.item_color(id)
	match String(Loot.item_info(id).get("family", "")):
		"hydraulic":
			_rods(p, c)
		"ion":
			_ion_coil(p, c)
		"tesla":
			_capacitor(p, c)
		"thermal":
			_fins(p, c)
		"scavenger":
			_wire(p, c)
		"optics":
			_lens(p, c)
		"slagborn":
			_billet(p, c)
		"signal":
			_board(p, c)
		_:
			B.add_plate(p, Vector3(0.5, 0.3, 0.35), Vector3.ZERO, GUNMETAL, "none")
			B.add_glow(p, Vector3(0.3, 0.02, 0.1), Vector3(0, 0.16, 0), c, 2.0)


static func _rods(p: Node3D, c: Color) -> void:
	for i in 3:
		var z := -0.16 + i * 0.16
		var y := 0.0 if i != 1 else 0.12
		ItemModels._mat(B.add_rod(p, 0.055, 0.85, Vector3(0, y, z), Vector3(0, 0, PI / 2), CHROME), ItemModels.shiny(CHROME, 0.08))
		ItemModels._mat(B.add_cylinder(p, 0.08, 0.08, Vector3(-0.32, y, z), Vector3(0, 0, PI / 2), c), ItemModels.shiny(c, 0.3))
		B.add_cylinder(p, 0.065, 0.05, Vector3(0.4, y, z), Vector3(0, 0, PI / 2), GUNMETAL)
	B.add_torus(p, 0.2, 0.24, Vector3(0.1, 0.05, 0), Vector3(0, PI / 2, 0), B.RUBBER).scale = Vector3(1, 0.9, 1.4)


static func _ion_coil(p: Node3D, c: Color) -> void:
	B.add_rod(p, 0.1, 0.8, Vector3.ZERO, Vector3(0, 0, PI / 2), GUNMETAL)
	for i in 11:
		var tm := B.add_torus(p, 0.1, 0.2, Vector3(-0.27 + i * 0.054, 0, 0), Vector3(0, 0, PI / 2), B.COPPER)
		ItemModels._mat(tm, ItemModels.shiny(B.COPPER.lightened(0.06 * (i % 2)), 0.3))
	for x in [-0.38, 0.38]:
		ItemModels._mat(B.add_cylinder(p, 0.24, 0.04, Vector3(x, 0, 0), Vector3(0, 0, PI / 2), c), ItemModels.glass(c, 0.75, 1.2))
	B.add_glow(p, Vector3(0.5, 0.012, 0.02), Vector3(0, 0.21, 0), c, 3.0)


static func _capacitor(p: Node3D, c: Color) -> void:
	B.add_cylinder(p, 0.22, 0.6, Vector3.ZERO, Vector3.ZERO, c.darkened(0.35))
	B.add_cylinder(p, 0.225, 0.14, Vector3(0, -0.18, 0), Vector3.ZERO, Color(0.12, 0.12, 0.14))
	ItemModels._mat(B.add_cylinder(p, 0.23, 0.05, Vector3(0, 0.31, 0), Vector3.ZERO, CHROME), ItemModels.shiny(CHROME, 0.2))
	for x in [-0.09, 0.09]:
		ItemModels._mat(B.add_rod(p, 0.03, 0.16, Vector3(x, 0.4, 0), Vector3.ZERO, BRASS), ItemModels.shiny(BRASS, 0.25))
	B.add_glow(p, Vector3(0.04, 0.3, 0.02), Vector3(0, 0.02, 0.22), c.lightened(0.3), 4.0)
	B.add_sphere(p, 0.04, Vector3(0, 0.5, 0), c, true)


static func _fins(p: Node3D, c: Color) -> void:
	B.add_plate(p, Vector3(0.7, 0.08, 0.36), Vector3(0, -0.22, 0), Color(0.3, 0.2, 0.14), "none")
	B.add_glow(p, Vector3(0.66, 0.02, 0.02), Vector3(0, -0.18, 0.18), c, 3.0)
	for i in 8:
		var fin := B.add_plate(p, Vector3(0.03, 0.4, 0.34), Vector3(-0.3 + i * 0.085, 0.02, 0), Color(0.35, 0.4, 0.55), "none", Vector3.ZERO, 0.005)
		ItemModels._mat(fin, ItemModels.shiny(Color(0.4, 0.46, 0.62).lerp(c, 0.12 * (i % 3)), 0.35))


static func _wire(p: Node3D, c: Color) -> void:
	var cols: Array[Color] = [c, Color(0.8, 0.22, 0.18), Color(0.2, 0.45, 0.85), B.COPPER]
	for i in 4:
		var t := B.add_torus(p, 0.2 + i * 0.025, 0.23 + i * 0.025, Vector3(0.02 * i, 0, -0.02 * i), Vector3(PI / 2 + 0.25 * i, 0.4 * i, 0), cols[i])
		t.scale = Vector3(1.0, 1.0, 0.8)
	B.add_plate(p, Vector3(0.1, 0.12, 0.5), Vector3(0, 0, 0.0), Color(0.15, 0.15, 0.16), "none", Vector3(0, 0.3, 0), 0.02)  # tape
	B.add_plate(p, Vector3(0.02, 0.05, 0.2), Vector3(0.28, 0.0, 0.1), Color(0.9, 0.9, 0.85), "none")  # zip tie


static func _lens(p: Node3D, c: Color) -> void:
	ItemModels._mat(B.add_torus(p, 0.26, 0.33, Vector3.ZERO, Vector3(PI / 2, 0, 0), CHROME), ItemModels.shiny(CHROME, 0.15))
	ItemModels._mat(B.add_cylinder(p, 0.27, 0.06, Vector3.ZERO, Vector3(PI / 2, 0, 0), c), ItemModels.glass(c, 0.5, 0.6))
	ItemModels._mat(B.add_sphere(p, 0.06, Vector3(-0.1, 0.1, 0.05), Color(1, 1, 1)), ItemModels.glass(Color(1, 1, 1), 0.7, 1.0))
	B.add_plate(p, Vector3(0.5, 0.05, 0.3), Vector3(0, -0.36, 0.0), Color(0.15, 0.25, 0.2), "none", Vector3.ZERO, 0.02)  # lens cloth


static func _billet(p: Node3D, c: Color) -> void:
	B.add_plate(p, Vector3(0.75, 0.24, 0.34), Vector3.ZERO, Color(0.2, 0.18, 0.17), "none", Vector3.ZERO, 0.04)
	B.add_plate(p, Vector3(0.7, 0.04, 0.3), Vector3(0, 0.14, 0), Color(0.28, 0.25, 0.23), "none", Vector3.ZERO, 0.02)
	var seam := B.add_glow(p, Vector3(0.62, 0.015, 0.03), Vector3(0, 0.165, 0), c, 4.5)
	seam.rotation.y = 0.18
	B.add_glow(p, Vector3(0.03, 0.2, 0.36), Vector3(0.38, 0, 0), c.darkened(0.2), 2.5)
	B.add_sphere(p, 0.05, Vector3(-0.2, 0.17, 0.08), c, true)


static func _board(p: Node3D, c: Color) -> void:
	B.add_plate(p, Vector3(0.66, 0.04, 0.44), Vector3.ZERO, ItemModels.PCB, "none", Vector3.ZERO, 0.01)
	for i in 4:
		B.add_glow(p, Vector3(0.5, 0.006, 0.012), Vector3(0, 0.025, -0.15 + i * 0.09), c, 1.6)
	B.add_plate(p, Vector3(0.18, 0.07, 0.18), Vector3(0.16, 0.05, 0.05), Color(0.07, 0.07, 0.08), "none")
	ItemModels._mat(B.add_rod(p, 0.015, 0.4, Vector3(-0.24, 0.2, -0.15), Vector3.ZERO, CHROME), ItemModels.shiny(CHROME, 0.2))
	B.add_sphere(p, 0.035, Vector3(-0.24, 0.41, -0.15), c, true)
