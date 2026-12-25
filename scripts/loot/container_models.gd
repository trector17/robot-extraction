class_name ContainerModels
extends RefCounted
## Detailed procedural models for loot containers (data/loot.json
## "containers"). Each kind gets its own silhouette and real hardware:
## hinges, latches, handles, stencilled labels, dents, scuffs and visible
## contents. LootContainer calls build() and keeps the returned handles.
##
##   build(visual, kind, size, color, seed) -> {blinkers: Array[MeshInstance3D],
##        lid: Node3D or null, lid_open: Vector3 (rotation when searched)}
##
## Unknown kinds get the generic reinforced case, so new data never breaks.


const STEEL := Color(0.62, 0.63, 0.66)
const DARK := Color(0.1, 0.1, 0.11)
const BRASS := Color(0.78, 0.62, 0.3)
const HAZARD := Color(0.95, 0.7, 0.1)
const PAPER := Color(0.85, 0.82, 0.72)
## Baked models swap to their light version past this distance.
const PROP_NEAR_M := 16.0
const PROP_FAR_M := 95.0


static func build(v: Node3D, kind: String, size: Vector3, color: Color, seed: int) -> Dictionary:
	var out := {"blinkers": [], "lid": null, "lid_open": Vector3(-1.9, 0, 0)}
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	# body material family: wood crates, canvas bags, cardboard, rusty scrap
	RobotBuilder.fam_hint = {"bag": "cloth", "duffel": "cloth", "box": "card", "crate": "wood",
		"scrap_heap": "rust", "slag_cart": "rust", "parts_bin": "rust"}.get(kind, "")
	match kind:
		"bag": _bag(v, size, color, rng, false)
		"duffel": _bag(v, size, color, rng, true)
		"box": _cardboard(v, size, color, rng, out)
		"crate": _wood_crate(v, size, color, rng, out)
		"toolbox": _toolbox(v, size, color, rng, out)
		"locker": _locker(v, size, color, rng, out, false)
		"weapon_locker": _locker(v, size, color, rng, out, true)
		"server_rack": _server_rack(v, size, color, rng, out)
		"safe": _safe(v, size, color, rng, out, false)
		"foundry_strongbox", "payroll_strongbox", "hull_strongbox": _safe(v, size, color, rng, out, true)
		"scrap_heap": _scrap_heap(v, size, color, rng)
		"parts_bin": _parts_bin(v, size, color, rng)
		"cash_register": _cash_register(v, size, color, rng, out)
		"courier_case": _courier_case(v, size, color, rng, out)
		"red_cache": _military_cache(v, size, color, rng, out)
		"slag_cart": _slag_cart(v, size, color, rng, out)
		"strongroom_chest": _strongroom_chest(v, size, color, rng, out)
		"buried_cache": _buried_cache(v, size, color, rng, out)
		_: _generic(v, size, color, rng, out)
	RobotBuilder.fam_hint = ""
	return out


# ------------------------------------------------------------------ helpers
static func _stencil(v: Node3D, text: String, pos: Vector3, rot_y: float, px: float, col: Color = PAPER) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = 64
	l.pixel_size = px
	l.modulate = Color(col.r, col.g, col.b, 0.85)
	l.outline_size = 0
	l.shaded = true
	l.double_sided = false
	l.position = pos
	l.rotation.y = rot_y
	l.alpha_cut = Label3D.ALPHA_CUT_DISCARD
	v.add_child(l)
	return l


## Dents and scuffs: a few slightly sunken, darker patches on a face.
static func _wear(v: Node3D, size: Vector3, color: Color, rng: RandomNumberGenerator, count: int, face_z: float) -> void:
	for i in count:
		var w := rng.randf_range(0.08, 0.2)
		var p := Vector3(rng.randf_range(-0.4, 0.4) * size.x, rng.randf_range(0.2, 0.8) * size.y, face_z)
		RobotBuilder.add_plate(v, Vector3(w, w * rng.randf_range(0.5, 1.0), 0.012), p, color.darkened(rng.randf_range(0.15, 0.35)), "none",
			Vector3(0, 0, rng.randf_range(-1, 1)), 0.004)


static func _hinge(v: Node3D, pos: Vector3, length: float, axis_x: bool = true) -> void:
	RobotBuilder.add_rod(v, 0.025, length, pos, Vector3(0, 0, PI / 2) if axis_x else Vector3.ZERO, DARK)


static func _latch(v: Node3D, pos: Vector3, col: Color = STEEL) -> void:
	RobotBuilder.add_plate(v, Vector3(0.07, 0.1, 0.025), pos, col, "none", Vector3.ZERO, 0.008)
	RobotBuilder.add_plate(v, Vector3(0.04, 0.05, 0.03), pos + Vector3(0, -0.06, 0.005), DARK, "none", Vector3.ZERO, 0.006)


static func _handle(v: Node3D, center: Vector3, width: float, along_x: bool = true) -> void:
	var a := center + (Vector3(width * 0.5, 0, 0) if along_x else Vector3(0, 0, width * 0.5))
	var b := center - (Vector3(width * 0.5, 0, 0) if along_x else Vector3(0, 0, width * 0.5))
	RobotBuilder.add_strut(v, a, a + Vector3(0, 0.06, 0), 0.025, DARK)
	RobotBuilder.add_strut(v, b, b + Vector3(0, 0.06, 0), 0.025, DARK)
	RobotBuilder.add_strut(v, a + Vector3(0, 0.06, 0), b + Vector3(0, 0.06, 0), 0.03, DARK)


static func _rivets(v: Node3D, from: Vector3, to: Vector3, n: int) -> void:
	for i in n:
		RobotBuilder.add_sphere(v, 0.014, from.lerp(to, float(i) / maxf(1.0, n - 1.0)), STEEL)


# ------------------------------------------------------------------ kinds
static func _bag(v: Node3D, s: Vector3, c: Color, rng: RandomNumberGenerator, tall: bool) -> void:
	var dark := c.darkened(0.4)
	if tall:
		_backpack(v, s, c, dark)
		return
	# Holdall lying on its side: a soft capsule body with end caps, a zip
	# with a pull tab, carry straps over the top and a side patch pocket.
	var body := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.5
	cap.height = 1.0 + s.x / maxf(s.y, 0.01) * 0.0
	body.mesh = cap
	body.material_override = RobotBuilder.make_mat(c)
	body.set_meta("base_color", c)
	body.set_meta("paint_role", "none")
	body.rotation = Vector3(0, rng.randf_range(-0.15, 0.15), PI / 2)
	body.scale = Vector3(s.y, s.x, s.z)
	body.position = Vector3(0, s.y * 0.48, 0)
	v.add_child(body)
	for sx in [-1.0, 1.0]:
		RobotBuilder.add_rod(v, s.y * 0.42, 0.03, Vector3(sx * s.x * 0.47, s.y * 0.48, 0), Vector3(0, 0, PI / 2), dark).scale = Vector3(1, 1, s.z / s.y)
	RobotBuilder.add_plate(v, Vector3(s.x * 0.8, 0.02, 0.03), Vector3(0, s.y * 0.96, 0), DARK, "none", Vector3.ZERO, 0.005)
	RobotBuilder.add_plate(v, Vector3(0.05, 0.02, 0.07), Vector3(s.x * 0.28, s.y * 0.97, 0.05), STEEL, "none", Vector3.ZERO, 0.005)
	for sx in [-0.25, 0.25]:
		RobotBuilder.add_strut(v, Vector3(sx * s.x, s.y * 0.9, -s.z * 0.3), Vector3(sx * s.x, s.y * 1.15, 0), 0.04, dark)
		RobotBuilder.add_strut(v, Vector3(sx * s.x, s.y * 1.15, 0), Vector3(sx * s.x, s.y * 0.9, s.z * 0.3), 0.04, dark)
	RobotBuilder.add_strut(v, Vector3(-s.x * 0.25, s.y * 1.15, 0), Vector3(s.x * 0.25, s.y * 1.15, 0), 0.05, dark)
	RobotBuilder.add_plate(v, Vector3(s.x * 0.35, s.y * 0.45, 0.04), Vector3(0, s.y * 0.45, s.z * 0.47), c.lightened(0.12), "none", Vector3(-0.1, 0, 0), 0.015)
	_stencil(v, "SUPPLY", Vector3(0, s.y * 0.45, s.z * 0.5 + 0.02), 0.0, 0.0011, Color(0.9, 0.85, 0.7))


## Upright field backpack: rounded pack, top flap with buckles, two side
## pockets, rolled bedroll on top, shoulder straps on the back.
static func _backpack(v: Node3D, s: Vector3, c: Color, dark: Color) -> void:
	var h := s.y
	RobotBuilder.add_plate(v, Vector3(s.x * 0.9, h * 0.8, s.z), Vector3(0, h * 0.4, 0), c, "none", Vector3.ZERO, 0.08)
	RobotBuilder.add_plate(v, Vector3(s.x * 0.92, h * 0.12, s.z * 1.05), Vector3(0, h * 0.8, 0.01), c.darkened(0.1), "none", Vector3.ZERO, 0.04)
	RobotBuilder.add_plate(v, Vector3(s.x * 0.8, h * 0.3, 0.05), Vector3(0, h * 0.68, s.z * 0.5 + 0.01), c.darkened(0.1), "none", Vector3(-0.08, 0, 0), 0.02)
	for sx in [-0.22, 0.22]:
		RobotBuilder.add_plate(v, Vector3(0.04, h * 0.28, 0.015), Vector3(sx * s.x, h * 0.6, s.z * 0.5 + 0.04), dark, "none", Vector3.ZERO, 0.003)
		RobotBuilder.add_plate(v, Vector3(0.06, 0.05, 0.02), Vector3(sx * s.x, h * 0.5, s.z * 0.5 + 0.045), STEEL, "none", Vector3.ZERO, 0.004)
	for sx in [-1.0, 1.0]:
		RobotBuilder.add_plate(v, Vector3(0.1, h * 0.35, s.z * 0.7), Vector3(sx * s.x * 0.5, h * 0.25, 0), c.lightened(0.08), "none", Vector3.ZERO, 0.03)
		RobotBuilder.add_strut(v, Vector3(sx * s.x * 0.25, h * 0.75, -s.z * 0.5), Vector3(sx * s.x * 0.28, h * 0.1, -s.z * 0.55), 0.05, dark)
	var roll := RobotBuilder.add_rod(v, 0.09, s.x * 1.1, Vector3(0, h * 0.92, 0), Vector3(0, 0, PI / 2), Color(0.35, 0.3, 0.22))
	roll.set_meta("paint_role", "none")
	for sx in [-0.3, 0.3]:
		RobotBuilder.add_torus(v, 0.085, 0.1, Vector3(sx * s.x, h * 0.92, 0), Vector3(0, 0, PI / 2), dark)


## A baked model from tools/blender/, near and far version. Loot models that
## carry their own texture set stay out of the shared surface pass and MeshBake.
static func _prop(parent: Node3D, stem: String, pose: Transform3D, skin: String = "") -> void:
	for level in 2:
		var mi := MeshInstance3D.new()
		mi.name = "%s_L%d" % [stem, level]
		mi.mesh = WorldProps.mesh(stem, level)
		mi.material_override = WorldProps.material(stem, skin)
		mi.transform = pose
		mi.visibility_range_begin = PROP_NEAR_M * level
		if level == 0:
			mi.visibility_range_end = PROP_NEAR_M
		else:
			mi.visibility_range_end = PROP_FAR_M
			mi.visibility_range_end_margin = 8.0
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.set_meta("no_auto_surface", true)
		mi.set_meta(MeshBake.META_OPT_OUT, true)
		mi.set_meta("world_prop", stem)
		parent.add_child(mi)


static func _cardboard(v: Node3D, s: Vector3, c: Color, rng: RandomNumberGenerator, out: Dictionary) -> void:
	var h := s.y
	if WorldProps.has("carton") and WorldProps.has("carton_flap"):
		# tools/blender/build_carton.py: 0.70 x 0.55 x 0.70 m, hinge at +X.
		var fit := Basis.from_scale(Vector3(s.x / 0.7, h / 0.55, s.z / 0.7))
		var yaw := Basis(Vector3.UP, rng.randf_range(-0.05, 0.05))
		var skin := "pale" if rng.randf() < 0.35 else ""
		_prop(v, "carton", Transform3D(yaw * fit, Vector3.ZERO), skin)
		var hinge := Node3D.new()
		hinge.name = "flap"
		hinge.position = yaw * Vector3(s.x * 0.5, h * 0.965, 0)
		hinge.rotation = Vector3(0, yaw.get_euler().y, -0.16)   # sprung up a finger's width
		v.add_child(hinge)
		_prop(hinge, "carton_flap", Transform3D(fit, Vector3.ZERO), skin)
		out["lid"] = hinge
		out["lid_open"] = Vector3(0, yaw.get_euler().y, -3.5)   # folded back over the side
		return
	RobotBuilder.add_plate(v, Vector3(s.x, h * 0.96, s.z), Vector3(0, h * 0.48, 0), c, "none", Vector3(0, rng.randf_range(-0.05, 0.05), 0), 0.01)
	# Two top flaps, one hinged open a little (crushed cardboard look).
	for side in [-1.0, 1.0]:
		var flap := RobotBuilder._joint(v, "flap", Vector3(side * s.x * 0.5, h * 0.96, 0))
		RobotBuilder.add_plate(flap, Vector3(s.x * 0.5, 0.012, s.z), Vector3(-side * s.x * 0.25, 0.006, 0), c.lightened(0.04), "none", Vector3.ZERO, 0.003)
		if side > 0:
			flap.rotation.z = 0.12
			out["lid"] = flap
			out["lid_open"] = Vector3(0, 0, 2.2)
	RobotBuilder.add_plate(v, Vector3(0.1, 0.015, s.z + 0.02), Vector3(0, h * 0.97, 0), Color(0.82, 0.74, 0.5), "none", Vector3.ZERO, 0.003)
	RobotBuilder.add_plate(v, Vector3(0.1, h * 0.4, 0.015), Vector3(0, h * 0.78, s.z * 0.5 + 0.004), Color(0.82, 0.74, 0.5), "none", Vector3.ZERO, 0.003)
	# Shipping label, "this way up" arrows and a crushed corner.
	RobotBuilder.add_plate(v, Vector3(s.x * 0.3, h * 0.22, 0.008), Vector3(-s.x * 0.22, h * 0.45, s.z * 0.5 + 0.004), PAPER, "none", Vector3.ZERO, 0.002)
	_stencil(v, "↑↑\nFRAGILE", Vector3(s.x * 0.24, h * 0.42, s.z * 0.5 + 0.006), 0.0, 0.0011, Color(0.3, 0.15, 0.1))
	RobotBuilder.add_plate(v, Vector3(0.14, 0.12, 0.14), Vector3(s.x * 0.45, h * 0.08, s.z * 0.45), c.darkened(0.25), "none", Vector3(0.3, 0.6, 0.2), 0.01)


static func _wood_crate(v: Node3D, s: Vector3, c: Color, rng: RandomNumberGenerator, out: Dictionary) -> void:
	var h := s.y
	var dark := c.darkened(0.35)
	# Planked sides: individual boards with slight colour/offset variation.
	var boards := 4
	for i in boards:
		var bh := h / boards
		var bc := c.lerp(c.darkened(0.2), rng.randf())
		RobotBuilder.add_plate(v, Vector3(s.x * 0.98, bh * 0.92, s.z * 0.98), Vector3(rng.randf_range(-0.01, 0.01), bh * (i + 0.5), 0), bc, "none", Vector3.ZERO, 0.01)
	# Frame: corner posts, top and bottom rails, diagonal brace on the front.
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			RobotBuilder.add_plate(v, Vector3(0.09, h + 0.02, 0.09), Vector3(sx * s.x * 0.47, h * 0.5, sz * s.z * 0.47), dark, "none")
	for y in [0.04, h - 0.04]:
		RobotBuilder.add_plate(v, Vector3(s.x + 0.03, 0.08, s.z + 0.03), Vector3(0, y, 0), dark, "none")
	for fz in [-1.0, 1.0]:
		RobotBuilder.add_strut(v, Vector3(-s.x * 0.42, h * 0.12, fz * (s.z * 0.5 + 0.02)), Vector3(s.x * 0.42, h * 0.88, fz * (s.z * 0.5 + 0.02)), 0.07, dark)
	# Lid on hinges with nails, stencil and a pry bar left on top.
	var lid := RobotBuilder._joint(v, "lid", Vector3(0, h, -s.z * 0.5))
	RobotBuilder.add_plate(lid, Vector3(s.x + 0.04, 0.05, s.z + 0.04), Vector3(0, 0.025, s.z * 0.5), c.lightened(0.05), "none")
	for sx in [-0.3, 0.3]:
		_hinge(v, Vector3(sx * s.x, h + 0.02, -s.z * 0.5 - 0.02), 0.14)
	out["lid"] = lid
	out["lid_open"] = Vector3(-1.9, 0, 0)
	_rivets(v, Vector3(-s.x * 0.4, h * 0.25, s.z * 0.5 + 0.03), Vector3(s.x * 0.4, h * 0.25, s.z * 0.5 + 0.03), 5)
	_stencil(v, "SCRAPLINE\nSALVAGE CO.", Vector3(0, h * 0.62, s.z * 0.5 + 0.035), 0.0, 0.0016, Color(0.12, 0.1, 0.08))
	RobotBuilder.add_strut(lid, Vector3(-s.x * 0.3, 0.07, s.z * 0.3), Vector3(s.x * 0.25, 0.07, s.z * 0.7), 0.03, Color(0.5, 0.15, 0.1))


static func _toolbox(v: Node3D, s: Vector3, c: Color, rng: RandomNumberGenerator, out: Dictionary) -> void:
	var h := s.y
	RobotBuilder.add_plate(v, Vector3(s.x, h * 0.62, s.z), Vector3(0, h * 0.31, 0), c, "none")
	var lid := RobotBuilder._joint(v, "lid", Vector3(0, h * 0.62, -s.z * 0.5))
	RobotBuilder.add_plate(lid, Vector3(s.x * 1.01, h * 0.36, s.z * 1.01), Vector3(0, h * 0.18, s.z * 0.5), c.lightened(0.06), "none")
	RobotBuilder.add_plate(lid, Vector3(s.x * 0.9, 0.025, s.z * 0.7), Vector3(0, h * 0.37, s.z * 0.5), c.darkened(0.3), "none")   # ribbed top
	out["lid"] = lid
	out["lid_open"] = Vector3(-1.6, 0, 0)
	_handle(lid, Vector3(0, h * 0.38, s.z * 0.5), s.x * 0.45)
	for sx in [-0.38, 0.38]:
		_latch(v, Vector3(sx * s.x, h * 0.62, s.z * 0.5 + 0.015))
	_hinge(v, Vector3(0, h * 0.62, -s.z * 0.5 - 0.02), s.x * 0.8)
	# Tray of tools peeking out: a wrench head and screwdriver handles.
	RobotBuilder.add_plate(v, Vector3(s.x * 0.85, 0.03, s.z * 0.8), Vector3(0, h * 0.6, 0), DARK, "none")
	RobotBuilder.add_rod(v, 0.025, s.x * 0.5, Vector3(-0.05, h * 0.64, 0.02), Vector3(0, 0, PI / 2), STEEL)
	RobotBuilder.add_rod(v, 0.035, 0.12, Vector3(s.x * 0.3, h * 0.66, -0.05), Vector3.ZERO, Color(0.9, 0.7, 0.1))
	_wear(v, s, c, rng, 3, s.z * 0.5 + 0.008)
	_stencil(v, "TOOLS", Vector3(0, h * 0.3, s.z * 0.5 + 0.012), 0.0, 0.0013, Color(0.95, 0.92, 0.85))


static func _locker(v: Node3D, s: Vector3, c: Color, rng: RandomNumberGenerator, out: Dictionary, weapons: bool) -> void:
	var h := s.y
	var fz := s.z * 0.5
	RobotBuilder.add_plate(v, Vector3(s.x, h, s.z), Vector3(0, h * 0.5, 0), c.darkened(0.15), "none", Vector3.ZERO, 0.02)
	RobotBuilder.add_plate(v, Vector3(s.x + 0.04, 0.06, s.z + 0.04), Vector3(0, h - 0.03, 0), c.darkened(0.35), "none")
	RobotBuilder.add_plate(v, Vector3(s.x + 0.02, 0.1, s.z + 0.02), Vector3(0, 0.05, 0), DARK, "none")
	var doors := 2 if weapons else 1
	var dw := s.x / doors
	for d in doors:
		var hx := -s.x * 0.5 + d * dw + (0.0 if d == 0 else dw)
		var door := RobotBuilder._joint(v, "door", Vector3(hx, 0, fz))
		var cx := dw * 0.5 * (1.0 if d == 0 else -1.0)
		RobotBuilder.add_plate(door, Vector3(dw * 0.96, h * 0.9, 0.025), Vector3(cx, h * 0.5, 0.012), c, "none", Vector3.ZERO, 0.006)
		for i in 5:   # louvre vents
			RobotBuilder.add_plate(door, Vector3(dw * 0.6, 0.025, 0.02), Vector3(cx, h * (0.8 + i * 0.03), 0.03), c.darkened(0.45), "none", Vector3(0.5, 0, 0), 0.004)
			RobotBuilder.add_plate(door, Vector3(dw * 0.6, 0.025, 0.02), Vector3(cx, h * (0.12 + i * 0.03), 0.03), c.darkened(0.45), "none", Vector3(0.5, 0, 0), 0.004)
		# Handle + padlock hasp on the opening edge.
		var ex := cx * 1.75
		RobotBuilder.add_plate(door, Vector3(0.03, 0.16, 0.04), Vector3(ex, h * 0.5, 0.04), STEEL, "none")
		RobotBuilder.add_torus(door, 0.025, 0.04, Vector3(ex, h * 0.43, 0.06), Vector3(PI / 2, 0, 0), BRASS)
		RobotBuilder.add_plate(door, Vector3(0.12, 0.08, 0.004), Vector3(cx, h * 0.7, 0.03), PAPER, "none", Vector3.ZERO, 0.001)   # name card
		if d == 0:
			out["lid"] = door
			out["lid_open"] = Vector3(0, -1.6, 0)
		for k in 3:
			_hinge(v, Vector3(hx, h * (0.15 + k * 0.35), fz + 0.01), 0.1, false)
	_wear(v, s, c, rng, 4, fz + 0.04)
	if weapons:
		# Hazard stripe band and a stencil.
		for i in 7:
			RobotBuilder.add_plate(v, Vector3(0.08, 0.06, 0.01), Vector3(-s.x * 0.42 + i * s.x * 0.14, h * 0.96, fz + 0.03),
				HAZARD if i % 2 == 0 else DARK, "none", Vector3(0, 0, 0.6), 0.003)
		_stencil(v, "ARMORY", Vector3(0, h * 0.62, fz + 0.045), 0.0, 0.0018, Color(0.95, 0.9, 0.6))
	else:
		_stencil(v, "%02d" % rng.randi_range(1, 48), Vector3(0, h * 0.7, fz + 0.045), 0.0, 0.0018, Color(0.95, 0.92, 0.85))


static func _server_rack(v: Node3D, s: Vector3, c: Color, rng: RandomNumberGenerator, out: Dictionary) -> void:
	var h := s.y
	var fz := s.z * 0.5
	RobotBuilder.add_plate(v, Vector3(s.x, h, s.z), Vector3(0, h * 0.5, 0), c, "none", Vector3.ZERO, 0.02)
	for sx in [-1.0, 1.0]:   # side rails with mounting holes
		RobotBuilder.add_plate(v, Vector3(0.05, h * 0.96, 0.04), Vector3(sx * s.x * 0.44, h * 0.5, fz + 0.01), STEEL.darkened(0.3), "none")
	var units := 9
	for i in units:
		var y := h * (0.07 + i * 0.1)
		var uc := Color(0.16, 0.16, 0.18) if i % 3 != 1 else Color(0.22, 0.22, 0.25)
		RobotBuilder.add_plate(v, Vector3(s.x * 0.82, h * 0.085, 0.03), Vector3(0, y, fz + 0.015), uc, "none", Vector3.ZERO, 0.006)
		for k in 4:   # drive bays
			RobotBuilder.add_plate(v, Vector3(s.x * 0.12, h * 0.05, 0.01), Vector3(-s.x * 0.28 + k * s.x * 0.14, y, fz + 0.033), DARK, "none", Vector3.ZERO, 0.002)
		var led_c: Color = [Color(0.2, 1.0, 0.4), Color(0.2, 0.7, 1.0), Color(1.0, 0.6, 0.1)][rng.randi_range(0, 2)]
		for k in 2:
			var led := RobotBuilder.add_glow(v, Vector3(0.025, 0.025, 0.012), Vector3(s.x * (0.3 + k * 0.05), y, fz + 0.036), led_c, 3.0)
			out["blinkers"].append(led)
	# Glass door frame (open when searched) and cable bundle on the side.
	var door := RobotBuilder._joint(v, "door", Vector3(-s.x * 0.5, 0, fz + 0.05))
	var gm := RobotBuilder.add_plate(door, Vector3(s.x * 0.98, h * 0.98, 0.012), Vector3(s.x * 0.49, h * 0.5, 0), Color(0.5, 0.7, 0.8), "none", Vector3.ZERO, 0.0)
	var m := gm.material_override as StandardMaterial3D
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.5, 0.7, 0.8, 0.18)
	m.roughness = 0.05
	m.metallic = 0.5
	m.albedo_texture = null
	RobotBuilder.add_plate(door, Vector3(0.04, h * 0.98, 0.03), Vector3(0.02, h * 0.5, 0), DARK, "none")
	RobotBuilder.add_plate(door, Vector3(0.04, h * 0.98, 0.03), Vector3(s.x * 0.96, h * 0.5, 0), DARK, "none")
	out["lid"] = door
	out["lid_open"] = Vector3(0, -1.7, 0)
	for k in 3:
		var cc: Color = [Color(0.1, 0.3, 0.8), Color(0.8, 0.6, 0.1), Color(0.15, 0.15, 0.15)][k]
		RobotBuilder.add_rod(v, 0.02, h * 0.9, Vector3(s.x * 0.52, h * 0.47, -s.z * 0.3 + k * 0.05), Vector3(0, 0, 0.02 * k), cc)


static func _safe(v: Node3D, s: Vector3, c: Color, rng: RandomNumberGenerator, out: Dictionary, foundry: bool) -> void:
	var h := s.y
	var fz := s.z * 0.5
	RobotBuilder.add_plate(v, Vector3(s.x, h, s.z), Vector3(0, h * 0.5, 0), c, "none", Vector3.ZERO, 0.05)
	# Feet, thick door with bolt studs, dial with tick marks, three-spoke wheel.
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			RobotBuilder.add_plate(v, Vector3(0.1, 0.05, 0.1), Vector3(sx * s.x * 0.4, -0.0, sz * s.z * 0.38), DARK, "none")
	var door := RobotBuilder._joint(v, "door", Vector3(-s.x * 0.42, 0, fz))
	RobotBuilder.add_plate(door, Vector3(s.x * 0.82, h * 0.82, 0.07), Vector3(s.x * 0.42, h * 0.5, 0.035), c.lightened(0.08), "none", Vector3.ZERO, 0.02)
	RobotBuilder.add_plate(door, Vector3(s.x * 0.7, h * 0.7, 0.01), Vector3(s.x * 0.42, h * 0.5, 0.075), c.darkened(0.1), "none", Vector3.ZERO, 0.005)
	for k in 8:
		var ang := TAU * k / 8.0
		RobotBuilder.add_rod(door, 0.022, 0.02, Vector3(s.x * 0.42 + cos(ang) * s.x * 0.36, h * 0.5 + sin(ang) * h * 0.36, 0.08), Vector3(PI / 2, 0, 0), STEEL)
	var dc := Vector3(s.x * 0.3, h * 0.6, 0.09)
	RobotBuilder.add_rod(door, 0.085, 0.04, dc, Vector3(PI / 2, 0, 0), BRASS)
	RobotBuilder.add_rod(door, 0.06, 0.06, dc + Vector3(0, 0, 0.02), Vector3(PI / 2, 0, 0), DARK)
	for k in 12:
		var ang2 := TAU * k / 12.0
		RobotBuilder.add_plate(door, Vector3(0.006, 0.018, 0.006), dc + Vector3(cos(ang2) * 0.1, sin(ang2) * 0.1, 0.01), PAPER, "none", Vector3(0, 0, ang2), 0.0)
	var wc := Vector3(s.x * 0.58, h * 0.4, 0.1)
	RobotBuilder.add_rod(door, 0.03, 0.05, wc, Vector3(PI / 2, 0, 0), STEEL)
	for k in 3:
		var ang3 := TAU * k / 3.0
		RobotBuilder.add_strut(door, wc, wc + Vector3(cos(ang3), sin(ang3), 0) * 0.12, 0.022, STEEL)
		RobotBuilder.add_sphere(door, 0.025, wc + Vector3(cos(ang3), sin(ang3), 0) * 0.12, DARK)
	for k in 3:
		_hinge(v, Vector3(-s.x * 0.43, h * (0.25 + k * 0.25), fz + 0.03), 0.09, false)
	out["lid"] = door
	out["lid_open"] = Vector3(0, -1.5, 0)
	# Gold bars visible inside once open.
	for k in 3:
		RobotBuilder.add_plate(v, Vector3(0.16, 0.06, 0.08), Vector3(-0.1 + k * 0.1, h * 0.25 + (0.06 if k == 1 else 0.0), fz - 0.12), Color(1.0, 0.78, 0.3), "none", Vector3.ZERO, 0.01)
	if foundry:
		# Riveted band straps, maker's plate, heat scorching.
		for y in [0.18, 0.82]:
			RobotBuilder.add_plate(v, Vector3(s.x + 0.03, 0.07, s.z + 0.03), Vector3(0, h * y, 0), c.darkened(0.4), "none")
			_rivets(v, Vector3(-s.x * 0.45, h * y, fz + 0.02), Vector3(s.x * 0.45, h * y, fz + 0.02), 6)
		_stencil(v, "FOUNDRY 7", Vector3(0, h * 0.94, fz + 0.03), 0.0, 0.0012, BRASS)
		_wear(v, s, Color(0.15, 0.08, 0.05), rng, 4, fz + 0.025)
	else:
		_stencil(v, "VAULTCO", Vector3(s.x * 0.0, h * 0.9, fz + 0.06), 0.0, 0.0012, BRASS)


static func _scrap_heap(v: Node3D, s: Vector3, c: Color, rng: RandomNumberGenerator) -> void:
	# A mound with recognisable junk: a tyre, pipes, a bent panel, a gear,
	# an old robot head with a dead visor.
	var mound := RobotBuilder.add_sphere(v, 0.5, Vector3(0, s.y * 0.25, 0), c.darkened(0.2))
	mound.scale = Vector3(s.x, s.y * 0.9, s.z)
	for i in 7:
		var sz := Vector3(rng.randf_range(0.2, 0.5), rng.randf_range(0.05, 0.2), rng.randf_range(0.2, 0.45))
		var pc := c.lerp([Color(0.5, 0.3, 0.18), Color(0.35, 0.37, 0.4), Color(0.55, 0.5, 0.3)][i % 3], 0.6)
		var b := RobotBuilder.add_plate(v, sz, Vector3(rng.randf_range(-0.38, 0.38) * s.x, s.y * rng.randf_range(0.3, 0.75), rng.randf_range(-0.35, 0.35) * s.z), pc, "none")
		b.rotation = Vector3(rng.randf_range(-0.6, 0.6), rng.randf_range(0, TAU), rng.randf_range(-0.6, 0.6))
	if WorldProps.has("tyre"):
		_prop(v, "tyre", Transform3D(Basis.from_euler(Vector3(1.1, 0.3, 0.2)).scaled_local(Vector3.ONE * 0.8), Vector3(s.x * 0.28, s.y * 0.55, s.z * 0.1)))
	else:
		var tyre := RobotBuilder.add_torus(v, 0.12, 0.26, Vector3(s.x * 0.28, s.y * 0.55, s.z * 0.1), Vector3(1.1, 0.3, 0.2), Color(0.06, 0.06, 0.06))
		tyre.set_meta("paint_role", "none")
	for k in 2:
		RobotBuilder.add_rod(v, 0.05, 0.9, Vector3(-s.x * 0.15 + k * 0.12, s.y * 0.7, -s.z * 0.1), Vector3(0.3, 0.8 * k, 1.2), Color(0.45, 0.3, 0.2))
	var gear := RobotBuilder.add_rod(v, 0.16, 0.05, Vector3(-s.x * 0.3, s.y * 0.75, s.z * 0.2), Vector3(0.9, 0, 0.3), STEEL.darkened(0.2))
	for k in 8:
		var ang := TAU * k / 8.0
		RobotBuilder.add_plate(v, Vector3(0.05, 0.05, 0.05), gear.position + Basis.from_euler(Vector3(0.9, 0, 0.3)) * Vector3(cos(ang) * 0.18, 0, sin(ang) * 0.18), STEEL.darkened(0.2), "none")
	var head := RobotBuilder.add_plate(v, Vector3(0.32, 0.24, 0.28), Vector3(s.x * 0.05, s.y * 0.9, s.z * 0.25), Color(0.4, 0.42, 0.45), "none", Vector3(0.4, 0.6, -0.3))
	RobotBuilder.add_plate(v, Vector3(0.24, 0.05, 0.02), head.position + Basis.from_euler(head.rotation) * Vector3(0, 0.02, 0.145), Color(0.1, 0.25, 0.3), "none", head.rotation, 0.0)


static func _parts_bin(v: Node3D, s: Vector3, c: Color, rng: RandomNumberGenerator) -> void:
	# Open-top plastic tote: tapered walls, lip, handle slots, full of parts.
	var h := s.y
	var wall := 0.04
	RobotBuilder.add_plate(v, Vector3(s.x * 0.92, 0.04, s.z * 0.92), Vector3(0, 0.02, 0), c, "none")
	for sz in [-1.0, 1.0]:
		RobotBuilder.add_plate(v, Vector3(s.x, h, wall), Vector3(0, h * 0.5, sz * (s.z * 0.5 - wall * 0.5)), c, "none", Vector3(sz * 0.06, 0, 0), 0.01)
	for sx in [-1.0, 1.0]:
		RobotBuilder.add_plate(v, Vector3(wall, h, s.z), Vector3(sx * (s.x * 0.5 - wall * 0.5), h * 0.5, 0), c, "none", Vector3(0, 0, -sx * 0.06), 0.01)
		RobotBuilder.add_plate(v, Vector3(0.012, 0.06, 0.2), Vector3(sx * (s.x * 0.5 + 0.012), h * 0.8, 0), DARK, "none", Vector3.ZERO, 0.0)
	for sz in [-1.0, 1.0]:   # rolled lip (open top)
		RobotBuilder.add_plate(v, Vector3(s.x + 0.06, 0.04, 0.07), Vector3(0, h - 0.02, sz * (s.z * 0.5 + 0.0)), c.lightened(0.1), "none")
	for sx in [-1.0, 1.0]:
		RobotBuilder.add_plate(v, Vector3(0.07, 0.04, s.z + 0.06), Vector3(sx * (s.x * 0.5 + 0.0), h - 0.02, 0), c.lightened(0.1), "none")
	# Contents: bolts, a servo, gears, wire coils.
	RobotBuilder.add_plate(v, Vector3(s.x * 0.9, 0.04, s.z * 0.88), Vector3(0, h * 0.72, 0), Color(0.2, 0.2, 0.22), "none")   # fill level
	for i in 18:
		var p := Vector3(rng.randf_range(-0.35, 0.35) * s.x, h * rng.randf_range(0.75, 0.98), rng.randf_range(-0.33, 0.33) * s.z)
		match i % 4:
			0: RobotBuilder.add_rod(v, 0.03, 0.12, p, Vector3(rng.randf() * PI, 0, rng.randf() * PI), STEEL)
			1: RobotBuilder.add_rod(v, 0.07, 0.03, p, Vector3(rng.randf() * PI, 0, rng.randf() * PI), BRASS)
			2: RobotBuilder.add_torus(v, 0.04, 0.07, p, Vector3(rng.randf() * PI, 0, 0), Color(0.75, 0.4, 0.2))
			3: RobotBuilder.add_plate(v, Vector3(0.12, 0.08, 0.1), p, Color(0.2, 0.2, 0.22), "none", Vector3(rng.randf(), rng.randf() * TAU, 0))
	RobotBuilder.add_plate(v, Vector3(s.x * 0.4, h * 0.25, 0.006), Vector3(0, h * 0.5, s.z * 0.5 + 0.01), PAPER, "none", Vector3(-0.06, 0, 0), 0.0)
	_stencil(v, "PARTS", Vector3(0, h * 0.5, s.z * 0.5 + 0.016), 0.0, 0.0013, Color(0.15, 0.15, 0.15))


static func _cash_register(v: Node3D, s: Vector3, c: Color, rng: RandomNumberGenerator, out: Dictionary) -> void:
	var h := s.y
	RobotBuilder.add_plate(v, Vector3(s.x, h * 0.35, s.z), Vector3(0, h * 0.175, 0), c.darkened(0.2), "none")
	# Cash drawer (slides open when searched) with coin tray.
	var drawer := RobotBuilder._joint(v, "drawer", Vector3(0, h * 0.1, 0))
	RobotBuilder.add_plate(drawer, Vector3(s.x * 0.9, h * 0.16, s.z * 0.9), Vector3(0, 0, 0.0), c, "none")
	RobotBuilder.add_plate(drawer, Vector3(0.08, 0.025, 0.02), Vector3(0, 0, s.z * 0.45 + 0.01), STEEL, "none")
	for k in 4:
		RobotBuilder.add_plate(drawer, Vector3(0.1, 0.02, 0.15), Vector3(-s.x * 0.3 + k * 0.13, h * 0.08, 0.05), Color(0.4, 0.65, 0.35), "none")
	out["lid"] = drawer
	out["lid_open"] = Vector3(0, 0, 0)
	out["lid_slide"] = Vector3(0, 0, s.z * 0.55)
	# Sloped keypad body, keys, display hood, receipt roll.
	RobotBuilder.add_plate(v, Vector3(s.x * 0.9, h * 0.25, s.z * 0.7), Vector3(0, h * 0.47, -s.z * 0.08), c, "none", Vector3(-0.35, 0, 0))
	for r in 3:
		for k in 4:
			var kc := Color(0.9, 0.88, 0.8) if k < 3 else Color(0.8, 0.25, 0.2)
			RobotBuilder.add_plate(v, Vector3(0.06, 0.03, 0.05), Vector3(-0.15 + k * 0.09, h * 0.58 - r * 0.035, s.z * 0.03 + r * 0.07), kc, "none", Vector3(-0.35, 0, 0), 0.006)
	RobotBuilder.add_plate(v, Vector3(s.x * 0.5, h * 0.25, 0.1), Vector3(0, h * 0.85, -s.z * 0.3), c.darkened(0.3), "none", Vector3(0.2, 0, 0))
	var disp := RobotBuilder.add_glow(v, Vector3(s.x * 0.38, h * 0.1, 0.01), Vector3(0, h * 0.87, -s.z * 0.24), Color(0.3, 1.0, 0.5), 1.5)
	out["blinkers"].append(disp)
	RobotBuilder.add_rod(v, 0.04, 0.12, Vector3(s.x * 0.35, h * 0.7, -s.z * 0.3), Vector3(0, 0, PI / 2), PAPER)


static func _courier_case(v: Node3D, s: Vector3, c: Color, rng: RandomNumberGenerator, out: Dictionary) -> void:
	# Hard-shell attaché case lying flat: rounded halves, chrome trim,
	# handle, twin combination clasps, corner guards.
	var h := s.y
	RobotBuilder.add_plate(v, Vector3(s.x, h * 0.5, s.z), Vector3(0, h * 0.25, 0), c.darkened(0.15), "none", Vector3.ZERO, 0.04)
	var lid := RobotBuilder._joint(v, "lid", Vector3(0, h * 0.5, -s.z * 0.5))
	RobotBuilder.add_plate(lid, Vector3(s.x, h * 0.48, s.z), Vector3(0, h * 0.24, s.z * 0.5), c, "none", Vector3.ZERO, 0.04)
	RobotBuilder.add_plate(lid, Vector3(s.x * 0.8, 0.01, s.z * 0.7), Vector3(0, h * 0.485, s.z * 0.5), c.lightened(0.15), "none", Vector3.ZERO, 0.0)
	out["lid"] = lid
	out["lid_open"] = Vector3(-1.4, 0, 0)
	RobotBuilder.add_plate(v, Vector3(s.x + 0.01, 0.02, s.z + 0.01), Vector3(0, h * 0.5, 0), STEEL, "none", Vector3.ZERO, 0.005)
	for sx in [-0.3, 0.3]:
		RobotBuilder.add_plate(v, Vector3(0.09, 0.07, 0.025), Vector3(sx * s.x, h * 0.5, s.z * 0.5 + 0.012), STEEL, "none", Vector3.ZERO, 0.008)
		for k in 3:
			RobotBuilder.add_rod(v, 0.008, 0.02, Vector3(sx * s.x - 0.025 + k * 0.025, h * 0.5, s.z * 0.5 + 0.03), Vector3(PI / 2, 0, 0), BRASS)
	_handle(v, Vector3(0, h * 0.5, s.z * 0.5 + 0.04), s.x * 0.3)
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			RobotBuilder.add_plate(v, Vector3(0.05, h * 0.95, 0.05), Vector3(sx * s.x * 0.48, h * 0.48, sz * s.z * 0.48), STEEL.darkened(0.2), "none", Vector3.ZERO, 0.01)
	# Glowing contents inside: data chips in foam.
	RobotBuilder.add_plate(v, Vector3(s.x * 0.85, 0.02, s.z * 0.85), Vector3(0, h * 0.49, 0), Color(0.12, 0.12, 0.13), "none")
	for k in 3:
		RobotBuilder.add_glow(v, Vector3(0.08, 0.012, 0.12), Vector3(-0.12 + k * 0.12, h * 0.505, 0), Color(0.3, 0.8, 1.0), 2.0)


static func _military_cache(v: Node3D, s: Vector3, c: Color, rng: RandomNumberGenerator, out: Dictionary) -> void:
	# Ammo-crate style: ribbed steel, recessed handles, clamp latches,
	# stencil + hazard markings, a red beacon on top.
	var h := s.y
	var fz := s.z * 0.5
	RobotBuilder.add_plate(v, Vector3(s.x, h * 0.8, s.z), Vector3(0, h * 0.4, 0), c, "none", Vector3.ZERO, 0.03)
	for i in 4:
		RobotBuilder.add_plate(v, Vector3(s.x + 0.02, 0.05, s.z + 0.02), Vector3(0, h * (0.1 + i * 0.2), 0), c.darkened(0.25), "none")
	var lid := RobotBuilder._joint(v, "lid", Vector3(0, h * 0.8, -fz))
	RobotBuilder.add_plate(lid, Vector3(s.x + 0.03, h * 0.2, s.z + 0.03), Vector3(0, h * 0.1, fz), c.lightened(0.04), "none", Vector3.ZERO, 0.03)
	RobotBuilder.add_plate(lid, Vector3(s.x * 0.85, 0.02, s.z * 0.6), Vector3(0, h * 0.21, fz), c.darkened(0.2), "none")
	out["lid"] = lid
	out["lid_open"] = Vector3(-1.8, 0, 0)
	for sx in [-0.35, 0.35]:
		_latch(v, Vector3(sx * s.x, h * 0.78, fz + 0.02), STEEL.darkened(0.2))
	for sx in [-1.0, 1.0]:
		_handle(v, Vector3(sx * (s.x * 0.5 + 0.03), h * 0.45, 0), s.z * 0.4, false)
	for i in 6:
		RobotBuilder.add_plate(v, Vector3(0.08, 0.05, 0.01), Vector3(-s.x * 0.4 + i * s.x * 0.16, h * 0.12, fz + 0.015),
			HAZARD if i % 2 == 0 else DARK, "none", Vector3(0, 0, 0.6), 0.003)
	_stencil(v, "RED YARD\nRESTRICTED", Vector3(0, h * 0.48, fz + 0.02), 0.0, 0.0016, Color(0.95, 0.9, 0.8))
	var beacon := RobotBuilder.add_sphere(lid, 0.05, Vector3(s.x * 0.38, h * 0.24, fz * 1.6), Color(1.0, 0.15, 0.1), true)
	out["blinkers"].append(beacon)
	# Inside: rifle rounds in a tray.
	for k in 6:
		RobotBuilder.add_rod(v, 0.02, 0.1, Vector3(-0.15 + k * 0.06, h * 0.75, 0), Vector3.ZERO, BRASS)


static func _slag_cart(v: Node3D, s: Vector3, c: Color, rng: RandomNumberGenerator, out: Dictionary) -> void:
	# Foundry mine cart: tapered tub on a chassis with four rail wheels,
	# a tow bar and cooling slag glowing through the crust.
	var h := s.y
	RobotBuilder.add_plate(v, Vector3(s.x * 0.8, 0.1, s.z * 0.6), Vector3(0, 0.25, 0), DARK, "none")
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			RobotBuilder.add_rod(v, 0.14, 0.06, Vector3(sx * s.x * 0.32, 0.14, sz * s.z * 0.32), Vector3(0, 0, PI / 2), Color(0.18, 0.17, 0.16))
			RobotBuilder.add_rod(v, 0.16, 0.025, Vector3(sx * s.x * 0.32 + sx * 0.035, 0.14, sz * s.z * 0.32), Vector3(0, 0, PI / 2), STEEL.darkened(0.3))
	var tub_h := h - 0.3
	RobotBuilder.add_cone(v, s.x * 0.5, s.x * 0.38, tub_h, Vector3(0, 0.3 + tub_h * 0.5, 0), Vector3(PI, 0, 0), c, false, 8).set_meta("paint_role", "none")
	RobotBuilder.add_torus(v, s.x * 0.46, s.x * 0.53, Vector3(0, h - 0.01, 0), Vector3.ZERO, c.darkened(0.4))
	var slag := RobotBuilder.add_rod(v, s.x * 0.47, 0.04, Vector3(0, h + 0.01, 0), Vector3.ZERO, Color(0.12, 0.08, 0.06))
	slag.set_meta("paint_role", "none")
	for k in 12:
		var a := TAU * k / 12.0 + rng.randf()
		var rr := rng.randf_range(0.05, s.x * 0.4)
		var g := RobotBuilder.add_glow(v, Vector3(rng.randf_range(0.14, 0.34), 0.03, rng.randf_range(0.04, 0.07)), Vector3(cos(a) * rr, h + 0.025, sin(a) * rr), Color(1.0, 0.42, 0.08), 5.0)
		g.rotation.y = rng.randf() * TAU
		out["blinkers"].append(g)
	var heat := OmniLight3D.new()
	heat.light_color = Color(1.0, 0.45, 0.12)
	heat.light_energy = 1.2
	heat.omni_range = 2.2
	heat.position = Vector3(0, h + 0.35, 0)
	v.add_child(heat)
	RobotBuilder.add_strut(v, Vector3(0, 0.25, s.z * 0.3), Vector3(0, 0.2, s.z * 0.7), 0.05, DARK)
	RobotBuilder.add_torus(v, 0.03, 0.06, Vector3(0, 0.2, s.z * 0.72), Vector3(0, 0, PI / 2), DARK)
	_wear(v, s, Color(0.1, 0.06, 0.04), rng, 3, s.z * 0.42)


static func _generic(v: Node3D, s: Vector3, c: Color, rng: RandomNumberGenerator, out: Dictionary) -> void:
	var h := s.y
	RobotBuilder.add_plate(v, Vector3(s.x, h * 0.75, s.z), Vector3(0, h * 0.375, 0), c, "none")
	var lid := RobotBuilder._joint(v, "lid", Vector3(0, h * 0.75, -s.z * 0.5))
	RobotBuilder.add_plate(lid, Vector3(s.x * 1.02, h * 0.25, s.z * 1.02), Vector3(0, h * 0.125, s.z * 0.5), c.lightened(0.06), "none")
	out["lid"] = lid
	for sx in [-0.3, 0.3]:
		_latch(v, Vector3(sx * s.x, h * 0.73, s.z * 0.5 + 0.015))
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			RobotBuilder.add_plate(v, Vector3(0.07, h + 0.01, 0.07), Vector3(sx * s.x * 0.48, h * 0.5, sz * s.z * 0.48), c.darkened(0.4), "none")
	_wear(v, s, c, rng, 3, s.z * 0.5 + 0.006)


static func _room_tier(v: Node3D) -> int:
	# Locked-room chests carry the room tier (1-6) in their container's
	# cap_override; the visual node is already parented when build() runs.
	var p := v.get_parent()
	if p and "cap_override" in p:
		return clampi(int(p.get("cap_override")), 1, PartDB.TIER_NAMES.size() - 1)
	return 2


static func _strongroom_chest(v: Node3D, s: Vector3, c: Color, rng: RandomNumberGenerator, out: Dictionary) -> void:
	# Armoured vault chest: banded body on skids, bevelled lid on a piano
	# hinge, corner caps, ring handles, a big lock plate whose keyhole ring
	# glows in the room's rarity colour, and riches inside.
	var tier := _room_tier(v)
	var tc := Loot.tier_color(tier)
	var body_c := c.darkened(0.25).lerp(tc.darkened(0.55), 0.35)
	var hb := s.y * 0.66
	var fz := s.z * 0.5
	for sx in [-0.36, 0.36]:   # skids
		RobotBuilder.add_plate(v, Vector3(0.1, 0.06, s.z * 0.95), Vector3(sx * s.x, 0.03, 0), DARK, "none")
	RobotBuilder.add_plate(v, Vector3(s.x, hb - 0.06, s.z), Vector3(0, 0.06 + (hb - 0.06) * 0.5, 0), body_c, "none", Vector3.ZERO, 0.03)
	for bx in [-0.3, 0.0, 0.3]:   # wrap-around bands
		RobotBuilder.add_plate(v, Vector3(0.07, hb - 0.04, s.z + 0.03), Vector3(bx * s.x, 0.06 + (hb - 0.06) * 0.5, 0), STEEL.darkened(0.35), "none")
		_rivets(v, Vector3(bx * s.x, 0.14, fz + 0.02), Vector3(bx * s.x, hb - 0.06, fz + 0.02), 4)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			RobotBuilder.add_plate(v, Vector3(0.12, hb + 0.02, 0.12), Vector3(sx * (s.x * 0.5 - 0.04), (hb + 0.02) * 0.5, sz * (fz - 0.04)), DARK, "none", Vector3.ZERO, 0.02)
		# ring handle on each end
		RobotBuilder.add_plate(v, Vector3(0.03, 0.12, 0.2), Vector3(sx * (s.x * 0.5 + 0.015), hb * 0.6, 0), STEEL.darkened(0.2), "none")
		RobotBuilder.add_torus(v, 0.055, 0.075, Vector3(sx * (s.x * 0.5 + 0.04), hb * 0.48, 0), Vector3(0, 0, PI / 2), STEEL)
	# Lock plate + glowing keyhole ring + tier pips.
	RobotBuilder.add_plate(v, Vector3(0.3, 0.3, 0.04), Vector3(0, hb * 0.62, fz + 0.03), BRASS.darkened(0.15), "none", Vector3.ZERO, 0.015)
	RobotBuilder.add_torus(v, 0.055, 0.075, Vector3(0, hb * 0.62, fz + 0.055), Vector3(PI / 2, 0, 0), tc, true)
	RobotBuilder.add_plate(v, Vector3(0.025, 0.06, 0.01), Vector3(0, hb * 0.6, fz + 0.055), DARK, "none")
	out["blinkers"].append(RobotBuilder.add_glow(v, Vector3(0.012, 0.012, 0.01), Vector3(0, hb * 0.64, fz + 0.056), tc, 3.0))
	for i in tier:
		RobotBuilder.add_glow(v, Vector3(0.04, 0.02, 0.01), Vector3((i - (tier - 1) * 0.5) * 0.06, hb * 0.62 - 0.12, fz + 0.055), tc, 2.2)
	# Lid on a piano hinge at the back.
	var lid := RobotBuilder._joint(v, "lid", Vector3(0, hb, -fz))
	var lh := s.y - hb
	RobotBuilder.add_plate(lid, Vector3(s.x + 0.04, lh * 0.55, s.z + 0.04), Vector3(0, lh * 0.275, fz), body_c.lightened(0.06), "none", Vector3.ZERO, 0.03)
	RobotBuilder.add_plate(lid, Vector3(s.x - 0.04, lh * 0.45, s.z * 0.8), Vector3(0, lh * 0.55 + lh * 0.2, fz), body_c.lightened(0.1), "none", Vector3.ZERO, 0.08)
	for bx in [-0.3, 0.0, 0.3]:
		RobotBuilder.add_plate(lid, Vector3(0.07, lh * 0.95, s.z * 0.84 + 0.05), Vector3(bx * s.x, lh * 0.5, fz), STEEL.darkened(0.35), "none", Vector3.ZERO, 0.02)
	RobotBuilder.add_plate(lid, Vector3(0.16, 0.12, 0.04), Vector3(0, 0.0, s.z + 0.03), BRASS.darkened(0.15), "none")   # hasp
	if tier >= 3:   # premium: glowing seam between lid and body
		RobotBuilder.add_glow(lid, Vector3(s.x - 0.1, 0.015, 0.015), Vector3(0, 0.01, s.z + 0.022), tc, 2.4)
		var lt := OmniLight3D.new()
		lt.light_color = tc
		lt.light_energy = 0.6 + 0.3 * (tier - 3)
		lt.omni_range = 2.5 + tier * 0.4
		lt.position = Vector3(0, s.y + 0.4, 0.4)
		v.add_child(lt)
	_hinge(v, Vector3(0, hb + 0.01, -fz - 0.02), s.x * 0.9)
	out["lid"] = lid
	# Riches inside, seen once the lid swings up.
	for k in 4:
		RobotBuilder.add_plate(v, Vector3(0.18, 0.07, 0.09), Vector3(-0.3 + k * 0.2, hb - 0.08, -0.08 + (k % 2) * 0.14), Color(1.0, 0.78, 0.3), "none", Vector3(0, rng.randf_range(-0.4, 0.4), 0), 0.01)
	RobotBuilder.add_sphere(v, 0.07, Vector3(0.12, hb - 0.04, 0.1), tc, true)
	_stencil(v, "STRONGROOM", Vector3(0, hb * 0.24, fz + 0.035), 0.0, 0.0011, PAPER)
	_wear(v, s, body_c, rng, 3, fz + 0.02)


static func _buried_cache(v: Node3D, s: Vector3, c: Color, rng: RandomNumberGenerator, out: Dictionary) -> void:
	# A dug-up ammo can sitting tilted in a fresh crater: churned dirt ring,
	# clods, a torn tarp corner and a few spilled coins.
	var dirt := Color(0.26, 0.18, 0.11)
	for k in 16:   # crater rim: overlapping matte lumps of churned earth
		var a := TAU * k / 16.0 + rng.randf() * 0.3
		var r := maxf(s.x, s.z) * rng.randf_range(0.62, 0.9)
		var m := RobotBuilder.add_sphere(v, rng.randf_range(0.12, 0.18), Vector3(cos(a) * r, 0.0, sin(a) * r), dirt.darkened(rng.randf() * 0.3))
		m.scale = Vector3(rng.randf_range(1.0, 1.6), rng.randf_range(0.4, 0.75), rng.randf_range(0.8, 1.3))
		m.rotation.y = a
		var dm := m.material_override as StandardMaterial3D
		if dm:
			dm = dm.duplicate()
			dm.roughness = 1.0
			dm.metallic = 0.0
			dm.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			m.material_override = dm
		m.set_meta("paint_role", "none")
	var pit := RobotBuilder.add_cylinder(v, maxf(s.x, s.z) * 0.7, 0.02, Vector3(0, 0.005, 0), Vector3.ZERO, Color(0.18, 0.12, 0.07))
	pit.set_meta("paint_role", "none")
	for k in 6:   # loose clods
		var a2 := rng.randf() * TAU
		var r2 := maxf(s.x, s.z) * rng.randf_range(0.9, 1.3)
		RobotBuilder.add_plate(v, Vector3.ONE * rng.randf_range(0.06, 0.12), Vector3(cos(a2) * r2, 0.03, sin(a2) * r2), dirt, "none", Vector3(rng.randf(), rng.randf(), rng.randf()))
	# The can, tilted and half sunk.
	var can := Node3D.new()
	can.name = "Can"
	can.position = Vector3(0, s.y * 0.15, 0)
	can.rotation = Vector3(0.18, rng.randf_range(-0.5, 0.5), -0.14)
	v.add_child(can)
	var olive := Color(0.3, 0.34, 0.2)
	var ch := s.y * 0.75
	RobotBuilder.add_plate(can, Vector3(s.x * 0.8, ch, s.z * 0.55), Vector3(0, ch * 0.5, 0), olive, "none", Vector3.ZERO, 0.02)
	for bx in [-0.3, 0.3]:
		RobotBuilder.add_plate(can, Vector3(0.03, ch * 0.9, s.z * 0.57), Vector3(bx * s.x, ch * 0.5, 0), olive.darkened(0.3), "none")
	var lid := RobotBuilder._joint(can, "lid", Vector3(0, ch, -s.z * 0.275))
	RobotBuilder.add_plate(lid, Vector3(s.x * 0.84, 0.05, s.z * 0.6), Vector3(0, 0.025, s.z * 0.275), olive.lightened(0.05), "none", Vector3.ZERO, 0.01)
	_handle(lid, Vector3(0, 0.05, s.z * 0.275), s.x * 0.35)
	_latch(can, Vector3(s.x * 0.36, ch - 0.06, 0), STEEL.darkened(0.3))
	out["lid"] = lid
	_stencil(can, "AMMO", Vector3(0, ch * 0.55, s.z * 0.28), 0.0, 0.0011, Color(0.85, 0.78, 0.4))
	# Mud caked on the lower half and a tarp corner snagged on it.
	RobotBuilder.add_plate(can, Vector3(s.x * 0.82, ch * 0.35, s.z * 0.57), Vector3(0, ch * 0.17, 0), dirt.lightened(0.05), "none", Vector3.ZERO, 0.02)
	RobotBuilder.add_plate(v, Vector3(0.4, 0.02, 0.35), Vector3(-s.x * 0.45, 0.06, s.z * 0.3), Color(0.22, 0.32, 0.38), "none", Vector3(0.3, 0.6, 0.2))
	for k in 5:   # spilled coins
		var a3 := rng.randf() * TAU
		RobotBuilder.add_cylinder(v, 0.035, 0.008, Vector3(cos(a3) * 0.35, 0.02 + k * 0.004, sin(a3) * 0.35), Vector3(rng.randf() * 0.3, 0, 0), Color(1.0, 0.78, 0.3))
	out["blinkers"].append(RobotBuilder.add_glow(v, Vector3(0.03, 0.03, 0.03), Vector3(0.2, 0.05, 0.25), Color(1.0, 0.82, 0.35), 2.0))
