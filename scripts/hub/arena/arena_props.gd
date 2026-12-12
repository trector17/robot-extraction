class_name ArenaProps
extends RefCounted
## Small in-world props shared by the Ring's booth, terminal and replay
## shelf: glowing 3D push buttons, printed paper (tickets, result slips),
## spinning mini robot models and KO confetti. Cheap meshes only, no physics
## except the click areas.


## A push button on a console: a lit cap with a label, clickable while the
## camera is focused. Returns the HubClickable; meta "cap" / "label" hold the
## parts so set_button() can restyle it.
static func button(parent: Node3D, size: Vector3, pos: Vector3, text: String, color: Color, tooltip: String, cb: Callable, font: int = 34) -> HubClickable:
	var root := Node3D.new()
	root.position = pos
	parent.add_child(root)
	RobotBuilder.add_box(root, Vector3(size.x + 0.03, size.y * 0.6, size.z + 0.03), Vector3(0, -size.y * 0.3, 0), Color(0.06, 0.06, 0.08))
	var cap := RobotBuilder.add_box(root, size, Vector3(0, size.y * 0.5, 0), color, true)
	cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var l := Label3D.new()
	l.text = text
	l.font_size = font
	l.pixel_size = 0.0022
	l.outline_size = 8
	l.outline_modulate = Color(0, 0, 0, 0.9)
	l.modulate = Color.WHITE
	l.rotation.x = -PI / 2
	l.position = Vector3(0, size.y + 0.002, 0)
	root.add_child(l)
	var c := HubClickable.make(root, size + Vector3(0.02, 0.06, 0.02), Vector3(0, size.y * 0.5, 0), tooltip, cb)
	c.highlight = cap
	c.highlight_color = Color(1, 1, 1)
	c.set_meta("cap", cap)
	c.set_meta("label", l)
	c.set_meta("color", color)
	c.set_meta("root", root)
	return c


## Enables / disables a button() (dims it) and optionally changes its text.
static func set_button(c: HubClickable, on: bool, text: String = "") -> void:
	if c == null or not is_instance_valid(c):
		return
	c.enabled = on
	var cap: MeshInstance3D = c.get_meta("cap")
	var col: Color = c.get_meta("color")
	if not c.hovered:
		var m := cap.material_override as StandardMaterial3D
		m.albedo_color = col if on else col.darkened(0.75)
		m.emission = col if on else col.darkened(0.8)
		m.emission_energy_multiplier = 2.0 if on else 0.3
	var l: Label3D = c.get_meta("label")
	if text != "":
		l.text = text
	l.modulate = Color.WHITE if on else Color(0.55, 0.55, 0.6)


## A printed paper slip lying flat (ticket, result slip). The text's top
## points along the slip's local -Z; rotate the returned node to face the
## reader. Meta "label" is the Label3D.
static func paper(parent: Node3D, size: Vector2, pos: Vector3, text: String, font: int = 24, ink: Color = Color(0.1, 0.1, 0.12)) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	parent.add_child(root)
	var sheet := RobotBuilder.add_box(root, Vector3(size.x, 0.003, size.y), Vector3(0, 0.0015, 0), Color(0.93, 0.91, 0.84))
	# unshaded so the paper reads white under the venue's coloured neon
	(sheet.material_override as StandardMaterial3D).shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	(sheet.material_override as StandardMaterial3D).albedo_color = Color(0.86, 0.84, 0.78)
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var l := Label3D.new()
	l.text = text
	l.font_size = font
	l.pixel_size = 0.0008
	l.modulate = ink
	l.outline_size = 0
	l.width = size.x / l.pixel_size * 0.92
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.rotation.x = -PI / 2
	l.position = Vector3(0, 0.0035, 0)
	l.double_sided = false
	root.add_child(l)
	root.set_meta("label", l)
	return root


## A small robot model on a glowing holo disc. Spin the returned node's
## child "Spin" (or call spin()) every frame.
static func mini_robot(parent: Node3D, loadout: Dictionary, team: String, pos: Vector3, scale: float, glow: Color) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	parent.add_child(root)
	var disc := RobotBuilder.add_cylinder(root, 0.12, 0.012, Vector3.ZERO, Vector3.ZERO, glow)
	disc.material_override = RobotBuilder.make_mat(glow, true, 2.5)
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var beam := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.13
	cm.bottom_radius = 0.1
	cm.height = 0.36
	beam.mesh = cm
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.albedo_color = Color(glow.r, glow.g, glow.b, 0.09)
	bm.cull_mode = BaseMaterial3D.CULL_DISABLED
	beam.material_override = bm
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.position.y = 0.18
	root.add_child(beam)
	var spin := Node3D.new()
	spin.name = "Spin"
	spin.position.y = 0.012
	spin.scale = Vector3.ONE * scale
	root.add_child(spin)
	if not loadout.is_empty():
		RobotBuilder.build(spin, loadout, team)
	for m in spin.find_children("*", "MeshInstance3D", true, false):
		(m as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return root


## Rebuilds the model on a mini_robot() for a new loadout.
static func set_mini_robot(root: Node3D, loadout: Dictionary, team: String) -> void:
	var spin: Node3D = root.get_node("Spin")
	for ch in spin.get_children():
		ch.queue_free()
	if not loadout.is_empty():
		RobotBuilder.build(spin, loadout, team)
		for m in spin.find_children("*", "MeshInstance3D", true, false):
			(m as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func spin(root: Node3D, delta: float, rate: float = 0.9) -> void:
	if root and is_instance_valid(root):
		(root.get_node("Spin") as Node3D).rotation.y += delta * rate


## Confetti burst that rains down over `center` (world space) then frees.
static func confetti(parent: Node3D, center: Vector3, n: int = 60, radius: float = 5.0, height: float = 7.0) -> void:
	var cols := [Color(1, 0.2, 0.75), Color(0.4, 0.95, 1.0), Color(1.0, 0.85, 0.2), Color(0.5, 1.0, 0.5), Color(1, 1, 1)]
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.12, 0.01, 0.08)
	var mats: Array = []
	for c in cols:
		mats.append(RobotBuilder.make_mat(c, true, 1.6))
	for i in n:
		var m := MeshInstance3D.new()
		m.mesh = mesh
		m.material_override = mats[i % mats.size()]
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(m)
		var a := randf() * TAU
		var r := sqrt(randf()) * radius
		var start := center + Vector3(cos(a) * r, height + randf() * 2.0, sin(a) * r)
		m.global_position = start
		m.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
		var land := start + Vector3(randf_range(-1.5, 1.5), 0, randf_range(-1.5, 1.5))
		land.y = center.y + 0.01
		var dur := randf_range(2.4, 3.8)
		var tw := m.create_tween()
		tw.tween_property(m, "global_position", land, dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tw.parallel().tween_property(m, "rotation", m.rotation + Vector3(randf_range(6, 14), randf_range(4, 10), 0), dur)
		tw.tween_interval(2.0)
		tw.tween_property(m, "scale", Vector3.ONE * 0.01, 0.4)
		tw.tween_callback(m.queue_free)


## Sparks fountain (a KO burst) at a world point.
static func sparks(parent: Node3D, pos: Vector3, color: Color, n: int = 16) -> void:
	for i in n:
		var m := RobotBuilder.add_box(parent, Vector3(0.06, 0.06, 0.06), Vector3.ZERO, color, true)
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.global_position = pos
		var to := pos + Vector3(randf_range(-1.6, 1.6), randf_range(0.6, 2.4), randf_range(-1.6, 1.6))
		var tw := m.create_tween()
		tw.tween_property(m, "global_position", to, 0.35).set_ease(Tween.EASE_OUT)
		tw.tween_property(m, "global_position", Vector3(to.x, pos.y - 0.3, to.z), 0.5).set_ease(Tween.EASE_IN)
		tw.parallel().tween_property(m, "scale", Vector3.ONE * 0.1, 0.5)
		tw.tween_callback(m.queue_free)
