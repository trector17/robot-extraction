class_name PilotModel
extends RefCounted
## Builds a human pilot (or NPC) from primitives. Used by the player's
## avatar, the mirror preview, and hub NPCs. Faces -Z. About 1.8 m tall.
## look keys: body (0-2), skin (Color), jacket (Color), pants (Color),
## headset (0-3, -1 = none), visor (Color).


static func _mat(c: Color, emissive: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.8
	if emissive:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 2.5
	return m


static func _box(parent: Node3D, size: Vector3, pos: Vector3, c: Color, emissive: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = _mat(c, emissive)
	parent.add_child(mi)
	return mi


static func _capsule(parent: Node3D, r: float, h: float, pos: Vector3, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = r
	cm.height = h
	mi.mesh = cm
	mi.position = pos
	mi.material_override = _mat(c)
	parent.add_child(mi)
	return mi


static func _sphere(parent: Node3D, r: float, pos: Vector3, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2
	mi.mesh = sm
	mi.position = pos
	mi.material_override = _mat(c)
	parent.add_child(mi)
	return mi


## Look built from the player's saved HubState profile.
static func look_from_profile(p: Dictionary) -> Dictionary:
	return {
		"body": int(p.get("body", 1)),
		"skin": HubState.SKIN_TONES[clampi(int(p.get("skin", 0)), 0, HubState.SKIN_TONES.size() - 1)],
		"jacket": HubState.JACKET_COLORS[clampi(int(p.get("jacket", 0)), 0, HubState.JACKET_COLORS.size() - 1)],
		"pants": Color(0.16, 0.17, 0.2),
		"headset": int(p.get("headset", 0)),
		"visor": HubState.VISOR_COLORS[clampi(int(p.get("visor", 0)), 0, HubState.VISOR_COLORS.size() - 1)],
	}


## Random NPC look, deterministic for a given seed.
static func random_look(seed_value: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return {
		"body": rng.randi_range(0, 2),
		"skin": HubState.SKIN_TONES[rng.randi_range(0, HubState.SKIN_TONES.size() - 1)],
		"jacket": Color.from_hsv(rng.randf(), rng.randf_range(0.3, 0.8), rng.randf_range(0.3, 0.9)),
		"pants": Color.from_hsv(rng.randf(), 0.2, rng.randf_range(0.1, 0.35)),
		"headset": rng.randi_range(-1, 3) if rng.randf() < 0.6 else -1,
		"visor": HubState.VISOR_COLORS[rng.randi_range(0, HubState.VISOR_COLORS.size() - 1)],
	}


## Builds the figure under root. Returns named parts for simple animation:
## {"torso", "head", "arm_l", "arm_r", "leg_l", "leg_r"} (pivot Node3Ds).
static func build(root: Node3D, look: Dictionary) -> Dictionary:
	var width: float = [0.36, 0.44, 0.54][clampi(int(look.get("body", 1)), 0, 2)]
	var skin: Color = look.get("skin", Color(0.8, 0.6, 0.45))
	var jacket: Color = look.get("jacket", Color(0.8, 0.4, 0.1))
	var pants: Color = look.get("pants", Color(0.15, 0.15, 0.18))
	var out := {}

	for side in [-1, 1]:
		var leg := Node3D.new()
		leg.position = Vector3(side * width * 0.28, 0.9, 0)
		root.add_child(leg)
		_capsule(leg, 0.09 + width * 0.05, 0.85, Vector3(0, -0.43, 0), pants)
		_box(leg, Vector3(0.16, 0.08, 0.26), Vector3(0, -0.86, -0.04), Color(0.1, 0.1, 0.1))
		out["leg_l" if side < 0 else "leg_r"] = leg

	var torso := Node3D.new()
	torso.position = Vector3(0, 0.9, 0)
	root.add_child(torso)
	_box(torso, Vector3(width, 0.58, 0.26), Vector3(0, 0.3, 0), jacket)
	_box(torso, Vector3(width * 0.7, 0.06, 0.27), Vector3(0, 0.05, 0), Color(0.12, 0.12, 0.12))
	out["torso"] = torso

	for side in [-1, 1]:
		var arm := Node3D.new()
		arm.position = Vector3(side * (width * 0.5 + 0.07), 1.45, 0)
		root.add_child(arm)
		_capsule(arm, 0.065, 0.62, Vector3(0, -0.3, 0), jacket.darkened(0.1))
		_sphere(arm, 0.06, Vector3(0, -0.63, 0), skin)
		out["arm_l" if side < 0 else "arm_r"] = arm

	var head := Node3D.new()
	head.position = Vector3(0, 1.58, 0)
	root.add_child(head)
	_box(head, Vector3(0.1, 0.08, 0.1), Vector3(0, -0.02, 0), skin)
	_sphere(head, 0.14, Vector3(0, 0.14, 0), skin)
	_box(head, Vector3(0.24, 0.07, 0.24), Vector3(0, 0.26, 0.02), skin.darkened(0.6))  # hair
	out["head"] = head

	var hs := int(look.get("headset", -1))
	var visor: Color = look.get("visor", Color(0.2, 0.9, 1.0))
	if hs >= 0:
		var dark := Color(0.12, 0.12, 0.14)
		match hs:
			0:  # wraparound visor
				_box(head, Vector3(0.3, 0.07, 0.06), Vector3(0, 0.15, -0.13), visor, true)
				_box(head, Vector3(0.31, 0.04, 0.28), Vector3(0, 0.15, 0), dark)
			1:  # goggles
				for sx in [-0.06, 0.06]:
					_box(head, Vector3(0.09, 0.07, 0.05), Vector3(sx, 0.15, -0.14), visor, true)
				_box(head, Vector3(0.3, 0.03, 0.28), Vector3(0, 0.15, 0), dark)
			2:  # halo ring
				_box(head, Vector3(0.3, 0.05, 0.05), Vector3(0, 0.15, -0.13), visor, true)
				var ring := MeshInstance3D.new()
				var tm := TorusMesh.new()
				tm.inner_radius = 0.17
				tm.outer_radius = 0.2
				ring.mesh = tm
				ring.position = Vector3(0, 0.38, 0)
				ring.material_override = _mat(visor, true)
				head.add_child(ring)
			_:  # crown rig with antennae
				_box(head, Vector3(0.3, 0.08, 0.06), Vector3(0, 0.15, -0.13), visor, true)
				_box(head, Vector3(0.3, 0.06, 0.3), Vector3(0, 0.3, 0), dark)
				for sx in [-0.12, 0.12]:
					_box(head, Vector3(0.02, 0.2, 0.02), Vector3(sx, 0.42, 0.05), dark)
					_box(head, Vector3(0.04, 0.04, 0.04), Vector3(sx, 0.53, 0.05), visor, true)
	return out


## Simple walk cycle. t = time, amount 0..1 (0 = standing).
static func animate(parts: Dictionary, t: float, amount: float) -> void:
	var swing := sin(t * 9.0) * 0.6 * amount
	if parts.has("leg_l"):
		(parts["leg_l"] as Node3D).rotation.x = swing
		(parts["leg_r"] as Node3D).rotation.x = -swing
		(parts["arm_l"] as Node3D).rotation.x = -swing * 0.8
		(parts["arm_r"] as Node3D).rotation.x = swing * 0.8
