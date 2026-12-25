class_name PilotModel
extends RefCounted
## Builds a human pilot (or NPC). Faces -Z. About 1.8 m tall. Hub characters
## get the new pilot body (scripts/hub/npc/npc_pilot.gd); the figure made of
## primitives below is what looks with `stock` set still use (the player's
## own hidden stand-ins and creator previews, which carry every saved option)
## and the fallback when the new art is missing. Both return the same joints.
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


## One material per exact colour, shared by every figure (the hub builds a few
## hundred, ~35 parts each, and used to give every part its own copy: ~4,000
## identical materials). Nothing recolours or animates a figure's materials
## after it is built; outfits are separate colours, not edits.
static var _mat_cache := {}


static func _mat(c: Color, emissive: bool = false) -> StandardMaterial3D:
	var key := Vector4(c.r, c.g, c.b, c.a) if not emissive else Vector4(c.r, c.g, c.b, c.a + 10.0)
	var cached: Variant = _mat_cache.get(key)
	if cached != null:
		return cached
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.8
	if emissive:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 2.5
	_mat_cache[key] = m
	return m


## A material derived from the shared colour material `_mat(c)` (a family detail
## pass and/or vertex colours), cached per kind and colour. The shared one is never
## edited: every pilot part of that colour uses it, so changing it in place would
## restyle them all (the same trap as recolouring a shared mesh).
static func _derived_mat(kind: String, c: Color, family: String, vertex_colors: bool) -> StandardMaterial3D:
	var key := "%s:%s" % [kind, c.to_html()]
	var cached: Variant = _mat_cache.get(key)
	if cached != null:
		return cached
	var m := _mat(c).duplicate() as StandardMaterial3D
	if family != "":
		SurfaceMats.detail_family(m, family)
	if vertex_colors:
		m.vertex_color_use_as_albedo = true
		m.vertex_color_is_srgb = true
	_mat_cache[key] = m
	return m


static func _box(parent: Node3D, size: Vector3, pos: Vector3, c: Color, emissive: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = MeshKit.bevel_box(size, minf(0.042, size[size.min_axis_index()] * 0.24))
	mi.position = pos
	mi.material_override = _mat(c, emissive)
	parent.add_child(mi)
	return mi


const ELBOW_REST := 0.31
const HAND_REACH := 0.356
const WALK_RATE := 9.0  # radians per animation second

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


## The comm cuff rides the forearm. Bake the chamfered case, rubber straps,
## inset display and copper catches once into a single vertex-coloured draw.
static func _comm_cuff(elbow: Node3D) -> void:
	if not _mesh_cache.has("comm_cuff"):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var rubber := Color("27282e")
		var trim := Color("868e92")
		var copper := Color("d88343")
		for y in [-0.258, -0.161]:
			_box_piece(st, Vector3(0, y, 0), Vector3(0.156, 0.032, 0.16), rubber)
			_box_piece(st, Vector3(-0.004, y, 0.08), Vector3(0.053, 0.025, 0.011), copper)
		_box_piece(st, Vector3(-0.074, -0.21, 0), Vector3(0.042, 0.158, 0.115), trim)
		_box_piece(st, Vector3(-0.094, -0.21, 0), Vector3(0.016, 0.129, 0.09), Color("131e26"))
		for i in 3:
			_box_piece(st, Vector3(-0.103, -0.18 - 0.021 * i, -0.009 * i), Vector3(0.004, 0.012, 0.068 - 0.018 * i), Color("59e0e4"))
		_box_piece(st, Vector3(-0.102, -0.253, 0.016), Vector3(0.014, 0.021, 0.036), copper)
		st.index()
		_mesh_cache["comm_cuff"] = st.commit()
	var cuff := MeshInstance3D.new()
	cuff.name = "CommCuff"
	cuff.mesh = _mesh_cache["comm_cuff"]
	cuff.material_override = _derived_mat("cuff", Color.WHITE, "gunmetal", true)
	cuff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	elbow.add_child(cuff)


static func _box_piece(st: SurfaceTool, pos: Vector3, size: Vector3, color: Color) -> void:
	var part := MeshKit.chamfer_box(size)
	var arrays: Array = part.get_meta(MeshBake.ARRAYS_META)[0]
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i in arrays[Mesh.ARRAY_INDEX]:
		st.set_color(color)
		st.set_normal(normals[i])
		st.add_vertex(pos + vertices[i])


## Shape the jaw, cheeks and nose in one skin-tinted surface. Extra samples
## down the centreline give the nose a narrow bridge at crowd resolution.
static func _face_mesh() -> ArrayMesh:
	if _mesh_cache.has("face"):
		return _mesh_cache["face"]
	# Height, half-width, depth radius, centre Z, nose projection.
	var profile := [
		[0.000, 0.000, 0.000, -0.056, 0.000],
		[0.017, 0.063, 0.090, -0.029, 0.000],
		[0.057, 0.097, 0.109, -0.021, 0.000],
		[0.090, 0.109, 0.121, -0.012, 0.000],
		[0.102, 0.115, 0.124, -0.009, 0.031],
		[0.129, 0.119, 0.131, -0.002, 0.014],
		[0.157, 0.119, 0.132,  0.002, 0.004],
		[0.191, 0.121, 0.138,  0.002, 0.000],
		[0.234, 0.110, 0.121,  0.009, 0.000],
		[0.269, 0.076, 0.088,  0.012, 0.000],
		[0.286, 0.000, 0.000,  0.012, 0.000],
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(Color.WHITE)
	var prev := PackedVector3Array()
	for row in profile:
		var ring := PackedVector3Array()
		for i in range(-9, 9):
			var a := signi(i) * (0.16 if absi(i) == 1 else (absi(i) - 1) * PI / 8.0)
			var nose: float = row[4] if i == 0 else 0.0
			ring.append(Vector3(row[1] * sin(a), row[0], row[3] - row[2] * cos(a) - nose))
		if not prev.is_empty():
			for i in ring.size():
				var j := (i + 1) % ring.size()
				if prev[i] != prev[j]:
					st.add_vertex(prev[i])
					st.add_vertex(prev[j])
					st.add_vertex(ring[j])
				if ring[i] != ring[j]:
					st.add_vertex(prev[i])
					st.add_vertex(ring[j])
					st.add_vertex(ring[i])
		prev = ring
	st.generate_normals()
	for side in [-1, 1]:
		_box_piece(st, Vector3(side * 0.116, 0.117, 0.0), Vector3(0.036, 0.067, 0.044), Color("f3ded6"))
		_box_piece(st, Vector3(side * 0.133, 0.12, 0.0), Vector3(0.006, 0.032, 0.021), Color("b4887e"))
	_box_piece(st, Vector3(0, 0.062, -0.129), Vector3(0.063, 0.009, 0.009), Color("824242"))
	st.index()
	_mesh_cache["face"] = st.commit()
	return _mesh_cache["face"]


static func _face(head: Node3D, skin: Color, headset: int) -> void:
	var face := MeshInstance3D.new()
	face.name = "Face"
	face.mesh = _face_mesh()
	face.material_override = _derived_mat("face", skin, "", true)
	head.add_child(face)
	if headset < 0:
		for ex in [-0.05, 0.05]:
			_box(head, Vector3(0.031, 0.022, 0.021), Vector3(ex, 0.151, -0.118), Color("19181c"))
		return
	# Snug oval headband joins the lenses at the temples.
	if not _mesh_cache.has("visor_band"):
		var band := CylinderMesh.new()
		band.radial_segments = 20
		band.rings = 0
		band.top_radius = 0.129
		band.bottom_radius = 0.129
		band.height = 0.032
		_mesh_cache["visor_band"] = band
	var strap := MeshInstance3D.new()
	strap.mesh = _mesh_cache["visor_band"]
	strap.scale.z = 1.12
	strap.position.y = 0.155
	strap.material_override = _mat(Color("22242a"))
	head.add_child(strap)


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
		"stock": true,   # the player's new body comes from pilot_pieces.gd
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


## Workwear for the crowd: dyed cotton and canvas, with a brighter trim.
const WORK_JACKETS: Array[Color] = [
	Color("2f4159"), Color("4b5539"), Color("35383d"), Color("9c5228"), Color("a5803a"), Color("5f2a2c"),
	Color("7c7363"), Color("2f4a40"), Color("50637a"), Color("a2937a"), Color("56402f"), Color("73777b"),
	Color("b9b1a0"), Color("28505a"), Color("7b3b2c"), Color("3d3a55"),
]
const WORK_ACCENTS: Array[Color] = [
	Color("b8602a"), Color("b9a03a"), Color("b4b2a8"), Color("8f2f28"), Color("34787c"), Color("565a5f"),
]


## One bolt of cloth is never quite the shade of the next.
static func _worn(c: Color, rng: RandomNumberGenerator) -> Color:
	return Color.from_hsv(fposmod(c.h + rng.randf_range(-0.015, 0.015), 1.0), clampf(c.s * rng.randf_range(0.85, 1.12), 0.0, 1.0),
		clampf(c.v * rng.randf_range(0.86, 1.12), 0.0, 1.0))


## Random NPC look, deterministic for a given seed.
static func random_look(seed_value: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return {
		"body": rng.randi_range(0, 2),
		"height": rng.randf_range(0.95, 1.045),
		"skin": HubState.SKIN_TONES[rng.randi_range(0, HubState.SKIN_TONES.size() - 1)],
		"jacket": _worn(WORK_JACKETS[rng.randi_range(0, WORK_JACKETS.size() - 1)], rng),
		"pants": _worn(PANTS_COLORS[rng.randi_range(0, PANTS_COLORS.size() - 1)], rng),
		"accent": WORK_ACCENTS[rng.randi_range(0, WORK_ACCENTS.size() - 1)],
		"headset": rng.randi_range(-1, 3) if rng.randf() < 0.6 else -1,
		"visor": HubState.VISOR_COLORS[rng.randi_range(0, HubState.VISOR_COLORS.size() - 1)],
		"hair": rng.randi_range(0, HAIR_STYLES.size() - 1),
		"hair_color": HAIR_COLORS[rng.randi_range(0, 5)] if rng.randf() < 0.9 else HAIR_COLORS[rng.randi_range(6, 7)],
		"outfit": rng.randi_range(0, OUTFITS.size() - 1),
		"accessory": rng.randi_range(0, ACCESSORIES.size() - 1) if rng.randf() < 0.55 else 0,
		"facial": rng.randi_range(0, FACIAL.size() - 1) if rng.randf() < 0.4 else 0,
	}


## Builds the figure under root. Returns named parts for simple animation:
## torso, head and left/right shoulder (arm), elbow, hip (leg) and knee pivots.
static func build(root: Node3D, look: Dictionary) -> Dictionary:
	if not look.get("stock", false):
		var joints := NpcPilot.build(root, look)
		if not joints.is_empty():
			return joints
	var width: float = [0.36, 0.44, 0.54][clampi(int(look.get("body", 1)), 0, 2)]
	var skin: Color = look.get("skin", Color(0.8, 0.6, 0.45))
	var jacket: Color = look.get("jacket", Color(0.8, 0.4, 0.1))
	var pants: Color = look.get("pants", Color(0.15, 0.15, 0.18))
	var out := {}
	var outfit := int(look.get("outfit", 0))
	if outfit == 3:
		pants = jacket.darkened(0.15)
	var boots := Color("25252a")

	for side in [-1, 1]:
		var leg := Node3D.new()
		leg.position = Vector3(side * width * 0.28, 0.9, 0)
		root.add_child(leg)
		_capsule(leg, 0.084 + width * 0.045, 0.55, Vector3(0, -0.19, 0), pants)
		var knee := Node3D.new()
		knee.position = Vector3(0, -0.41, 0)
		leg.add_child(knee)
		_capsule(knee, 0.077, 0.47, Vector3(0, -0.17, 0), pants.darkened(0.12))
		_box(knee, Vector3(0.147, 0.14, 0.08), Vector3(0, 0.0, -0.069), boots)
		_capsule(knee, 0.088, 0.27, Vector3(0, -0.33, 0), boots)
		_box(knee, Vector3(0.174, 0.126, 0.285), Vector3(0, -0.416, -0.048), boots)
		_box(knee, Vector3(0.18, 0.037, 0.29), Vector3(0, -0.471, -0.048), Color("141417"))
		out["knee_l" if side < 0 else "knee_r"] = knee
		out["leg_l" if side < 0 else "leg_r"] = leg

	var torso := Node3D.new()
	torso.position = Vector3(0, 0.9, 0)
	root.add_child(torso)
	var shirt := Color(0.82, 0.8, 0.74) if outfit == 2 else jacket
	# Shaped jacket, padded collar and waist webbing.
	var chest := _capsule(torso, 0.15, 0.58, Vector3(0, 0.335, 0), shirt)
	chest.scale = Vector3(width / 0.29, 1.03, 1.0)
	var waist := _capsule(torso, 0.136, 0.34, Vector3(0, 0.095, 0), shirt.darkened(0.1))
	waist.scale.x = width / 0.31
	_box(torso, Vector3(width * 0.86, 0.069, 0.284), Vector3(0, 0.044, 0), boots)
	_capsule(torso, 0.079, 0.23, Vector3(0, 0.625, 0), skin)
	_box(torso, Vector3(width * 0.65, 0.10, 0.24), Vector3(0, 0.574, 0), shirt.darkened(0.31))
	if outfit == 0 or outfit == 3:
		for side in [-1, 1]:
			var strap := _box(torso, Vector3(0.048, 0.48, 0.25), Vector3(side * width * 0.254, 0.321, 0), boots)
			strap.rotation.z = -side * 0.105
			_box(torso, Vector3(0.08, 0.125, 0.13), Vector3(side * width * 0.41, 0.058, 0.051), boots)
		_box(torso, Vector3(0.19, 0.18, 0.055), Vector3(0, 0.382, 0.148), boots)
		_box(torso, Vector3(0.107, 0.016, 0.015), Vector3(0, 0.407, 0.18), look.get("visor", Color.CYAN), true)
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
	var sleeve := skin if outfit == 2 else jacket.darkened(0.1)
	for side in [-1, 1]:
		var arm := Node3D.new()
		arm.position = Vector3(side * (width * 0.5 + 0.033), 1.405, 0)
		root.add_child(arm)
		var upper := _capsule(arm, 0.093, 0.42, Vector3(0, -0.115, 0), sleeve)
		var elbow := Node3D.new()
		elbow.position.y = -0.274
		elbow.rotation.x = ELBOW_REST
		arm.add_child(elbow)
		var lower := _capsule(elbow, 0.074, 0.35, Vector3(0, -0.138, 0), sleeve.darkened(0.1))
		if outfit != 2:  # the vest leaves the arms bare
			upper.material_override = _derived_mat("cloth", sleeve, "cloth", false)
			lower.material_override = _derived_mat("cloth", sleeve.darkened(0.1), "cloth", false)
		if side < 0:
			_comm_cuff(elbow)
		else:
			_box(elbow, Vector3(0.137, 0.069, 0.146), Vector3(0, -0.264, 0), boots)
		_capsule(elbow, 0.055, 0.17, Vector3(0, -HAND_REACH, 0), skin)
		out["elbow_l" if side < 0 else "elbow_r"] = elbow
		out["arm_l" if side < 0 else "arm_r"] = arm

	var head := Node3D.new()
	head.position = Vector3(0, 1.58, 0)
	root.add_child(head)
	_box(head, Vector3(0.1, 0.08, 0.1), Vector3(0, -0.02, 0), skin)
	var hs := int(look.get("headset", -1))
	_face(head, skin, hs)
	_build_hair(head, int(look.get("hair", 0)), look.get("hair_color", skin.darkened(0.6)))
	_build_facial(head, int(look.get("facial", 0)), look.get("hair_color", skin.darkened(0.6)))
	out["head"] = head
	_build_accessory(root, torso, int(look.get("accessory", 0)), width, jacket, look.get("visor", Color(0.2, 0.9, 1.0)))

	var visor: Color = look.get("visor", Color(0.2, 0.9, 1.0))
	if hs >= 0:
		var dark := Color(0.12, 0.12, 0.14)
		match hs:
			0:  # wraparound visor
				_box(head, Vector3(0.257, 0.066, 0.048), Vector3(0, 0.155, -0.127), visor, true)
			1:  # goggles
				for sx in [-0.06, 0.06]:
					var lens := _box(head, Vector3(0.094, 0.066, 0.048), Vector3(sx, 0.155, -0.13), visor, true)
					lens.rotation.y = -sx * 6.0
			2:  # halo ring
				_box(head, Vector3(0.25, 0.05, 0.048), Vector3(0, 0.155, -0.127), visor, true)
				var ring := MeshInstance3D.new()
				var tm := TorusMesh.new()
				tm.inner_radius = 0.17
				tm.outer_radius = 0.2
				ring.mesh = tm
				ring.position = Vector3(0, 0.38, 0)
				ring.material_override = _mat(visor, true)
				head.add_child(ring)
			_:  # crown rig with antennae
				_box(head, Vector3(0.267, 0.078, 0.05), Vector3(0, 0.155, -0.127), visor, true)
				_box(head, Vector3(0.3, 0.06, 0.3), Vector3(0, 0.3, 0), dark)
				for sx in [-0.12, 0.12]:
					_box(head, Vector3(0.02, 0.2, 0.02), Vector3(sx, 0.42, 0.05), dark)
					_box(head, Vector3(0.04, 0.04, 0.04), Vector3(sx, 0.53, 0.05), visor, true)
	return out


static func _build_hair(head: Node3D, style: int, c: Color) -> void:
	match style:
		0:  # short
			_sphere(head, 0.135, Vector3(0, 0.213, 0.017), c).scale = Vector3(0.95, 0.73, 1.08)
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
			_sphere(head, 0.135, Vector3(0, 0.213, 0.017), c).scale = Vector3(0.95, 0.73, 1.08)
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
			for side in [-1, 1]:
				_box(torso, Vector3(0.048, 0.46, 0.31), Vector3(side * width * 0.28, 0.35, 0.03), dark)
				_box(torso, Vector3(0.086, 0.21, 0.114), Vector3(side * width * 0.38, 0.239, 0.236), jacket.darkened(0.4))
			_box(torso, Vector3(width * 0.74, 0.15, 0.046), Vector3(0, 0.397, 0.285), jacket.darkened(0.35))
			_box(torso, Vector3(width * 0.44, 0.019, 0.014), Vector3(0, 0.385, 0.31), glow, true)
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


## Walk cycle. t = time, amount 0..1 (0 = standing). The body dips as the
## legs spread (so the planted boot stays on the floor) and rises over the
## stance leg, shifts its weight over the planted foot, leans into the walk;
## the head steadies against the torso twist, arms swing slightly out;
## standing pilots breathe. Parts are siblings, so each rides the offsets.
static func animate(parts: Dictionary, t: float, amount: float) -> void:
	var swing := sin(t * WALK_RATE) * 0.48 * amount
	var idle := 1.0 - clampf(amount * 2.0, 0.0, 1.0)
	var phase := 0.0
	var torso := parts.get("torso") as Node3D
	if torso:
		phase = float(torso.get_instance_id() % 97)
	var breath := sin(Time.get_ticks_msec() * 0.0017 + phase) * 0.007 * idle if idle > 0.0 else 0.0
	var dip := 0.9 * (1.0 - cos(swing))
	var sway := cos(t * WALK_RATE) * 0.02 * amount
	var lean := 0.06 * amount
	_ride(parts.get("leg_l"), Vector3(0.0, -dip, 0.0))
	_ride(parts.get("leg_r"), Vector3(0.0, -dip, 0.0))
	_ride(torso, Vector3(sway, -dip, 0.0))
	_ride(parts.get("head"), Vector3(sway, breath * 1.2 - dip, -0.68 * lean))
	_ride(parts.get("arm_l"), Vector3(sway, breath - dip, -0.5 * lean))
	_ride(parts.get("arm_r"), Vector3(sway, breath - dip, -0.5 * lean))
	if torso:
		torso.rotation.x = -lean
	if parts.has("knee_l"):
		# The trailing shin folds on the forward swing and extends for contact.
		var bend := cos(t * WALK_RATE - 0.42)
		(parts["knee_l"] as Node3D).rotation.x = -maxf(0, bend) * 0.84 * amount
		(parts["knee_r"] as Node3D).rotation.x = -maxf(0, -bend) * 0.84 * amount
		if torso:
			torso.rotation.y = swing * 0.28
		if parts.get("head") is Node3D:
			(parts["head"] as Node3D).rotation.y = -swing * 0.12   # eyes stay on the path
	if parts.has("leg_l"):
		(parts["leg_l"] as Node3D).rotation.x = swing
		(parts["leg_r"] as Node3D).rotation.x = -swing
		(parts["arm_l"] as Node3D).rotation.x = -swing * 0.8
		(parts["arm_r"] as Node3D).rotation.x = swing * 0.8
		(parts["arm_l"] as Node3D).rotation.z = -absf(swing) * 0.1
		(parts["arm_r"] as Node3D).rotation.z = absf(swing) * 0.1

	if parts.has("elbow_l"):
		# The arm coming forward folds while its opposite opens. Keep a
		# slight bend even at full extension and relax back into the idle.
		var flex := ELBOW_REST + 0.08 * amount + breath * 3.0
		(parts["elbow_l"] as Node3D).rotation.x = flex - swing * 0.52
		(parts["elbow_r"] as Node3D).rotation.x = flex + swing * 0.52


## Seats a figure on a stool or chair whose cushion is `seat_h` above the
## figure's own origin: hips on the cushion, knees over the edge. k goes from
## 0 (standing) to 1 (seated). Arms and head stay the caller's.
static func sit(parts: Dictionary, seat_h: float, k: float = 1.0) -> void:
	var torso := parts.get("torso") as Node3D
	if torso == null or not parts.has("knee_l"):
		return
	var fig := torso.get_parent() as Node3D
	fig.position.y = (seat_h + 0.086 - 0.886 * fig.scale.y) * k
	for side in ["l", "r"]:
		(parts["leg_" + side] as Node3D).rotation.x = (1.25 if side == "l" else 1.2) * k
		(parts["knee_" + side] as Node3D).rotation.x = (-1.35 if side == "l" else -1.25) * k


## Places a part at its build position plus `offset` (rest kept in meta).
static func _ride(n: Variant, offset: Vector3) -> void:
	if not (n is Node3D) or not is_instance_valid(n):
		return
	var nd := n as Node3D
	if not nd.has_meta("anim_rest"):
		nd.set_meta("anim_rest", nd.position)
	nd.position = (nd.get_meta("anim_rest") as Vector3) + offset
