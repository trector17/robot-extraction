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
const LEG_HEIGHTS := {"wheels": 0.6, "legs": 1.1, "treads": 0.7}


static func make_mat(c: Color, emissive: bool = false, energy: float = 2.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.75
	m.metallic = 0.35
	if emissive:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = energy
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
		var muzzle_z := -1.0
		match String(w.get("model", "gun")):
			"laser":
				add_box(pv, Vector3(0.2, 0.2, 1.3), Vector3(0, 0, -0.6), col)
				add_box(pv, Vector3(0.24, 0.24, 0.1), Vector3(0, 0, -1.25), Color(0.4, 0.9, 1.0), true)
				muzzle_z = -1.35
			"cannon":
				add_cylinder(pv, 0.17, 1.5, Vector3(0, 0, -0.7), Vector3(PI / 2, 0, 0), col)
				muzzle_z = -1.5
			"saw":
				add_box(pv, Vector3(0.12, 0.12, 0.6), Vector3(0, 0, -0.35), col.darkened(0.3))
				add_cylinder(pv, 0.55, 0.05, Vector3(0, 0, -0.85), Vector3(0, 0, PI / 2), Color(0.8, 0.8, 0.85))
				muzzle_z = -0.9
			"fist":
				add_box(pv, Vector3(0.22, 0.22, 0.5), Vector3(0, 0, -0.3), col.darkened(0.2))
				add_box(pv, Vector3(0.55, 0.55, 0.5), Vector3(0, 0, -0.75), col)
				muzzle_z = -0.9
			"club":
				add_box(pv, Vector3(0.14, 0.14, 1.2), Vector3(0, 0, -0.65), Color(0.4, 0.38, 0.35))
				muzzle_z = -1.2
			_:
				add_box(pv, Vector3(0.16, 0.16, 1.1), Vector3(0, 0, -0.55), col)
				add_box(pv, Vector3(0.2, 0.28, 0.35), Vector3(0, -0.15, -0.1), col.darkened(0.4))
				muzzle_z = -1.1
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
	return info
