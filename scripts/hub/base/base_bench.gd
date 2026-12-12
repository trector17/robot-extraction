class_name HubBaseBench
extends Node3D
## The side-project corner of the home Workbench (scripts/home/stations/
## workbench.gd builds the bench itself, the crate vice and the tool
## pegboard). It sits on the right end of the bench top and only shows once
## the Workbench station is built. Click the welding torch (or the project
## itself) to tinker: sparks fly and the little side project, a pocket
## drone, gains a part. After STAGES tinkers it is finished: its eye lights
## up and it hovers when clicked. The wrench spins, the desk lamp toggles.
## Progress persists in HubState.stats. start() focuses just this corner;
## the Workbench's own focus view covers it too.

signal tinkered(stage: int)

## Offset of this corner along the workbench (station-local x).
const BENCH_OFFSET := Vector3(1.45, 0, 0.0)
const STAT := "bench_tinker"
const STAGES := 6
const COOLDOWN := 0.45

var hub: Hub
var top_y: float = 0.95
var project: Node3D
var stage_nodes: Array[Node3D] = []
var torch: Node3D
var torch_click: HubClickable
var project_click: HubClickable
var wrench: Node3D
var lamp_head_mat: StandardMaterial3D
var lamp_on: bool = true
var progress_label: Label3D
var drone_eye_mat: StandardMaterial3D
var _cool: float = 0.0
var _t: float = 0.0
var _hover_t: float = 0.0
var _rotors: Array[Node3D] = []
var _torch_home := Vector3(-0.42, 0.0, 0.18)


func setup(p_hub: Hub, _room: Node3D) -> void:
	hub = p_hub
	var bay: Dictionary = HomeQuarters.BAYS["workbench"]
	var rot := float(bay.get("rot", PI))
	position = (bay["pos"] as Vector3) + Basis(Vector3.UP, rot) * BENCH_OFFSET
	rotation.y = rot   # local +Z faces into the room
	_torch_home.y = top_y + 0.03
	var dark := HomeKit.metal("dark")
	# Desk lamp: weighted base, two-section arm with a spring, emissive head (no extra light).
	var lx := 0.45
	HomeKit.cyl(self, 0.075, 0.025, Vector3(lx, top_y + 0.013, -0.25), dark)
	HomeKit.strut(self, Vector3(lx, top_y, -0.25), Vector3(lx - 0.08, top_y + 0.45, -0.15), 0.022, HomeKit.chrome())
	HomeKit.strut(self, Vector3(lx - 0.08, top_y + 0.45, -0.15), Vector3(lx - 0.28, top_y + 0.5, 0.0), 0.02, HomeKit.chrome())
	HomeKit.sphere(self, 0.022, Vector3(lx - 0.08, top_y + 0.45, -0.15), dark)
	var head := HomeKit.cone(self, 0.085, 0.035, 0.11, Vector3(lx - 0.3, top_y + 0.46, 0.02), HomeKit.paint(Color(0.85, 0.3, 0.18), 0.35))
	lamp_head_mat = HubBaseKit.glow_mat(Color(1.0, 0.9, 0.6), 2.5)
	HomeKit.cyl(self, 0.07, 0.005, Vector3(lx - 0.3, top_y + 0.402, 0.02), lamp_head_mat)
	var lamp_click := HubClickable.make(self, Vector3(0.22, 0.2, 0.22), Vector3(lx - 0.3, top_y + 0.46, 0.02), "Desk lamp", func(_b: int, _p: Vector3) -> void: toggle_lamp())
	lamp_click.highlight = head
	# Welding torch with its hose, resting in a little cradle.
	torch = Node3D.new()
	torch.position = _torch_home
	torch.rotation.y = 0.5
	add_child(torch)
	var grip := HomeKit.cyl(torch, 0.022, 0.18, Vector3.ZERO, HomeKit.rubber(Color(0.15, 0.15, 0.17)), Vector3(0, 0, PI / 2))
	HomeKit.cyl(torch, 0.011, 0.1, Vector3(0.13, 0.0, 0), HomeKit.metal("brass"), Vector3(0, 0, PI / 2))
	HomeKit.box(torch, Vector3(0.018, 0.018, 0.018), Vector3(0.19, 0.0, 0), HomeKit.glow(HubUI.CYAN, 3.0))
	HomeKit.strut(self, _torch_home + Vector3(-0.1, -0.01, -0.04), Vector3(-0.58, top_y - 0.25, -0.38), 0.018, HomeKit.rubber())
	torch_click = HubClickable.make(torch, Vector3(0.3, 0.1, 0.1), Vector3(0.04, 0, 0), "Weld (tinker)", func(_b: int, _p: Vector3) -> void: tinker())
	torch_click.highlight = grip
	# Wrench.
	wrench = Node3D.new()
	wrench.position = Vector3(-0.12, top_y + 0.012, 0.3)
	add_child(wrench)
	var shaft := HomeKit.box(wrench, Vector3(0.22, 0.012, 0.03), Vector3.ZERO, HomeKit.chrome())
	HomeKit.box(wrench, Vector3(0.045, 0.014, 0.06), Vector3(0.12, 0, 0), HomeKit.chrome())
	var wc := HubClickable.make(wrench, Vector3(0.28, 0.06, 0.1), Vector3.ZERO, "Wrench", func(_b: int, _p: Vector3) -> void: spin_wrench())
	wc.highlight = shaft
	# Scattered bolts and a magnetic parts tray.
	HomeKit.box(self, Vector3(0.16, 0.025, 0.1), Vector3(0.38, top_y + 0.012, 0.3), HomeKit.paint(Color(0.2, 0.35, 0.6)))
	var bolts: Array = []
	for i in 7:
		bolts.append(Vector3(0.32 + (i % 4) * 0.035, top_y + 0.03, 0.28 + int(i / 4.0) * 0.035))
	HomeKit.rivets(self, bolts, 0.009, HomeKit.metal("steel"), Vector3.UP)
	# The side project on a cutting mat with a printed grid.
	var matm := HomeKit.paint(Color(0.12, 0.3, 0.24), 0.8)
	HomeKit.box(self, Vector3(0.5, 0.006, 0.4), Vector3(0.0, top_y + 0.003, 0.05), matm)
	for i in 5:
		HomeKit.box(self, Vector3(0.004, 0.002, 0.38), Vector3(-0.2 + i * 0.1, top_y + 0.007, 0.05), HomeKit.glow(Color(0.5, 0.8, 0.6), 0.2))
	project = Node3D.new()
	project.position = Vector3(0.0, top_y + 0.01, 0.05)
	add_child(project)
	_build_project()
	project_click = HubClickable.make(self, Vector3(0.45, 0.3, 0.4), Vector3(0.0, top_y + 0.15, 0.05), "", func(_b: int, _p: Vector3) -> void: _on_project_click())
	progress_label = HubBaseKit.label(self, Vector3(0.0, top_y + 0.42, -0.1), "", HubUI.CYAN, 24, 0.0018)
	progress_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_apply_stage()
	HomeBase.events.changed.connect(_sync_built)
	_sync_built()


func _exit_tree() -> void:
	if HomeBase.events.changed.is_connected(_sync_built):
		HomeBase.events.changed.disconnect(_sync_built)


## The corner only exists on a built Workbench.
func _sync_built() -> void:
	var on := HomeBase.is_built("workbench")
	visible = on
	for c in find_children("*", "HubClickable", true, false):
		(c as HubClickable).enabled = on
	if not on:
		_reset_project_pos()


func _reset_project_pos() -> void:
	if project:
		project.position.y = top_y + 0.01


func _build_project() -> void:
	var dark := Color(0.2, 0.21, 0.24)
	var accent := HubUI.ACCENT
	# Stage 1: cross frame
	var s1 := Node3D.new()
	RobotBuilder.add_box(s1, Vector3(0.34, 0.025, 0.03), Vector3(0, 0.06, 0), dark).rotation.y = PI / 4
	RobotBuilder.add_box(s1, Vector3(0.34, 0.025, 0.03), Vector3(0, 0.06, 0), dark).rotation.y = -PI / 4
	# Stage 2: body pod
	var s2 := Node3D.new()
	RobotBuilder.add_box(s2, Vector3(0.12, 0.06, 0.14), Vector3(0, 0.09, 0), accent)
	# Stages 3-4: rotors (two each)
	var s3 := Node3D.new()
	var s4 := Node3D.new()
	for i in 4:
		var a := PI / 4 + i * PI / 2
		var r := Node3D.new()
		r.position = Vector3(cos(a) * 0.12, 0.085, sin(a) * 0.12)
		RobotBuilder.add_cylinder(r, 0.012, 0.03, Vector3.ZERO, Vector3.ZERO, dark)
		RobotBuilder.add_box(r, Vector3(0.11, 0.004, 0.018), Vector3(0, 0.017, 0), Color(0.75, 0.75, 0.78))
		(s3 if i < 2 else s4).add_child(r)
		_rotors.append(r)
	# Stage 5: battery + antenna
	var s5 := Node3D.new()
	RobotBuilder.add_box(s5, Vector3(0.08, 0.03, 0.06), Vector3(0, 0.045, 0), Color(0.3, 0.6, 0.35))
	RobotBuilder.add_box(s5, Vector3(0.006, 0.08, 0.006), Vector3(0.03, 0.15, 0.05), dark)
	# Stage 6: the eye
	var s6 := Node3D.new()
	var eye := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.022
	sm.height = 0.044
	eye.mesh = sm
	eye.position = Vector3(0, 0.09, 0.075)
	drone_eye_mat = HubBaseKit.glow_mat(HubUI.CYAN, 3.0)
	eye.material_override = drone_eye_mat
	s6.add_child(eye)
	for s in [s1, s2, s3, s4, s5, s6]:
		project.add_child(s)
		stage_nodes.append(s)


func stage() -> int:
	return clampi(int(HubState.stats.get(STAT, 0)), 0, STAGES)


func is_finished() -> bool:
	return stage() >= STAGES


func _apply_stage() -> void:
	var s := stage()
	for i in stage_nodes.size():
		stage_nodes[i].visible = i < s
	if is_finished():
		progress_label.text = "POCKET DRONE  complete"
		project_click.tooltip = "Fly the pocket drone"
	else:
		progress_label.text = "POCKET DRONE  %d / %d" % [s, STAGES]
		project_click.tooltip = "Work on the pocket drone"


func start() -> void:
	if hub.is_focused():
		return
	hub.focus_view(self, Hub.view(to_global(Vector3(0.0, 1.6, 0.95)), to_global(Vector3(0.0, top_y, 0.0))),
		"Click the torch to tinker   E  tinker   Click the lamp or wrench   Esc  back", Callable(), 0.8)


func _unhandled_input(event: InputEvent) -> void:
	if hub == null or hub.focus_owner != self:
		return
	if event.is_action_pressed("interact") or (event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_SPACE):
		get_viewport().set_input_as_handled()
		_on_project_click()


func _on_project_click() -> void:
	if is_finished():
		fly_drone()
	else:
		tinker()


## One unit of work: sparks, and the project gains its next part.
func tinker() -> bool:
	if _cool > 0.0:
		return false
	_cool = COOLDOWN
	var tw := torch.create_tween()
	tw.tween_property(torch, "position", Vector3(0.0, top_y + 0.12, 0.08), 0.12)
	tw.tween_property(torch, "position", _torch_home, 0.3).set_delay(0.15)
	HubBaseKit.sparks(self, project.position + Vector3(0, 0.08, 0))
	if is_finished():
		HubFX.float_text(self, project.position + Vector3(0, 0.3, 0), "polished", HubUI.CYAN, 28, 0.2, 1.0)
		return true
	HubState.bump_stat(STAT)
	_apply_stage()
	var s := stage()
	var names := ["frame tacked", "pod welded", "rotors 1-2", "rotors 3-4", "battery in", "eye online!"]
	HubFX.float_text(self, project.position + Vector3(-0.2, 0.22, 0.1), names[s - 1], HubUI.ACCENT if s < STAGES else HubUI.GOOD, 26, 0.25, 1.3)
	if s >= STAGES:
		hub.announce("Pocket drone complete", 2.0, HubUI.GOOD)
		HubState.save_game()
	tinkered.emit(s)
	return true


func fly_drone() -> void:
	if _hover_t > 0.0:
		return
	_hover_t = 2.6
	HubFX.float_text(self, project.position + Vector3(0, 0.45, 0), "bzzzt", HubUI.CYAN, 28, 0.2, 1.0)


func spin_wrench() -> void:
	var tw := wrench.create_tween()
	tw.tween_property(wrench, "rotation:y", wrench.rotation.y + TAU, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	HubFX.float_text(self, wrench.position + Vector3(0, 0.2, 0), "clank", Color(0.85, 0.85, 0.9), 26, 0.15, 0.8)


func toggle_lamp() -> void:
	lamp_on = not lamp_on
	lamp_head_mat.emission_energy_multiplier = 2.5 if lamp_on else 0.0
	lamp_head_mat.albedo_color = Color(1.0, 0.9, 0.6) if lamp_on else Color(0.4, 0.38, 0.32)


func _process(delta: float) -> void:
	_t += delta
	_cool = maxf(0.0, _cool - delta)
	if is_finished():
		drone_eye_mat.emission_energy_multiplier = 2.0 + 1.0 * sin(_t * 3.0)
	if _hover_t > 0.0:
		_hover_t = maxf(0.0, _hover_t - delta)
		var k := sin((1.0 - _hover_t / 2.6) * PI)
		project.position.y = top_y + 0.01 + 0.25 * k
		project.rotation.y += delta * 2.0 * k
		for r in _rotors:
			r.rotation.y += delta * 40.0
	elif project.position.y != top_y + 0.01:
		project.position.y = top_y + 0.01
