class_name RobotBuilder
extends RefCounted
## Builds a robot's visuals from procedural meshes, plus the hitbox shape for
## each slot. Used by in-yard robots, the garage preview and the arena.
## Robots face -Z (Godot's forward).
##
## Look: chamfered armour (MeshKit.bevel_box), grime/dent detail materials
## (SurfaceMats), chassis details by part family (scavenger patch plates,
## thermal fins, tesla coils, optics lens, ion halo, hydraulic pistons),
## tier trims, jointed legs and spinning wheels driven by RobotAnim.
##
## Contract kept for callers: build(root, loadout, team) -> {slots, muzzles,
## body_size, chest_height}; pivots named chassis/legs/weapon_l/weapon_r/core;
## every mesh has meta "base_color" (damage tinting) and "paint_role"
## (primary|secondary|trim|glow|none, read by the paint system). Meshes may
## be nested under joints: use tint_pivot() to recolour a whole pivot.

const TIER_COLORS: Array[Color] = [
	Color(0.45, 0.33, 0.20),  # Junk: rust brown
	Color(0.52, 0.50, 0.46),  # Scrap
	Color(0.66, 0.68, 0.72),  # Standard
	Color(0.35, 0.52, 0.80),  # Refined
	Color(0.58, 0.36, 0.86),  # Elite: purple
	Color(0.92, 0.52, 0.16),  # Legendary: orange
	Color(0.82, 0.16, 0.18),  # Mystic: red
]
const EYE_PLAYER := Color(0.2, 0.9, 1.0)
const EYE_ENEMY := Color(1.0, 0.2, 0.1)
const LEG_HEIGHTS := {"wheels": 0.6, "legs": 1.1, "treads": 0.7, "hover": 0.75, "spider": 0.9, "quad": 1.0, "jets": 0.9}
const STEEL := Color(0.78, 0.79, 0.82)
const DARK := Color(0.12, 0.12, 0.13)
const RUBBER := Color(0.07, 0.07, 0.075)
const GOLD := Color(0.95, 0.72, 0.28)
const COPPER := Color(0.78, 0.45, 0.25)
const HAZARD := Color(0.95, 0.7, 0.1)
const GLOW_FIRE := Color(1.0, 0.5, 0.12)
const GLOW_ARC := Color(0.55, 0.65, 1.0)
const GLOW_PLASMA := Color(0.4, 1.0, 0.45)
const GLOW_LASER := Color(0.4, 0.9, 1.0)
const GLOW_HOVER := Color(0.35, 0.8, 1.0)
const PAINT_PATH := "res://scripts/custom/robot_paint.gd"


## Surface family for colours that would otherwise read as paint or rust
## (e.g. ContainerModels sets "wood" while building a crate). Steel and
## rubber colours keep their own family. Reset to "" when done.
static var fam_hint := ""


## Material for a part. `fam` picks a SurfaceMats object family (paint,
## steel, rust, rubber, wood, cloth, card); empty = guessed from the colour.
static func make_mat(c: Color, emissive: bool = false, energy: float = 2.0, fam: String = "") -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.75
	m.metallic = 0.35
	if emissive:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = energy
	else:
		if fam == "":
			fam = SurfaceMats.guess_family(c)
			if fam_hint != "" and (fam == "paint" or fam == "rust"):
				fam = fam_hint
		SurfaceMats.detail_family(m, fam)
	return m


## Bare metal (barrels, blades, joints): shiny, streaky steel.
static func metal_mat(c: Color) -> StandardMaterial3D:
	return make_mat(c, false, 2.0, "steel")


static func _finish(mi: MeshInstance3D, parent: Node3D, pos: Vector3, color: Color, role: String) -> MeshInstance3D:
	mi.position = pos
	# armour the paint shop recolours is painted, whatever its base colour
	if (role == "primary" or role == "secondary") and fam_hint == "" and mi.material_override is StandardMaterial3D:
		var pm := mi.material_override as StandardMaterial3D
		if not pm.emission_enabled and String(pm.get_meta("surface_family", "")) != "paint":
			SurfaceMats.detail_family(pm, "paint")
	# dark trim plates read as glossy gunmetal instead of matte rubber
	elif role == "trim" and fam_hint == "" and mi.material_override is StandardMaterial3D:
		var tm := mi.material_override as StandardMaterial3D
		if not tm.emission_enabled and String(tm.get_meta("surface_family", "")) == "rubber":
			SurfaceMats.detail_family(tm, "gunmetal")
	mi.set_meta("base_color", color)
	mi.set_meta("paint_role", role)
	parent.add_child(mi)
	return mi


## Lightly chamfered box (edges catch the light). Same signature as before.
static func add_box(parent: Node3D, size: Vector3, pos: Vector3, color: Color, emissive: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = MeshKit.bevel_box(size, minf(minf(minf(size.x, size.y), size.z) * 0.12, 0.04))
	mi.material_override = make_mat(color, emissive)
	return _finish(mi, parent, pos, color, "glow" if emissive else "secondary")


## Armour plate with a visible chamfer. `role` is the paint role.
static func add_plate(parent: Node3D, size: Vector3, pos: Vector3, color: Color, role: String = "primary",
		rot: Vector3 = Vector3.ZERO, bevel: float = -1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = MeshKit.bevel_box(size, bevel)
	mi.rotation = rot
	mi.material_override = make_mat(color, role == "glow", 2.5)
	return _finish(mi, parent, pos, color, role)


static func add_glow(parent: Node3D, size: Vector3, pos: Vector3, color: Color, energy: float = 3.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = make_mat(color, true, energy)
	return _finish(mi, parent, pos, color, "glow")


static func add_cylinder(parent: Node3D, radius: float, height: float, pos: Vector3, rot: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = 20
	cm.rings = 1
	mi.mesh = cm
	mi.rotation = rot
	mi.material_override = make_mat(color)
	return _finish(mi, parent, pos, color, "secondary")


## Bare-metal cylinder (barrels, axles, pistons): paint leaves it alone.
static func add_rod(parent: Node3D, radius: float, height: float, pos: Vector3, rot: Vector3, color: Color = STEEL) -> MeshInstance3D:
	var mi := add_cylinder(parent, radius, height, pos, rot, color)
	mi.material_override = metal_mat(color)
	mi.set_meta("paint_role", "none")
	return mi


static func add_torus(parent: Node3D, inner: float, outer: float, pos: Vector3, rot: Vector3, color: Color, emissive: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = inner
	tm.outer_radius = outer
	tm.rings = 24
	tm.ring_segments = 8
	mi.mesh = tm
	mi.rotation = rot
	mi.material_override = make_mat(color, emissive, 3.0)
	return _finish(mi, parent, pos, color, "glow" if emissive else "trim")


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
	cm.rings = 1
	mi.mesh = cm
	mi.rotation = rot
	mi.material_override = make_mat(color, emissive, 2.5)
	return _finish(mi, parent, pos, color, "glow" if emissive else "secondary")


static func add_sphere(parent: Node3D, radius: float, pos: Vector3, color: Color, emissive: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 16
	sm.rings = 8
	mi.mesh = sm
	mi.material_override = make_mat(color, emissive, 3.0)
	return _finish(mi, parent, pos, color, "glow" if emissive else "secondary")


## Box stretched between two points (limbs, struts, claw prongs).
static func add_strut(parent: Node3D, a: Vector3, b: Vector3, thickness: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var d := b - a
	var length := maxf(d.length(), 0.01)
	mi.mesh = MeshKit.bevel_box(Vector3(thickness, thickness, length), thickness * 0.18)
	var dir := d / length
	var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.FORWARD
	mi.material_override = make_mat(color)
	_finish(mi, parent, Vector3.ZERO, color, "secondary")
	mi.transform = Transform3D(Basis.looking_at(dir, up), (a + b) * 0.5)
	return mi


## Recolours every mesh under a pivot (joints included) toward black by
## `darken` (0..1) for damage; emissive parts dim with it.
static func tint_pivot(pv: Node, darken: float) -> void:
	if pv == null:
		return
	for child in pv.get_children():
		if child is MeshInstance3D and child.has_meta("base_color"):
			var m := (child as MeshInstance3D).material_override as StandardMaterial3D
			if m:
				var base: Color = child.get_meta("base_color")
				m.albedo_color = base.darkened(darken)
				child.set_meta("dim", darken)
				if m.emission_enabled:
					if not child.has_meta("base_energy"):
						child.set_meta("base_energy", m.emission_energy_multiplier)
					m.emission_energy_multiplier = float(child.get_meta("base_energy")) * (1.0 - darken)
		if child.get_child_count() > 0:
			tint_pivot(child, darken)


static func part_color(p: Dictionary, team: String) -> Color:
	var c: Color = TIER_COLORS[clampi(int(p.get("tier", 1)), 0, TIER_COLORS.size() - 1)]
	if team == "enemy":
		c = c.lerp(Color(0.6, 0.18, 0.12), 0.35)
	return c


static func _v3(a: Variant, fallback: Vector3) -> Vector3:
	if a is Array and a.size() == 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return fallback


static func _joint(parent: Node3D, node_name: String, pos: Vector3) -> Node3D:
	var j := Node3D.new()
	j.name = node_name
	j.position = pos
	parent.add_child(j)
	return j


## A cosmetic head (EnemyHeads) only draws when the models are on and the id has one.
static func _cosmetic_head_ok(id: String) -> bool:
	return id != "" and PartModels.enabled and PartModels.has_model(id)


## Builds visuals under `root`. Returns:
## { slots: {slot: {pivot, shape, pos}}, muzzles: {slot: Node3D},
##   body_size: Vector3, chest_height: float }
static func build(root: Node3D, loadout: Dictionary, team: String, cosmetic_head: String = "") -> Dictionary:
	var info := {"slots": {}, "muzzles": {}}
	var chassis := PartDB.get_part(String(loadout.get("chassis", "")))
	var legs := PartDB.get_part(String(loadout.get("legs", "")))
	var csize := _v3(chassis.get("size", null), Vector3(1.2, 1.0, 1.0))
	var leg_type := String(legs.get("type", "wheels"))
	var leg_h: float = LEG_HEIGHTS.get(leg_type, 0.6)
	var chest_y := leg_h + csize.y * 0.5
	var eye := EYE_PLAYER if team == "player" else EYE_ENEMY
	var anim := RobotAnim.new()
	anim.name = "Anim"

	# --- chassis + optics head
	if not chassis.is_empty():
		var pv := Node3D.new()
		pv.name = "chassis"
		pv.position = Vector3(0, chest_y, 0)
		root.add_child(pv)
		var head_part := PartDB.get_part(String(loadout.get("head", "")))
		if PartModels.has_model(String(loadout.get("chassis", ""))):
			# Trial: GLB part model (scripts/robot/part_models.gd). Off by default.
			var chm := PartModels.instance(String(loadout.get("chassis", "")), team, PartModels.build_lod)
			pv.add_child(chm)
			PartModels.bind(chm, anim)
			if head_part.is_empty() and not _cosmetic_head_ok(cosmetic_head):
				PartModels.add_puck(pv, csize, eye)
		else:
			_build_chassis(pv, chassis, csize, part_color(chassis, team), eye, team, head_part.is_empty())
			TierStyle.apply(pv, int(chassis.get("tier", 1)), String(loadout.get("chassis", "")))
		var shape := BoxShape3D.new()
		# The built-in head is part of the chassis hitbox; a fitted head part
		# has its own hitbox on top, so the chassis box stops at its top deck.
		var head_room := 0.4 if head_part.is_empty() else 0.0
		shape.size = Vector3(csize.x, csize.y + head_room, csize.z)
		info.slots["chassis"] = {"pivot": pv, "shape": shape, "pos": Vector3(0, chest_y + head_room * 0.5, 0)}
		# --- fitted head part (its own slot, hitbox and silhouette; see RobotStyles)
		if not head_part.is_empty():
			var hpv := Node3D.new()
			hpv.name = "head_part"  # the chassis' built-in head joint is "chassis/head"
			hpv.position = Vector3(0, chest_y + csize.y * 0.5 + 0.22, -csize.z * 0.12)
			hpv.scale = Vector3.ONE * RobotStyles.HEAD_SCALE
			root.add_child(hpv)
			if PartModels.has_model(String(loadout.get("head", ""))):
				var hm := PartModels.instance(String(loadout.get("head", "")), team, PartModels.build_lod)
				hpv.add_child(hm)
				PartModels.bind(hm, anim)
			else:
				RobotStyles.head(hpv, String(head_part.get("style", "visor")), part_color(head_part, team), eye, int(head_part.get("tier", 1)))
				TierStyle.apply(hpv, int(head_part.get("tier", 1)), String(loadout.get("head", "")), true, false)
			var hshape := BoxShape3D.new()
			hshape.size = Vector3(0.6, 0.5, 0.55) * RobotStyles.HEAD_SCALE
			info.slots["head"] = {"pivot": hpv, "shape": hshape, "pos": hpv.position + Vector3(0, 0.05, 0)}
		elif _cosmetic_head_ok(cosmetic_head) and PartModels.has_model(String(loadout.get("chassis", ""))):
			# Looks only (EnemyHeads): a head model on a robot with no head part. No slot
			# entry, so no hitbox, health or loot; the chassis box keeps the old head room.
			var chpv := Node3D.new()
			chpv.name = "head_part"
			chpv.position = Vector3(0, chest_y + csize.y * 0.5 + 0.22, -csize.z * 0.12)
			chpv.scale = Vector3.ONE * RobotStyles.HEAD_SCALE
			chpv.set_meta("min_lod", 1)   # PartLod never gives it the close model: cheap to draw
			root.add_child(chpv)
			var chm2 := PartModels.instance(cosmetic_head, team, maxi(PartModels.build_lod, 1))
			chm2.set_meta("cosmetic_head", true)
			chpv.add_child(chm2)
			PartModels.bind(chm2, anim)

	# --- locomotion
	if not legs.is_empty():
		var pv := Node3D.new()
		pv.name = "legs"
		root.add_child(pv)
		var col := part_color(legs, team)
		if PartModels.has_model(String(loadout.get("legs", ""))):
			var lm := PartModels.instance(String(loadout.get("legs", "")), team, PartModels.build_lod)
			lm.position.y = -PartModels.ground_sink(String(loadout.get("legs", "")))
			pv.add_child(lm)
			PartModels.bind(lm, anim)
		else:
			_build_legs_any(pv, legs, csize, leg_h, col, anim)
			TierStyle.apply(pv, int(legs.get("tier", 1)), String(loadout.get("legs", "")), true, false)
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
		var look := look_of(w)
		if PartModels.has_model(String(loadout.get(slot, ""))):
			var wm := PartModels.instance(String(loadout.get(slot, "")), team, PartModels.build_lod)
			pv.add_child(wm)
			info.muzzles[slot] = PartModels.detach_muzzle(wm, pv)  # stays put when PartLod swaps the model
			PartModels.bind(wm, anim)
		else:
			# Shoulder mount: a chamfered housing with a joint cap on the outside.
			add_plate(pv, Vector3(0.34, 0.46, 0.48), Vector3.ZERO, col.darkened(0.25), "secondary")
			add_rod(pv, 0.13, 0.08, Vector3(sx * 0.19, 0, 0), Vector3(0, 0, PI / 2), DARK)
			var muzzle_z := _build_weapon(pv, look, col, anim)
			TierStyle.apply(pv, int(w.get("tier", 1)), String(loadout.get(slot, "")), true, false)
			info.muzzles[slot] = _weapon_muzzle(pv, look, muzzle_z)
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
		var gc := Color(glow.x, glow.y, glow.z)
		if PartModels.has_model(String(loadout.get("core", ""))):
			var cm := PartModels.instance(String(loadout.get("core", "")), team, PartModels.build_lod)
			pv.add_child(cm)
			PartModels.bind(cm, anim)
		else:
			_build_core(pv, int(core.get("tier", 1)), part_color(core, team), gc, anim, String(core.get("look", "")))
			TierStyle.apply(pv, int(core.get("tier", 1)), String(loadout.get("core", "")), true, false)
		var shape := SphereShape3D.new()
		shape.radius = 0.4
		info.slots["core"] = {"pivot": pv, "shape": shape, "pos": pv.position}

	root.add_child(anim)
	anim.bind(root)
	info["body_size"] = Vector3(csize.x + 0.7, leg_h + csize.y + 0.45, csize.z + 0.5)
	info["chest_height"] = chest_y
	# Paint/customisation pass (UI thread's RobotPaint), when that module exists.
	if ResourceLoader.exists(PAINT_PATH):
		var paint: Variant = load(PAINT_PATH)
		if paint and paint.has_method("apply"):
			paint.apply(root, loadout, team)
	RobotLOD.apply(root)  # C52: small details stop drawing past ~50 m
	return info


## A single part as a free-standing model (ground pickups, shop shelves,
## loot reveals). Centered on the origin and scaled to fit `fit` metres.
## `tier` overrides the part's rarity look (refined instances); -1 = its own.
static func build_part_preview(parent: Node3D, part_id: String, fit: float = 0.9, team: String = "player", tier: int = -1) -> Node3D:
	var p := PartDB.get_part(part_id)
	var holder := Node3D.new()
	holder.name = "PartPreview"
	parent.add_child(holder)
	var model := Node3D.new()
	holder.add_child(model)
	var col := part_color(p, team)
	var anim := RobotAnim.new()
	# Trial GLB part models (PartModels): the distance model reads well at icon,
	# shelf and pickup size and is cheap when a shop shows dozens of them.
	var glb := PartModels.has_model(part_id)
	match String(p.get("slot", "")):
		_ when glb:
			model.add_child(PartModels.instance(part_id, team, 1))
			match String(p.get("slot", "")):
				"weapon":
					model.rotation.y = PI / 2   # side-on, like the code-built preview
				"head":
					model.rotation.y = PI * 1.2   # face (-Z) toward the camera, three-quarter
		"chassis":
			var cs := _v3(p.get("size", null), Vector3(1.2, 1.0, 1.0))
			_build_chassis(model, p, cs, col, EYE_PLAYER, team, false)   # heads are their own part
		"legs":
			var cs2 := Vector3(1.2, 1.0, 1.0)
			var lt := String(p.get("type", "wheels"))
			var lh: float = LEG_HEIGHTS.get(lt, 0.6)
			_build_legs_any(model, p, cs2, lh, col, anim)
		"weapon":
			add_plate(model, Vector3(0.34, 0.46, 0.48), Vector3.ZERO, col.darkened(0.25), "secondary")
			_build_weapon(model, look_of(p), col)
			model.rotation.y = PI / 2   # show the weapon side-on
		"core":
			var glow := _v3(p.get("color", null), Vector3(1, 0.6, 0.2))
			_build_core(model, int(p.get("tier", 1)), col, Color(glow.x, glow.y, glow.z), anim, String(p.get("look", "")))
		"head":
			# Head parts use the same fitted-head silhouettes as on the robot.
			model.rotation.y = PI * 1.2   # turn the face (-Z) toward the camera, three-quarter
			RobotStyles.head(model, String(p.get("style", "visor")), col, EYE_PLAYER, tier if tier >= 0 else int(p.get("tier", 1)))
		"chip" when PartLooks.has("chip", String(p.get("look", ""))):
			PartLooks.chip(model, p, col)
		_:
			# AI chips and anything else: a circuit board with a glowing die.
			add_plate(model, Vector3(0.5, 0.05, 0.36), Vector3.ZERO, Color(0.1, 0.35, 0.18), "secondary")
			add_plate(model, Vector3(0.18, 0.05, 0.18), Vector3(0, 0.05, 0), DARK, "trim")
			add_glow(model, Vector3(0.1, 0.01, 0.1), Vector3(0, 0.08, 0), GLOW_LASER, 3.0)
			for k in 6:
				add_plate(model, Vector3(0.03, 0.02, 0.06), Vector3(-0.2 + k * 0.08, 0.0, 0.2), GOLD, "trim")
	# Rarity look (TierStyle): worn junk up to gold-trimmed / crystal Mystic.
	if not glb:
		TierStyle.apply(model, tier if tier >= 0 else int(p.get("tier", 1)), part_id)
	anim.free()
	# Fit and centre using the combined mesh bounds.
	var box := AABB()
	var first := true
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var xf := holder.global_transform.affine_inverse() * m.global_transform if m.is_inside_tree() else _rel_xform(holder, m)
		var b := xf * m.get_aabb()
		box = b if first else box.merge(b)
		first = false
	if not first:
		var longest := maxf(box.size.x, maxf(box.size.y, box.size.z))
		var k2 := fit / maxf(longest, 0.01)
		holder.scale = Vector3.ONE * k2
		model.position -= box.get_center()
	return holder


static func _rel_xform(top: Node3D, n: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = n
	while cur and cur != top:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


## Weapon visual key: the part's signature "look" when one is drawn,
## else its gameplay "model" (combat/AI/sfx read "model", never "look").
static func look_of(w: Dictionary) -> String:
	var look := String(w.get("look", ""))
	if look != "" and PartLooks.has("weapon", look):
		return look
	return String(w.get("model", "gun"))


## Locomotion visual: a signature "look" if the part has one, else by
## gameplay "type" (which also sets height and controls, see LEG_HEIGHTS).
static func _build_legs_any(pv: Node3D, legs: Dictionary, csize: Vector3, leg_h: float, col: Color, anim: RobotAnim) -> void:
	var tier := int(legs.get("tier", 1))
	var look := String(legs.get("look", ""))
	if PartLooks.has("legs", look):
		PartLooks.legs(pv, look, csize, leg_h, col, tier, anim)
		return
	var leg_type := String(legs.get("type", "wheels"))
	match leg_type:
		"legs":
			_build_biped(pv, csize, leg_h, col, tier, anim)
		"treads":
			_build_treads(pv, csize, leg_h, col, anim)
		"hover", "spider", "quad", "jets":
			_build_locomotion(pv, leg_type, csize, leg_h, col, anim)
		_:
			_build_wheels(pv, csize, leg_h, col, tier, anim)


# ====================================================================== chassis
static func _build_chassis(pv: Node3D, p: Dictionary, cs: Vector3, col: Color, eye: Color, team: String,
		build_head: bool = true) -> void:
	var tier := int(p.get("tier", 1))
	var family := String(p.get("family", ""))
	var junk := tier == 0 or bool(p.get("junk", false))
	var id := String(p.get("id", ""))
	var w := cs.x
	var h := cs.y
	var d := cs.z
	var dark := col.darkened(0.45)
	var mid := col.darkened(0.2)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(id)

	var style := String(p.get("look", p.get("style", "boxy")))
	var signature := PartLooks.has("chassis", style)
	var styled := signature or RobotStyles.has_torso(style)
	if signature:
		# Signature body for one part (data "look"; scripts/robot/looks/).
		PartLooks.torso(pv, style, w, h, d, col, eye, tier)
	elif styled:
		# Body variant silhouette (frame, bulwark, wedge, dome, barrel, ...).
		RobotStyles.torso(pv, style, w, h, d, col, eye)
	else:
		# Torso: hull block, glacis chest plate, narrower waist, top deck.
		add_plate(pv, Vector3(w * 0.86, h * 0.74, d * 0.84), Vector3(0, h * 0.06, 0), col, "primary")
		add_plate(pv, Vector3(w * 0.72, h * 0.46, 0.14), Vector3(0, h * 0.12, -d * 0.42 - 0.05), col.lightened(0.06), "primary",
			Vector3(-0.18, 0, 0))
		add_plate(pv, Vector3(w * 0.58, h * 0.3, d * 0.62), Vector3(0, -h * 0.38, 0), dark, "trim")
		add_plate(pv, Vector3(w * 0.78, 0.1, d * 0.76), Vector3(0, h * 0.45, 0.02), mid, "secondary")
	# Panel seams on the flanks and a belly light strip.
	for sx in ([] if styled else [-1.0, 1.0]):
		add_plate(pv, Vector3(0.02, h * 0.5, 0.03), Vector3(sx * w * 0.432, h * 0.06, -d * 0.12), DARK, "trim", Vector3.ZERO, 0.0)
		add_plate(pv, Vector3(0.02, 0.03, d * 0.6), Vector3(sx * w * 0.432, h * 0.2, 0.0), DARK, "trim", Vector3.ZERO, 0.0)
	# Shoulder pauldrons over the arm mounts (junk frames lose one).
	for sx in [-1.0, 1.0]:
		if junk and sx > 0.0:
			add_rod(pv, 0.07, 0.3, Vector3(sx * w * 0.48, h * 0.25, 0), Vector3(0, 0, PI / 2), Color(0.35, 0.3, 0.26))
			continue
		var heavy := w >= 1.9
		var ps := Vector3(0.46 if heavy else 0.36, h * (0.46 if heavy else 0.38), d * 0.72)
		add_plate(pv, ps, Vector3(sx * (w * 0.5 + 0.06), h * 0.28, 0), col, "primary", Vector3(0, 0, -sx * 0.16))
		add_plate(pv, Vector3(ps.x * 0.9, 0.06, ps.z * 0.9), Vector3(sx * (w * 0.5 + 0.08), h * 0.28 + ps.y * 0.5, 0), dark, "trim",
			Vector3(0, 0, -sx * 0.16))
	# Back: vent slats and a spine.
	for i in 3:
		add_plate(pv, Vector3(w * 0.5, 0.05, 0.06), Vector3(0, h * (0.32 - i * 0.12), d * 0.43), DARK, "trim")
	# Neck mount. Heads are their own part (slot "head", RobotStyles), so a
	# chassis never carries a helmet: a fitted head part sits on this mount.
	var head_y := h * 0.5 + 0.22
	var hz := -d * 0.12
	var head_root := _joint(pv, "head", Vector3(0, head_y, hz))
	if junk:
		head_root.rotation = Vector3(0.05, 0.18, 0.12)
	add_rod(pv, 0.1, 0.16, Vector3(0, h * 0.5 + 0.06, hz), Vector3.ZERO, DARK)
	add_torus(pv, 0.1, 0.15, Vector3(0, h * 0.5 + 0.14, hz), Vector3.ZERO, mid)   # mount collar
	if build_head:
		# No head part fitted (robot in the field): a low sensor puck on the
		# mount stands in as the stock optics. Not a head: no helmet, no face.
		add_cylinder(head_root, 0.17, 0.08, Vector3(0, -0.04, 0), Vector3.ZERO, dark)
		add_glow(head_root, Vector3(0.22, 0.04, 0.04), Vector3(0, -0.04, -0.16), eye, 3.0)
		var ax := 0.12
		add_rod(head_root, 0.012, 0.3, Vector3(ax, 0.12, 0.06), Vector3(0, 0, -0.12), STEEL)
		if tier >= 2:
			add_sphere(head_root, 0.025, Vector3(ax - 0.02, 0.28, 0.06), eye, true)

	# Tier dressing.
	if tier >= 3:
		for sx in [-1.0, 1.0]:
			add_glow(pv, Vector3(0.035, h * 0.36, 0.03), Vector3(sx * w * 0.33, h * 0.14, -d * 0.5 - 0.06), eye, 2.5)
	if tier >= PartDB.TIER_MYSTIC:
		add_plate(pv, Vector3(w * 0.74, 0.05, 0.16), Vector3(0, h * 0.36, -d * 0.44 - 0.06), GOLD, "trim", Vector3(-0.18, 0, 0))
		add_torus(pv, 0.5, 0.56, Vector3(0, h * 0.25, d * 0.5 + 0.35), Vector3(PI / 2, 0, 0), eye, true)
	if w >= 1.9:
		# Heavy frames: hanging front skirt armour.
		for sx in [-1.0, 0.0, 1.0]:
			add_plate(pv, Vector3(w * 0.26, h * 0.32, 0.08), Vector3(sx * w * 0.28, -h * 0.36, -d * 0.36), mid, "secondary",
				Vector3(0.12, 0, 0))
	if junk:
		# Rust patches and a bent sheet.
		for i in 3:
			var c := Color(0.42, 0.24, 0.12).lerp(Color(0.3, 0.27, 0.22), rng.randf())
			add_plate(pv, Vector3(rng.randf_range(0.2, 0.4), rng.randf_range(0.15, 0.3), 0.04),
				Vector3(rng.randf_range(-w * 0.3, w * 0.3), rng.randf_range(-h * 0.2, h * 0.3), -d * 0.42 - 0.1),
				c, "none", Vector3(0, 0, rng.randf_range(-0.4, 0.4)))

	match family:
		"scavenger":
			for i in 4:
				var c2 := Color(0.5, 0.4, 0.3).lerp(Color(0.35, 0.42, 0.38), rng.randf())
				var side := -1.0 if i % 2 == 0 else 1.0
				var pp := Vector3(side * w * 0.44, rng.randf_range(-h * 0.15, h * 0.3), rng.randf_range(-d * 0.3, d * 0.3))
				add_plate(pv, Vector3(0.05, rng.randf_range(0.22, 0.4), rng.randf_range(0.25, 0.45)), pp, c2, "none",
					Vector3(rng.randf_range(-0.3, 0.3), 0, 0))
				for k in 2:
					add_sphere(pv, 0.025, pp + Vector3(side * 0.03, 0.08 - k * 0.16, 0.1), STEEL)
			add_rod(pv, 0.07, h * 0.9, Vector3(w * 0.3, h * 0.55, d * 0.4), Vector3.ZERO, Color(0.3, 0.27, 0.24))
			add_rod(pv, 0.09, 0.06, Vector3(w * 0.3, h * 1.0, d * 0.4), Vector3.ZERO, DARK)
		"thermal":
			for i in 6:
				add_plate(pv, Vector3(0.04, h * 0.5, 0.3), Vector3(-w * 0.3 + i * w * 0.12, h * 0.2, d * 0.5 + 0.1), DARK, "trim")
			for sx in [-1.0, 1.0]:
				for k in 3:
					add_glow(pv, Vector3(0.03, 0.03, d * 0.3), Vector3(sx * w * 0.435, -h * 0.05 - k * 0.08, -d * 0.1), GLOW_FIRE, 3.0)
		"tesla":
			for sx in [-1.0, 1.0]:
				var base := Vector3(sx * (w * 0.5 + 0.02), h * 0.5 + 0.05, d * 0.15)
				add_rod(pv, 0.05, 0.5, base + Vector3(0, 0.22, 0), Vector3.ZERO, DARK)
				for k in 4:
					add_torus(pv, 0.06, 0.11 - k * 0.012, base + Vector3(0, 0.08 + k * 0.1, 0), Vector3.ZERO, COPPER)
				add_sphere(pv, 0.08, base + Vector3(0, 0.52, 0), GLOW_ARC, true)
		"ion":
			add_torus(pv, 0.42, 0.47, Vector3(0, h * 0.1, d * 0.5 + 0.2), Vector3(PI / 2, 0, 0), GLOW_HOVER, true)
			for sx in [-1.0, 1.0]:
				add_glow(pv, Vector3(0.03, 0.03, d * 0.7), Vector3(sx * w * 0.3, h * 0.43, 0), GLOW_HOVER, 2.5)
		"hydraulic":
			for sx in [-1.0, 1.0]:
				add_rod(pv, 0.06, h * 0.55, Vector3(sx * w * 0.36, -h * 0.12, -d * 0.44), Vector3(0.15, 0, 0), DARK)
				add_rod(pv, 0.035, h * 0.4, Vector3(sx * w * 0.36, h * 0.18, -d * 0.48), Vector3(0.15, 0, 0), STEEL)
			for i in 4:
				add_plate(pv, Vector3(0.1, 0.06, 0.02), Vector3(-0.2 + i * 0.13, -h * 0.3, -d * 0.31 - 0.01),
					HAZARD if i % 2 == 0 else DARK, "none", Vector3(0, 0, 0.6))


# ====================================================================== core
static func _build_core(pv: Node3D, tier: int, col: Color, gc: Color, anim: RobotAnim, look: String = "") -> void:
	if PartLooks.has("core", look):
		PartLooks.core(pv, look, tier, col, gc, anim)
		return
	add_plate(pv, Vector3(0.62, 0.62, 0.18), Vector3(0, 0, -0.08), col.darkened(0.3), "secondary")
	var sphere := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.24
	sm.height = 0.48
	sm.radial_segments = 24   # C52: Godot's default 64 x 32 is 4k triangles per core
	sm.rings = 12
	sphere.mesh = sm
	sphere.material_override = make_mat(gc, true, 3.0)
	_finish(sphere, pv, Vector3(0, 0, 0.08), gc, "none")
	# Cage: four bars and a cooling ring.
	for a in 4:
		var ang := TAU * a / 4.0 + PI / 4.0
		var o := Vector3(cos(ang), sin(ang), 0) * 0.27
		add_strut(pv, o + Vector3(0, 0, -0.02), o * 0.55 + Vector3(0, 0, 0.3), 0.04, DARK).set_meta("paint_role", "trim")
	var ring := add_torus(pv, 0.25, 0.3, Vector3(0, 0, 0.1), Vector3(PI / 2, 0, 0), DARK)
	if tier >= 3:
		var r2 := add_torus(pv, 0.3, 0.33, Vector3(0, 0, 0.1), Vector3(PI / 2, 0, 0), gc, true)
		anim.spinners.append({"node": r2, "axis": Vector3.UP, "speed": 1.6})
	anim.spinners.append({"node": ring, "axis": Vector3.UP, "speed": -0.6})
	anim.pulses.append(sphere)


# ====================================================================== legs
static func _build_wheels(pv: Node3D, cs: Vector3, leg_h: float, col: Color, tier: int, anim: RobotAnim) -> void:
	var r := 0.3
	# Chassis-to-axle frame and suspension.
	add_plate(pv, Vector3(cs.x * 0.7, 0.16, cs.z * 0.8), Vector3(0, leg_h - 0.08, 0), col.darkened(0.4), "trim")
	for sz in [-1.0, 1.0]:
		add_rod(pv, 0.05, cs.x + 0.1, Vector3(0, r, sz * cs.z * 0.35), Vector3(0, 0, PI / 2), DARK)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var c := Vector3(sx * cs.x * 0.5, r, sz * cs.z * 0.35)
			add_strut(pv, Vector3(sx * cs.x * 0.3, leg_h - 0.1, c.z), c + Vector3(-sx * 0.1, 0.05, 0), 0.07, col.darkened(0.2))
			var wheel := _joint(pv, "wheel", c)
			add_cylinder(wheel, r, 0.24, Vector3.ZERO, Vector3(0, 0, PI / 2), RUBBER).set_meta("paint_role", "none")
			add_cylinder(wheel, r * 0.62, 0.26, Vector3.ZERO, Vector3(0, 0, PI / 2), col)
			add_rod(wheel, r * 0.2, 0.3, Vector3.ZERO, Vector3(0, 0, PI / 2), STEEL)
			for k in 3:
				var spoke := add_plate(wheel, Vector3(0.04, r * 1.1, 0.06), Vector3(sx * 0.135, 0, 0), DARK, "trim")
				spoke.rotation = Vector3(TAU * k / 3.0, 0, 0)
			var tread := MeshInstance3D.new()
			tread.mesh = MeshKit.tread(r)
			tread.material_override = make_mat(Color("292625"), false, 1.0, "rubber")
			_finish(tread, wheel, Vector3.ZERO, Color("292625"), "none")
			add_torus(wheel, r * 0.56, r * 0.7, Vector3(sx * 0.13, 0, 0), Vector3(0, 0, PI / 2), Color("ce812b"))
			anim.wheels.append({"node": wheel, "radius": r})
			# Mudguard.
			add_plate(pv, Vector3(0.3, 0.05, 0.62), Vector3(c.x, r * 2 + 0.06, c.z), col, "primary")
			if tier >= 3:
				add_glow(pv, Vector3(0.31, 0.02, 0.05), Vector3(c.x, r * 2 + 0.09, c.z - 0.29 * sz), GLOW_HOVER, 2.0)


static func _build_biped(pv: Node3D, cs: Vector3, leg_h: float, col: Color, tier: int, anim: RobotAnim) -> void:
	add_plate(pv, Vector3(cs.x * 0.55, 0.22, cs.z * 0.5), Vector3(0, leg_h - 0.05, 0), col.darkened(0.4), "trim")
	var upper := leg_h * 0.5
	var lower := leg_h * 0.5 - 0.1
	for i in 2:
		var sx := -1.0 if i == 0 else 1.0
		var hip := _joint(pv, "hip", Vector3(sx * cs.x * 0.3, leg_h - 0.05, 0))
		add_rod(hip, 0.12, 0.3, Vector3.ZERO, Vector3(0, 0, PI / 2), DARK)
		var knee_pos := Vector3(0, -upper, -0.14)
		add_plate(hip, Vector3(0.3, upper * 0.92, 0.34), knee_pos * 0.5, col, "primary", Vector3(-atan2(0.14, upper), 0, 0))
		var knee := _joint(hip, "knee", knee_pos)
		add_rod(knee, 0.11, 0.34, Vector3.ZERO, Vector3(0, 0, PI / 2), DARK)
		add_plate(knee, Vector3(0.22, 0.14, 0.12), Vector3(0, 0.03, -0.14), col.lightened(0.05), "primary")
		var ankle := Vector3(0, -lower, 0.14)
		add_plate(knee, Vector3(0.24, lower * 0.95, 0.26), ankle * 0.5, col.darkened(0.15), "secondary", Vector3(atan2(0.14, lower), 0, 0))
		add_rod(knee, 0.035, lower * 0.8, ankle * 0.5 + Vector3(0, 0, 0.16), Vector3(atan2(0.14, lower), 0, 0), STEEL)
		var foot := _joint(knee, "foot", ankle)
		add_plate(foot, Vector3(0.38, 0.12, 0.6), Vector3(0, 0.01, -0.08), col.darkened(0.3), "secondary")
		add_plate(foot, Vector3(0.4, 0.05, 0.16), Vector3(0, -0.025, -0.36), DARK, "trim")
		if tier >= 3:
			add_glow(knee, Vector3(0.12, 0.03, 0.02), Vector3(0, 0.03, -0.205), GLOW_HOVER, 2.5)
		anim.hips.append({"hip": hip, "knee": knee, "foot": foot, "phase": PI * i, "kind": "biped"})


static func _build_treads(pv: Node3D, cs: Vector3, leg_h: float, col: Color, anim: RobotAnim) -> void:
	var length := cs.z * 1.3
	add_plate(pv, Vector3(cs.x * 0.7, 0.2, cs.z * 0.8), Vector3(0, leg_h - 0.1, 0), col.darkened(0.4), "trim")
	for sx in [-1.0, 1.0]:
		var x: float = sx * (cs.x * 0.5 - 0.05)
		add_plate(pv, Vector3(0.44, leg_h * 0.8, length), Vector3(x, leg_h * 0.42, 0), RUBBER, "none", Vector3.ZERO, 0.12)
		# Road wheels (spin with speed) on the outer face.
		var n := 4
		for k in n:
			var z := -length * 0.38 + k * length * 0.76 / (n - 1)
			var wheel := _joint(pv, "wheel", Vector3(x + sx * 0.2, leg_h * 0.32, z))
			add_cylinder(wheel, leg_h * 0.22, 0.06, Vector3.ZERO, Vector3(0, 0, PI / 2), col.darkened(0.25))
			add_rod(wheel, 0.05, 0.08, Vector3.ZERO, Vector3(0, 0, PI / 2), STEEL)
			add_plate(wheel, Vector3(0.07, leg_h * 0.3, 0.04), Vector3(sx * 0.01, 0, 0), DARK, "trim")
			anim.wheels.append({"node": wheel, "radius": leg_h * 0.22})
		# Track lugs top and bottom.
		for k in 9:
			var z2 := -length * 0.45 + k * length * 0.9 / 8.0
			add_plate(pv, Vector3(0.46, 0.05, 0.08), Vector3(x, leg_h * 0.83, z2), DARK, "none")
			add_plate(pv, Vector3(0.46, 0.05, 0.08), Vector3(x, 0.025, z2), DARK, "none")
		# Side skirt armour.
		add_plate(pv, Vector3(0.06, leg_h * 0.42, length * 0.9), Vector3(x + sx * 0.25, leg_h * 0.66, 0), col, "primary")
		add_plate(pv, Vector3(0.5, 0.06, length * 0.92), Vector3(x, leg_h * 0.88, 0), col.darkened(0.1), "primary")


## Other locomotion types. Pivot origin is at ground level under the chassis.
static func _build_locomotion(pv: Node3D, leg_type: String, csize: Vector3, leg_h: float, col: Color, anim: RobotAnim) -> void:
	match leg_type:
		"hover":
			# Skirt disc with a glowing underside and two fan ducts; bobs.
			var bob := _joint(pv, "bob", Vector3.ZERO)
			anim.bobbers.append(bob)
			var r := maxf(csize.x, csize.z) * 0.62
			add_plate(bob, Vector3(csize.x * 0.6, leg_h * 0.5, csize.z * 0.6), Vector3(0, leg_h * 0.7, 0), col.darkened(0.3), "trim")
			add_cone(bob, r, r * 0.88, 0.22, Vector3(0, leg_h * 0.45, 0), Vector3.ZERO, col, false, 28).set_meta("paint_role", "primary")
			add_torus(bob, r * 0.86, r * 0.98, Vector3(0, leg_h * 0.45 + 0.1, 0), Vector3.ZERO, col.darkened(0.45))
			add_cone(bob, r * 0.85, r * 0.85, 0.05, Vector3(0, leg_h * 0.45 - 0.12, 0), Vector3.ZERO, GLOW_HOVER, true, 28)
			var jet := add_cone(bob, r * 0.5, r * 0.12, 0.3, Vector3(0, leg_h * 0.45 - 0.29, 0), Vector3(PI, 0, 0), GLOW_HOVER, true, 16)
			anim.flames.append(jet)
			for sx in [-1.0, 1.0]:
				var duct := Vector3(sx * r * 0.7, leg_h * 0.45 + 0.17, csize.z * 0.3)
				add_cone(bob, 0.24, 0.24, 0.16, duct, Vector3.ZERO, DARK)
				var fan := _joint(bob, "fan", duct + Vector3(0, 0.09, 0))
				for k in 3:
					add_plate(fan, Vector3(0.4, 0.02, 0.07), Vector3.ZERO, STEEL, "none", Vector3(0, TAU * k / 6.0, 0.25))
				anim.spinners.append({"node": fan, "axis": Vector3.UP, "speed": 14.0})
		"spider":
			# Low abdomen plus six jointed legs splayed outward; legs ripple.
			add_plate(pv, Vector3(csize.x * 0.7, 0.32, csize.z * 0.9), Vector3(0, leg_h - 0.1, 0), col.darkened(0.35), "trim")
			add_plate(pv, Vector3(csize.x * 0.5, 0.2, csize.z * 0.5), Vector3(0, leg_h - 0.3, csize.z * 0.15), col, "primary")
			var idx := 0
			for sx in [-1.0, 1.0]:
				for zf in [-0.45, 0.0, 0.45]:
					var z: float = zf * csize.z
					var hip_p := Vector3(sx * csize.x * 0.32, leg_h - 0.1, z)
					var hip := _joint(pv, "hip", hip_p)
					var knee := Vector3(sx * (csize.x * 0.18 + 0.5), 0.4, z * 0.25)
					var foot := Vector3(sx * (csize.x * 0.18 + 0.85), 0.14 - leg_h, z * 0.55)
					add_sphere(hip, 0.1, Vector3.ZERO, DARK)
					add_strut(hip, Vector3.ZERO, knee, 0.15, col).set_meta("paint_role", "primary")
					add_strut(hip, knee, foot, 0.1, col.darkened(0.25))
					add_sphere(hip, 0.09, knee, col.darkened(0.4))
					add_cone(hip, 0.05, 0.0, 0.14, foot + Vector3(0, -0.07, 0), Vector3(PI, 0, 0), STEEL)
					anim.hips.append({"hip": hip, "phase": PI * float(idx % 2), "kind": "spider"})
					idx += 1
		"quad":
			# Four stocky piston legs at the corners, knees bent outward.
			add_plate(pv, Vector3(csize.x * 0.9, 0.26, csize.z * 0.9), Vector3(0, leg_h - 0.12, 0), col.darkened(0.35), "trim")
			var idx := 0
			for sx in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					var hip_p := Vector3(sx * csize.x * 0.42, leg_h - 0.12, sz * csize.z * 0.4)
					var hip := _joint(pv, "hip", hip_p)
					var knee := Vector3(sx * 0.3, -leg_h * 0.45, sz * 0.15)
					var foot := Vector3(sx * 0.18, 0.12 - (leg_h - 0.12), sz * csize.z * 0.08)
					add_rod(hip, 0.15, 0.3, Vector3.ZERO, Vector3(0, 0, PI / 2), DARK)
					add_strut(hip, Vector3.ZERO, knee, 0.27, col).set_meta("paint_role", "primary")
					add_strut(hip, knee, foot, 0.2, col.darkened(0.2))
					add_rod(hip, 0.04, leg_h * 0.5, (knee + foot) * 0.5 + Vector3(sx * 0.12, 0, 0), Vector3.ZERO, STEEL)
					add_sphere(hip, 0.14, knee, DARK)
					add_plate(hip, Vector3(0.44, 0.12, 0.5), Vector3(foot.x, foot.y - 0.06, foot.z), col.darkened(0.45), "secondary")
					anim.hips.append({"hip": hip, "phase": PI * float((idx + (1 if sz > 0 else 0)) % 2), "kind": "quad"})
					idx += 1
		"jets":
			# Keel plus four angled thrusters with glowing nozzles and flames.
			add_plate(pv, Vector3(csize.x * 0.5, 0.36, csize.z * 0.8), Vector3(0, leg_h - 0.15, 0), col.darkened(0.3), "trim")
			var tilt := -0.45
			var axis := Vector3(0, cos(tilt), sin(tilt))
			for sx in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					var c := Vector3(sx * csize.x * 0.42, leg_h * 0.55, sz * csize.z * 0.3)
					add_strut(pv, Vector3(0, leg_h - 0.15, c.z), c, 0.1, col.darkened(0.2))
					add_cone(pv, 0.21, 0.14, 0.45, c, Vector3(tilt, 0, 0), col).set_meta("paint_role", "primary")
					add_torus(pv, 0.18, 0.22, c + axis * 0.1, Vector3(tilt, 0, 0), DARK)
					var nozzle := c - axis * 0.225
					add_cone(pv, 0.21, 0.21, 0.04, nozzle, Vector3(tilt, 0, 0), GLOW_FIRE, true)
					var flame := add_cone(pv, 0.0, 0.17, 0.35, nozzle - axis * 0.18, Vector3(tilt, 0, 0), Color(1.0, 0.75, 0.3), true)
					anim.flames.append(flame)


## Anchor fire FX and collision queries to an actual barrel, launch tube,
## or emitter. Gatling outlets rotate with the modeled barrel cluster.
static func _weapon_muzzle(pivot: Node3D, look: String, depth: float) -> Node3D:
	var muzzle := Node3D.new()
	muzzle.name = "Muzzle"
	var parent := pivot
	var outlet := Vector3(0, 0, depth)
	match look:
		"gun":
			outlet.y = 0.03
		"laser":
			outlet.z = -1.4
		"cannon", "howitzer", "flamer":
			outlet.y = 0.02
		"rifle":
			outlet = Vector3(0, 0.04, -1.49)
		"smg":
			outlet = Vector3(0, 0.03, -0.94)
		"shotgun":
			outlet = Vector3(0.08, 0.03, depth)
		"sniper":
			outlet = Vector3(0, 0.03, -2.19)
		"tesla":
			outlet.z = -1.36
		"chaingun", "rivet_gatling":
			parent = pivot.get_node("barrels")
			outlet = Vector3(0.11, 0, -0.53) if look == "chaingun" else Vector3(0.1, 0, -0.86)
		"rocket_pod":
			outlet = Vector3(0.14, -0.09, depth)
		"missile_pod":
			outlet.y = 0.08
		"vls_box":
			outlet = Vector3(-0.19, 0.61, -0.18)
		"thunder_twin":
			outlet.y = 0.2
		"siege_mortar":
			outlet = Vector3(0, 0.32, -1.12)
	parent.add_child(muzzle)
	muzzle.position = outlet
	return muzzle


## Weapon visual by "model". Pivot is the shoulder mount; forward is -Z.
## Returns the muzzle (or striking end) z offset. Unknown models fall back
## to the generic gun.
static func _build_weapon(pv: Node3D, model: String, col: Color, anim: RobotAnim = null) -> float:
	if PartLooks.has("weapon", model):
		return PartLooks.weapon(pv, model, col, anim)
	var fwd := Vector3(PI / 2, 0, 0)  # cylinder axis along Z
	match model:
		# ---------------------------------------------------------- ranged
		"laser":
			add_plate(pv, Vector3(0.24, 0.26, 0.7), Vector3(0, 0, -0.4), col, "secondary")
			add_rod(pv, 0.07, 0.7, Vector3(0, 0, -1.0), fwd, DARK)
			for i in 4:   # heat-sink fins
				add_plate(pv, Vector3(0.32, 0.03, 0.08), Vector3(0, 0.0, -0.18 - i * 0.13), DARK, "trim")
			add_glow(pv, Vector3(0.03, 0.03, 0.55), Vector3(0, 0.14, -0.4), GLOW_LASER, 2.5)
			add_torus(pv, 0.07, 0.11, Vector3(0, 0, -1.3), Vector3(PI / 2, 0, 0), GLOW_LASER, true)
			add_sphere(pv, 0.06, Vector3(0, 0, -1.33), GLOW_LASER.lerp(Color.WHITE, 0.4), true)
			return -1.38
		"cannon":
			add_plate(pv, Vector3(0.42, 0.4, 0.55), Vector3(0, 0.02, -0.25), col, "secondary")
			add_rod(pv, 0.13, 1.25, Vector3(0, 0.02, -0.95), fwd, Color(0.3, 0.3, 0.32))
			add_rod(pv, 0.17, 0.25, Vector3(0, 0.02, -0.6), fwd, DARK)
			add_plate(pv, Vector3(0.36, 0.22, 0.24), Vector3(0, 0.02, -1.6), DARK, "trim")   # muzzle brake
			for sx in [-1.0, 1.0]:
				add_plate(pv, Vector3(0.05, 0.12, 0.1), Vector3(sx * 0.2, 0.02, -1.6), Color(0.06, 0.06, 0.06), "none")
			add_plate(pv, Vector3(0.18, 0.18, 0.3), Vector3(0.0, 0.26, -0.3), col.darkened(0.3), "trim")
			return -1.72
		"rifle":
			add_plate(pv, Vector3(0.18, 0.26, 0.55), Vector3(0, -0.02, -0.25), col.darkened(0.3), "secondary")
			add_rod(pv, 0.05, 1.0, Vector3(0, 0.04, -0.95), fwd, DARK)
			add_plate(pv, Vector3(0.14, 0.14, 0.5), Vector3(0, 0.04, -0.72), col, "primary")   # handguard
			for i in 3:   # handguard vents
				add_plate(pv, Vector3(0.15, 0.02, 0.06), Vector3(0, 0.1, -0.58 - i * 0.12), DARK, "trim")
			add_rod(pv, 0.07, 0.12, Vector3(0, 0.04, -1.42), fwd, DARK)   # flash hider
			add_rod(pv, 0.04, 0.3, Vector3(0, 0.2, -0.35), fwd, DARK)   # optic
			add_rod(pv, 0.05, 0.04, Vector3(0, 0.2, -0.51), fwd, DARK)
			add_glow(pv, Vector3(0.04, 0.04, 0.01), Vector3(0, 0.2, -0.535), Color(1.0, 0.25, 0.2), 2.0)
			add_plate(pv, Vector3(0.1, 0.25, 0.12), Vector3(0, -0.22, -0.3), DARK, "trim", Vector3(0.25, 0, 0))   # curved mag
			add_plate(pv, Vector3(0.03, 0.05, 0.3), Vector3(0.1, 0.0, -0.3), STEEL, "none")   # bolt rail
			return -1.45
		"smg":
			add_plate(pv, Vector3(0.22, 0.26, 0.6), Vector3(0, 0, -0.3), col, "primary")
			add_rod(pv, 0.07, 0.3, Vector3(0, 0.03, -0.72), fwd, col.darkened(0.35))   # suppressor shroud
			for i in 4:
				add_torus(pv, 0.06, 0.075, Vector3(0, 0.03, -0.6 - i * 0.07), fwd, DARK)
			add_rod(pv, 0.04, 0.08, Vector3(0, 0.03, -0.89), fwd, DARK)
			add_plate(pv, Vector3(0.1, 0.4, 0.13), Vector3(0, -0.3, -0.38), DARK, "trim")   # stick mag
			add_plate(pv, Vector3(0.12, 0.05, 0.14), Vector3(0, -0.5, -0.38), STEEL, "none")
			add_plate(pv, Vector3(0.24, 0.05, 0.4), Vector3(0, 0.15, -0.3), DARK, "trim")   # top rail
			add_plate(pv, Vector3(0.06, 0.06, 0.08), Vector3(0, 0.2, -0.48), DARK, "trim")
			add_glow(pv, Vector3(0.02, 0.02, 0.1), Vector3(0.115, 0.05, -0.3), Color(1.0, 0.55, 0.15), 1.6)
			return -0.92
		"chaingun":
			add_rod(pv, 0.2, 0.35, Vector3(0, 0, -0.25), fwd, col.darkened(0.3))
			add_torus(pv, 0.18, 0.22, Vector3(0, 0, -0.42), fwd, DARK)
			var barrels := _joint(pv, "barrels", Vector3(0, 0, -0.85))
			for i in 6:
				var a := TAU * i / 6.0
				add_rod(barrels, 0.04, 1.0, Vector3(cos(a) * 0.11, sin(a) * 0.11, 0), fwd, Color(0.24, 0.24, 0.26))
			for bz in [-0.15, 0.3]:
				add_rod(barrels, 0.17, 0.05, Vector3(0, 0, bz), fwd, DARK)   # barrel clamps
			add_rod(barrels, 0.17, 0.06, Vector3(0, 0, -0.35), fwd, DARK)
			if anim:
				anim.spinners.append({"node": barrels, "axis": Vector3.FORWARD, "speed": 2.5})
			add_plate(pv, Vector3(0.3, 0.3, 0.32), Vector3(0.27, -0.13, -0.15), col, "primary")   # ammo box
			add_plate(pv, Vector3(0.31, 0.04, 0.33), Vector3(0.27, 0.0, -0.15), DARK, "trim")
			for k in 5:   # ammo belt links
				add_plate(pv, Vector3(0.05, 0.06, 0.04), Vector3(0.16 - k * 0.03, 0.02 + k * 0.025, -0.3 - k * 0.025), Color(0.75, 0.6, 0.25), "none")
			add_strut(pv, Vector3(0, 0.2, -0.2), Vector3(0, 0.2, -0.5), 0.04, STEEL)   # carry handle
			return -1.38
		"shotgun":
			add_plate(pv, Vector3(0.3, 0.22, 0.4), Vector3(0, 0, -0.25), col.darkened(0.3), "secondary")
			for bx in [-0.08, 0.08]:
				add_rod(pv, 0.075, 0.9, Vector3(bx, 0.03, -0.85), fwd, Color(0.26, 0.25, 0.25))
				add_rod(pv, 0.085, 0.06, Vector3(bx, 0.03, -1.27), fwd, DARK)
			add_plate(pv, Vector3(0.18, 0.1, 0.4), Vector3(0, -0.12, -0.7), Color(0.38, 0.24, 0.13), "none")   # wood pump grip
			for i in 4:
				add_plate(pv, Vector3(0.19, 0.02, 0.03), Vector3(0, -0.07, -0.56 - i * 0.09), Color(0.22, 0.14, 0.08), "none")
			add_plate(pv, Vector3(0.05, 0.05, 0.75), Vector3(0, 0.13, -0.8), STEEL, "none")   # vent rib
			add_sphere(pv, 0.025, Vector3(0, 0.16, -1.2), Color(1.0, 0.6, 0.2), true)   # bead sight
			for k in 3:   # side shell carrier
				add_rod(pv, 0.03, 0.1, Vector3(0.17, 0.0, -0.15 - k * 0.07), Vector3.ZERO, Color(0.85, 0.15, 0.1))
			return -1.32
		"sniper":
			add_plate(pv, Vector3(0.18, 0.24, 0.6), Vector3(0, -0.02, -0.25), col.darkened(0.3), "secondary")
			add_rod(pv, 0.045, 1.6, Vector3(0, 0.03, -1.3), fwd, DARK)
			add_rod(pv, 0.07, 0.5, Vector3(0, 0.03, -0.75), fwd, col)   # barrel sleeve
			add_rod(pv, 0.07, 0.55, Vector3(0, 0.24, -0.4), fwd, DARK)   # scope
			add_rod(pv, 0.09, 0.12, Vector3(0, 0.24, -0.7), fwd, DARK)
			add_rod(pv, 0.085, 0.1, Vector3(0, 0.24, -0.12), fwd, DARK)
			add_rod(pv, 0.03, 0.08, Vector3(0, 0.33, -0.4), Vector3.ZERO, STEEL)   # turret
			add_rod(pv, 0.03, 0.08, Vector3(0.09, 0.24, -0.4), Vector3(0, 0, PI / 2), STEEL)
			add_glow(pv, Vector3(0.1, 0.1, 0.01), Vector3(0, 0.24, -0.765), GLOW_LASER, 1.8)   # lens
			for rz in [-0.3, -0.5]:
				add_plate(pv, Vector3(0.08, 0.1, 0.04), Vector3(0, 0.14, rz), DARK, "trim")   # scope rings
			add_plate(pv, Vector3(0.14, 0.12, 0.2), Vector3(0, 0.03, -2.08), DARK, "trim")   # muzzle brake
			for sx in [-1.0, 1.0]:
				add_plate(pv, Vector3(0.02, 0.06, 0.04), Vector3(sx * 0.075, 0.03, -2.06), Color(0.04, 0.04, 0.04), "none")
			add_plate(pv, Vector3(0.06, 0.08, 0.04), Vector3(0.1, 0.06, -0.1), STEEL, "none")   # bolt
			add_strut(pv, Vector3(0, -0.05, -1.0), Vector3(-0.15, -0.4, -1.05), 0.03, DARK)
			add_strut(pv, Vector3(0, -0.05, -1.0), Vector3(0.15, -0.4, -1.05), 0.03, DARK)
			return -2.15
		"railgun":
			add_plate(pv, Vector3(0.28, 0.3, 0.5), Vector3(0, 0, -0.25), col.darkened(0.3), "secondary")
			for ry in [-0.12, 0.12]:
				add_plate(pv, Vector3(0.12, 0.07, 1.6), Vector3(0, ry, -1.2), col, "primary")
				add_plate(pv, Vector3(0.14, 0.02, 1.5), Vector3(0, ry * 1.5, -1.2), DARK, "trim")
			add_glow(pv, Vector3(0.04, 0.12, 1.5), Vector3(0, 0, -1.2), GLOW_LASER, 2.6)
			for i in 4:
				add_rod(pv, 0.2, 0.06, Vector3(0, 0, -0.6 - i * 0.38), fwd, DARK)
				add_torus(pv, 0.2, 0.215, Vector3(0, 0, -0.6 - i * 0.38), fwd, GLOW_LASER, true)
			for sx in [-1.0, 1.0]:   # capacitor banks
				for k in 3:
					add_rod(pv, 0.045, 0.22, Vector3(sx * 0.17, -0.06 + k * 0.06, -0.25), fwd, Color(0.2, 0.32, 0.5))
			add_rod(pv, 0.02, 0.5, Vector3(0.12, 0.16, -0.4), fwd, Color(0.85, 0.5, 0.2))   # power cable
			return -2.0
		"howitzer":
			add_plate(pv, Vector3(0.45, 0.45, 0.6), Vector3(0, 0, -0.2), col.darkened(0.3), "secondary")
			add_rod(pv, 0.24, 1.6, Vector3(0, 0.02, -1.1), fwd, col)
			add_rod(pv, 0.27, 0.3, Vector3(0, 0.02, -0.45), fwd, DARK)   # breech collar
			for i in 3:
				add_torus(pv, 0.24, 0.27, Vector3(0, 0.02, -0.8 - i * 0.35), fwd, DARK)
			add_rod(pv, 0.07, 0.8, Vector3(0, 0.3, -0.7), fwd, DARK)   # recoil cylinder
			add_rod(pv, 0.05, 0.8, Vector3(0, -0.26, -0.7), fwd, STEEL)
			add_plate(pv, Vector3(0.62, 0.3, 0.22), Vector3(0, 0.02, -1.95), DARK, "trim")   # muzzle brake
			for sx in [-1.0, 1.0]:
				for k in 2:
					add_plate(pv, Vector3(0.03, 0.2, 0.05), Vector3(sx * (0.2 + k * 0.08), 0.02, -1.95), Color(0.04, 0.04, 0.04), "none")
			add_plate(pv, Vector3(0.2, 0.06, 0.3), Vector3(0, 0.25, -0.15), Color(0.85, 0.65, 0.1), "none")   # hazard plate
			for k in 3:
				add_plate(pv, Vector3(0.05, 0.065, 0.3), Vector3(-0.07 + k * 0.07, 0.25, -0.15), DARK, "none", Vector3(0, 0, 0.6))
			return -2.07
		"rocket_pod":
			add_plate(pv, Vector3(0.6, 0.6, 0.75), Vector3(0, 0.05, -0.45), col, "primary")
			add_plate(pv, Vector3(0.64, 0.08, 0.6), Vector3(0, 0.38, -0.45), DARK, "trim")
			for sx in [-1.0, 1.0]:
				add_plate(pv, Vector3(0.04, 0.5, 0.65), Vector3(sx * 0.31, 0.05, -0.45), col.darkened(0.3), "secondary")
			for gx in [-0.14, 0.14]:
				for gy in [-0.09, 0.19]:
					add_rod(pv, 0.11, 0.12, Vector3(gx, gy, -0.85), fwd, DARK)
					add_torus(pv, 0.1, 0.12, Vector3(gx, gy, -0.9), fwd, Color(0.85, 0.65, 0.1))
					add_cone(pv, 0.07, 0.0, 0.12, Vector3(gx, gy, -0.83), Vector3(-PI / 2, 0, 0), Color(0.9, 0.25, 0.15))
			add_glow(pv, Vector3(0.05, 0.03, 0.01), Vector3(0.22, 0.32, -0.83), Color(0.3, 1.0, 0.4), 2.0)   # arm light
			return -0.92
		"missile_pod":
			add_plate(pv, Vector3(0.75, 0.62, 0.5), Vector3(0, 0.08, -0.35), col, "primary")
			add_plate(pv, Vector3(0.78, 0.08, 0.52), Vector3(0, 0.42, -0.35), col.darkened(0.35), "secondary")
			add_plate(pv, Vector3(0.79, 0.66, 0.05), Vector3(0, 0.08, -0.6), DARK, "trim")   # launch face
			for gx in [-0.22, 0.0, 0.22]:
				for gy in [-0.1, 0.08, 0.26]:
					add_rod(pv, 0.07, 0.06, Vector3(gx, gy, -0.62), fwd, Color(0.05, 0.05, 0.05))
					add_sphere(pv, 0.035, Vector3(gx, gy, -0.65), Color(1.0, 0.85, 0.3), true)
			for sx in [-1.0, 1.0]:   # hinged side doors
				add_plate(pv, Vector3(0.03, 0.5, 0.42), Vector3(sx * 0.39, 0.08, -0.35), col.darkened(0.15), "secondary")
				add_rod(pv, 0.02, 0.5, Vector3(sx * 0.4, 0.08, -0.56), Vector3.ZERO, STEEL)
			add_rod(pv, 0.015, 0.25, Vector3(0.3, 0.55, -0.2), Vector3.ZERO, STEEL)   # antenna
			add_glow(pv, Vector3(0.03, 0.03, 0.03), Vector3(0.3, 0.68, -0.2), Color(1.0, 0.25, 0.2), 3.0)
			return -0.68
		"flamer":
			var tank_c := Color(0.75, 0.2, 0.1)
			add_rod(pv, 0.16, 0.5, Vector3(0, -0.28, -0.15), Vector3.ZERO, tank_c).set_meta("paint_role", "none")
			add_sphere(pv, 0.16, Vector3(0, -0.03, -0.15), tank_c)
			add_sphere(pv, 0.16, Vector3(0, -0.53, -0.15), tank_c)
			add_torus(pv, 0.15, 0.17, Vector3(0, -0.2, -0.15), Vector3.ZERO, Color(0.9, 0.85, 0.75))   # warning band
			add_rod(pv, 0.035, 0.06, Vector3(0, 0.13, -0.15), Vector3.ZERO, STEEL)   # valve
			add_rod(pv, 0.05, 0.02, Vector3(0, 0.17, -0.15), Vector3.ZERO, Color(0.8, 0.1, 0.1))
			add_rod(pv, 0.06, 0.6, Vector3(0, 0.02, -0.5), fwd, col)
			for i in 3:   # heat shield fins
				add_torus(pv, 0.06, 0.1, Vector3(0, 0.02, -0.35 - i * 0.12), fwd, DARK)
			add_strut(pv, Vector3(0, -0.15, -0.3), Vector3(0, -0.05, -0.65), 0.03, Color(0.25, 0.25, 0.25))   # fuel hose
			add_cone(pv, 0.07, 0.17, 0.35, Vector3(0, 0.02, -0.95), Vector3(-PI / 2, 0, 0), col.darkened(0.3))
			add_torus(pv, 0.15, 0.18, Vector3(0, 0.02, -1.12), fwd, Color(0.15, 0.1, 0.08))   # scorched lip
			add_rod(pv, 0.015, 0.2, Vector3(0, -0.12, -0.95), fwd, STEEL)   # igniter
			add_sphere(pv, 0.05, Vector3(0, -0.12, -1.0), GLOW_FIRE, true)
			return -1.13
		"plasma":
			add_plate(pv, Vector3(0.24, 0.24, 1.0), Vector3(0, 0, -0.55), col, "primary")
			add_rod(pv, 0.21, 0.05, Vector3(0, 0.05, -0.25), Vector3.ZERO, DARK)   # containment cage
			for k in 4:
				var a := TAU * k / 4.0 + PI / 4
				add_rod(pv, 0.015, 0.4, Vector3(cos(a) * 0.2, 0.05, -0.25 + sin(a) * 0.2), Vector3.ZERO, STEEL)
			add_sphere(pv, 0.17, Vector3(0, 0.05, -0.25), GLOW_PLASMA, true)
			for i in 3:
				add_cone(pv, 0.17, 0.17, 0.05, Vector3(0, 0, -0.6 - i * 0.2), fwd, GLOW_PLASMA, true)
				add_cone(pv, 0.19, 0.19, 0.02, Vector3(0, 0, -0.63 - i * 0.2), fwd, DARK)
			for sx in [-1.0, 1.0]:   # vent slots
				add_plate(pv, Vector3(0.02, 0.12, 0.5), Vector3(sx * 0.125, 0, -0.75), DARK, "trim")
			add_cone(pv, 0.18, 0.1, 0.18, Vector3(0, 0, -1.12), Vector3(-PI / 2, 0, 0), DARK)
			add_torus(pv, 0.08, 0.1, Vector3(0, 0, -1.2), fwd, GLOW_PLASMA, true)
			return -1.22
		"tesla":
			add_plate(pv, Vector3(0.22, 0.22, 0.3), Vector3(0, 0, -0.2), col, "primary")
			add_rod(pv, 0.06, 0.5, Vector3(0, 0, -0.45), fwd, DARK)
			for i in 4:   # copper coil discs with insulators between
				add_cone(pv, 0.2 - i * 0.03, 0.2 - i * 0.03, 0.05, Vector3(0, 0, -0.45 - i * 0.14), fwd, Color(0.8, 0.5, 0.25))
				add_rod(pv, 0.07, 0.07, Vector3(0, 0, -0.52 - i * 0.14), fwd, Color(0.9, 0.88, 0.8))
			add_rod(pv, 0.04, 0.35, Vector3(0, 0, -1.0), fwd, col)
			add_torus(pv, 0.18, 0.22, Vector3(0, 0, -1.22), fwd, Color(0.75, 0.75, 0.8))   # halo ring
			add_sphere(pv, 0.14, Vector3(0, 0, -1.22), GLOW_ARC, true)
			for k in 3:   # arc spikes
				var a := TAU * k / 3.0
				add_glow(pv, Vector3(0.015, 0.015, 0.12), Vector3(cos(a) * 0.12, sin(a) * 0.12, -1.12), GLOW_ARC, 3.0)
			return -1.25
		"prism":
			add_cone(pv, 0.14, 0.14, 1.2, Vector3(0, 0, -0.65), fwd, col, false, 6)
			add_cone(pv, 0.17, 0.17, 0.08, Vector3(0, 0, -0.3), fwd, DARK, false, 6)
			add_cone(pv, 0.16, 0.16, 0.05, Vector3(0, 0, -1.0), fwd, DARK, false, 6)
			for k in 3:   # crystal prongs
				var a := TAU * k / 3.0 + PI / 2
				add_strut(pv, Vector3(cos(a) * 0.12, sin(a) * 0.12, -1.22), Vector3(cos(a) * 0.2, sin(a) * 0.2, -1.42), 0.03, STEEL)
			add_glow(pv, Vector3(0.02, 0.02, 0.9), Vector3(0, 0.145, -0.65), Color(0.75, 0.55, 1.0), 2.0)
			var crystal := add_box(pv, Vector3(0.18, 0.18, 0.18), Vector3(0, 0, -1.38), Color(0.75, 0.55, 1.0), true)
			crystal.rotation = Vector3(PI / 4, 0, PI / 4)
			return -1.48
		"beam_cutter":
			add_plate(pv, Vector3(0.26, 0.22, 0.6), Vector3(0, 0, -0.35), col, "primary")
			add_plate(pv, Vector3(0.2, 0.08, 0.3), Vector3(0, 0.14, -0.3), DARK, "trim")
			for px in [-0.12, 0.12]:
				add_plate(pv, Vector3(0.05, 0.06, 0.38), Vector3(px, 0, -0.82), col.darkened(0.3), "secondary")
				add_glow(pv, Vector3(0.02, 0.02, 0.04), Vector3(px, 0, -0.99), Color(1.0, 0.4, 0.2), 3.0)
			add_box(pv, Vector3(0.2, 0.025, 0.025), Vector3(0, 0, -0.98), Color(1.0, 0.4, 0.2), true)
			add_rod(pv, 0.025, 0.3, Vector3(0.14, -0.08, -0.4), fwd, Color(0.2, 0.5, 0.9))   # coolant line
			add_glow(pv, Vector3(0.12, 0.02, 0.02), Vector3(0, 0.11, -0.12), Color(1.0, 0.55, 0.2), 1.6)
			return -1.0
		# ----------------------------------------------------------- melee
		"saw":
			add_plate(pv, Vector3(0.18, 0.2, 0.6), Vector3(0, 0, -0.35), col.darkened(0.3), "secondary")
			var blade := _joint(pv, "saw_blade", Vector3(0, 0, -0.85))
			var disc := add_rod(blade, 0.5, 0.04, Vector3.ZERO, Vector3(0, 0, PI / 2), Color(0.82, 0.82, 0.86))
			disc.set_meta("paint_role", "none")
			for k in 12:   # teeth
				var ang := TAU * k / 12.0
				var tooth := add_plate(blade, Vector3(0.03, 0.1, 0.08), Vector3(0, sin(ang) * 0.53, cos(ang) * 0.53), STEEL, "none")
				tooth.rotation = Vector3(-ang + 0.5, 0, 0)
			add_rod(blade, 0.12, 0.08, Vector3.ZERO, Vector3(0, 0, PI / 2), DARK)
			if anim:
				anim.spinners.append({"node": blade, "axis": Vector3.RIGHT, "speed": 4.0})
			add_plate(pv, Vector3(0.08, 0.36, 0.5), Vector3(0.06, 0.35, -0.75), col, "primary", Vector3(0.3, 0, 0))   # guard
			return -0.9
		"fist":
			add_rod(pv, 0.09, 0.45, Vector3(0, 0, -0.3), fwd, STEEL)   # piston
			add_rod(pv, 0.13, 0.2, Vector3(0, 0, -0.2), fwd, DARK)
			add_plate(pv, Vector3(0.55, 0.5, 0.42), Vector3(0, 0, -0.72), col, "primary")
			for k in 4:   # knuckles
				add_plate(pv, Vector3(0.12, 0.14, 0.12), Vector3(-0.19 + k * 0.127, 0.12, -0.97), col.darkened(0.25), "secondary")
			add_plate(pv, Vector3(0.14, 0.22, 0.2), Vector3(0.3, -0.05, -0.75), col.darkened(0.25), "secondary")   # thumb
			add_plate(pv, Vector3(0.5, 0.06, 0.3), Vector3(0, 0.27, -0.7), DARK, "trim")
			return -1.03
		"club":
			add_rod(pv, 0.07, 1.2, Vector3(0, 0, -0.65), fwd, Color(0.4, 0.36, 0.32))
			add_rod(pv, 0.1, 0.2, Vector3(0, 0, -1.15), fwd, Color(0.3, 0.27, 0.25))   # pipe fitting
			add_rod(pv, 0.085, 0.25, Vector3(0, 0, -0.2), fwd, Color(0.15, 0.12, 0.1))   # taped grip
			return -1.25
		"blade":
			add_plate(pv, Vector3(0.16, 0.16, 0.35), Vector3(0, 0, -0.25), col.darkened(0.3), "secondary")
			add_rod(pv, 0.09, 0.2, Vector3(0, 0, -0.3), fwd, Color(0.15, 0.12, 0.1))   # wrapped grip
			for i in 3:
				add_torus(pv, 0.08, 0.1, Vector3(0, 0, -0.24 - i * 0.06), fwd, Color(0.3, 0.22, 0.15))
			add_plate(pv, Vector3(0.44, 0.1, 0.09), Vector3(0, 0, -0.45), col, "primary")   # crossguard
			for sx in [-1.0, 1.0]:
				add_plate(pv, Vector3(0.06, 0.14, 0.1), Vector3(sx * 0.23, 0.02, -0.45), DARK, "trim")
			add_plate(pv, Vector3(0.05, 0.24, 1.1), Vector3(0, 0, -1.03), STEEL, "none")
			add_plate(pv, Vector3(0.02, 0.04, 1.08), Vector3(0, 0.13, -1.03), Color(0.92, 0.94, 0.98), "none")   # honed edge
			add_plate(pv, Vector3(0.055, 0.03, 0.85), Vector3(0, -0.03, -0.95), DARK, "none")   # fuller
			var tip := add_plate(pv, Vector3(0.05, 0.17, 0.17), Vector3(0, -0.03, -1.6), STEEL, "none")
			tip.rotation = Vector3(PI / 4, 0, 0)
			add_glow(pv, Vector3(0.056, 0.02, 0.3), Vector3(0, 0.06, -0.7), col.lightened(0.4), 1.4)   # etched rune strip
			return -1.6
		"cleaver":
			add_plate(pv, Vector3(0.18, 0.18, 0.45), Vector3(0, 0, -0.3), col.darkened(0.25), "secondary")
			add_plate(pv, Vector3(0.06, 0.65, 0.75), Vector3(0, -0.12, -0.85), STEEL, "none")
			add_plate(pv, Vector3(0.025, 0.06, 0.77), Vector3(0, -0.46, -0.85), Color(0.92, 0.94, 0.98), "none")   # edge
			add_plate(pv, Vector3(0.07, 0.1, 0.75), Vector3(0, 0.22, -0.85), col, "primary")   # spine
			for k in 4:   # rivets
				add_rod(pv, 0.025, 0.08, Vector3(0, 0.08, -0.6 - k * 0.17), Vector3(0, 0, PI / 2), DARK)
			for k in 3:   # nicks in the edge
				add_plate(pv, Vector3(0.07, 0.05, 0.04), Vector3(0, -0.44, -0.62 - k * 0.2 - 0.05 * k), Color(0.3, 0.28, 0.27), "none")
			add_rod(pv, 0.05, 0.08, Vector3(0, 0.1, -1.12), Vector3(0, 0, PI / 2), DARK)   # hang hole
			add_plate(pv, Vector3(0.065, 0.18, 0.22), Vector3(0, -0.08, -0.72), Color(0.42, 0.24, 0.12), "none")   # rust bloom
			return -1.22
		"chainsaw":
			add_plate(pv, Vector3(0.36, 0.36, 0.45), Vector3(0, 0, -0.3), col, "primary")
			add_plate(pv, Vector3(0.38, 0.1, 0.3), Vector3(0, 0.2, -0.32), DARK, "trim")   # engine cover
			for i in 4:
				add_plate(pv, Vector3(0.02, 0.2, 0.3), Vector3(0.19, 0, -0.18 - i * 0.07), DARK, "trim")   # cooling fins
			add_rod(pv, 0.04, 0.1, Vector3(-0.12, 0.25, -0.15), Vector3(0, 0, 0), Color(0.8, 0.1, 0.1))   # pull start
			add_plate(pv, Vector3(0.05, 0.24, 1.15), Vector3(0, 0, -1.05), STEEL, "none")   # bar
			for ey in [-0.13, 0.13]:
				add_plate(pv, Vector3(0.07, 0.04, 1.15), Vector3(0, ey, -1.05), DARK, "none")
				for k in 10:   # chain teeth
					add_plate(pv, Vector3(0.08, 0.04, 0.04), Vector3(0, ey + signf(ey) * 0.03, -0.55 - k * 0.11), Color(0.55, 0.55, 0.58), "none")
			add_rod(pv, 0.13, 0.07, Vector3(0, 0, -1.62), Vector3(0, 0, PI / 2), DARK)
			add_plate(pv, Vector3(0.3, 0.04, 0.2), Vector3(0, 0.22, -0.6), col.darkened(0.3), "secondary", Vector3(0.4, 0, 0))   # hand guard
			return -1.7
		"drill":
			add_rod(pv, 0.22, 0.4, Vector3(0, 0, -0.35), fwd, col)
			add_torus(pv, 0.21, 0.24, Vector3(0, 0, -0.52), fwd, DARK)
			for k in 6:   # motor vents
				var a := TAU * k / 6.0
				add_plate(pv, Vector3(0.04, 0.04, 0.25), Vector3(cos(a) * 0.22, sin(a) * 0.22, -0.32), DARK, "trim")
			var bit := _joint(pv, "drill_bit", Vector3(0, 0, -1.0))
			add_cone(bit, 0.24, 0.0, 0.9, Vector3.ZERO, Vector3(-PI / 2, 0, 0), STEEL)
			for k in 3:   # spiral flutes
				var a := TAU * k / 3.0
				for j in 4:
					var r := 0.2 - j * 0.05
					var z := 0.3 - j * 0.2
					var fl := add_plate(bit, Vector3(0.05, 0.03, 0.14), Vector3(cos(a + j * 0.8) * r, sin(a + j * 0.8) * r, z), Color(0.5, 0.5, 0.52), "none")
					fl.rotation = Vector3(0, 0, a + j * 0.8)
			if anim:
				anim.spinners.append({"node": bit, "axis": Vector3.FORWARD, "speed": 3.0})
			return -1.45
		"hammer":
			add_plate(pv, Vector3(0.12, 0.12, 0.9), Vector3(0, 0, -0.55), Color(0.35, 0.3, 0.25), "none")
			for i in 4:   # grip wraps
				add_plate(pv, Vector3(0.14, 0.14, 0.04), Vector3(0, 0, -0.2 - i * 0.07), Color(0.15, 0.12, 0.1), "none")
			add_plate(pv, Vector3(0.75, 0.42, 0.42), Vector3(0, 0, -1.15), col, "primary")
			add_plate(pv, Vector3(0.08, 0.46, 0.46), Vector3(-0.38, 0, -1.15), DARK, "trim")
			add_plate(pv, Vector3(0.08, 0.46, 0.46), Vector3(0.38, 0, -1.15), DARK, "trim")
			add_plate(pv, Vector3(0.5, 0.06, 0.44), Vector3(0, 0.22, -1.15), col.darkened(0.3), "secondary")
			for sx in [-1.0, 1.0]:   # piston boosters
				add_rod(pv, 0.06, 0.3, Vector3(sx * 0.2, 0.28, -1.15), Vector3.ZERO, STEEL)
			for sx in [-1.0, 1.0]:
				for sy in [-1.0, 1.0]:
					add_rod(pv, 0.03, 0.05, Vector3(sx * 0.43, sy * 0.15, -1.15 + 0.15 * sx * sy), Vector3(0, 0, PI / 2), STEEL)   # bolts
			add_glow(pv, Vector3(0.2, 0.03, 0.02), Vector3(0, 0.08, -0.93), Color(1.0, 0.55, 0.15), 1.8)
			return -1.36
		"mace":
			add_plate(pv, Vector3(0.12, 0.12, 0.85), Vector3(0, 0, -0.5), Color(0.4, 0.38, 0.35), "none")
			add_rod(pv, 0.1, 0.08, Vector3(0, 0, -0.84), fwd, DARK)   # collar
			var head := Vector3(0, 0, -1.1)
			add_sphere(pv, 0.27, head, col)
			add_torus(pv, 0.26, 0.29, head, Vector3.ZERO, DARK)   # equator band
			for d in [Vector3.UP, Vector3.DOWN, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD,
					Vector3(0.7, 0.7, 0), Vector3(-0.7, 0.7, 0), Vector3(0.7, -0.7, 0), Vector3(-0.7, -0.7, 0),
					Vector3(0.6, 0, -0.8), Vector3(-0.6, 0, -0.8), Vector3(0, 0.6, -0.8), Vector3(0, -0.6, -0.8)]:
				add_cone(pv, 0.07, 0.0, 0.2, head + d.normalized() * 0.33, _cone_rot(d), STEEL)
			add_strut(pv, Vector3(0, 0, -0.15), Vector3(0, -0.12, -0.05), 0.02, STEEL)   # wrist loop
			return -1.45
		"ram":
			add_rod(pv, 0.2, 0.6, Vector3(0, 0, -0.4), fwd, col)
			add_torus(pv, 0.19, 0.23, Vector3(0, 0, -0.68), fwd, DARK)
			add_rod(pv, 0.12, 0.6, Vector3(0, 0, -0.95), fwd, STEEL)
			for sx in [-1.0, 1.0]:   # guide rods
				add_rod(pv, 0.03, 0.75, Vector3(sx * 0.22, 0.1, -0.9), fwd, STEEL)
			add_plate(pv, Vector3(0.65, 0.65, 0.14), Vector3(0, 0, -1.3), col.darkened(0.3), "secondary")
			add_plate(pv, Vector3(0.55, 0.55, 0.06), Vector3(0, 0, -1.39), DARK, "trim")
			for sx in [-1.0, 1.0]:   # impact studs
				for sy in [-1.0, 1.0]:
					add_cone(pv, 0.07, 0.03, 0.08, Vector3(sx * 0.18, sy * 0.18, -1.45), Vector3(-PI / 2, 0, 0), STEEL)
			for k in 5:   # hazard stripes
				add_plate(pv, Vector3(0.06, 0.66, 0.02), Vector3(-0.24 + k * 0.12, 0, -1.225), Color(0.95, 0.75, 0.1), "none", Vector3(0, 0, 0.5))
			return -1.37
		"claw":
			add_plate(pv, Vector3(0.28, 0.28, 0.5), Vector3(0, 0, -0.3), col, "primary")
			add_rod(pv, 0.16, 0.08, Vector3(0, 0, -0.56), fwd, DARK)   # wrist ring
			for k in 3:   # hydraulic lines
				var a := TAU * k / 3.0 + PI / 2
				add_rod(pv, 0.02, 0.4, Vector3(cos(a) * 0.15, sin(a) * 0.15, -0.3), fwd, Color(0.85, 0.5, 0.2))
			var base := Vector3(0, 0, -0.55)
			for a in [0.0, TAU / 3.0, TAU * 2.0 / 3.0]:
				var out := Vector3(cos(a + PI / 2), sin(a + PI / 2), 0)
				var mid := base + out * 0.28 + Vector3(0, 0, -0.3)
				var tip := base + out * 0.08 + Vector3(0, 0, -0.65)
				add_strut(pv, base, mid, 0.08, col.darkened(0.2))
				add_sphere(pv, 0.055, mid, DARK)   # knuckle
				add_strut(pv, mid, tip, 0.06, STEEL)
				add_cone(pv, 0.03, 0.0, 0.1, tip, _cone_rot(tip - mid), Color(0.9, 0.92, 0.95))   # talon
			return -1.2
		"prod":
			add_plate(pv, Vector3(0.16, 0.16, 0.35), Vector3(0, 0, -0.25), col.darkened(0.3), "secondary")
			add_plate(pv, Vector3(0.18, 0.1, 0.2), Vector3(0, 0.12, -0.25), DARK, "trim")   # battery
			add_glow(pv, Vector3(0.12, 0.02, 0.02), Vector3(0, 0.175, -0.25), GLOW_ARC, 2.0)
			add_rod(pv, 0.04, 0.9, Vector3(0, 0, -0.85), fwd, Color(0.85, 0.75, 0.2))
			for i in 3:   # insulator rings
				add_rod(pv, 0.06, 0.04, Vector3(0, 0, -0.55 - i * 0.12), fwd, Color(0.12, 0.12, 0.12))
			add_glow(pv, Vector3(0.02, 0.02, 0.5), Vector3(0, 0.045, -0.95), Color(1.0, 0.85, 0.2), 1.2)   # charge stripe
			for px in [-0.06, 0.06]:
				add_box(pv, Vector3(0.03, 0.03, 0.14), Vector3(px, 0, -1.36), GLOW_ARC, true)
			add_sphere(pv, 0.035, Vector3(0, 0, -1.43), GLOW_ARC.lerp(Color.WHITE, 0.4), true)   # arc spark
			return -1.43
		_:
			add_plate(pv, Vector3(0.2, 0.24, 0.55), Vector3(0, 0, -0.3), col, "secondary")
			add_rod(pv, 0.055, 0.7, Vector3(0, 0.03, -0.85), fwd, DARK)
			add_rod(pv, 0.075, 0.3, Vector3(0, 0.03, -0.75), fwd, col.darkened(0.3))   # shroud
			add_plate(pv, Vector3(0.12, 0.3, 0.14), Vector3(0, -0.22, -0.3), DARK, "trim")   # magazine
			add_plate(pv, Vector3(0.06, 0.06, 0.12), Vector3(0, 0.15, -0.4), DARK, "trim")
			add_glow(pv, Vector3(0.03, 0.025, 0.02), Vector3(0, 0.15, -0.47), Color(1.0, 0.3, 0.2), 2.0)
			return -1.22


## Rotation that points a cone's top (+Y) along `dir`.
static func _cone_rot(dir: Vector3) -> Vector3:
	var d := dir.normalized()
	if absf(d.dot(Vector3.UP)) > 0.999:
		return Vector3.ZERO if d.y > 0.0 else Vector3(PI, 0, 0)
	var axis := Vector3.UP.cross(d).normalized()
	return Basis(axis, Vector3.UP.angle_to(d)).get_euler()
