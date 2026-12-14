class_name PilotModel
extends RefCounted
## Builds a human pilot (or NPC) from primitives. Used by the player's
## avatar, the mirror preview, and hub NPCs. Faces -Z. About 1.8 m tall.
## look keys: body (0-2), skin (Color), jacket (Color), pants (Color),
## headset (0-3, -1 = none), visor (Color), hair (index into HAIR_STYLES),
## hair_color (Color), outfit (OUTFITS), accessory (ACCESSORIES),
## facial (FACIAL). Missing keys fall back to the original look.

const HAIR_STYLES: Array[String] = ["Short", "Buzz", "Mohawk", "Long", "Bun", "Spikes", "Bald", "Swept"]
const HAIR_COLORS: Array[Color] = [
	Color(0.08, 0.07, 0.06), Color(0.25, 0.15, 0.08), Color(0.5, 0.22, 0.1), Color(0.85, 0.7, 0.4),
	Color(0.6, 0.6, 0.62), Color(0.95, 0.95, 0.93), Color(1.0, 0.3, 0.6), Color(0.15, 0.8, 0.8),
]
const HAIR_COLOR_NAMES: Array[String] = ["Black", "Brown", "Auburn", "Blonde", "Grey", "White", "Neon pink", "Teal"]
const PANTS_COLORS: Array[Color] = [
	Color(0.16, 0.17, 0.2), Color(0.12, 0.2, 0.35), Color(0.3, 0.27, 0.2), Color(0.22, 0.28, 0.18),
	Color(0.08, 0.08, 0.09), Color(0.55, 0.5, 0.42), Color(0.4, 0.12, 0.12), Color(0.35, 0.36, 0.4),
]
const PANTS_NAMES: Array[String] = ["Charcoal", "Denim", "Khaki", "Olive", "Black", "Sand", "Oxblood", "Slate"]
const OUTFITS: Array[String] = ["Jacket", "Hoodie", "Vest", "Flight suit", "Trench coat"]
const ACCESSORIES: Array[String] = ["None", "Backpack", "Scarf", "Shoulder lamp", "Tool belt", "Antenna pack"]
const FACIAL: Array[String] = ["None", "Stubble", "Beard", "Moustache"]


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


## C52: pilot / crowd limbs and heads use low segment counts (the Godot
## defaults, 64 x 32 per sphere, made the plaza crowd ~3.8M triangles) and
## share one mesh per size. Materials stay per mesh (outfits recolour them).
const CAPSULE_SEGMENTS := 16
const CAPSULE_RINGS := 4
const SPHERE_SEGMENTS := 16
const SPHERE_RINGS := 8
static var _mesh_cache := {}


static func _capsule(parent: Node3D, r: float, h: float, pos: Vector3, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var key := "c%.3f/%.3f" % [r, h]
	if not _mesh_cache.has(key):
		var cm := CapsuleMesh.new()
		cm.radius = r
		cm.height = h
		cm.radial_segments = CAPSULE_SEGMENTS
		cm.rings = CAPSULE_RINGS
		_mesh_cache[key] = cm
	mi.mesh = _mesh_cache[key]
	mi.position = pos
	mi.material_override = _mat(c)
	parent.add_child(mi)
	return mi


static func _sphere(parent: Node3D, r: float, pos: Vector3, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var key := "s%.3f" % r
	if not _mesh_cache.has(key):
		var sm := SphereMesh.new()
		sm.radius = r
		sm.height = r * 2
		sm.radial_segments = SPHERE_SEGMENTS
		sm.rings = SPHERE_RINGS
		_mesh_cache[key] = sm
	mi.mesh = _mesh_cache[key]
	mi.position = pos
	mi.material_override = _mat(c)
	parent.add_child(mi)
	return mi


## Index of the HAIR_COLORS swatch closest to c.
static func nearest_hair_color(c: Color) -> int:
	var best := 0
	var best_d := INF
	for i in HAIR_COLORS.size():
		var h: Color = HAIR_COLORS[i]
		var d := Vector3(h.r - c.r, h.g - c.g, h.b - c.b).length_squared()
		if d < best_d:
			best_d = d
			best = i
	return best


## Look built from the player's saved HubState profile.
static func look_from_profile(p: Dictionary) -> Dictionary:
	return {
		"body": int(p.get("body", 1)),
		"skin": HubState.SKIN_TONES[clampi(int(p.get("skin", 0)), 0, HubState.SKIN_TONES.size() - 1)],
		"jacket": HubState.JACKET_COLORS[clampi(int(p.get("jacket", 0)), 0, HubState.JACKET_COLORS.size() - 1)],
		"pants": PANTS_COLORS[clampi(int(p.get("pants", 0)), 0, PANTS_COLORS.size() - 1)],
		"headset": int(p.get("headset", 0)),
		"visor": HubState.VISOR_COLORS[clampi(int(p.get("visor", 0)), 0, HubState.VISOR_COLORS.size() - 1)],
		"hair": clampi(int(p.get("hair", 0)), 0, HAIR_STYLES.size() - 1),
		"hair_color": HAIR_COLORS[clampi(int(p.get("hair_color", 1)), 0, HAIR_COLORS.size() - 1)],
		"outfit": clampi(int(p.get("outfit", 0)), 0, OUTFITS.size() - 1),
		"accessory": clampi(int(p.get("accessory", 0)), 0, ACCESSORIES.size() - 1),
		"facial": clampi(int(p.get("facial", 0)), 0, FACIAL.size() - 1),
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
		"hair": rng.randi_range(0, HAIR_STYLES.size() - 1),
		"hair_color": HAIR_COLORS[rng.randi_range(0, 5)] if rng.randf() < 0.9 else HAIR_COLORS[rng.randi_range(6, 7)],
		"outfit": rng.randi_range(0, OUTFITS.size() - 1),
		"accessory": rng.randi_range(0, ACCESSORIES.size() - 1) if rng.randf() < 0.55 else 0,
		"facial": rng.randi_range(0, FACIAL.size() - 1) if rng.randf() < 0.4 else 0,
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

	var outfit := int(look.get("outfit", 0))
	var torso := Node3D.new()
	torso.position = Vector3(0, 0.9, 0)
	root.add_child(torso)
	var shirt := Color(0.82, 0.8, 0.74) if outfit == 2 else jacket
	_box(torso, Vector3(width, 0.58, 0.26), Vector3(0, 0.3, 0), shirt)
	_box(torso, Vector3(width * 0.7, 0.06, 0.27), Vector3(0, 0.05, 0), Color(0.12, 0.12, 0.12))
	match outfit:
		1:  # hoodie: hood bunched behind the neck + front pocket
			_box(torso, Vector3(width * 0.62, 0.16, 0.14), Vector3(0, 0.6, 0.12), jacket.darkened(0.12))
			_box(torso, Vector3(width * 0.6, 0.14, 0.02), Vector3(0, 0.2, -0.14), jacket.darkened(0.2))
		2:  # open vest over a light shirt
			for sx in [-1.0, 1.0]:
				_box(torso, Vector3(width * 0.34, 0.56, 0.28), Vector3(sx * width * 0.33, 0.3, 0), jacket)
		3:  # flight suit: collar, chest rig, shoulder pads
			_box(torso, Vector3(width * 0.5, 0.06, 0.28), Vector3(0, 0.58, 0), jacket.darkened(0.3))
			_box(torso, Vector3(width * 0.8, 0.16, 0.04), Vector3(0, 0.38, -0.14), Color(0.15, 0.15, 0.17))
			for sx in [-1.0, 1.0]:
				_box(torso, Vector3(0.14, 0.06, 0.2), Vector3(sx * (width * 0.5 + 0.04), 0.58, 0), jacket.darkened(0.25))
		4:  # trench coat: long tails over the legs + lapels
			_box(torso, Vector3(width * 1.02, 0.5, 0.28), Vector3(0, -0.2, 0.0), jacket.darkened(0.08))
			for sx in [-1.0, 1.0]:
				_box(torso, Vector3(0.05, 0.3, 0.02), Vector3(sx * width * 0.18, 0.42, -0.14), jacket.darkened(0.3))
	out["torso"] = torso
	if outfit == 3:
		pants = jacket.darkened(0.15)   # one-piece suit
		for leg_side in ["leg_l", "leg_r"]:
			for c in (out[leg_side] as Node3D).get_children():
				if c is MeshInstance3D and (c as MeshInstance3D).mesh is CapsuleMesh:
					((c as MeshInstance3D).material_override as StandardMaterial3D).albedo_color = pants

	var sleeve := skin if outfit == 2 else jacket.darkened(0.1)
	for side in [-1, 1]:
		var arm := Node3D.new()
		arm.position = Vector3(side * (width * 0.5 + 0.07), 1.45, 0)
		root.add_child(arm)
		_capsule(arm, 0.065, 0.62, Vector3(0, -0.3, 0), sleeve)
		_sphere(arm, 0.06, Vector3(0, -0.63, 0), skin)
		out["arm_l" if side < 0 else "arm_r"] = arm

	var head := Node3D.new()
	head.position = Vector3(0, 1.58, 0)
	root.add_child(head)
	_box(head, Vector3(0.1, 0.08, 0.1), Vector3(0, -0.02, 0), skin)
	_sphere(head, 0.14, Vector3(0, 0.14, 0), skin)
	for ex in [-0.05, 0.05]:   # eyes (covered by most headsets)
		_box(head, Vector3(0.035, 0.025, 0.02), Vector3(ex, 0.16, -0.132), Color(0.06, 0.06, 0.07))
	_build_hair(head, int(look.get("hair", 0)), look.get("hair_color", skin.darkened(0.6)))
	_build_facial(head, int(look.get("facial", 0)), look.get("hair_color", skin.darkened(0.6)))
	out["head"] = head
	_build_accessory(root, torso, int(look.get("accessory", 0)), width, jacket, look.get("visor", Color(0.2, 0.9, 1.0)))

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


static func _build_hair(head: Node3D, style: int, c: Color) -> void:
	match style:
		0:  # short
			_box(head, Vector3(0.24, 0.07, 0.24), Vector3(0, 0.26, 0.02), c)
		1:  # buzz
			_box(head, Vector3(0.25, 0.03, 0.25), Vector3(0, 0.255, 0.01), c.lerp(Color(0.5, 0.45, 0.4), 0.25))
		2:  # mohawk
			_box(head, Vector3(0.05, 0.14, 0.26), Vector3(0, 0.32, 0.02), c)
		3:  # long
			_box(head, Vector3(0.26, 0.07, 0.26), Vector3(0, 0.26, 0.02), c)
			_box(head, Vector3(0.28, 0.32, 0.08), Vector3(0, 0.08, 0.13), c)
		4:  # bun
			_box(head, Vector3(0.25, 0.06, 0.25), Vector3(0, 0.26, 0.02), c)
			_sphere(head, 0.07, Vector3(0, 0.25, 0.17), c)
		5:  # spikes
			_box(head, Vector3(0.24, 0.05, 0.24), Vector3(0, 0.25, 0.02), c)
			for i in 5:
				var mi := MeshInstance3D.new()
				var cm := CylinderMesh.new()
				cm.top_radius = 0.0
				cm.bottom_radius = 0.04
				cm.height = 0.12
				mi.mesh = cm
				mi.position = Vector3(-0.08 + i * 0.04, 0.32, 0.02 + (i % 2) * 0.05)
				mi.rotation = Vector3(0.2 * ((i % 2) * 2 - 1), 0, (i - 2) * 0.25)
				mi.material_override = _mat(c)
				head.add_child(mi)
		6:  # bald
			pass
		7:  # swept fringe
			_box(head, Vector3(0.24, 0.07, 0.24), Vector3(0, 0.26, 0.02), c)
			var fr := _box(head, Vector3(0.2, 0.05, 0.08), Vector3(0.03, 0.24, -0.12), c)
			fr.rotation.z = -0.3


static func _build_facial(head: Node3D, style: int, c: Color) -> void:
	match style:
		1:  # stubble
			_box(head, Vector3(0.2, 0.08, 0.04), Vector3(0, 0.05, -0.115), c.lerp(Color(0.5, 0.4, 0.35), 0.45))
		2:  # beard
			_box(head, Vector3(0.22, 0.12, 0.06), Vector3(0, 0.04, -0.11), c)
		3:  # moustache
			_box(head, Vector3(0.12, 0.025, 0.03), Vector3(0, 0.09, -0.14), c)


static func _build_accessory(root: Node3D, torso: Node3D, kind: int, width: float, jacket: Color, glow: Color) -> void:
	var dark := Color(0.14, 0.14, 0.16)
	match kind:
		1:  # backpack
			_box(torso, Vector3(width * 0.8, 0.42, 0.16), Vector3(0, 0.3, 0.2), dark.lerp(jacket, 0.25))
			_box(torso, Vector3(width * 0.6, 0.1, 0.08), Vector3(0, 0.08, 0.3), dark)
		2:  # scarf
			_box(torso, Vector3(width * 0.62, 0.08, 0.3), Vector3(0, 0.6, 0), Color(0.75, 0.2, 0.15).lerp(jacket.inverted(), 0.3))
			_box(torso, Vector3(0.07, 0.24, 0.03), Vector3(width * 0.18, 0.46, -0.15), Color(0.75, 0.2, 0.15).lerp(jacket.inverted(), 0.3))
		3:  # shoulder lamp
			_box(torso, Vector3(0.1, 0.08, 0.12), Vector3(-width * 0.42, 0.64, 0), dark)
			_box(torso, Vector3(0.06, 0.05, 0.02), Vector3(-width * 0.42, 0.64, -0.07), glow, true)
		4:  # tool belt
			_box(torso, Vector3(width * 1.04, 0.07, 0.29), Vector3(0, 0.03, 0), Color(0.35, 0.22, 0.12))
			for sx in [-1.0, 1.0]:
				_box(torso, Vector3(0.08, 0.1, 0.06), Vector3(sx * width * 0.36, 0.0, -0.15), Color(0.3, 0.19, 0.1))
		5:  # antenna pack
			_box(torso, Vector3(width * 0.6, 0.3, 0.12), Vector3(0, 0.34, 0.19), dark)
			_box(torso, Vector3(0.015, 0.45, 0.015), Vector3(width * 0.22, 0.7, 0.22), dark)
			_box(torso, Vector3(0.04, 0.04, 0.04), Vector3(width * 0.22, 0.94, 0.22), glow, true)


## Simple walk cycle. t = time, amount 0..1 (0 = standing).
static func animate(parts: Dictionary, t: float, amount: float) -> void:
	var swing := sin(t * 9.0) * 0.6 * amount
	if parts.has("leg_l"):
		(parts["leg_l"] as Node3D).rotation.x = swing
		(parts["leg_r"] as Node3D).rotation.x = -swing
		(parts["arm_l"] as Node3D).rotation.x = -swing * 0.8
		(parts["arm_r"] as Node3D).rotation.x = swing * 0.8
