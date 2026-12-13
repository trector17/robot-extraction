extends SubViewportContainer
## The 3D mech bay: the current build on a turntable in its own SubViewport.
## Drag to rotate (left/right) and tilt (up/down), scroll to zoom. Idles
## into a slow spin. The selected slot's part pulses orange.

const Style := preload("res://scripts/garage/garage_style.gd")

const TARGET := Vector3(0, 1.15, 0)
const MIN_DIST := 3.2
const MAX_DIST := 11.0
const IDLE_SPIN_DELAY := 3.0

var viewport: SubViewport
var camera: Camera3D
var turntable: Node3D
var robot_holder: Node3D
var _glow_meshes: Array[MeshInstance3D] = []
var _info: Dictionary = {}
var _yaw: float = PI + 0.5
var _pitch: float = -0.22
var _dist: float = 6.6
var _dist_target: float = 6.6
var _dragging: bool = false
var _idle: float = 99.0
var _t: float = 0.0
var _beacons: Array[MeshInstance3D] = []
var highlighted_slot: String = ""


func _init() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_2X
	viewport.handle_input_locally = false
	add_child(viewport)
	_build_bay()


func _build_bay() -> void:
	var root := Node3D.new()
	viewport.add_child(root)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.045, 0.05, 0.065)
	PostFX.apply(env, "interior")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.42, 0.45, 0.55)
	env.ambient_light_energy = 0.55
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.08, 0.09, 0.12)
	env.fog_density = 0.025
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)

	# Floor, back wall, side pillars.
	RobotBuilder.add_box(root, Vector3(40, 0.2, 40), Vector3(0, -0.1, 0), Color(0.16, 0.17, 0.19))
	for i in range(-6, 7):
		RobotBuilder.add_box(root, Vector3(0.03, 0.01, 40), Vector3(i * 2.0, 0.005, 0), Color(0.22, 0.23, 0.26))
		RobotBuilder.add_box(root, Vector3(40, 0.01, 0.03), Vector3(0, 0.005, i * 2.0), Color(0.22, 0.23, 0.26))
	RobotBuilder.add_box(root, Vector3(40, 14, 0.4), Vector3(0, 7, -7), Color(0.13, 0.14, 0.17))
	for x in [-6.0, -3.0, 3.0, 6.0]:
		RobotBuilder.add_box(root, Vector3(0.7, 14, 0.7), Vector3(x, 7, -6.6), Color(0.19, 0.2, 0.24))
	# Hazard stripes along the wall base.
	for i in range(-10, 11):
		var c := Style.ACCENT.darkened(0.25) if i % 2 == 0 else Color(0.08, 0.08, 0.09)
		var stripe := RobotBuilder.add_box(root, Vector3(1.0, 0.5, 0.05), Vector3(i * 1.0, 0.45, -6.78), c)
		stripe.rotation.z = 0.5
	# Emissive light strips on the wall.
	for y in [3.2, 6.0]:
		RobotBuilder.add_box(root, Vector3(9.0, 0.08, 0.05), Vector3(0, y, -6.75), Color(0.25, 0.7, 1.0), true)
	_beacons.append(RobotBuilder.add_box(root, Vector3(0.25, 0.25, 0.1), Vector3(-4.5, 4.5, -6.7), Style.ACCENT, true))
	_beacons.append(RobotBuilder.add_box(root, Vector3(0.25, 0.25, 0.1), Vector3(4.5, 4.5, -6.7), Style.ACCENT, true))
	# Some clutter: crates and a parts rack.
	for d in [[Vector3(-4.2, 0.45, -3.2), 0.9, 0.3], [Vector3(-3.3, 0.35, -3.9), 0.7, -0.2], [Vector3(-4.0, 1.15, -3.3), 0.5, 0.5], [Vector3(4.4, 0.5, -2.6), 1.0, -0.4]]:
		var crate := RobotBuilder.add_box(root, Vector3.ONE * float(d[1]), d[0], Color(0.32, 0.26, 0.17))
		crate.rotation.y = float(d[2])
	RobotBuilder.add_box(root, Vector3(2.4, 0.08, 0.6), Vector3(3.6, 1.6, -6.2), Color(0.3, 0.31, 0.34))
	RobotBuilder.add_box(root, Vector3(2.4, 0.08, 0.6), Vector3(3.6, 2.6, -6.2), Color(0.3, 0.31, 0.34))
	for x in [2.5, 4.7]:
		RobotBuilder.add_box(root, Vector3(0.08, 3.0, 0.6), Vector3(x, 1.5, -6.2), Color(0.25, 0.26, 0.29))

	# Turntable.
	turntable = Node3D.new()
	root.add_child(turntable)
	RobotBuilder.add_cylinder(root, 2.3, 0.25, Vector3(0, 0.12, 0), Vector3.ZERO, Color(0.27, 0.29, 0.33))
	RobotBuilder.add_cylinder(root, 2.4, 0.06, Vector3(0, 0.03, 0), Vector3.ZERO, Style.ACCENT)
	var glow := RobotBuilder.add_cylinder(root, 2.05, 0.02, Vector3(0, 0.255, 0), Vector3.ZERO, Color(0.15, 0.45, 0.7))
	(glow.material_override as StandardMaterial3D).emission_enabled = true
	(glow.material_override as StandardMaterial3D).emission = Color(0.1, 0.35, 0.6)
	robot_holder = Node3D.new()
	robot_holder.position = Vector3(0, 0.25, 0)
	turntable.add_child(robot_holder)

	# Lights.
	var key := SpotLight3D.new()
	key.position = Vector3(3, 7, 5)
	key.look_at_from_position(key.position, Vector3(0, 1, 0))
	key.spot_range = 22
	key.spot_angle = 32
	key.light_energy = 7
	key.shadow_enabled = true
	root.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation = Vector3(-0.9, -0.6, 0)
	fill.light_energy = 0.35
	fill.light_color = Color(0.7, 0.75, 0.9)
	root.add_child(fill)
	var rim := OmniLight3D.new()
	rim.position = Vector3(-3, 3.2, -3)
	rim.light_color = Color(0.3, 0.7, 1.0)
	rim.light_energy = 2.5
	rim.omni_range = 10
	root.add_child(rim)
	var warm := OmniLight3D.new()
	warm.position = Vector3(3.5, 1.0, 2.0)
	warm.light_color = Color(1.0, 0.6, 0.25)
	warm.light_energy = 1.2
	warm.omni_range = 7
	root.add_child(warm)

	camera = Camera3D.new()
	camera.fov = 50
	root.add_child(camera)
	camera.current = true
	_update_camera()


## Physical Recall Tags (C7): a small tag model hangs off each tagged
## slot's part on the preview robot.
var recall_tags: Array = []
var _tag_nodes: Array = []


func set_recall_tags(slots: Array) -> void:
	if slots == recall_tags and _tag_nodes.size() == slots.size():
		return
	recall_tags = slots.duplicate()
	_place_tags()


func _place_tags() -> void:
	for n in _tag_nodes:
		if is_instance_valid(n):
			n.queue_free()
	_tag_nodes.clear()
	var slots: Dictionary = _info.get("slots", {})
	for sl in recall_tags:
		if not slots.has(sl):
			continue
		var piv := (slots[sl] as Dictionary).get("pivot") as Node3D
		if piv == null:
			continue
		# Hang it on the outside face of the part, slightly forward.
		var box := AABB()
		var first := true
		for mi in piv.find_children("*", "MeshInstance3D", true, false):
			var m := mi as MeshInstance3D
			var b := piv.global_transform.affine_inverse() * m.global_transform * m.get_aabb()
			box = b if first else box.merge(b)
			first = false
		var anchor := Node3D.new()
		anchor.name = "RecallTag_" + String(sl)
		piv.add_child(anchor)
		var c := box.get_center()
		var side := 1.0 if c.x >= 0.0 else -1.0
		anchor.position = Vector3(c.x + side * box.size.x * 0.5, c.y + box.size.y * 0.25, box.end.z) if not first else Vector3.ZERO
		anchor.rotation = Vector3(-1.2, 0.0, 0.25 * side)
		ItemModels.build(anchor, "item", "recall_tag", 0.42)
		_tag_nodes.append(anchor)


func rebuild(loadout: Dictionary) -> void:
	for c in robot_holder.get_children():
		robot_holder.remove_child(c)
		c.queue_free()
	var holder := Node3D.new()
	robot_holder.add_child(holder)
	_info = RobotBuilder.build(holder, loadout, "player")
	RobotPaint.paint_pilot(holder, loadout)
	set_highlight(highlighted_slot)
	_tag_nodes.clear()
	_place_tags()


## Makes the selected slot's part glow on the preview ("" or "chip" clears it).
func set_highlight(slot: String) -> void:
	highlighted_slot = slot
	for m in _glow_meshes:
		if is_instance_valid(m):
			var mat := m.material_override as StandardMaterial3D
			mat.emission_enabled = bool(m.get_meta("was_emissive", false))
			mat.emission = m.get_meta("orig_emission", Color.BLACK)
			mat.emission_energy_multiplier = float(m.get_meta("orig_energy", 1.0))
	_glow_meshes.clear()
	var slots: Dictionary = _info.get("slots", {})
	if not slots.has(slot):
		return
	var piv := (slots[slot] as Dictionary).get("pivot") as Node3D
	if piv == null:
		return
	for c in piv.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		var mat := mi.material_override as StandardMaterial3D
		if mat == null:
			continue
		if not mi.has_meta("orig_emission"):
			mi.set_meta("was_emissive", mat.emission_enabled)
			mi.set_meta("orig_emission", mat.emission)
			mi.set_meta("orig_energy", mat.emission_energy_multiplier)
		if bool(mi.get_meta("was_emissive", false)):
			continue
		mat.emission_enabled = true
		mat.emission = Style.ACCENT
		_glow_meshes.append(mi)


func _process(delta: float) -> void:
	_t += delta
	_idle += delta
	if not _dragging and _idle > IDLE_SPIN_DELAY:
		_yaw += delta * 0.35
	_dist = lerpf(_dist, _dist_target, minf(1.0, delta * 10.0))
	_update_camera()
	var pulse := 0.9 + 1.4 * (0.5 + 0.5 * sin(_t * 5.0))
	for m in _glow_meshes:
		if is_instance_valid(m):
			(m.material_override as StandardMaterial3D).emission_energy_multiplier = pulse
	for b in _beacons:
		b.visible = fmod(_t, 1.6) < 1.1


func _update_camera() -> void:
	if camera == null:
		return
	# Yaw spins the turntable (lights stay put); pitch and zoom move the camera.
	turntable.rotation.y = _yaw
	var off := Vector3(0, 0, _dist).rotated(Vector3.RIGHT, _pitch)
	camera.look_at_from_position(TARGET + off, TARGET)


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb:
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
			_idle = 0.0
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_dist_target = clampf(_dist_target - 0.5, MIN_DIST, MAX_DIST)
			_idle = 0.0
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_dist_target = clampf(_dist_target + 0.5, MIN_DIST, MAX_DIST)
			_idle = 0.0
		accept_event()
	var mm := event as InputEventMouseMotion
	if mm and _dragging:
		_yaw += mm.relative.x * 0.01
		_pitch = clampf(_pitch - mm.relative.y * 0.005, -0.8, 0.15)
		_idle = 0.0
		accept_event()
