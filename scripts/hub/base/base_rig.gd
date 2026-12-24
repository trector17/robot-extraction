class_name HubBaseRig
extends Node3D
## The link rig chair. Pressing E at it plays the sit-down: the camera
## cuts to a 3/4 view, the pilot walks to the chair, turns, sits (a seated
## clone of the PilotModel with posed leg/arm pivots), the halo lowers onto
## their head and the visor glows, the camera pushes from behind the chair
## into the visor in first person, a static burst fills the screen ("LINK
## ESTABLISHED") and GameState.request_scene("garage") fires.
## Esc before the link burst cancels: the pilot stands back up.

signal link_started
signal link_cancelled
signal linked

const STAND_SPOT := Vector3(0, 0, -0.95)   # rig-local, in front of the seat
const SEAT_SPOT := Vector3(0, -0.1, 0.02)
const WALK_SPEED := 2.4
const Motion := preload("res://scripts/hub/visual/district_motion.gd")
const T_TURN := 0.4
const T_SIT := 0.85
const T_PUSH := 1.9
const T_LINK := 1.15
const T_STAND := 0.5
const LEG_SIT := 1.45
const ARM_SIT := 0.6
const HALO_UP := 2.25
const HALO_DOWN := 1.64
const ACTIVE := ["walk", "turn", "sit", "push"]

const LINK_SHADER := """
shader_type canvas_item;
uniform float amount = 0.0;
uniform float flash = 0.0;
uniform float time_s = 0.0;
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void fragment() {
	vec2 uv = UV;
	float n = hash(floor(uv * vec2(320.0, 180.0)) + floor(time_s * 30.0));
	float scan = 0.5 + 0.5 * sin(uv.y * 900.0 + time_s * 40.0);
	float band = step(0.965, fract(uv.y * 3.0 - time_s * 2.5));
	vec3 cyan = vec3(0.35, 0.95, 1.0);
	float r = length((uv - 0.5) * vec2(1.78, 1.0));
	float ring = smoothstep(0.05, 0.0, abs(r - flash * 1.4));
	vec3 col = mix(vec3(n * 0.75), cyan * n, 0.6) * (0.55 + 0.45 * scan);
	col += cyan * band * 0.7 + cyan * ring * 1.6;
	col += vec3(1.0) * pow(max(0.0, 1.0 - flash * 1.6), 3.0) * 0.0;
	col = mix(col, cyan * 0.15, smoothstep(0.75, 1.0, flash) * 0.6);
	COLOR = vec4(col, amount * (0.6 + 0.4 * n));
}
"""

var hub: Hub
var state: String = "idle"
var speed: float = 1.0
## Tests: tidy up after the scene request instead of waiting to be freed.
var stay_after_link: bool = false
var clone: Node3D
var clone_parts: Dictionary = {}
var _figure: Motion        # the new pilot body standing in for the clone
var _art: Node
var halo: Node3D
var halo_mat: StandardMaterial3D
var rod: MeshInstance3D
var pad_mat: StandardMaterial3D
var sign: Label3D
var screen_labels: Array[Label3D] = []
var screen_mats: Array[StandardMaterial3D] = []
var overlay_layer: CanvasLayer
var overlay: ColorRect
var overlay_mat: ShaderMaterial
var link_label: Label
var link_sub: Label
var _t: float = 0.0
var _anim_t: float = 0.0
var _path: Array[Vector3] = []
var _yaw_from: float = 0.0
var _sit_from: Vector3
var _cam_from: Transform3D
var _visor_mats: Array[StandardMaterial3D] = []
var _visor_base: Array[float] = []
var _stand_from: Dictionary = {}
var _idle_t: float = 0.0


func setup(p_hub: Hub, _room: Node3D) -> void:
	hub = p_hub
	position = Hub.RIG_POS
	var frame := Color(0.15, 0.15, 0.17)
	var pad := Color(0.25, 0.27, 0.32)
	Hub.solid_box(self, Vector3(1.2, 0.5, 1.2), Vector3(0, 0.25, 0), frame)
	RobotBuilder.add_box(self, Vector3(1.0, 0.25, 1.0), Vector3(0, 0.62, 0), pad)
	# Low backrest (shoulder height) so the camera can push in over it.
	RobotBuilder.add_box(self, Vector3(1.0, 0.9, 0.25), Vector3(0, 1.1, 0.45), pad)
	RobotBuilder.add_box(self, Vector3(0.6, 0.22, 0.14), Vector3(0, 1.45, 0.36), pad.lightened(0.08))
	RobotBuilder.add_box(self, Vector3(1.02, 0.04, 0.27), Vector3(0, 1.0, 0.45), HubUI.CYAN.darkened(0.3), true)
	for sx in [-0.58, 0.58]:
		RobotBuilder.add_box(self, Vector3(0.16, 0.1, 0.8), Vector3(sx, 0.95, 0.05), frame)
		RobotBuilder.add_box(self, Vector3(0.1, 0.3, 0.1), Vector3(sx, 0.8, 0.3), frame)
		RobotBuilder.add_box(self, Vector3(0.1, 0.03, 0.3), Vector3(sx, 1.01, -0.2), HubUI.CYAN, true)
	# Mast up the right side, an arm over the seat and the halo housing.
	RobotBuilder.add_box(self, Vector3(0.12, 1.9, 0.12), Vector3(0.62, 1.55, 0.5), frame)
	RobotBuilder.add_box(self, Vector3(0.75, 0.1, 0.12), Vector3(0.3, 2.5, 0.5), frame)
	RobotBuilder.add_box(self, Vector3(0.5, 0.16, 0.6), Vector3(0, 2.5, 0.2), Color(0.12, 0.12, 0.14))
	RobotBuilder.add_box(self, Vector3(0.52, 0.04, 0.04), Vector3(0, 2.44, -0.1), HubUI.CYAN, true)
	# Cable bundle from the mast down to the base.
	RobotBuilder.add_strut(self, Vector3(0.62, 0.6, 0.6), Vector3(0.3, 0.1, 0.9), 0.05, Color(0.08, 0.08, 0.09))
	halo = Node3D.new()
	halo.position = Vector3(0, HALO_UP, 0.02)
	add_child(halo)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.19
	tm.outer_radius = 0.235
	ring.mesh = tm
	halo_mat = HubBaseKit.glow_mat(HubUI.CYAN, 1.2)
	ring.material_override = halo_mat
	halo.add_child(ring)
	rod = MeshInstance3D.new()
	var rb := BoxMesh.new()
	rb.size = Vector3(0.04, 1.0, 0.04)
	rod.mesh = rb
	rod.material_override = RobotBuilder.make_mat(Color(0.2, 0.2, 0.22))
	add_child(rod)
	_update_rod()
	# Floor pad ring.
	var padring := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.35
	cm.bottom_radius = 1.35
	cm.height = 0.02
	padring.mesh = cm
	padring.position = Vector3(0, 0.03, 0)
	pad_mat = HubBaseKit.glow_mat(HubUI.CYAN.darkened(0.6), 0.6)
	padring.material_override = pad_mat
	add_child(padring)
	RobotBuilder.add_cylinder(self, 1.2, 0.025, Vector3(0, 0.035, 0), Vector3.ZERO, Color(0.16, 0.17, 0.2))
	# Side monitors with status text.
	for i in 2:
		var sx := -1.6 if i == 0 else 1.6
		var scr := MeshInstance3D.new()
		var sb := BoxMesh.new()
		sb.size = Vector3(0.9, 0.6, 0.06)
		scr.mesh = sb
		scr.position = Vector3(sx, 1.6, -0.2)
		var sm := HubBaseKit.glow_mat(Color(0.03, 0.12, 0.16), 1.0)
		scr.material_override = sm
		add_child(scr)
		screen_mats.append(sm)
		RobotBuilder.add_box(self, Vector3(0.06, 1.3, 0.06), Vector3(sx, 0.65, -0.15), frame)
		RobotBuilder.add_box(self, Vector3(1.0, 0.7, 0.04), Vector3(sx, 1.6, -0.15), Color(0.08, 0.08, 0.1))
		var l := HubBaseKit.label(self, Vector3(sx, 1.6, -0.24), "", Color(0.6, 1.0, 1.0), 28, 0.003)
		l.rotation.y = PI   # read from the front (-Z side)
		screen_labels.append(l)
	sign = hub.add_sign("LINK RIG", Vector3(0, 3.0, 0.3), HubUI.CYAN, 40, self, true)
	var it := HubInteractable.make("Sit in the link rig (build and deploy)", func() -> void: hub._enter_rig(), 2.4)
	add_child(it)
	_build_overlay()
	_set_screens("LINK RIG\nSTANDBY", "PILOT\n" + String(HubState.profile.get("callsign", "")))


func _build_overlay() -> void:
	overlay_layer = CanvasLayer.new()
	overlay_layer.layer = 20
	add_child(overlay_layer)
	overlay = ColorRect.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = LINK_SHADER
	overlay_mat = ShaderMaterial.new()
	overlay_mat.shader = sh
	overlay.material = overlay_mat
	overlay.visible = false
	overlay_layer.add_child(overlay)
	link_label = HubUI.label("LINK ESTABLISHED", 64, HubUI.CYAN)
	link_label.set_anchors_preset(Control.PRESET_CENTER)
	link_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	link_label.offset_left = -500
	link_label.offset_right = 500
	link_label.offset_top = -50
	link_label.offset_bottom = 30
	link_label.pivot_offset = Vector2(500, 40)
	link_label.visible = false
	overlay_layer.add_child(link_label)
	link_sub = HubUI.label("", 20, Color(0.8, 0.95, 1.0))
	link_sub.set_anchors_preset(Control.PRESET_CENTER)
	link_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	link_sub.offset_left = -500
	link_sub.offset_right = 500
	link_sub.offset_top = 40
	link_sub.offset_bottom = 70
	link_sub.visible = false
	overlay_layer.add_child(link_sub)


func is_busy() -> bool:
	return state != "idle"


# ------------------------------------------------------------- sequence
## Starts the sit-down. Called by Hub._enter_rig().
func start() -> void:
	if state != "idle" or hub == null or hub.pilot == null:
		return
	var pilot := hub.pilot
	clone = Node3D.new()
	clone.name = "SeatedPilot"
	add_child(clone)
	clone_parts = PilotModel.build(clone, PilotModel.look_from_profile(HubState.profile))
	# The new pilot body takes the clone's place; the clone keeps all the
	# timing and stays posed (hidden) underneath.
	_art = hub.get_node_or_null("DistrictAssets")
	_figure = _art.call("dress_follower", clone, 1.6) if _art != null and _art.has_method("dress_follower") else null
	if _figure != null:
		_figure.sit_style = &"chair"
		clone.visible = false
	var lp := to_local(pilot.global_position)
	clone.position = Vector3(lp.x, 0, lp.z)
	clone.rotation.y = pilot.model_root.global_rotation.y - global_rotation.y
	_visor_mats.clear()
	_visor_base.clear()
	for mi in HubBaseKit.meshes_under(clone_parts["head"]):
		var m := mi.material_override as StandardMaterial3D
		if m and m.emission_enabled:
			_visor_mats.append(m)
			_visor_base.append(m.emission_energy_multiplier)
	# Route: around the chair if coming from behind it, then to the stand spot.
	_path.clear()
	if clone.position.z > -0.5:
		var sx := 1.0 if clone.position.x >= 0.0 else -1.0
		_path.append(Vector3(sx * 2.5, 0, clone.position.z))
		_path.append(Vector3(sx * 2.5, 0, -1.4))
	_path.append(STAND_SPOT)
	state = "walk"
	_t = 0.0
	sign.visible = false
	hub.focus_view(self, _side_view(), "Esc  stand up", _on_focus_exit, 0.9)
	_set_screens("HANDSHAKE\n...", "PILOT\n" + String(HubState.profile.get("callsign", "")))
	link_started.emit()


func _side_view() -> Transform3D:
	return Hub.view(to_global(Vector3(2.7, 2.1, -3.4)), to_global(Vector3(0, 1.05, -0.3)))


func _on_focus_exit() -> void:
	if state in ACTIVE:
		cancel()
	elif state == "link" or state == "done":
		_cleanup()
		state = "idle"


## Stands the pilot back up (Esc during the sit-down).
func cancel() -> void:
	if not state in ACTIVE:
		return
	var was := state
	var seated := was == "sit" or was == "push"
	_stand_from = {
		"pos": clone.position,
		"legs": (clone_parts["leg_l"] as Node3D).rotation.x,
		"arms": (clone_parts["arm_l"] as Node3D).rotation.x,
		"halo": halo.position.y,
		"seated": seated,
	}
	_set_head(true)
	halo.visible = true
	rod.visible = true
	state = "standup"
	_t = 0.0
	var pilot := hub.pilot
	var spot := STAND_SPOT + Vector3(0, 0, -0.1) if seated or was == "turn" else Vector3(clone.position.x, 0, clone.position.z)
	pilot.global_position = to_global(spot)
	pilot.velocity = Vector3.ZERO
	pilot.model_root.rotation.y = clone.rotation.y + global_rotation.y
	if hub.is_focused() and hub.focus_owner == self:
		hub.end_focus()
	_set_screens("LINK RIG\nABORTED", "PILOT\n" + String(HubState.profile.get("callsign", "")))
	link_cancelled.emit()


func _unhandled_input(event: InputEvent) -> void:
	# The burst is past the point of no return: swallow Esc.
	if (state == "link" or state == "done") and event.is_action_pressed("release_mouse"):
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_idle_t += delta
	if state == "idle":
		pad_mat.emission_energy_multiplier = 0.5 + 0.25 * sin(_idle_t * 1.7)
		return
	var dt := delta * speed
	_t += dt
	match state:
		"walk":
			_step_walk(dt)
		"turn":
			var k := smoothstep(0.0, 1.0, _t / T_TURN)
			clone.rotation.y = lerp_angle(_yaw_from, 0.0, k)
			PilotModel.animate(clone_parts, _anim_t, 0.0)
			if _t >= T_TURN:
				state = "sit"
				_t = 0.0
				_sit_from = clone.position
		"sit":
			var k := smoothstep(0.0, 1.0, minf(1.0, _t / T_SIT))
			clone.position = _sit_from.lerp(SEAT_SPOT, k)
			_pose(k * LEG_SIT, k * ARM_SIT)
			halo.position.y = lerpf(HALO_UP, HALO_DOWN, smoothstep(0.3, 1.0, _t / T_SIT))
			_update_rod()
			_glow(k)
			_set_screens("SYNC %d%%" % int(k * 60.0), "VISOR\nPAIRING")
			if _t >= T_SIT:
				state = "push"
				_t = 0.0
				_cam_from = hub.focus_cam.global_transform
		"push":
			var k := minf(1.0, _t / T_PUSH)
			_glow(1.0 + k * 0.6)
			_set_screens("SYNC %d%%" % int(60.0 + k * 39.0), "VISOR\nLOCKED")
			hub.move_focus(push_camera(k), 0.0, lerpf(60.0, 44.0, smoothstep(0.55, 1.0, k)))
			var inside := k > 0.78
			_set_head(not inside)
			halo.visible = not inside
			rod.visible = not inside
			if k >= 1.0:
				state = "link"
				_t = 0.0
				overlay.visible = true
				link_label.visible = true
				link_sub.visible = true
				hub.set_hint("")
				link_sub.text = "pilot %s  >>  rig  >>  garage console" % String(HubState.profile.get("callsign", "")).to_lower()
		"link":
			var k := minf(1.0, _t / T_LINK)
			overlay_mat.set_shader_parameter("amount", minf(1.0, k * 3.0))
			overlay_mat.set_shader_parameter("flash", k)
			overlay_mat.set_shader_parameter("time_s", _idle_t)
			link_label.scale = Vector2.ONE * (1.0 + 0.08 * sin(k * 20.0) * (1.0 - k))
			link_label.modulate.a = minf(1.0, k * 4.0)
			_set_screens("LINKED", "LINKED")
			if _t >= T_LINK:
				_finish_link()
		"standup":
			var k := smoothstep(0.0, 1.0, minf(1.0, _t / T_STAND))
			var legs: float = _stand_from["legs"]
			var arms: float = _stand_from["arms"]
			_pose(lerpf(legs, 0.0, k), lerpf(arms, 0.0, k))
			if bool(_stand_from["seated"]):
				clone.position = (_stand_from["pos"] as Vector3).lerp(STAND_SPOT + Vector3(0, 0, -0.1), k)
			halo.position.y = lerpf(float(_stand_from["halo"]), HALO_UP, k)
			_update_rod()
			_glow(1.0 - k)
			if _t >= T_STAND and not hub.is_focused():
				_cleanup()
				state = "idle"


func _step_walk(dt: float) -> void:
	if _path.is_empty():
		state = "turn"
		_t = 0.0
		_yaw_from = clone.rotation.y
		return
	var target: Vector3 = _path[0]
	var to := target - clone.position
	to.y = 0.0
	var step := WALK_SPEED * dt
	if to.length() <= step:
		clone.position = target
		_path.remove_at(0)
	else:
		var dir := to.normalized()
		clone.position += dir * step
		clone.rotation.y = lerp_angle(clone.rotation.y, atan2(-dir.x, -dir.z), clampf(dt * 10.0, 0.0, 1.0))
	_anim_t += dt * (WALK_SPEED / 4.2)
	PilotModel.animate(clone_parts, _anim_t, 0.7)


## Camera for push progress k (0..1): 3/4 view -> high behind the chair ->
## over the backrest -> into the visor, looking ahead at the screens.
func push_camera(k: float) -> Transform3D:
	var head := to_global(Vector3(0, 1.6, 0.0))
	var behind := Hub.view(to_global(Vector3(0.0, 2.3, 1.7)), head)
	var over := Hub.view(to_global(Vector3(0.0, 2.2, 0.62)), to_global(Vector3(0, 1.62, -0.1)))
	var eye := Hub.view(to_global(Vector3(0.0, 1.63, -0.2)), to_global(Vector3(0, 1.5, -4.0)))
	if k < 0.42:
		return _cam_from.interpolate_with(behind, smoothstep(0.0, 1.0, k / 0.42))
	if k < 0.72:
		return behind.interpolate_with(over, smoothstep(0.0, 1.0, (k - 0.42) / 0.3))
	var u := (k - 0.72) / 0.28
	return over.interpolate_with(eye, u * u * (2.0 - u))


func _finish_link() -> void:
	state = "done"
	HubState.bump_stat("rig_links")
	GameState.request_scene("garage")
	linked.emit()
	if stay_after_link:
		hub.end_focus(0.0)   # runs _on_focus_exit -> _cleanup


func _set_head(shown: bool) -> void:
	(clone_parts["head"] as Node3D).visible = shown
	if _figure != null:
		_figure.head_hidden = not shown


func _pose(legs: float, arms: float) -> void:
	if _figure != null:
		_figure.sit = clampf(legs / LEG_SIT, 0.0, 1.0)
	for k in ["leg_l", "leg_r"]:
		(clone_parts[k] as Node3D).rotation.x = legs
	for k in ["arm_l", "arm_r"]:
		(clone_parts[k] as Node3D).rotation.x = arms
	(clone_parts["arm_l"] as Node3D).rotation.z = -arms * 0.25
	(clone_parts["arm_r"] as Node3D).rotation.z = arms * 0.25


func _glow(k: float) -> void:
	for i in _visor_mats.size():
		_visor_mats[i].emission_energy_multiplier = _visor_base[i] * (1.0 + 2.5 * k)
	halo_mat.emission_energy_multiplier = 1.2 + 4.5 * k
	pad_mat.emission_energy_multiplier = 0.6 + 3.0 * k
	for sm in screen_mats:
		sm.emission_energy_multiplier = 1.0 + 1.5 * k


func visor_energy() -> float:
	return _visor_mats[0].emission_energy_multiplier if not _visor_mats.is_empty() else halo_mat.emission_energy_multiplier


func _update_rod() -> void:
	var top := 2.42
	var bottom := halo.position.y + 0.02
	rod.scale = Vector3(1, maxf(0.01, top - bottom), 1)
	rod.position = Vector3(0.2, (top + bottom) / 2, 0.02)


func _set_screens(left: String, right: String) -> void:
	if screen_labels.size() == 2:
		screen_labels[0].text = left
		screen_labels[1].text = right


func _cleanup() -> void:
	sign.visible = true
	if _figure != null and is_instance_valid(_art):
		_art.call("release_follower", _figure)
	_figure = null
	_art = null
	if clone and is_instance_valid(clone):
		clone.queue_free()
	clone = null
	clone_parts = {}
	_visor_mats.clear()
	_visor_base.clear()
	halo.visible = true
	rod.visible = true
	halo.position.y = HALO_UP
	_update_rod()
	_glow(0.0)
	overlay.visible = false
	link_label.visible = false
	link_sub.visible = false
	overlay_mat.set_shader_parameter("amount", 0.0)
	_set_screens("LINK RIG\nSTANDBY", "PILOT\n" + String(HubState.profile.get("callsign", "")))
