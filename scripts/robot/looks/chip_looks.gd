extends RefCounted
## AI chip models (see PartLooks). Chips never show on the robot, only as
## pickups, shop items and inventory icons. A look is "<form>_<topper>":
##   form by rarity: cracked (Junk) -> board (Scrap) -> socket (Standard,
##   socketed chip with heat sink) -> cart (Refined, sealed cartridge with a
##   light bar) -> array (Elite, purple glass stack on a heat-sink plinth) ->
##   module (Legendary, gold module with a hologram) ->
##   crystal / seal (Mystic)
##   topper by behaviour, so no two chips of one rarity look alike.

const B := preload("res://scripts/robot/robot_builder.gd")

const PCB := Color(0.1, 0.35, 0.18)
const LOOKS: Array[String] = [
	"cracked_tape",
	"board_fan", "board_magnet", "board_trigger", "board_crate", "board_tripwire",
	"socket_lens", "socket_shield", "socket_claw", "socket_wing", "socket_coil", "socket_flame", "socket_spring",
	"cart_fangs", "cart_bolt", "cart_gear", "cart_anvil",
	"module_ghost", "module_dish",
	"crystal_eye", "seal_ward",
	# More Parts (2026-12-19); "array" is the Elite form.
	"board_knuckle", "socket_valve", "cart_shoe",
	"array_drop", "array_wall", "module_pyre", "module_snow", "crystal_halo",
	# Elite variety (2026-12-20):
	"array_bolt", "array_magnet",
]


static func build(look: String, pv: Node3D, ctx: Dictionary) -> float:
	var parts := look.split("_", true, 1)
	var form := parts[0]
	var topper := parts[1] if parts.size() > 1 else ""
	var tc: Color = Loot.tier_color(int(ctx.get("tier", 1)))
	var top := _form(pv, form, tc)
	# Toppers are what tells chips of one rarity apart, so draw them big.
	var tp := Node3D.new()
	tp.name = "topper"
	tp.position = top
	tp.scale = Vector3.ONE * (1.9 if form in ["cart", "seal"] else 1.4)
	pv.add_child(tp)
	_topper(tp, topper, Vector3.ZERO, tc)
	return 0.0


## Builds the base and returns the point the topper sits on.
static func _form(pv: Node3D, form: String, tc: Color) -> Vector3:
	match form:
		"cracked":
			B.add_plate(pv, Vector3(0.26, 0.04, 0.34), Vector3(-0.13, 0, 0), PCB.darkened(0.3), "secondary", Vector3(0, 0, 0.05))
			B.add_plate(pv, Vector3(0.24, 0.04, 0.34), Vector3(0.14, -0.01, 0.02), PCB.darkened(0.3), "secondary", Vector3(0, 0.12, -0.08))
			B.add_plate(pv, Vector3(0.16, 0.05, 0.12), Vector3(0, 0.03, 0), B.DARK, "trim")
			return Vector3(0, 0.05, 0)
		"board":
			B.add_plate(pv, Vector3(0.5, 0.04, 0.36), Vector3.ZERO, PCB, "secondary")
			for k in 8:   # gold edge pins
				B.add_plate(pv, Vector3(0.03, 0.02, 0.06), Vector3(-0.21 + k * 0.06, 0.0, 0.2), B.GOLD, "trim")
			for k in 5:   # traces
				B.add_plate(pv, Vector3(0.36, 0.005, 0.01), Vector3(0, 0.022, -0.14 + k * 0.06), Color(0.75, 0.62, 0.25), "none")
			B.add_plate(pv, Vector3(0.16, 0.04, 0.16), Vector3(0, 0.04, -0.02), B.DARK, "trim")
			return Vector3(0, 0.06, -0.02)
		"socket":
			B.add_plate(pv, Vector3(0.44, 0.05, 0.44), Vector3.ZERO, Color(0.12, 0.2, 0.32), "secondary")
			B.add_plate(pv, Vector3(0.3, 0.06, 0.3), Vector3(0, 0.05, 0), Color(0.85, 0.8, 0.65), "none")   # ceramic socket
			B.add_plate(pv, Vector3(0.24, 0.05, 0.24), Vector3(0, 0.1, 0), B.DARK, "trim")
			for k in 6:   # heat-sink fins
				B.add_plate(pv, Vector3(0.22, 0.08, 0.015), Vector3(0, 0.16, -0.1 + k * 0.04), B.STEEL, "none")
			B.add_glow(pv, Vector3(0.04, 0.01, 0.04), Vector3(0.17, 0.08, 0.17), tc, 2.5)
			return Vector3(0, 0.22, 0)
		"cart":
			B.add_plate(pv, Vector3(0.36, 0.12, 0.48), Vector3.ZERO, Color(0.2, 0.22, 0.26), "secondary")
			B.add_plate(pv, Vector3(0.38, 0.03, 0.5), Vector3(0, 0.07, 0), B.STEEL, "none")
			B.add_glow(pv, Vector3(0.28, 0.02, 0.04), Vector3(0, 0.09, -0.18), tc, 3.0)   # light bar
			B.add_plate(pv, Vector3(0.3, 0.06, 0.05), Vector3(0, -0.02, 0.26), B.GOLD, "trim")   # contact edge
			for k in 3:   # grip ridges
				B.add_plate(pv, Vector3(0.38, 0.02, 0.02), Vector3(0, 0.09, 0.1 + k * 0.05), B.DARK, "none")
			return Vector3(0, 0.1, 0)
		"array":
			B.add_plate(pv, Vector3(0.42, 0.08, 0.42), Vector3.ZERO, Color(0.16, 0.12, 0.22), "secondary")
			for k in 3:   # stacked glass wafers, offset like a fanned deck
				var wafer := B.add_plate(pv, Vector3(0.32, 0.03, 0.26), Vector3(-0.03 + k * 0.03, 0.07 + k * 0.05, -0.02 + k * 0.02), tc.lightened(0.15 * k), "none")
				wafer.material_override = B.make_mat(tc.lightened(0.15 * k), true, 1.4)
			for sx in [-1.0, 1.0]:   # side heat-sink fins
				for k in 3:
					B.add_plate(pv, Vector3(0.02, 0.1, 0.36), Vector3(sx * (0.19 + k * 0.03), 0.04, 0), B.STEEL, "none")
			return Vector3(0, 0.22, 0.02)
		"module":
			B.add_plate(pv, Vector3(0.44, 0.1, 0.44), Vector3.ZERO, B.DARK, "secondary")
			B.add_plate(pv, Vector3(0.46, 0.03, 0.46), Vector3(0, 0.06, 0), B.GOLD, "trim")
			for sx in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					B.add_cone(pv, 0.03, 0.02, 0.06, Vector3(sx * 0.18, 0.1, sz * 0.18), Vector3.ZERO, B.GOLD)
			B.add_cone(pv, 0.1, 0.1, 0.02, Vector3(0, 0.08, 0), Vector3.ZERO, tc, true, 20)   # projector lens
			var holo := B.add_cone(pv, 0.02, 0.16, 0.24, Vector3(0, 0.2, 0), Vector3.ZERO, tc, true, 20)
			var m := holo.material_override as StandardMaterial3D
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.albedo_color.a = 0.25
			return Vector3(0, 0.36, 0)
		"crystal":
			B.add_cone(pv, 0.2, 0.24, 0.06, Vector3(0, 0, 0), Vector3.ZERO, Color(0.1, 0.05, 0.08), false, 6)
			B.add_cone(pv, 0.12, 0.0, 0.4, Vector3(0, 0.23, 0), Vector3.ZERO, tc, true, 6)
			B.add_cone(pv, 0.12, 0.12, 0.06, Vector3(0, 0.06, 0), Vector3.ZERO, tc, true, 6)
			for k in 4:   # side shards
				var a := TAU * k / 4.0
				B.add_cone(pv, 0.05, 0.0, 0.2, Vector3(cos(a) * 0.15, 0.1, sin(a) * 0.15), Vector3(sin(a) * 0.4, 0, -cos(a) * 0.4), tc.lightened(0.2), true, 4)
			return Vector3(0, 0.2, 0)
		"seal":
			B.add_cylinder(pv, 0.24, 0.07, Vector3.ZERO, Vector3.ZERO, Color(0.1, 0.05, 0.08))
			B.add_torus(pv, 0.21, 0.25, Vector3(0, 0.04, 0), Vector3.ZERO, B.GOLD)
			for k in 8:   # rune notches
				var a := TAU * k / 8.0
				B.add_glow(pv, Vector3(0.04, 0.01, 0.02), Vector3(cos(a) * 0.17, 0.045, sin(a) * 0.17), tc, 3.0).rotation.y = -a
			return Vector3(0, 0.05, 0)
	return Vector3.ZERO


static func _topper(pv: Node3D, topper: String, at: Vector3, tc: Color) -> void:
	match topper:
		"tape":
			B.add_plate(pv, Vector3(0.08, 0.01, 0.4), at + Vector3(0, -0.02, 0), Color(0.75, 0.7, 0.55), "none", Vector3(0, 0.3, 0))
		"fan":
			B.add_cylinder(pv, 0.09, 0.03, at + Vector3(0, 0.02, 0), Vector3.ZERO, B.DARK)
			for k in 5:
				B.add_plate(pv, Vector3(0.16, 0.01, 0.03), at + Vector3(0, 0.04, 0), B.STEEL, "none", Vector3(0, TAU * k / 5.0, 0.3))
		"magnet":
			for sx in [-1.0, 1.0]:
				B.add_plate(pv, Vector3(0.05, 0.14, 0.05), at + Vector3(sx * 0.06, 0.07, 0), Color(0.85, 0.15, 0.12) if sx < 0 else B.STEEL, "none")
			B.add_plate(pv, Vector3(0.17, 0.05, 0.05), at + Vector3(0, 0.14, 0), Color(0.85, 0.15, 0.12), "none")
		"trigger":
			B.add_cylinder(pv, 0.06, 0.04, at + Vector3(0, 0.02, 0), Vector3.ZERO, B.HAZARD)
			B.add_sphere(pv, 0.045, at + Vector3(0, 0.05, 0), Color(0.95, 0.1, 0.1), true)
		"crate":
			B.add_plate(pv, Vector3(0.14, 0.1, 0.12), at + Vector3(0, 0.05, 0), Color(0.55, 0.4, 0.22), "none")
			B.add_plate(pv, Vector3(0.15, 0.02, 0.02), at + Vector3(0, 0.07, 0.061), Color(0.3, 0.2, 0.1), "none")
		"tripwire":
			B.add_cylinder(pv, 0.05, 0.06, at + Vector3(-0.08, 0.03, 0), Vector3(0, 0, PI / 2), Color(0.6, 0.5, 0.3))
			B.add_strut(pv, at + Vector3(-0.05, 0.03, 0), at + Vector3(0.18, 0.03, 0.1), 0.01, Color(0.8, 0.8, 0.8))
			B.add_cone(pv, 0.04, 0.02, 0.05, at + Vector3(0.18, 0.04, 0.1), Vector3.ZERO, B.GOLD)   # bell
		"lens":
			B.add_rod(pv, 0.06, 0.1, at + Vector3(0, 0.05, 0), Vector3.ZERO, B.DARK)
			B.add_sphere(pv, 0.05, at + Vector3(0, 0.11, 0), B.GLOW_LASER, true)
		"shield":
			B.add_plate(pv, Vector3(0.16, 0.18, 0.03), at + Vector3(0, 0.09, 0), Color(0.3, 0.5, 0.75), "none")
			B.add_cone(pv, 0.08, 0.0, 0.08, at + Vector3(0, -0.02, 0), Vector3(PI, 0, 0), Color(0.3, 0.5, 0.75), false, 4)
		"claw":
			for k in 3:
				var a := TAU * k / 3.0
				B.add_strut(pv, at, at + Vector3(cos(a) * 0.08, 0.12, sin(a) * 0.08), 0.025, B.STEEL)
			B.add_sphere(pv, 0.03, at + Vector3(0, 0.05, 0), B.GOLD)
		"wing":
			for sx in [-1.0, 1.0]:
				B.add_plate(pv, Vector3(0.16, 0.015, 0.08), at + Vector3(sx * 0.09, 0.06, 0), Color(0.92, 0.92, 0.95), "none", Vector3(0, 0, sx * 0.5))
		"coil":
			for k in 4:
				B.add_torus(pv, 0.04, 0.06, at + Vector3(0, 0.02 + k * 0.035, 0), Vector3.ZERO, B.COPPER)
			B.add_sphere(pv, 0.035, at + Vector3(0, 0.17, 0), B.GLOW_ARC, true)
		"flame":
			B.add_cone(pv, 0.06, 0.0, 0.16, at + Vector3(0, 0.08, 0), Vector3.ZERO, B.GLOW_FIRE, true, 8)
			B.add_cone(pv, 0.035, 0.0, 0.1, at + Vector3(0.05, 0.05, 0.02), Vector3(0, 0, -0.3), Color(1.0, 0.8, 0.3), true, 8)
		"spring":
			for k in 5:
				B.add_torus(pv, 0.035, 0.05, at + Vector3(0, 0.02 + k * 0.03, 0), Vector3(0.2 * (k % 2), 0, 0), B.STEEL)
			B.add_plate(pv, Vector3(0.1, 0.02, 0.1), at + Vector3(0, 0.17, 0), Color(0.9, 0.3, 0.2), "none")
		"fangs":
			for k in 4:
				B.add_cone(pv, 0.03, 0.0, 0.12, at + Vector3(-0.09 + k * 0.06, 0.06, -0.1), Vector3.ZERO, Color(0.95, 0.15, 0.12), true, 4)
		"bolt":
			B.add_plate(pv, Vector3(0.04, 0.12, 0.03), at + Vector3(-0.02, 0.07, 0), B.HAZARD, "none", Vector3(0, 0, 0.5))
			B.add_plate(pv, Vector3(0.04, 0.12, 0.03), at + Vector3(0.03, 0.15, 0), B.HAZARD, "none", Vector3(0, 0, 0.5))
		"gear":
			B.add_cylinder(pv, 0.08, 0.03, at + Vector3(0, 0.02, 0), Vector3.ZERO, B.STEEL)
			for k in 8:
				var a := TAU * k / 8.0
				B.add_plate(pv, Vector3(0.03, 0.03, 0.03), at + Vector3(cos(a) * 0.09, 0.02, sin(a) * 0.09), B.STEEL, "none")
		"anvil":
			B.add_plate(pv, Vector3(0.16, 0.05, 0.08), at + Vector3(0, 0.09, 0), B.DARK, "none")
			B.add_plate(pv, Vector3(0.06, 0.06, 0.05), at + Vector3(0, 0.04, 0), B.DARK, "none")
			B.add_cone(pv, 0.025, 0.0, 0.07, at + Vector3(0.11, 0.09, 0), Vector3(0, 0, -PI / 2), B.DARK)
			B.add_glow(pv, Vector3(0.05, 0.02, 0.03), at + Vector3(0, 0.12, 0), B.GLOW_FIRE, 3.0)
		"ghost":
			var g := B.add_sphere(pv, 0.07, at + Vector3(0, 0.02, 0), Color(0.85, 0.95, 1.0), true)
			g.scale = Vector3(1.0, 1.4, 1.0)
			for k in 3:
				B.add_cone(pv, 0.025, 0.0, 0.06, at + Vector3(-0.04 + k * 0.04, -0.08, 0), Vector3(PI, 0, 0), Color(0.85, 0.95, 1.0), true, 6)
		"dish":
			B.add_cone(pv, 0.03, 0.1, 0.05, at + Vector3(0, 0.0, 0), Vector3(0.5, 0, 0), B.STEEL, false, 16)
			B.add_sphere(pv, 0.025, at + Vector3(0, 0.05, -0.04), tc, true)
		"eye":
			B.add_sphere(pv, 0.07, at + Vector3(0, 0.04, -0.09), Color(1.0, 0.95, 0.9), true)
			B.add_sphere(pv, 0.035, at + Vector3(0, 0.04, -0.15), Color(0.1, 0.0, 0.05))
		"knuckle":   # brass knuckles
			for k in 4:
				B.add_torus(pv, 0.02, 0.035, at + Vector3(-0.09 + k * 0.06, 0.06, 0), Vector3(PI / 2, 0, 0), B.GOLD)
			B.add_plate(pv, Vector3(0.24, 0.03, 0.04), at + Vector3(0, 0.02, 0.03), B.GOLD, "none")
		"valve":   # pressure valve wheel on a pipe stub
			B.add_rod(pv, 0.03, 0.1, at + Vector3(0, 0.05, 0), Vector3.ZERO, B.COPPER)
			B.add_torus(pv, 0.06, 0.08, at + Vector3(0, 0.11, 0), Vector3.ZERO, Color(0.85, 0.15, 0.12))
			for k in 2:
				B.add_plate(pv, Vector3(0.14, 0.015, 0.015), at + Vector3(0, 0.11, 0), Color(0.85, 0.15, 0.12), "none", Vector3(0, k * PI / 2, 0))
		"shoe":   # winged sprint shoe
			B.add_plate(pv, Vector3(0.08, 0.06, 0.18), at + Vector3(0, 0.03, 0), Color(0.9, 0.9, 0.92), "none")
			B.add_plate(pv, Vector3(0.09, 0.02, 0.2), at + Vector3(0, 0.0, 0), Color(0.9, 0.3, 0.2), "none")
			B.add_plate(pv, Vector3(0.12, 0.015, 0.06), at + Vector3(0.07, 0.07, 0.05), Color(0.95, 0.95, 1.0), "none", Vector3(0, 0, 0.6))
		"drop":   # blood drop
			B.add_sphere(pv, 0.06, at + Vector3(0, 0.05, 0), Color(0.75, 0.05, 0.1), true)
			B.add_cone(pv, 0.055, 0.0, 0.1, at + Vector3(0, 0.12, 0), Vector3.ZERO, Color(0.75, 0.05, 0.1), true, 12)
		"wall":   # little brick wall
			for row in 2:
				for k in 3:
					B.add_plate(pv, Vector3(0.07, 0.04, 0.05), at + Vector3(-0.08 + k * 0.08 + row * 0.04, 0.025 + row * 0.045, 0), Color(0.6, 0.6, 0.62), "none")
		"pyre":   # brazier of flames
			B.add_cone(pv, 0.07, 0.05, 0.06, at + Vector3(0, 0.03, 0), Vector3.ZERO, B.DARK)
			for k in 3:
				var a := TAU * k / 3.0
				B.add_cone(pv, 0.035, 0.0, 0.14, at + Vector3(cos(a) * 0.03, 0.13, sin(a) * 0.03), Vector3.ZERO, B.GLOW_FIRE, true, 6)
		"snow":   # six-armed snowflake
			for k in 3:
				B.add_plate(pv, Vector3(0.2, 0.02, 0.02), at + Vector3(0, 0.08, 0), Color(0.75, 0.95, 1.0), "none", Vector3(0, 0, PI / 3 * k))
			B.add_sphere(pv, 0.03, at + Vector3(0, 0.08, 0), Color(0.8, 1.0, 1.0), true)
		"halo":   # floating double halo
			B.add_torus(pv, 0.08, 0.1, at + Vector3(0, 0.12, 0), Vector3.ZERO, B.GOLD, true)
			B.add_torus(pv, 0.05, 0.065, at + Vector3(0, 0.18, 0), Vector3(0.3, 0, 0), tc, true)
		"ward":
			B.add_cone(pv, 0.05, 0.0, 0.18, at + Vector3(0, 0.09, 0), Vector3.ZERO, B.GOLD, false, 4)
			for k in 4:
				var a := TAU * k / 4.0
				B.add_cone(pv, 0.03, 0.0, 0.1, at + Vector3(cos(a) * 0.11, 0.04, sin(a) * 0.11), Vector3.ZERO, tc, true, 4)
