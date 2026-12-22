extends SubViewportContainer
## The 3D mech bay: the current build on a turntable in its own SubViewport.
## Drag to rotate (left/right) and tilt (up/down), scroll to zoom. Idles
## into a slow spin. The selected slot's part pulses orange.

const Style := preload("res://scripts/garage/garage_style.gd")

const TARGET := Vector3(0, 1.36, 0)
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
var _dist: float = 4.78
var _dist_target: float = 4.78
var _dragging: bool = false
var _idle: float = 99.0
var _t: float = 0.0
var highlighted_slot: String = ""


func _init() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.handle_input_locally = false
	add_child(viewport)
	_build_bay()


func _ready() -> void:
	Settings.changed.connect(_sync_quality)
	_sync_quality("gfx_preset")


## A SubViewport does not inherit changes to the main window. Follow the
## player's resolution and AA settings, including automatic preset changes.
## On the upper presets give small parts extra samples at inspection zoom.
func _sync_quality(key: String) -> void:
	if key not in ["gfx_preset", "render_scale", "msaa", "fxaa", "postfx"] or not is_inside_tree():
		return
	var window := get_tree().root
	var custom := int(Settings.get_value("gfx_preset")) == Settings.GFX_CUSTOM
	var inspection := not custom and PostFX.quality() in ["high", "ultra"]
	viewport.msaa_3d = Viewport.MSAA_4X if inspection else window.msaa_3d
	viewport.screen_space_aa = window.screen_space_aa
	viewport.scaling_3d_scale = window.scaling_3d_scale


func _build_bay() -> void:
	var root := Node3D.new()
	viewport.add_child(root)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.045, 0.05, 0.065)
	PostFX.apply(env, "interior")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.58, 0.63, 0.72)
	env.ambient_light_energy = 0.8
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.fog_enabled = true
	env.fog_light_color = Color(0.08, 0.09, 0.12)
	env.fog_density = 0.025
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)

	# A recessed service lift looking through to the shutter and tool bays.
	var steel := BayKit.steel(Color("48515a"))
	var amber := BayKit.painted(Color("cf7226"))
	var graphite := BayKit.painted(Color("232930"))
	var tube := BayKit.glow(Color("c2f3fc"), 3.2)
	var lamp := BayKit.glow(Color("ff932f"), 3.4)
	BayKit.bx(root, Vector3(34, 0.2, 32), Vector3(0, -0.1, 0), BayKit.floor_mat())
	BayKit.bx(root, Vector3(26, 15, 0.4), Vector3(0, 6, -7), BayKit.wall_mat())
	for j in 18:
		BayKit.bb(root, Vector3(6.2, 0.31, 0.17), Vector3(0, 0.165 + j * 0.32, -6.62), graphite)
	BayKit.bx(root, Vector3(6.2, 0.32, 0.12), Vector3(0, 0.23, -6.48), BayKit.hazard())
	var sign := BayKit.stencil(root, Vector3(0, 3.65, -6.49), "0 7", Color("768287"), 130, 0.016)
	sign.font = preload("res://art/barlow/BarlowCondensed-Black.ttf")
	for side in [-1, 1]:
		var x: float = 3.4 * side
		BayKit.ibeam(root, Vector3(x, 0, -6.3), 9, 0.54)
		BayKit.bb(root, Vector3(0.76, 1.4, 0.98), Vector3(x, 0.7, -6.2), amber)
		BayKit.bb(root, Vector3(0.19, 2.4, 0.22), Vector3(x, 3.3, -6.02), graphite)
		BayKit.bx(root, Vector3(0.08, 2.25, 0.06), Vector3(x, 3.3, -5.9), tube)
		for j in 4:
			var y := 3.8 + j * 0.24
			BayKit.rod(root, Vector3(x, y, -6), Vector3(10 * side, y, -6), 0.09, amber if j == 2 else steel)
		for j in 3:
			BayKit.cable(root, Vector3(x, 6.4, -5.9), Vector3(8 * side, 5.8, -4.4), 1.8 + 0.4 * j, 0.035, BayKit.rubber())
			BayKit.bb(root, Vector3(3, 0.14, 1), Vector3(5.6 * side, j * 1.04 + 0.1, -5.9), steel)
			for k in 2:
				var crate: Node3D = BayKit.crate_model(root, 0, 1.9)["root"]
				for piece in crate.find_children("*", "MeshInstance3D", true, false):
					var finish := piece.material_override as StandardMaterial3D
					if finish and finish.albedo_color.s > 0.35:
						piece.material_override = steel if j != 1 else graphite
				crate.position = Vector3((4.9 + k * 1.37) * side, j * 1.04 + 0.17, -5.88)
		for j in 2:
			BayKit.ibeam(root, Vector3((4.16 + j * 2.96) * side, 0, -5.42), 3.7, 0.18)
		BayKit.bx(root, Vector3(2.9, 0.06, 0.12), Vector3(5.64 * side, 3.47, -5.42), lamp)
		BayKit.cable(root, Vector3(3.0 * side, 0.08, -2.6), Vector3(x, 1.0, -6.1), 0.25, 0.054, BayKit.rubber())
		BayKit.bx(root, Vector3(0.14, 0.012, 15), Vector3(side * 2.65, 0.007, 0), amber)
		var back := OmniLight3D.new()
		back.position = Vector3(x, 2.9, -4.6)
		back.light_color = Color("80dbff") if side < 0 else Color("ff904f")
		back.light_energy = 4.2
		back.omni_range = 5
		root.add_child(back)

	# Baked reflections of the bay (lamps, hazard paint, tubes) for the
	# robot's paint and chrome and the turntable's diamond plate.
	if PostFX.quality() != "low":
		var probe := ReflectionProbe.new()
		probe.name = "BayProbe"
		probe.position = Vector3(0, 2.0, -1.0)
		probe.size = Vector3(20, 9, 14)
		probe.origin_offset = Vector3(0, 2.2, 0)   # capture from above the robot
		probe.box_projection = true
		probe.interior = true
		probe.update_mode = ReflectionProbe.UPDATE_ONCE
		probe.ambient_mode = ReflectionProbe.AMBIENT_ENVIRONMENT
		root.add_child(probe)

	turntable = Node3D.new()
	root.add_child(turntable)
	BayKit.mi(root, BayKit.cyl(2.27, 2.43, 0.2, 80), Vector3.UP * 0.1, graphite)
	BayKit.mi(root, BayKit.cyl(2.08, 2.12, 0.05, 80), Vector3.UP * 0.225, BayKit.diamond_plate())
	BayKit.mi(root, BayKit.torus(2.09, 2.14), Vector3.UP * 0.205, lamp)
	for i in 36:
		var a := i * TAU / 36.0
		var pos := Vector3(sin(a), 0, cos(a)) * 2.23
		BayKit.bb(root, Vector3(0.32, 0.05, 0.17), pos + Vector3.UP * 0.2, amber if i % 3 == 0 else steel, Vector3(0, a, 0))
		BayKit.mi(root, BayKit.cyl(0.034, 0.034, 0.028, 6), pos + Vector3.UP * 0.23, graphite)
	robot_holder = Node3D.new()
	robot_holder.position = Vector3(0, 0.25, 0)
	turntable.add_child(robot_holder)

	# Lights.
	var key := SpotLight3D.new()
	key.position = Vector3(3, 7, 5)
	key.look_at_from_position(key.position, Vector3(0, 1, 0))
	key.spot_range = 22
	key.spot_angle = 32
	key.light_energy = 7.5
	key.light_color = Color("fff1de")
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
	rim.light_energy = 5.5
	rim.omni_range = 10
	root.add_child(rim)
	var warm := OmniLight3D.new()
	warm.position = Vector3(3.5, 1.0, 2.0)
	warm.light_color = Color(1.0, 0.6, 0.25)
	warm.light_energy = 1.75
	warm.omni_range = 7
	root.add_child(warm)
	# A broad, cool bounce keeps the blade and wheel hubs readable as the
	# turntable rotates through the shadow of the key.
	var bounce := OmniLight3D.new()
	bounce.position = Vector3(-3.2, 1.6, 1.8)
	bounce.light_color = Color("c4e1ff")
	bounce.light_energy = 2.3
	bounce.omni_range = 6.5
	root.add_child(bounce)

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


## Close framing for the standalone starter inspection.
func frame_starter() -> void:
	# Leave room below the front tyres for the playtest controls.
	camera.v_offset = -0.23
	_yaw = PI + 0.61
	_dist = 4.02
	_dist_target = _dist
	_idle = 0.0
	_update_camera()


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
