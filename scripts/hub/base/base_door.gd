class_name HubBaseDoor
extends Node3D
## The Base's sliding double door (north wall, x -2..2). Two panels slide
## into the wall when the pilot comes within OPEN_DIST and slide shut once
## they are beyond CLOSE_DIST. A chime light over the frame flashes green
## when it opens and settles to amber when shut.

signal door_opened
signal door_closed

const POS := Vector3(0, 0, 12)
const OPEN_DIST := 3.4
const CLOSE_DIST := 4.3
const SPEED := 1.8            # open_amount per second
const PANEL_W := 2.0
const SLIDE := 1.95
const AMBER := Color(1.0, 0.62, 0.15)
const GREEN := Color(0.35, 1.0, 0.5)

var hub: Hub
var open_amount: float = 0.0
var want_open: bool = false
var panels: Array[StaticBody3D] = []
var chime_mat: StandardMaterial3D
var chime_light: OmniLight3D
var status_label: Label3D
var status_out: Label3D
var _chime_t: float = 0.0


func setup(p_hub: Hub, _room: Node3D) -> void:
	hub = p_hub
	position = POS
	var metal := Color(0.32, 0.34, 0.38)
	for side in [-1, 1]:
		var body := StaticBody3D.new()
		body.name = "PanelL" if side < 0 else "PanelR"
		body.position = Vector3(side * PANEL_W / 2, 2.0, 0)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(PANEL_W, 4.0, 0.14)
		cs.shape = bs
		body.add_child(cs)
		add_child(body)
		RobotBuilder.add_box(body, Vector3(PANEL_W, 4.0, 0.12), Vector3.ZERO, metal)
		# Meeting edge glow, a viewing slit and stencilled half-letters.
		RobotBuilder.add_box(body, Vector3(0.05, 3.6, 0.14), Vector3(-side * (PANEL_W / 2 - 0.04), 0, 0), HubUI.CYAN.darkened(0.2), true)
		for zf in [-1, 1]:
			RobotBuilder.add_box(body, Vector3(0.9, 0.12, 0.02), Vector3(-side * 0.35, 0.5, zf * 0.065), Color(0.08, 0.1, 0.12))
			RobotBuilder.add_box(body, Vector3(PANEL_W - 0.2, 0.06, 0.02), Vector3(0, -1.2, zf * 0.065), HubUI.ACCENT.darkened(0.3))
			var l := HubBaseKit.label(body, Vector3(-side * 0.45, -0.3, zf * 0.07), "BA" if (side < 0) == (zf > 0) else "SE", Color(0.75, 0.78, 0.82), 120, 0.006)
			if zf < 0:
				l.rotation.y = PI
		panels.append(body)
	# Frame and chime light bar.
	var frame := Color(0.12, 0.13, 0.15)
	for sx in [-2.08, 2.08]:
		RobotBuilder.add_box(self, Vector3(0.16, 4.1, 0.6), Vector3(sx, 2.05, 0), frame)
	RobotBuilder.add_box(self, Vector3(4.3, 0.16, 0.6), Vector3(0, 4.05, 0), frame)
	var bar := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.4, 0.07, 0.66)
	bar.mesh = bm
	bar.position = Vector3(0, 3.92, 0)
	chime_mat = HubBaseKit.glow_mat(AMBER, 1.5)
	bar.material_override = chime_mat
	add_child(bar)
	chime_light = Hub.light(self, Vector3(0, 3.6, 0.9), AMBER, 0.3, 4.0)
	chime_light.shadow_enabled = false
	status_label = HubBaseKit.label(self, Vector3(0, 3.65, 0.35), "SEALED", AMBER, 28, 0.004)
	status_out = HubBaseKit.label(self, Vector3(0, 3.65, -0.35), "SEALED", AMBER, 28, 0.004)
	status_out.rotation.y = PI
	# Floor sensor plate on both sides.
	for zf in [-1.0, 1.0]:
		RobotBuilder.add_box(self, Vector3(3.6, 0.012, 0.8), Vector3(0, 0.04, zf * 0.8), Color(0.18, 0.2, 0.22))
		RobotBuilder.add_box(self, Vector3(3.6, 0.014, 0.05), Vector3(0, 0.045, zf * 1.2), HubUI.CYAN.darkened(0.45), true)


func pilot_distance() -> float:
	if hub == null or hub.pilot == null:
		return INF
	var p := hub.pilot.global_position
	return Vector2(p.x - global_position.x, p.z - global_position.z).length()


func is_open() -> bool:
	return open_amount > 0.99


func is_closed() -> bool:
	return open_amount < 0.01


func _physics_process(delta: float) -> void:
	var d := pilot_distance()
	var was := want_open
	if d < OPEN_DIST:
		want_open = true
	elif d > CLOSE_DIST:
		want_open = false
	if want_open and not was:
		_chime_t = 1.0
		door_opened.emit()
	elif was and not want_open:
		door_closed.emit()
	open_amount = move_toward(open_amount, 1.0 if want_open else 0.0, SPEED * delta)
	var e := smoothstep(0.0, 1.0, open_amount)
	panels[0].position.x = -PANEL_W / 2 - SLIDE * e
	panels[1].position.x = PANEL_W / 2 + SLIDE * e
	# Chime: a bright green pulse on opening, steady green while open, amber when sealed.
	_chime_t = maxf(0.0, _chime_t - delta * 1.6)
	var c := AMBER.lerp(GREEN, e)
	var pulse := _chime_t * (0.6 + 0.4 * sin(_chime_t * 30.0))
	chime_mat.albedo_color = c
	chime_mat.emission = c
	chime_mat.emission_energy_multiplier = 1.5 + 4.0 * pulse
	chime_light.light_color = c
	chime_light.light_energy = 0.3 + 2.2 * pulse + 0.3 * e
	status_label.modulate = c
	status_label.text = "OPEN" if e > 0.5 else "SEALED"
	status_out.modulate = c
	status_out.text = "WELCOME" if e > 0.5 else "SEALED"
