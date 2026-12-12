class_name RobotBuilder
extends RefCounted
## Builds a robot's placeholder visuals from primitives, plus the hitbox
## shape for each slot. Used by in-yard robots and by the garage preview.
## Robots face -Z (Godot's forward).

const TIER_COLORS: Array[Color] = [
	Color(0.45, 0.33, 0.20),  # Junk: rust brown
	Color(0.52, 0.50, 0.46),  # Scrap
	Color(0.66, 0.68, 0.72),  # Standard
	Color(0.35, 0.52, 0.80),  # Refined
	Color(0.62, 0.42, 0.85),  # Prototype
	Color(0.92, 0.76, 0.30),  # Relic
]
const EYE_PLAYER := Color(0.2, 0.9, 1.0)
const EYE_ENEMY := Color(1.0, 0.2, 0.1)
const LEG_HEIGHTS := {"wheels": 0.6, "legs": 1.1, "treads": 0.7, "hover": 0.75, "spider": 0.9, "quad": 1.0, "jets": 0.9}
const STEEL := Color(0.78, 0.79, 0.82)
const DARK := Color(0.12, 0.12, 0.13)
const GLOW_FIRE := Color(1.0, 0.5, 0.12)
const GLOW_ARC := Color(0.55, 0.65, 1.0)
const GLOW_PLASMA := Color(0.4, 1.0, 0.45)
const GLOW_LASER := Color(0.4, 0.9, 1.0)
const GLOW_HOVER := Color(0.35, 0.8, 1.0)


static func make_mat(c: Color, emissive: bool = false, energy: float = 2.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.75
	m.metallic = 0.35
	if emissive:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = energy
	else:
		SurfaceMats.detail(m, 0.45, false, 0.25)
	return m


static func add_box(parent: Node3D, size: Vector3, pos: Vector3, color: Color, emissive: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = make_mat(color, emissive)
	mi.set_meta("base_color", color)
	parent.add_child(mi)
	return mi


static func add_cylinder(parent: Node3D, radius: float, height: float, pos: Vector3, rot: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	mi.mesh = cm
	mi.position = pos
	mi.rotation = rot
	mi.material_override = make_mat(color)
	mi.set_meta("base_color", color)
	parent.add_child(mi)
	return mi


## Cone / tapered cylinder (top_radius 0 makes a point). Axis is local +Y
## before `rot`; rotation (-PI/2, 0, 0) points the top toward -Z (forward).
static func add_cone(parent: Node3D, bottom_r: float, top_r: float, height: float, pos: Vector3, rot: Vector3,
		color: Color, emissive: bool = false, segments: int = 16) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = top_r
	cm.bottom_radius = bottom_r
	cm.height = height
	cm.radial_segments = segments
	mi.mesh = cm
	mi.position = pos
	mi.rotation = rot
	mi.material_override = make_mat(color, emissive, 2.5)
	mi.set_meta("base_color", color)
	parent.add_child(mi)
	return mi


static func add_sphere(parent: Node3D, radius: float, pos: Vector3, color: Color, emissive: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 16
	sm.rings = 8
	mi.mesh = sm
	mi.position = pos
	mi.material_override = make_mat(color, emissive, 3.0)
	mi.set_meta("base_color", color)
	parent.add_child(mi)
	return mi


## Box stretched between two points (limbs, struts, claw prongs).
static func add_strut(parent: Node3D, a: Vector3, b: Vector3, thickness: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	var d := b - a
	var length := maxf(d.length(), 0.01)
	bm.size = Vector3(thickness, thickness, length)
	mi.mesh = bm
	var dir := d / length
	var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.FORWARD
	mi.transform = Transform3D(Basis.looking_at(dir, up), (a + b) * 0.5)
	mi.material_override = make_mat(color)
	mi.set_meta("base_color", color)
	parent.add_child(mi)
	return mi


static func part_color(p: Dictionary, team: String) -> Color:
	var c: Color = TIER_COLORS[clampi(int(p.get("tier", 1)), 0, TIER_COLORS.size() - 1)]
	if team == "enemy":
		c = c.lerp(Color(0.6, 0.18, 0.12), 0.35)
	return c


static func _v3(a: Variant, fallback: Vector3) -> Vector3:
	if a is Array and a.size() == 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return fallback


## Builds visuals under `root`. Returns:
## { slots: {slot: {pivot, shape, pos}}, muzzles: {slot: Node3D},
##   body_size: Vector3, chest_height: float }
static func build(root: Node3D, loadout: Dictionary, team: String) -> Dictionary:
	var info := {"slots": {}, "muzzles": {}}
	var chassis := PartDB.get_part(String(loadout.get("chassis", "")))
	var legs := PartDB.get_part(String(loadout.get("legs", "")))
	var csize := _v3(chassis.get("size", null), Vector3(1.2, 1.0, 1.0))
	var leg_type := String(legs.get("type", "wheels"))
	var leg_h: float = LEG_HEIGHTS.get(leg_type, 0.6)
	var chest_y := leg_h + csize.y * 0.5

	# --- chassis + optics head
	if not chassis.is_empty():
		var pv := Node3D.new()
		pv.name = "chassis"
		pv.position = Vector3(0, chest_y, 0)
		root.add_child(pv)
		var col := part_color(chassis, team)
		add_box(pv, csize, Vector3.ZERO, col)
		add_box(pv, Vector3(csize.x * 0.9, 0.12, csize.z * 0.9), Vector3(0, csize.y * 0.5 + 0.02, 0), col.darkened(0.3))
		var head_y := csize.y * 0.5 + 0.2
		add_box(pv, Vector3(0.5, 0.35, 0.45), Vector3(0, head_y, -csize.z * 0.15), col.darkened(0.15))
		add_box(pv, Vector3(0.38, 0.09, 0.05), Vector3(0, head_y + 0.03, -csize.z * 0.15 - 0.24),
			EYE_PLAYER if team == "player" else EYE_ENEMY, true)
		var shape := BoxShape3D.new()
		shape.size = Vector3(csize.x, csize.y + 0.4, csize.z)
		info.slots["chassis"] = {"pivot": pv, "shape": shape, "pos": Vector3(0, chest_y + 0.2, 0)}

	# --- locomotion
	if not legs.is_empty():
		var pv := Node3D.new()
		pv.name = "legs"
		root.add_child(pv)
		var col := part_color(legs, team)
		match leg_type:
			"legs":
				for sx in [-1.0, 1.0]:
					add_box(pv, Vector3(0.3, leg_h, 0.35), Vector3(sx * csize.x * 0.3, leg_h * 0.5, 0), col)
					add_box(pv, Vector3(0.45, 0.15, 0.65), Vector3(sx * csize.x * 0.3, 0.075, -0.1), col.darkened(0.3))
			"treads":
				for sx in [-1.0, 1.0]:
					add_box(pv, Vector3(0.45, leg_h, csize.z * 1.3), Vector3(sx * (csize.x * 0.5 - 0.05), leg_h * 0.5, 0), col.darkened(0.35))
					add_box(pv, Vector3(0.5, 0.12, csize.z * 1.1), Vector3(sx * (csize.x * 0.5 - 0.05), leg_h - 0.06, 0), col)
			"hover", "spider", "quad", "jets":
				_build_locomotion(pv, leg_type, csize, leg_h, col)
			_:
				add_box(pv, Vector3(csize.x, 0.15, 0.2), Vector3(0, 0.3, -csize.z * 0.35), col.darkened(0.4))
				add_box(pv, Vector3(csize.x, 0.15, 0.2), Vector3(0, 0.3, csize.z * 0.35), col.darkened(0.4))
				for sx in [-1.0, 1.0]:
					for sz in [-1.0, 1.0]:
						add_cylinder(pv, 0.3, 0.25, Vector3(sx * csize.x * 0.5, 0.3, sz * csize.z * 0.35),
							Vector3(0, 0, PI / 2), Color(0.12, 0.12, 0.12))
		var shape := BoxShape3D.new()
		shape.size = Vector3(csize.x + 0.4, leg_h, csize.z * 1.2)
		info.slots["legs"] = {"pivot": pv, "shape": shape, "pos": Vector3(0, leg_h * 0.5, 0)}

	# --- weapons (left = -X, right = +X)
	for slot in ["weapon_l", "weapon_r"]:
		var w := PartDB.get_part(String(loadout.get(slot, "")))
		if w.is_empty():
			continue
		var sx := -1.0 if slot == "weapon_l" else 1.0
		var pv := Node3D.new()
		pv.name = slot
		pv.position = Vector3(sx * (csize.x * 0.5 + 0.3), chest_y, 0)
		root.add_child(pv)
		var col := part_color(w, team)
		add_box(pv, Vector3(0.32, 0.45, 0.45), Vector3.ZERO, col.darkened(0.25))
		var muzzle_z := _build_weapon(pv, String(w.get("model", "gun")), col)
		var muzzle := Node3D.new()
		muzzle.position = Vector3(0, 0, muzzle_z)
		pv.add_child(muzzle)
		info.muzzles[slot] = muzzle
		var shape := BoxShape3D.new()
		shape.size = Vector3(0.55, 0.6, 1.3)
		info.slots[slot] = {"pivot": pv, "shape": shape, "pos": pv.position + Vector3(0, 0, -0.45)}

	# --- core (mounted on the back: flank a bot to hit it)
	var core := PartDB.get_part(String(loadout.get("core", "")))
	if not core.is_empty():
		var pv := Node3D.new()
		pv.name = "core"
		pv.position = Vector3(0, chest_y, csize.z * 0.5 + 0.22)
		root.add_child(pv)
		var glow := _v3(core.get("color", null), Vector3(1, 0.6, 0.2))
		add_box(pv, Vector3(0.6, 0.6, 0.18), Vector3(0, 0, -0.08), part_color(core, team).darkened(0.3))
		var sphere := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.26
		sm.height = 0.52
		sphere.mesh = sm
		var gc := Color(glow.x, glow.y, glow.z)
		sphere.material_override = make_mat(gc, true, 3.0)
		sphere.set_meta("base_color", gc)
		sphere.position = Vector3(0, 0, 0.08)
		pv.add_child(sphere)
		var shape := SphereShape3D.new()
		shape.radius = 0.4
		info.slots["core"] = {"pivot": pv, "shape": shape, "pos": pv.position}

	info["body_size"] = Vector3(csize.x + 0.7, leg_h + csize.y + 0.45, csize.z + 0.5)
	info["chest_height"] = chest_y
	RobotPaint.apply(root, loadout, team)   # paint job / emblem pass (scripts/custom/robot_paint.gd)
	return info


## New locomotion types. Pivot origin is at ground level under the chassis.
static func _build_locomotion(pv: Node3D, leg_type: String, csize: Vector3, leg_h: float, col: Color) -> void:
	match leg_type:
		"hover":
			# Flat skirt disc with a glowing underside and two fan ducts.
			var r := maxf(csize.x, csize.z) * 0.62
			add_box(pv, Vector3(csize.x * 0.6, leg_h * 0.5, csize.z * 0.6), Vector3(0, leg_h * 0.7, 0), col.darkened(0.3))
			add_cone(pv, r, r * 0.9, 0.2, Vector3(0, leg_h * 0.45, 0), Vector3.ZERO, col, false, 24)
			add_cone(pv, r * 0.85, r * 0.85, 0.05, Vector3(0, leg_h * 0.45 - 0.12, 0), Vector3.ZERO, GLOW_HOVER, true, 24)
			add_cone(pv, r * 0.5, r * 0.15, 0.25, Vector3(0, leg_h * 0.45 - 0.27, 0), Vector3(PI, 0, 0), GLOW_HOVER, true, 16)
			for sx in [-1.0, 1.0]:
				add_cone(pv, 0.22, 0.22, 0.14, Vector3(sx * r * 0.7, leg_h * 0.45 + 0.15, csize.z * 0.3), Vector3.ZERO, DARK)
		"spider":
			# Low abdomen plus six jointed legs splayed outward.
			add_box(pv, Vector3(csize.x * 0.7, 0.3, csize.z * 0.9), Vector3(0, leg_h - 0.1, 0), col.darkened(0.35))
			for sx in [-1.0, 1.0]:
				for zf in [-0.45, 0.0, 0.45]:
					var z: float = zf * csize.z
					var hip := Vector3(sx * csize.x * 0.32, leg_h - 0.1, z)
					var knee := Vector3(sx * (csize.x * 0.5 + 0.5), leg_h + 0.3, z * 1.25)
					var foot := Vector3(sx * (csize.x * 0.5 + 0.85), 0.04, z * 1.55)
					add_strut(pv, hip, knee, 0.14, col)
					add_strut(pv, knee, foot, 0.1, col.darkened(0.25))
					add_sphere(pv, 0.09, knee, col.darkened(0.4))
		"quad":
			# Four stocky piston legs at the corners, knees bent outward.
			add_box(pv, Vector3(csize.x * 0.9, 0.25, csize.z * 0.9), Vector3(0, leg_h - 0.12, 0), col.darkened(0.35))
			for sx in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					var hip := Vector3(sx * csize.x * 0.42, leg_h - 0.12, sz * csize.z * 0.4)
					var knee := Vector3(sx * (csize.x * 0.5 + 0.3), leg_h * 0.55, sz * (csize.z * 0.4 + 0.15))
					var foot := Vector3(sx * (csize.x * 0.5 + 0.2), 0.12, sz * csize.z * 0.48)
					add_strut(pv, hip, knee, 0.26, col)
					add_strut(pv, knee, foot, 0.2, col.darkened(0.2))
					add_box(pv, Vector3(0.42, 0.12, 0.48), Vector3(foot.x, 0.06, foot.z), col.darkened(0.45))
		"jets":
			# Keel plus four angled thrusters with glowing nozzles and flames.
			add_box(pv, Vector3(csize.x * 0.5, 0.35, csize.z * 0.8), Vector3(0, leg_h - 0.15, 0), col.darkened(0.3))
			var tilt := -0.45
			var axis := Vector3(0, cos(tilt), sin(tilt))
			for sx in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					var c := Vector3(sx * csize.x * 0.42, leg_h * 0.55, sz * csize.z * 0.3)
					add_strut(pv, Vector3(0, leg_h - 0.15, c.z), c, 0.1, col.darkened(0.2))
					add_cone(pv, 0.2, 0.14, 0.45, c, Vector3(tilt, 0, 0), col)
					var nozzle := c - axis * 0.225
					add_cone(pv, 0.21, 0.21, 0.04, nozzle, Vector3(tilt, 0, 0), GLOW_FIRE, true)
					add_cone(pv, 0.0, 0.17, 0.35, nozzle - axis * 0.18, Vector3(tilt, 0, 0), Color(1.0, 0.75, 0.3), true)


## Weapon visual by "model". Pivot is the shoulder mount; forward is -Z.
## Returns the muzzle (or striking end) z offset. Unknown models fall back
## to the generic gun.
static func _build_weapon(pv: Node3D, model: String, col: Color) -> float:
	var fwd := Vector3(PI / 2, 0, 0)  # cylinder axis along Z
	match model:
		# ---------------------------------------------------------- ranged
		"laser":
			add_box(pv, Vector3(0.2, 0.2, 1.3), Vector3(0, 0, -0.6), col)
			add_box(pv, Vector3(0.24, 0.24, 0.1), Vector3(0, 0, -1.25), GLOW_LASER, true)
			return -1.35
		"cannon":
			add_cylinder(pv, 0.17, 1.5, Vector3(0, 0, -0.7), fwd, col)
			return -1.5
		"rifle":
			add_box(pv, Vector3(0.18, 0.26, 0.55), Vector3(0, -0.02, -0.25), col.darkened(0.3))
			add_cylinder(pv, 0.06, 1.0, Vector3(0, 0.04, -0.95), fwd, col)
			add_cylinder(pv, 0.05, 0.3, Vector3(0, 0.2, -0.35), fwd, DARK)
			add_box(pv, Vector3(0.1, 0.25, 0.12), Vector3(0, -0.22, -0.3), DARK)
			return -1.45
		"smg":
			add_box(pv, Vector3(0.22, 0.26, 0.6), Vector3(0, 0, -0.3), col)
			add_cylinder(pv, 0.05, 0.35, Vector3(0, 0.03, -0.75), fwd, DARK)
			add_box(pv, Vector3(0.1, 0.35, 0.14), Vector3(0, -0.28, -0.35), DARK)
			return -0.92
		"chaingun":
			add_cylinder(pv, 0.2, 0.35, Vector3(0, 0, -0.25), fwd, col.darkened(0.3))
			for i in 6:
				var a := TAU * i / 6.0
				add_cylinder(pv, 0.04, 1.0, Vector3(cos(a) * 0.11, sin(a) * 0.11, -0.85), fwd, col)
			add_cylinder(pv, 0.17, 0.06, Vector3(0, 0, -1.2), fwd, DARK)
			add_box(pv, Vector3(0.3, 0.25, 0.3), Vector3(0.25, -0.15, -0.15), DARK)
			return -1.38
		"shotgun":
			add_box(pv, Vector3(0.3, 0.22, 0.4), Vector3(0, 0, -0.25), col.darkened(0.3))
			for bx in [-0.08, 0.08]:
				add_cylinder(pv, 0.075, 0.9, Vector3(bx, 0.03, -0.85), fwd, col)
				add_cylinder(pv, 0.05, 0.02, Vector3(bx, 0.03, -1.3), fwd, DARK)
			add_box(pv, Vector3(0.18, 0.1, 0.4), Vector3(0, -0.12, -0.7), DARK)
			return -1.32
		"sniper":
			add_box(pv, Vector3(0.18, 0.24, 0.6), Vector3(0, -0.02, -0.25), col.darkened(0.3))
			add_cylinder(pv, 0.045, 1.6, Vector3(0, 0.03, -1.3), fwd, col)
			add_cylinder(pv, 0.07, 0.55, Vector3(0, 0.22, -0.4), fwd, DARK)
			add_box(pv, Vector3(0.05, 0.04, 0.02), Vector3(0, 0.22, -0.68), GLOW_LASER, true)
			add_box(pv, Vector3(0.14, 0.1, 0.16), Vector3(0, 0.03, -2.08), DARK)
			add_strut(pv, Vector3(0, -0.05, -1.0), Vector3(-0.15, -0.4, -1.05), 0.03, DARK)
			add_strut(pv, Vector3(0, -0.05, -1.0), Vector3(0.15, -0.4, -1.05), 0.03, DARK)
			return -2.15
		"railgun":
			add_box(pv, Vector3(0.28, 0.3, 0.5), Vector3(0, 0, -0.25), col.darkened(0.3))
			for ry in [-0.12, 0.12]:
				add_box(pv, Vector3(0.12, 0.07, 1.6), Vector3(0, ry, -1.2), col)
			add_box(pv, Vector3(0.04, 0.12, 1.5), Vector3(0, 0, -1.2), GLOW_LASER, true)
			for i in 4:
				add_cylinder(pv, 0.2, 0.06, Vector3(0, 0, -0.6 - i * 0.38), fwd, DARK)
			return -2.0
		"howitzer":
			add_box(pv, Vector3(0.45, 0.45, 0.6), Vector3(0, 0, -0.2), col.darkened(0.3))
			add_cylinder(pv, 0.24, 1.6, Vector3(0, 0.02, -1.1), fwd, col)
			add_cylinder(pv, 0.07, 0.8, Vector3(0, 0.3, -0.7), fwd, DARK)
			add_box(pv, Vector3(0.62, 0.3, 0.22), Vector3(0, 0.02, -1.95), DARK)
			return -2.07
		"rocket_pod":
			add_box(pv, Vector3(0.6, 0.6, 0.75), Vector3(0, 0.05, -0.45), col)
			for gx in [-0.14, 0.14]:
				for gy in [-0.09, 0.19]:
					add_cylinder(pv, 0.11, 0.12, Vector3(gx, gy, -0.85), fwd, DARK)
					add_cone(pv, 0.07, 0.0, 0.12, Vector3(gx, gy, -0.83), Vector3(-PI / 2, 0, 0), Color(0.9, 0.25, 0.15))
			return -0.92
		"missile_pod":
			add_box(pv, Vector3(0.75, 0.62, 0.5), Vector3(0, 0.08, -0.35), col)
			add_box(pv, Vector3(0.78, 0.08, 0.52), Vector3(0, 0.42, -0.35), col.darkened(0.35))
			for gx in [-0.22, 0.0, 0.22]:
				for gy in [-0.1, 0.08, 0.26]:
					add_cylinder(pv, 0.07, 0.06, Vector3(gx, gy, -0.62), fwd, DARK)
					add_sphere(pv, 0.035, Vector3(gx, gy, -0.65), Color(1.0, 0.85, 0.3), true)
			return -0.68
		"flamer":
			add_cylinder(pv, 0.16, 0.5, Vector3(0, -0.28, -0.15), Vector3.ZERO, Color(0.75, 0.2, 0.1))
			add_cylinder(pv, 0.06, 0.6, Vector3(0, 0.02, -0.5), fwd, col)
			add_cone(pv, 0.07, 0.17, 0.35, Vector3(0, 0.02, -0.95), Vector3(-PI / 2, 0, 0), col.darkened(0.3))
			add_sphere(pv, 0.05, Vector3(0, -0.12, -1.0), GLOW_FIRE, true)
			return -1.13
		"plasma":
			add_box(pv, Vector3(0.24, 0.24, 1.0), Vector3(0, 0, -0.55), col)
			add_sphere(pv, 0.2, Vector3(0, 0.05, -0.25), GLOW_PLASMA, true)
			for i in 3:
				add_cone(pv, 0.17, 0.17, 0.05, Vector3(0, 0, -0.6 - i * 0.2), fwd, GLOW_PLASMA, true)
			add_cone(pv, 0.18, 0.1, 0.18, Vector3(0, 0, -1.12), Vector3(-PI / 2, 0, 0), DARK)
			return -1.22
		"tesla":
			add_cylinder(pv, 0.06, 0.5, Vector3(0, 0, -0.35), fwd, DARK)
			for i in 4:
				add_cone(pv, 0.2 - i * 0.03, 0.2 - i * 0.03, 0.05, Vector3(0, 0, -0.45 - i * 0.14), fwd, Color(0.8, 0.5, 0.25))
			add_cylinder(pv, 0.04, 0.35, Vector3(0, 0, -1.0), fwd, col)
			add_sphere(pv, 0.17, Vector3(0, 0, -1.22), GLOW_ARC, true)
			return -1.25
		"prism":
			add_cone(pv, 0.14, 0.14, 1.2, Vector3(0, 0, -0.65), fwd, col, false, 6)
			add_cone(pv, 0.17, 0.17, 0.08, Vector3(0, 0, -0.3), fwd, DARK, false, 6)
			var crystal := add_box(pv, Vector3(0.18, 0.18, 0.18), Vector3(0, 0, -1.38), Color(0.75, 0.55, 1.0), true)
			crystal.rotation = Vector3(PI / 4, 0, PI / 4)
			return -1.48
		"beam_cutter":
			add_box(pv, Vector3(0.26, 0.22, 0.6), Vector3(0, 0, -0.35), col)
			for px in [-0.12, 0.12]:
				add_box(pv, Vector3(0.05, 0.06, 0.38), Vector3(px, 0, -0.82), col.darkened(0.3))
			add_box(pv, Vector3(0.2, 0.025, 0.025), Vector3(0, 0, -0.98), Color(1.0, 0.4, 0.2), true)
			return -1.0
		# ----------------------------------------------------------- melee
		"saw":
			add_box(pv, Vector3(0.12, 0.12, 0.6), Vector3(0, 0, -0.35), col.darkened(0.3))
			add_cylinder(pv, 0.55, 0.05, Vector3(0, 0, -0.85), Vector3(0, 0, PI / 2), Color(0.8, 0.8, 0.85))
			return -0.9
		"fist":
			add_box(pv, Vector3(0.22, 0.22, 0.5), Vector3(0, 0, -0.3), col.darkened(0.2))
			add_box(pv, Vector3(0.55, 0.55, 0.5), Vector3(0, 0, -0.75), col)
			return -0.9
		"club":
			add_box(pv, Vector3(0.14, 0.14, 1.2), Vector3(0, 0, -0.65), Color(0.4, 0.38, 0.35))
			return -1.2
		"blade":
			add_box(pv, Vector3(0.16, 0.16, 0.35), Vector3(0, 0, -0.25), col.darkened(0.3))
			add_box(pv, Vector3(0.4, 0.1, 0.08), Vector3(0, 0, -0.45), DARK)
			add_box(pv, Vector3(0.05, 0.24, 1.15), Vector3(0, 0, -1.05), STEEL)
			add_box(pv, Vector3(0.02, 0.04, 1.1), Vector3(0, 0.13, -1.05), col.lightened(0.3))
			return -1.6
		"cleaver":
			add_box(pv, Vector3(0.18, 0.18, 0.45), Vector3(0, 0, -0.3), col.darkened(0.25))
			add_box(pv, Vector3(0.06, 0.65, 0.75), Vector3(0, -0.12, -0.85), STEEL)
			add_box(pv, Vector3(0.07, 0.1, 0.75), Vector3(0, 0.22, -0.85), col)
			return -1.22
		"chainsaw":
			add_box(pv, Vector3(0.36, 0.36, 0.45), Vector3(0, 0, -0.3), col)
			add_box(pv, Vector3(0.05, 0.24, 1.15), Vector3(0, 0, -1.05), STEEL)
			for ey in [-0.13, 0.13]:
				add_box(pv, Vector3(0.07, 0.04, 1.15), Vector3(0, ey, -1.05), DARK)
			add_cylinder(pv, 0.12, 0.07, Vector3(0, 0, -1.62), Vector3(0, 0, PI / 2), DARK)
			return -1.7
		"drill":
			add_cylinder(pv, 0.22, 0.4, Vector3(0, 0, -0.35), fwd, col)
			add_cone(pv, 0.24, 0.0, 0.9, Vector3(0, 0, -1.0), Vector3(-PI / 2, 0, 0), STEEL)
			for i in 3:
				var ring := 0.19 - i * 0.06
				add_cone(pv, ring, ring, 0.04, Vector3(0, 0, -0.75 - i * 0.2), fwd, DARK)
			return -1.45
		"hammer":
			add_box(pv, Vector3(0.12, 0.12, 0.9), Vector3(0, 0, -0.55), Color(0.35, 0.3, 0.25))
			add_box(pv, Vector3(0.75, 0.42, 0.42), Vector3(0, 0, -1.15), col)
			add_box(pv, Vector3(0.08, 0.46, 0.46), Vector3(-0.38, 0, -1.15), DARK)
			add_box(pv, Vector3(0.08, 0.46, 0.46), Vector3(0.38, 0, -1.15), DARK)
			return -1.36
		"mace":
			add_box(pv, Vector3(0.12, 0.12, 0.85), Vector3(0, 0, -0.5), Color(0.4, 0.38, 0.35))
			var head := Vector3(0, 0, -1.1)
			add_sphere(pv, 0.27, head, col)
			for d in [Vector3.UP, Vector3.DOWN, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD,
					Vector3(0.7, 0.7, 0), Vector3(-0.7, 0.7, 0), Vector3(0.7, -0.7, 0), Vector3(-0.7, -0.7, 0)]:
				add_cone(pv, 0.07, 0.0, 0.2, head + d * 0.33, _cone_rot(d), STEEL)
			return -1.45
		"ram":
			add_cylinder(pv, 0.2, 0.6, Vector3(0, 0, -0.4), fwd, col)
			add_cylinder(pv, 0.12, 0.6, Vector3(0, 0, -0.95), fwd, STEEL)
			add_box(pv, Vector3(0.65, 0.65, 0.14), Vector3(0, 0, -1.3), col.darkened(0.3))
			return -1.37
		"claw":
			add_box(pv, Vector3(0.28, 0.28, 0.5), Vector3(0, 0, -0.3), col)
			var base := Vector3(0, 0, -0.55)
			for a in [0.0, TAU / 3.0, TAU * 2.0 / 3.0]:
				var out := Vector3(cos(a + PI / 2), sin(a + PI / 2), 0)
				var mid := base + out * 0.28 + Vector3(0, 0, -0.3)
				var tip := base + out * 0.08 + Vector3(0, 0, -0.65)
				add_strut(pv, base, mid, 0.08, col.darkened(0.2))
				add_strut(pv, mid, tip, 0.06, STEEL)
			return -1.2
		"prod":
			add_box(pv, Vector3(0.16, 0.16, 0.35), Vector3(0, 0, -0.25), col.darkened(0.3))
			add_cylinder(pv, 0.04, 0.9, Vector3(0, 0, -0.85), fwd, Color(0.85, 0.75, 0.2))
			for px in [-0.06, 0.06]:
				add_box(pv, Vector3(0.03, 0.03, 0.14), Vector3(px, 0, -1.36), GLOW_ARC, true)
			return -1.43
		_:
			add_box(pv, Vector3(0.16, 0.16, 1.1), Vector3(0, 0, -0.55), col)
			add_box(pv, Vector3(0.2, 0.28, 0.35), Vector3(0, -0.15, -0.1), col.darkened(0.4))
			return -1.1


## Rotation that points a cone's top (+Y) along `dir`.
static func _cone_rot(dir: Vector3) -> Vector3:
	var d := dir.normalized()
	if absf(d.dot(Vector3.UP)) > 0.999:
		return Vector3.ZERO if d.y > 0.0 else Vector3(PI, 0, 0)
	var axis := Vector3.UP.cross(d).normalized()
	return Basis(axis, Vector3.UP.angle_to(d)).get_euler()
