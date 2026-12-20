class_name RobotStyles
extends RefCounted
## Body (chassis) and head silhouettes. Each chassis part has a "style" and
## each head part has a "style" in the part data; this file turns them into
## distinct shapes so a variant reads at a glance, and its stat tradeoff
## (data/builder/40_heads.json, chassis "mods") matches the look:
##   heavy and armoured looks bulky, fast looks narrow, sensors look tall.
##
## Called from RobotBuilder: torso(...) replaces the default torso block and
## head(...) builds a fitted head part. Uses RobotBuilder's mesh helpers so
## paint roles, damage tinting and materials match every other part.

const RB := preload("res://scripts/robot/robot_builder.gd")

## Chassis styles drawn here. Anything else ("boxy", "scrap", "") keeps
## RobotBuilder's default torso.
## Head parts are drawn a bit larger than the stock head so they read at a glance.
const HEAD_SCALE := 1.3
const TORSO_STYLES: Array[String] = ["frame", "bulwark", "wedge", "dome", "barrel", "crate", "spine", "monolith"]
const HEAD_STYLES: Array[String] = ["visor", "bucket", "dome", "mono", "jaw", "mast", "crest", "antenna", "compound", "cupola", "halo", "junk",
	"welder", "stag", "lantern", "warmask", "crown"]  # More Parts (2026-12-19)


static func has_torso(style: String) -> bool:
	return TORSO_STYLES.has(style)


# ===================================================================== torso
## Builds the torso for `style` into the chassis pivot. w/h/d is the chassis size.
static func torso(pv: Node3D, style: String, w: float, h: float, d: float, col: Color, eye: Color) -> void:
	var dark := col.darkened(0.45)
	var mid := col.darkened(0.2)
	match style:
		"frame":
			# Open skeletal frame: light, fast, exposed. Spine + ribs + small chest plate.
			# (Primary chest plate first: the paint system and its tests read the first mesh.)
			RB.add_plate(pv, Vector3(w * 0.55, h * 0.42, 0.1), Vector3(0, h * 0.14, -d * 0.36), col, "primary", Vector3(-0.12, 0, 0))
			for sx in [-1.0, 1.0]:
				RB.add_rod(pv, 0.06, h * 0.95, Vector3(sx * w * 0.3, 0, 0), Vector3.ZERO, RB.STEEL)
				RB.add_rod(pv, 0.05, d * 0.8, Vector3(sx * w * 0.3, h * 0.4, 0), Vector3(PI / 2, 0, 0), RB.STEEL)
				RB.add_rod(pv, 0.05, d * 0.8, Vector3(sx * w * 0.3, -h * 0.35, 0), Vector3(PI / 2, 0, 0), RB.STEEL)
			for i in 4:
				RB.add_rod(pv, 0.035, w * 0.62, Vector3(0, h * (0.32 - i * 0.2), d * 0.3), Vector3(0, 0, PI / 2), RB.DARK)
			RB.add_plate(pv, Vector3(w * 0.4, h * 0.5, d * 0.45), Vector3(0, 0, 0.02), mid, "secondary")
			RB.add_glow(pv, Vector3(0.06, h * 0.35, 0.06), Vector3(0, 0, d * 0.24), eye, 2.0)
			RB.add_plate(pv, Vector3(w * 0.7, 0.08, d * 0.7), Vector3(0, h * 0.47, 0), dark, "trim")
			# Recovery frame with double tow eyes, pinned skid plate and exposed cooler.
			var ochre := Color("e68b27")
			var ink := Color("24282a")
			RB.add_plate(pv, Vector3(w * 0.78, 0.24, 0.24), Vector3(0, -0.19, -d * 0.4), ochre, "secondary", Vector3(-0.24, 0, 0))
			for k in 5:
				RB.add_plate(pv, Vector3(0.078, 0.204, 0.019), Vector3((k - 2) * 0.123, -0.164, -d * 0.4 - 0.122), ink, "none", Vector3(-0.24, 0, -0.4))
			for k in 4:
				RB.add_plate(pv, Vector3(w * 0.36, 0.024, 0.055), Vector3(0, h * 0.21 - k * 0.054, -d * 0.425), ink, "none")
			for side in [-1, 1]:
				var x: float = side * w * 0.34
				RB.add_plate(pv, Vector3(0.155, 0.48, 0.24), Vector3(x, 0.13, -0.33), ochre, "secondary", Vector3(-0.12, 0, 0))
				RB.add_torus(pv, 0.053, 0.086, Vector3(x, -0.18, -0.54), Vector3(PI / 2, 0, 0), RB.STEEL)
				for y in [0.0, 0.28]:
					RB.add_rod(pv, 0.035, 0.08, Vector3(x, y, -0.45), Vector3(PI / 2, 0, 0), RB.STEEL)
				RB.add_plate(pv, Vector3(0.21, 0.53, 0.26), Vector3(x, 0.1, 0.37), ochre, "secondary")
				RB.add_glow(pv, Vector3(0.135, 0.034, 0.04), Vector3(x, 0.27, 0.5), Color("ff5527"), 2.3)
				RB.add_strut(pv, Vector3(x, 0.28, 0.36), Vector3(x, 0.57, 0.26), 0.043, RB.STEEL)
			RB.add_rod(pv, 0.014, 0.63, Vector3(-0.4, 0.73, 0.32), Vector3(0.15, 0, 0.09), ink)
		"bulwark":
			# Stacked slab armour: thick glacis, layered side skirts. Heavy and slow.
			RB.add_plate(pv, Vector3(w * 0.9, h * 0.8, d * 0.86), Vector3(0, h * 0.04, 0), col, "primary")
			RB.add_plate(pv, Vector3(w * 0.94, h * 0.55, 0.22), Vector3(0, h * 0.1, -d * 0.45 - 0.08), col.lightened(0.05), "primary",
				Vector3(-0.28, 0, 0))
			RB.add_plate(pv, Vector3(w * 0.8, h * 0.18, 0.18), Vector3(0, -h * 0.3, -d * 0.46), mid, "secondary", Vector3(0.2, 0, 0))
			for sx in [-1.0, 1.0]:
				for k in 2:
					RB.add_plate(pv, Vector3(0.12, h * (0.62 - k * 0.18), d * (0.82 - k * 0.1)),
						Vector3(sx * (w * 0.47 + 0.06 + k * 0.08), -h * 0.02 - k * 0.06, 0), mid if k == 0 else dark, "secondary")
			RB.add_plate(pv, Vector3(w * 0.84, 0.14, d * 0.8), Vector3(0, h * 0.47, 0), dark, "trim")
			for i in 5:
				RB.add_sphere(pv, 0.035, Vector3(-w * 0.36 + i * w * 0.18, h * 0.32, -d * 0.52 - 0.12), RB.STEEL)
		"wedge":
			# Forward-raked wedge: low and narrow nose for speed, thin armour.
			RB.add_plate(pv, Vector3(w * 0.8, h * 0.62, d * 0.7), Vector3(0, h * 0.0, d * 0.1), col, "primary")
			RB.add_plate(pv, Vector3(w * 0.7, 0.12, d * 0.75), Vector3(0, h * 0.22, -d * 0.3), col.lightened(0.06), "primary",
				Vector3(-0.42, 0, 0))
			RB.add_plate(pv, Vector3(w * 0.6, 0.1, d * 0.6), Vector3(0, -h * 0.2, -d * 0.32), mid, "secondary", Vector3(0.3, 0, 0))
			for sx in [-1.0, 1.0]:
				RB.add_plate(pv, Vector3(0.08, h * 0.5, d * 0.9), Vector3(sx * w * 0.4, 0.0, -d * 0.05), dark, "trim",
					Vector3(0, sx * 0.22, 0))
				RB.add_glow(pv, Vector3(0.03, 0.03, d * 0.55), Vector3(sx * w * 0.3, h * 0.25, -d * 0.2), eye, 2.5)
			RB.add_plate(pv, Vector3(w * 0.3, h * 0.25, 0.3), Vector3(0, h * 0.35, d * 0.3), dark, "trim")
		"dome":
			# Rounded turtle shell: deflects hits, but the shell crowds the arms (less accurate).
			var shell := RB.add_sphere(pv, 0.5, Vector3(0, h * 0.06, 0), col)
			shell.scale = Vector3(w * 0.95, h * 0.95, d * 0.95)
			shell.set_meta("paint_role", "primary")
			RB.add_torus(pv, 0.42, 0.5, Vector3(0, -h * 0.12, 0), Vector3.ZERO, dark).scale = Vector3(w * 1.05, 1.0, d * 1.05)
			RB.add_plate(pv, Vector3(w * 0.5, h * 0.25, d * 0.5), Vector3(0, -h * 0.38, 0), dark, "trim")
			for i in 3:
				var a := -0.6 + i * 0.6
				RB.add_glow(pv, Vector3(0.05, 0.05, 0.05), Vector3(sin(a) * w * 0.42, h * 0.18, -cos(a) * d * 0.42), eye, 2.5)
		"barrel":
			# Horizontal drum: big internal volume, banded radiators run cool, soft sides.
			var drum := RB.add_cylinder(pv, 0.5, 1.0, Vector3(0, 0, 0), Vector3(PI / 2, 0, 0), col)
			drum.scale = Vector3(w * 0.85, d * 0.9, h * 0.85)
			drum.set_meta("paint_role", "primary")
			for k in 3:
				RB.add_torus(pv, 0.47, 0.53, Vector3(0, 0, -d * 0.35 + k * d * 0.35), Vector3(PI / 2, 0, 0), dark).scale = \
					Vector3(w * 0.86, h * 0.86, 1.0)
			RB.add_plate(pv, Vector3(w * 0.5, h * 0.2, d * 0.7), Vector3(0, -h * 0.42, 0), dark, "trim")
			for i in 5:
				RB.add_plate(pv, Vector3(0.04, h * 0.4, 0.05), Vector3(-w * 0.2 + i * w * 0.1, h * 0.05, -d * 0.47), RB.DARK, "trim")
		"crate":
			# Cargo crate: slatted box, corner brackets, hazard stripes. Hauls a lot.
			RB.add_plate(pv, Vector3(w * 0.9, h * 0.82, d * 0.88), Vector3(0, h * 0.02, 0), col, "primary", Vector3.ZERO, 0.02)
			for i in 4:
				RB.add_plate(pv, Vector3(w * 0.92, 0.05, 0.04), Vector3(0, -h * 0.3 + i * h * 0.2, -d * 0.45), dark, "trim")
			for sx in [-1.0, 1.0]:
				for sy in [-1.0, 1.0]:
					RB.add_plate(pv, Vector3(0.14, 0.14, d * 0.92), Vector3(sx * w * 0.44, sy * h * 0.39, 0), RB.DARK, "trim")
				RB.add_rod(pv, 0.03, 0.3, Vector3(sx * w * 0.47, h * 0.05, 0), Vector3(PI / 2, 0, 0), RB.STEEL)
			for i in 5:
				RB.add_plate(pv, Vector3(0.12, 0.06, 0.02), Vector3(-w * 0.3 + i * w * 0.15, -h * 0.38, -d * 0.46),
					RB.HAZARD if i % 2 == 0 else RB.DARK, "none", Vector3(0, 0, 0.6))
		"spine":
			# Narrow conductor column with exposed coils: hits harder, runs hot.
			RB.add_plate(pv, Vector3(w * 0.45, h * 0.95, d * 0.55), Vector3(0, 0, 0), col, "primary")
			RB.add_plate(pv, Vector3(w * 0.75, h * 0.3, d * 0.7), Vector3(0, h * 0.28, 0), mid, "secondary")
			RB.add_plate(pv, Vector3(w * 0.55, h * 0.18, d * 0.6), Vector3(0, -h * 0.38, 0), dark, "trim")
			for k in 4:
				RB.add_torus(pv, 0.16, 0.22, Vector3(0, -h * 0.25 + k * 0.12, -d * 0.3), Vector3(PI / 2, 0, 0), RB.COPPER)
			RB.add_glow(pv, Vector3(0.05, h * 0.6, 0.05), Vector3(0, -h * 0.05, -d * 0.31), eye, 3.0)
			for sx in [-1.0, 1.0]:
				RB.add_rod(pv, 0.04, h * 0.7, Vector3(sx * w * 0.3, -h * 0.05, d * 0.2), Vector3.ZERO, RB.COPPER)
		"monolith":
			# Tall obelisk slab with glowing seams: huge armour and sensors, ponderous.
			RB.add_plate(pv, Vector3(w * 0.7, h * 1.1, d * 0.7), Vector3(0, h * 0.1, 0), col, "primary", Vector3.ZERO, 0.03)
			RB.add_plate(pv, Vector3(w * 0.88, h * 0.4, d * 0.86), Vector3(0, -h * 0.25, 0), dark, "secondary")
			for sx in [-1.0, 1.0]:
				RB.add_glow(pv, Vector3(0.025, h * 0.9, 0.025), Vector3(sx * w * 0.2, h * 0.12, -d * 0.36), eye, 3.0)
			RB.add_glow(pv, Vector3(w * 0.5, 0.025, 0.025), Vector3(0, h * 0.35, -d * 0.36), eye, 3.0)
			RB.add_plate(pv, Vector3(w * 0.5, 0.1, d * 0.5), Vector3(0, h * 0.68, 0), mid, "trim")


# ====================================================================== head
## Builds a head part of `style` under `hr` (origin = neck top, facing -Z).
static func head(hr: Node3D, style: String, col: Color, eye: Color, tier: int) -> void:
	var dark := col.darkened(0.45)
	var mid := col.darkened(0.15)
	match style:
		"bucket":
			# Armoured helmet with a thin slit: tough, half blind.
			RB.add_plate(hr, Vector3(0.6, 0.44, 0.56), Vector3(0, 0.04, 0), col, "primary")
			RB.add_plate(hr, Vector3(0.66, 0.08, 0.62), Vector3(0, 0.27, 0), dark, "trim")
			RB.add_glow(hr, Vector3(0.36, 0.03, 0.04), Vector3(0, 0.06, -0.29), eye, 3.0)
			for sx in [-1.0, 1.0]:
				RB.add_sphere(hr, 0.035, Vector3(sx * 0.27, -0.06, -0.24), RB.STEEL)
		"dome":
			# Glass sensor dome on a thin collar: sees far, cracks easily.
			RB.add_plate(hr, Vector3(0.46, 0.12, 0.42), Vector3(0, -0.1, 0), dark, "trim")
			var g := RB.add_sphere(hr, 0.25, Vector3(0, 0.1, 0), eye.lerp(Color(0.6, 0.9, 1.0), 0.5), true)
			g.scale = Vector3(1.0, 0.8, 1.0)
			RB.add_torus(hr, 0.22, 0.26, Vector3(0, -0.02, 0), Vector3.ZERO, mid)
			RB.add_rod(hr, 0.012, 0.3, Vector3(0, 0.38, 0), Vector3.ZERO)
		"mono":
			# Single long-barrel lens: steady aim, narrow view.
			RB.add_plate(hr, Vector3(0.42, 0.32, 0.4), Vector3(0, 0, 0.02), mid, "secondary")
			RB.add_rod(hr, 0.13, 0.26, Vector3(0, 0, -0.3), Vector3(PI / 2, 0, 0), RB.DARK)
			RB.add_torus(hr, 0.1, 0.14, Vector3(0, 0, -0.44), Vector3(PI / 2, 0, 0), eye, true)
			RB.add_sphere(hr, 0.085, Vector3(0, 0, -0.41), eye.lerp(Color.WHITE, 0.3), true)
		"jaw":
			# Heavy brawler jaw with a grille: hits harder, aim wobbles.
			RB.add_plate(hr, Vector3(0.56, 0.3, 0.5), Vector3(0, 0.08, 0), col, "primary")
			RB.add_plate(hr, Vector3(0.62, 0.2, 0.42), Vector3(0, -0.14, -0.06), dark, "secondary", Vector3(0.2, 0, 0))
			for i in 4:
				RB.add_plate(hr, Vector3(0.04, 0.12, 0.04), Vector3(-0.15 + i * 0.1, -0.14, -0.29), RB.STEEL, "none")
			for sx in [-1.0, 1.0]:
				RB.add_glow(hr, Vector3(0.1, 0.05, 0.04), Vector3(sx * 0.13, 0.12, -0.26), eye, 3.0)
		"mast":
			# Periscope mast: tall scanner head, a bigger target.
			RB.add_plate(hr, Vector3(0.36, 0.22, 0.36), Vector3(0, -0.04, 0), mid, "secondary")
			RB.add_rod(hr, 0.06, 0.5, Vector3(0, 0.3, 0), Vector3.ZERO, RB.STEEL)
			RB.add_plate(hr, Vector3(0.3, 0.16, 0.24), Vector3(0, 0.6, -0.04), col, "primary")
			RB.add_glow(hr, Vector3(0.22, 0.05, 0.04), Vector3(0, 0.6, -0.17), eye, 3.0)
			RB.add_glow(hr, Vector3(0.1, 0.04, 0.04), Vector3(0, 0.0, -0.19), eye, 2.0)
		"crest":
			# Finned heat-sink crest: cools the frame, fins block side view.
			RB.add_plate(hr, Vector3(0.5, 0.3, 0.46), Vector3(0, 0, 0), mid, "secondary")
			RB.add_glow(hr, Vector3(0.38, 0.06, 0.04), Vector3(0, 0.02, -0.24), eye, 3.0)
			for i in 5:
				RB.add_plate(hr, Vector3(0.03, 0.22 - absf(i - 2) * 0.04, 0.4), Vector3(-0.16 + i * 0.08, 0.24, 0.02), RB.DARK, "trim")
			RB.add_glow(hr, Vector3(0.34, 0.02, 0.3), Vector3(0, 0.16, 0.02), RB.GLOW_FIRE, 2.0)
		"antenna":
			# Arc antenna array: coils and prongs, boosts arc damage, runs warm.
			RB.add_plate(hr, Vector3(0.46, 0.3, 0.42), Vector3(0, 0, 0), mid, "secondary")
			RB.add_glow(hr, Vector3(0.34, 0.05, 0.04), Vector3(0, 0.02, -0.22), eye, 3.0)
			for sx in [-1.0, 0.0, 1.0]:
				RB.add_rod(hr, 0.018, 0.42 if sx == 0.0 else 0.32, Vector3(sx * 0.16, 0.34, 0.05), Vector3(0, 0, -sx * 0.25), RB.COPPER)
				RB.add_sphere(hr, 0.04, Vector3(sx * 0.2, 0.52 if sx == 0.0 else 0.47, 0.05), RB.GLOW_ARC, true)
			RB.add_torus(hr, 0.08, 0.12, Vector3(0, 0.2, 0.05), Vector3.ZERO, RB.COPPER)
		"compound":
			# Insect compound eyes: wide view and decent aim, thin casing.
			RB.add_plate(hr, Vector3(0.44, 0.3, 0.4), Vector3(0, 0, 0.04), mid, "secondary")
			for sx in [-1.0, 1.0]:
				var e := RB.add_sphere(hr, 0.13, Vector3(sx * 0.17, 0.03, -0.18), eye.lerp(Color(0.2, 1.0, 0.6), 0.3), true)
				e.scale = Vector3(1.0, 1.15, 0.9)
			for k in 2:
				RB.add_sphere(hr, 0.05, Vector3(-0.06 + k * 0.12, 0.17, -0.18), eye, true)
		"cupola":
			# Armoured turret cupola with periscope blocks: very tough, heavy.
			var c := RB.add_cylinder(hr, 0.34, 0.34, Vector3(0, 0.04, 0), Vector3.ZERO, col)
			c.set_meta("paint_role", "primary")
			RB.add_cylinder(hr, 0.3, 0.08, Vector3(0, 0.25, 0), Vector3.ZERO, dark).set_meta("paint_role", "trim")
			for i in 4:
				var a := -0.9 + i * 0.6
				RB.add_plate(hr, Vector3(0.12, 0.08, 0.08), Vector3(sin(a) * 0.3, 0.12, -cos(a) * 0.3), RB.DARK, "trim", Vector3(0, a, 0))
				RB.add_glow(hr, Vector3(0.08, 0.025, 0.02), Vector3(sin(a) * 0.35, 0.12, -cos(a) * 0.35), eye, 2.5)
			RB.add_rod(hr, 0.03, 0.18, Vector3(0.18, 0.35, 0.1), Vector3.ZERO)
		"halo":
			# Relic halo: floating ring over a faceted crystal face.
			var f := RB.add_cone(hr, 0.22, 0.0, 0.4, Vector3(0, 0.04, 0), Vector3(PI, 0, 0), col, false, 6)
			f.set_meta("paint_role", "primary")
			RB.add_cone(hr, 0.22, 0.0, 0.26, Vector3(0, 0.37, 0), Vector3.ZERO, mid, false, 6)
			RB.add_glow(hr, Vector3(0.3, 0.04, 0.04), Vector3(0, 0.22, -0.18), eye, 3.5)
			RB.add_torus(hr, 0.3, 0.34, Vector3(0, 0.62, 0), Vector3(0.2, 0, 0), RB.GOLD, true)
		"welder":
			# Flip-up welding mask with a dark glass window and a hose.
			RB.add_plate(hr, Vector3(0.5, 0.42, 0.44), Vector3(0, 0, 0.02), col, "primary")
			RB.add_plate(hr, Vector3(0.54, 0.46, 0.06), Vector3(0, 0.02, -0.23), dark, "trim", Vector3(-0.12, 0, 0))
			RB.add_plate(hr, Vector3(0.3, 0.1, 0.03), Vector3(0, 0.06, -0.27), Color(0.05, 0.12, 0.08), "none", Vector3(-0.12, 0, 0))
			RB.add_glow(hr, Vector3(0.26, 0.03, 0.02), Vector3(0, 0.06, -0.29), RB.GLOW_FIRE, 2.2)
			for sx in [-1.0, 1.0]:
				RB.add_cylinder(hr, 0.05, 0.06, Vector3(sx * 0.27, 0.02, 0), Vector3(0, 0, PI / 2), RB.STEEL)
			RB.add_strut(hr, Vector3(0.15, -0.18, 0.15), Vector3(0.25, -0.3, 0.3), 0.04, RB.DARK)   # air hose
		"stag":
			# Antlered skull: short snout, two branching antlers.
			RB.add_plate(hr, Vector3(0.44, 0.32, 0.46), Vector3(0, 0, 0), mid, "secondary")
			RB.add_plate(hr, Vector3(0.26, 0.18, 0.24), Vector3(0, -0.06, -0.3), col, "primary")
			for sx in [-1.0, 1.0]:
				RB.add_glow(hr, Vector3(0.08, 0.05, 0.03), Vector3(sx * 0.14, 0.06, -0.24), eye, 3.0)
				var base := Vector3(sx * 0.16, 0.16, 0.02)
				var tip := base + Vector3(sx * 0.3, 0.42, 0.06)
				RB.add_strut(hr, base, tip, 0.05, Color(0.78, 0.7, 0.55))
				for k in 2:   # tines
					var at := base.lerp(tip, 0.45 + k * 0.3)
					RB.add_strut(hr, at, at + Vector3(sx * 0.02, 0.16, -0.12), 0.035, Color(0.78, 0.7, 0.55))
		"lantern":
			# Caged storm lantern: glass globe in a wire cage, carry ring on top.
			RB.add_plate(hr, Vector3(0.4, 0.08, 0.4), Vector3(0, -0.16, 0), dark, "trim")
			var globe := RB.add_sphere(hr, 0.2, Vector3(0, 0.06, 0), eye.lerp(Color(1.0, 0.9, 0.6), 0.5), true)
			globe.scale = Vector3(1.0, 1.25, 1.0)
			for k in 4:
				var a := TAU * k / 4.0 + PI / 4
				RB.add_rod(hr, 0.015, 0.46, Vector3(cos(a) * 0.22, 0.06, sin(a) * 0.22), Vector3.ZERO, col)
			RB.add_plate(hr, Vector3(0.36, 0.06, 0.36), Vector3(0, 0.31, 0), col, "primary")
			RB.add_torus(hr, 0.07, 0.1, Vector3(0, 0.42, 0), Vector3(PI / 2, 0, 0), RB.STEEL)
		"warmask":
			# Oni war mask: horned brow, fanged grimace, slit eyes.
			RB.add_plate(hr, Vector3(0.54, 0.44, 0.42), Vector3(0, 0, 0.04), dark, "trim")
			RB.add_plate(hr, Vector3(0.56, 0.46, 0.06), Vector3(0, 0, -0.2), Color(0.7, 0.12, 0.1), "primary")
			RB.add_plate(hr, Vector3(0.5, 0.08, 0.08), Vector3(0, 0.14, -0.25), dark, "trim", Vector3(0, 0, 0))   # heavy brow
			for sx in [-1.0, 1.0]:
				RB.add_glow(hr, Vector3(0.12, 0.03, 0.02), Vector3(sx * 0.13, 0.07, -0.24), eye, 3.2)
				RB.add_cone(hr, 0.05, 0.0, 0.28, Vector3(sx * 0.22, 0.32, -0.12), Vector3(-0.3, 0, -sx * 0.4), RB.GOLD)   # horn
				RB.add_cone(hr, 0.025, 0.0, 0.08, Vector3(sx * 0.1, -0.14, -0.25), Vector3(PI, 0, 0), Color(0.95, 0.92, 0.85))   # fang
		"crown":
			# Crown of wires: thin face under a ring of copper spikes and floating sparks.
			RB.add_plate(hr, Vector3(0.4, 0.34, 0.38), Vector3(0, 0, 0.02), mid, "secondary")
			RB.add_glow(hr, Vector3(0.3, 0.04, 0.03), Vector3(0, 0.02, -0.18), eye, 3.5)
			RB.add_torus(hr, 0.24, 0.28, Vector3(0, 0.22, 0), Vector3.ZERO, RB.GOLD)
			for k in 7:
				var a := TAU * k / 7.0
				var root := Vector3(cos(a) * 0.26, 0.24, sin(a) * 0.26)
				RB.add_strut(hr, root, root * Vector3(1.25, 1.0, 1.25) + Vector3(0, 0.26 + (k % 2) * 0.1, 0), 0.02, RB.COPPER)
				RB.add_sphere(hr, 0.035, root * Vector3(1.25, 1.0, 1.25) + Vector3(0, 0.3 + (k % 2) * 0.1, 0), RB.GLOW_ARC, true)
		"cowl":
			# Hooded scout cowl: a pyramid hood over a single violet slit, tails trailing.
			RB.add_plate(hr, Vector3(0.46, 0.34, 0.42), Vector3(0, -0.02, 0.03), dark, "trim")
			var hood := RB.add_cone(hr, 0.34, 0.0, 0.5, Vector3(0, 0.3, 0.03), Vector3(0, PI / 4, 0), col, false, 4)
			hood.set_meta("paint_role", "primary")
			RB.add_plate(hr, Vector3(0.3, 0.18, 0.04), Vector3(0, 0.02, -0.21), Color("0b0813"), "none")
			RB.add_glow(hr, Vector3(0.04, 0.14, 0.02), Vector3(0, 0.02, -0.235), eye, 3.4)
			for sx in [-1.0, 1.0]:
				RB.add_strut(hr, Vector3(sx * 0.14, 0.12, 0.2), Vector3(sx * 0.22, -0.14, 0.52), 0.035, mid)
		"binocular":
			# Twin lens tubes on a bridge: long-range glass, a brow plate on top.
			RB.add_plate(hr, Vector3(0.52, 0.12, 0.34), Vector3(0, 0.17, 0.02), mid, "secondary")
			RB.add_plate(hr, Vector3(0.14, 0.2, 0.3), Vector3(0, 0.0, 0.04), dark, "trim")   # bridge
			for sx in [-1.0, 1.0]:
				RB.add_cylinder(hr, 0.12, 0.36, Vector3(sx * 0.19, -0.02, -0.12), Vector3(PI / 2, 0, 0), col).set_meta("paint_role", "primary")
				RB.add_torus(hr, 0.1, 0.14, Vector3(sx * 0.19, -0.02, -0.31), Vector3(PI / 2, 0, 0), RB.STEEL)
				RB.add_sphere(hr, 0.085, Vector3(sx * 0.19, -0.02, -0.3), eye, true)
		"reticle":
			# Floating target rings with a cross-hair around a small sensor face.
			RB.add_plate(hr, Vector3(0.34, 0.26, 0.34), Vector3(0, -0.02, 0.06), mid, "secondary")
			RB.add_torus(hr, 0.2, 0.24, Vector3(0, 0.02, -0.2), Vector3(PI / 2, 0, 0), RB.STEEL)
			RB.add_torus(hr, 0.1, 0.13, Vector3(0, 0.02, -0.24), Vector3(PI / 2, 0, 0), eye, true)
			for k in 4:
				var a := PI / 2 * k
				RB.add_plate(hr, Vector3(0.03, 0.1, 0.03), Vector3(cos(a) * 0.3, 0.02 + sin(a) * 0.3, -0.2), RB.GOLD, "none", Vector3(0, 0, a))
			RB.add_sphere(hr, 0.04, Vector3(0, 0.02, -0.26), eye.lerp(Color.WHITE, 0.4), true)
		"junk":
			# Rusty bucket with one cracked eye.
			RB.add_plate(hr, Vector3(0.48, 0.34, 0.44), Vector3(0, 0, 0), Color(0.42, 0.28, 0.16), "primary")
			RB.add_plate(hr, Vector3(0.2, 0.14, 0.04), Vector3(0.12, 0.08, -0.22), Color(0.3, 0.26, 0.22), "none", Vector3(0, 0, 0.3))
			RB.add_sphere(hr, 0.06, Vector3(-0.1, 0.04, -0.22), eye, true)
		_:
			# "visor": the classic helmet and visor band.
			RB.add_plate(hr, Vector3(0.52, 0.34, 0.46), Vector3.ZERO, mid, "secondary")
			RB.add_plate(hr, Vector3(0.56, 0.08, 0.3), Vector3(0, 0.17, -0.06), dark, "trim")
			RB.add_plate(hr, Vector3(0.49, 0.17, 0.06), Vector3(0, 0.03, -0.23), Color("10171b"), "none")
			for side in [-1, 1]:
				var pos := Vector3(side * 0.12, 0.03, -0.27)
				RB.add_torus(hr, 0.052, 0.074, pos, Vector3(PI / 2, 0, 0), RB.STEEL)
				RB.add_sphere(hr, 0.047, pos, eye, true)
				RB.add_plate(hr, Vector3(0.05, 0.27, 0.37), Vector3(side * 0.267, 0, 0), Color("d58326"), "secondary")
			RB.add_plate(hr, Vector3(0.57, 0.055, 0.46), Vector3(0, 0.174, -0.065), Color("ec952e"), "secondary", Vector3(-0.07, 0, 0))
			RB.add_plate(hr, Vector3(0.44, 0.06, 0.08), Vector3(0, -0.1, -0.22), dark, "trim")
	if tier >= 3 and style != "halo":
		RB.add_plate(hr, Vector3(0.3, 0.03, 0.03), Vector3(0, -0.17, -0.2), RB.GOLD if tier >= PartDB.TIER_MYSTIC else eye, "glow" if tier < PartDB.TIER_MYSTIC else "trim")
