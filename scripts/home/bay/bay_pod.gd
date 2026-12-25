class_name BayPod
extends Node3D
## One public link pod in the Pilot Bay: a reclined chair under a hinged
## hood visor, fed by cable bundles from the tray on the wall behind it.
## The seat faces -Z (local). NPC pilots occupy some pods (hood down, visor
## glowing, "IN USE"). On a free pod, E plays a short sit-down: the camera
## swings to a 3/4 view, your pilot settles into the chair, the hood lowers,
## the camera pushes into the visor, a static flash reads LINK ESTABLISHED
## and the mech bay opens (the module's request_scene, hookable in tests).
## Esc before the flash stands you back up.

signal linked

const Pieces := preload("res://scripts/hub/visual/pilot_pieces.gd")
const Motion := preload("res://scripts/hub/visual/district_motion.gd")

const T_SEAT := 0.9
const T_HOOD := 0.6
const T_PUSH := 1.3
const T_LINK := 0.9
const ACTIVE := ["seat", "hood", "push"]
const HIP := Vector3(0, 0.74, 0.12)     # pivot the seated figure leans around
const LEAN := 0.42                       # backrest recline (rad)
const LEG_POSE := 1.18
const ARM_POSE := 0.35
const LEG_DROP := 0.15                   # the recline lifts the legs; lay them on the rest
const HOOD_PIVOT := Vector3(0, 2.32, 0.98)
const HOOD_UP := 0.95                    # hood raised (rad about X)
const STAND_SPOT := Vector3(0, 0, -1.75)

var module: Node3D          # the pilot_bay module (request_scene, show_link)
var hub: Hub
var number: int = 1
var occupied: bool = false  # an NPC pilot is linked in
var state: String = "idle"
var speed: float = 1.0
var interact: HubInteractable
var hood: Node3D
var visor_mat: StandardMaterial3D
var lamp_mat: StandardMaterial3D
var status_label: Label3D
var screen_label: Label3D
var hip: Node3D
var figure: Node3D
var figure_parts: Dictionary = {}
var _motion: Motion = null   # drives the player's assembled pilot (no figure_parts then)
var npc_name: String = ""
var _hood_from: float = HOOD_UP
var _hood_to: float = HOOD_UP
var _hood_t: float = 1.0
var _t: float = 0.0
var _idle_t: float = 0.0
var _seat_from: Vector3
var _yaw_from: float = 0.0
var _cam_from: Transform3D


func setup(p_module: Node3D, p_hub: Hub, p_number: int) -> void:
	module = p_module
	hub = p_hub
	number = p_number
	name = "Pod%d" % number
	_build()
	interact = HubInteractable.make("Link in at pod %d (build and deploy)" % number, start, 1.5)
	interact.position = STAND_SPOT + Vector3(0, 0, 0.25)
	interact.locked_reason = func() -> String: return "Pod %d  IN USE" % number if occupied or state != "idle" else ""
	add_child(interact)
	_refresh_status()


# ------------------------------------------------------------- building
func _build() -> void:
	var dark := BayKit.steel(Color(0.16, 0.17, 0.19), 0.45)
	var blue := BayKit.painted(BayKit.BAY_BLUE)
	var trim := BayKit.steel(Color(0.5, 0.52, 0.56), 0.3)
	var leather := BayKit.leather(Color(0.3, 0.1, 0.08))
	# Plinth + front step.
	BayKit.solid(self, Vector3(1.7, 0.22, 2.5), Vector3(0, 0.11, 0.15), dark, 0.04)
	BayKit.bx(self, Vector3(1.66, 0.05, 0.02), Vector3(0, 0.16, -1.105), BayKit.hazard())
	BayKit.bb(self, Vector3(1.3, 0.035, 0.55), Vector3(0, 0.018, -1.42), BayKit.diamond_plate(), Vector3.ZERO, 0.01)
	BayKit.stencil(self, Vector3(0, 0.04, -1.42), "%02d" % number, Color(0.95, 0.75, 0.2, 0.9), 96, 0.004, Vector3(-PI / 2, PI, 0))
	BayKit.bx(self, Vector3(1.72, 0.02, 0.02), Vector3(0, 0.222, -1.1), BayKit.glow(HubUI.CYAN, 1.4))
	# Seat pedestal, pan, backrest, headrest, leg rest.
	BayKit.mi(self, BayKit.cyl(0.16, 0.22, 0.36), Vector3(0, 0.4, 0.1), trim)
	BayKit.mi(self, BayKit.cyl(0.24, 0.24, 0.04), Vector3(0, 0.58, 0.1), dark)
	BayKit.bb(self, Vector3(0.66, 0.13, 0.64), Vector3(0, 0.63, 0.06), leather, Vector3(-0.06, 0, 0), 0.05)
	var back := Node3D.new()
	back.position = Vector3(0, 0.66, 0.36)
	back.rotation.x = LEAN
	add_child(back)
	BayKit.bb(back, Vector3(0.66, 1.0, 0.14), Vector3(0, 0.52, 0.04), leather, Vector3.ZERO, 0.05)
	BayKit.bb(back, Vector3(0.7, 1.04, 0.06), Vector3(0, 0.52, 0.13), dark, Vector3.ZERO, 0.02)
	BayKit.bb(back, Vector3(0.36, 0.2, 0.14), Vector3(0, 1.12, 0.0), leather, Vector3.ZERO, 0.05)
	BayKit.bx(back, Vector3(0.02, 0.9, 0.02), Vector3(-0.34, 0.52, -0.02), BayKit.glow(HubUI.CYAN, 1.0))
	BayKit.bx(back, Vector3(0.02, 0.9, 0.02), Vector3(0.34, 0.52, -0.02), BayKit.glow(HubUI.CYAN, 1.0))
	var legrest := Node3D.new()
	legrest.position = Vector3(0, 0.62, -0.26)
	legrest.rotation.x = -0.12
	add_child(legrest)
	BayKit.bb(legrest, Vector3(0.58, 0.1, 0.62), Vector3(0, 0, -0.3), leather, Vector3.ZERO, 0.04)
	BayKit.bb(legrest, Vector3(0.62, 0.05, 0.08), Vector3(0, -0.02, -0.62), trim, Vector3.ZERO, 0.015)
	BayKit.rod(self, Vector3(0, 0.25, -0.5), Vector3(0, 0.56, -0.7), 0.03, trim)
	# Armrests with a control pad.
	for sx in [-1.0, 1.0]:
		BayKit.rod(self, Vector3(sx * 0.42, 0.55, 0.1), Vector3(sx * 0.42, 0.84, 0.1), 0.025, trim)
		BayKit.bb(self, Vector3(0.12, 0.07, 0.52), Vector3(sx * 0.42, 0.87, 0.02), leather, Vector3.ZERO, 0.03)
	BayKit.bb(self, Vector3(0.14, 0.03, 0.2), Vector3(0.42, 0.915, -0.12), dark, Vector3.ZERO, 0.01)
	for i in 3:
		BayKit.bx(self, Vector3(0.025, 0.012, 0.025), Vector3(0.39 + i * 0.03, 0.935, -0.16), BayKit.glow([HubUI.GOOD, HubUI.ACCENT, HubUI.CYAN][i], 2.5))
	BayKit.bx(self, Vector3(0.1, 0.01, 0.06), Vector3(0.42, 0.935, -0.07), BayKit.glow(HubUI.CYAN.darkened(0.3), 1.5))
	# Rear column with the pod number and status lamp.
	BayKit.bb(self, Vector3(0.32, 2.3, 0.3), Vector3(0, 1.37, 1.05), blue, Vector3.ZERO, 0.04)
	BayKit.bb(self, Vector3(0.36, 0.1, 0.34), Vector3(0, 0.27, 1.05), trim, Vector3.ZERO, 0.02)
	BayKit.bb(self, Vector3(0.26, 0.34, 0.03), Vector3(0, 1.95, 0.885), BayKit.steel(Color(0.08, 0.08, 0.09), 0.3), Vector3.ZERO, 0.01)
	var num := BayKit.label(self, Vector3(0, 1.95, 0.868), "%02d" % number, Color(1.0, 0.8, 0.35), 72, 0.003, PI, 4)
	num.modulate = Color(1.0, 0.82, 0.4)
	var pts: Array = []
	for y in [0.5, 0.9, 1.3, 1.7, 2.3]:
		for sx2 in [-0.12, 0.12]:
			pts.append(Vector3(sx2, y, 0.895))
	BayKit.rivets(self, pts, 0.012, BayKit.chrome(), Vector3.FORWARD)
	lamp_mat = BayKit.glow_own(HubUI.GOOD, 2.5)
	BayKit.mi(self, BayKit.sphere(0.06), Vector3(0, 2.56, 1.05), lamp_mat)
	BayKit.mi(self, BayKit.cyl(0.075, 0.075, 0.05), Vector3(0, 2.5, 1.05), trim)
	status_label = BayKit.label(self, Vector3(0, 2.82, 1.05), "FREE", HubUI.GOOD, 44, 0.004, PI)
	# Side monitor on a little arm.
	BayKit.rod(self, Vector3(0.17, 1.6, 1.0), Vector3(0.78, 1.45, 0.4), 0.02, trim)
	BayKit.bb(self, Vector3(0.46, 0.3, 0.04), Vector3(0.8, 1.42, 0.38), dark, Vector3(0, PI + 0.5, 0), 0.012)
	var scr := BayKit.bx(self, Vector3(0.4, 0.24, 0.005), Vector3(0.79, 1.42, 0.36), BayKit.glow(Color(0.02, 0.1, 0.13), 1.0), Vector3(0, PI + 0.5, 0))
	scr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	screen_label = BayKit.label(self, Vector3(0.785, 1.42, 0.35), "", Color(0.6, 1.0, 1.0), 22, 0.0028, 0.5, 4)
	screen_label.rotation.y = PI + 0.5   # Label3D reads from +Z: turn it to the walkway
	# Hood: arm from the column top, shell over the head, glowing visor ring.
	hood = Node3D.new()
	hood.position = HOOD_PIVOT
	hood.rotation.x = HOOD_UP
	add_child(hood)
	BayKit.bb(self, Vector3(0.4, 0.2, 0.36), HOOD_PIVOT + Vector3(0, 0, 0.04), blue, Vector3.ZERO, 0.04)
	BayKit.mi(self, BayKit.cyl(0.08, 0.08, 0.46), HOOD_PIVOT, trim, Vector3(0, 0, PI / 2))
	var tip := Vector3(0, -0.62, -0.56)
	BayKit.rod(hood, Vector3(0.16, 0, 0), tip + Vector3(0.16, 0.24, 0.1), 0.035, trim)
	BayKit.rod(hood, Vector3(-0.16, 0, 0), tip + Vector3(-0.16, 0.24, 0.1), 0.035, trim)
	var shell := Node3D.new()
	shell.position = tip
	shell.rotation.x = -0.75
	hood.add_child(shell)
	var dome := SphereMesh.new()
	dome.radius = 0.3
	dome.height = 0.3
	dome.is_hemisphere = true
	dome.radial_segments = 24
	dome.rings = 8
	var dm := BayKit.mi(shell, dome, Vector3.ZERO, BayKit.painted(Color(0.85, 0.87, 0.9), 0.3))
	dm.scale = Vector3(1.0, 1.15, 1.08)
	BayKit.mi(shell, BayKit.torus(0.29, 0.335), Vector3(0, 0.0, 0), dark).scale = Vector3(1.0, 1.0, 1.08)
	visor_mat = BayKit.glow_own(HubUI.CYAN, 1.0)
	BayKit.mi(shell, BayKit.torus(0.27, 0.295), Vector3(0, -0.01, 0), visor_mat).scale = Vector3(1.0, 1.0, 1.08)
	BayKit.bx(shell, Vector3(0.36, 0.05, 0.04), Vector3(0, 0.16, -0.3), visor_mat)
	for sx3 in [-0.2, 0.0, 0.2]:
		BayKit.bx(shell, Vector3(0.03, 0.12, 0.03), Vector3(sx3, 0.3, 0.06), dark)
	# Cable bundle: column back up to the wall tray, and a floor duct.
	var cm: Array[StandardMaterial3D] = [BayKit.rubber(), BayKit.rubber(Color(0.1, 0.12, 0.2)), BayKit.rubber(Color(0.25, 0.08, 0.06))]
	for i in 3:
		var ox := (i - 1) * 0.07
		BayKit.cable(self, Vector3(ox, 2.2, 1.22), Vector3(ox * 2.0, 4.3, 2.35), -0.15, 0.025, cm[i], 4)
		BayKit.cable(self, Vector3(ox, 0.35, 1.22), Vector3(ox * 1.5 + 0.5, 0.05, 1.7), 0.05, 0.022, cm[i], 3)
	BayKit.cable(self, Vector3(0.06, 2.1, 0.92), Vector3(0.0, 1.6, 0.9), 0.0, 0.015, cm[1], 1)
	for y2 in [0.6, 1.1, 1.6]:
		BayKit.bx(self, Vector3(0.26, 0.04, 0.06), Vector3(0, y2, 1.22), trim)
	hip = Node3D.new()
	hip.position = HIP
	hip.rotation.x = LEAN * 0.9
	add_child(hip)


# ---------------------------------------------------------- occupants
## Seats a figure (NPC look or the player's) in the chair.
func _seat_figure(look: Dictionary) -> void:
	_clear_figure()
	figure = Node3D.new()
	figure.name = "Seated"
	figure.position = Vector3(0, -0.9, 0)
	hip.add_child(figure)
	figure_parts = PilotModel.build(figure, look)
	_pose(1.0)


## The player's own pilot: the assembled pilot, seated with the same solved
## chair pose the hub uses (legs out on the leg rest, hands forward). Falls
## back to the old figure if the pieces are missing.
func _seat_player() -> void:
	var body := Pieces.make_figure(HubState.profile, 0)
	if body == null:
		_seat_figure(PilotModel.look_from_profile(HubState.profile))
		return
	_clear_figure()
	figure = Node3D.new()
	figure.name = "Seated"
	figure.position = Vector3(0, -0.9, 0)
	hip.add_child(figure)
	body.rotation.y = PI   # the assembled pilot faces +Z, the seat faces -Z
	figure.add_child(body)
	body.set_meta("district_clip", &"At_Rest")
	_motion = Motion.new(body, 0.0)
	_motion.sit_style = &"chair"
	_motion.chair_leg_drop = LEG_DROP
	_motion.sit = 0.0
	_motion.sample(0.0, 0.0, Vector3.ZERO)


func _pose(k: float) -> void:
	if _motion != null:
		_motion.sit = k
		return
	if figure_parts.is_empty():
		return
	for p in ["leg_l", "leg_r"]:
		(figure_parts[p] as Node3D).rotation.x = LEG_POSE * k
	for p in ["arm_l", "arm_r"]:
		(figure_parts[p] as Node3D).rotation.x = ARM_POSE * k
	(figure_parts["arm_l"] as Node3D).rotation.z = -0.28 * k
	(figure_parts["arm_r"] as Node3D).rotation.z = 0.28 * k


func _clear_figure() -> void:
	if figure and is_instance_valid(figure):
		figure.queue_free()
	figure = null
	figure_parts = {}
	_motion = null


## An NPC pilot links in (true) or logs out (false).
func set_occupied(on: bool, seed_value: int = 0, who: String = "") -> void:
	if state != "idle":
		return
	occupied = on
	if on:
		var look := PilotModel.random_look(seed_value)
		look["headset"] = seed_value % 2   # visor or goggles: something that glows
		_seat_figure(look)
		npc_name = who
		_move_hood(0.0)
	else:
		_clear_figure()
		npc_name = ""
		_move_hood(HOOD_UP)
	_refresh_status()


func _move_hood(target: float, instant: bool = false) -> void:
	_hood_from = hood.rotation.x
	_hood_to = target
	_hood_t = 1.0 if instant else 0.0
	if instant:
		hood.rotation.x = target


func _refresh_status() -> void:
	var busy := occupied or state != "idle"
	status_label.text = "IN USE" if busy else "FREE"
	status_label.modulate = HubUI.BAD if busy else HubUI.GOOD
	lamp_mat.albedo_color = HubUI.BAD if busy else HubUI.GOOD
	lamp_mat.emission = lamp_mat.albedo_color
	visor_mat.emission_energy_multiplier = 3.0 if busy else 0.8
	if state != "idle":
		screen_label.text = "POD %02d\nPILOT %s\nSYNCING" % [number, String(HubState.profile.get("callsign", "")).to_upper()]
	elif occupied:
		screen_label.text = "POD %02d\nPILOT %s\nLINKED" % [number, npc_name.to_upper()]
	else:
		screen_label.text = "POD %02d\nREADY\nPRESS E" % number


func is_free() -> bool:
	return not occupied and state == "idle"


# -------------------------------------------------------- the sit-down
func start() -> void:
	if not is_free() or hub == null or hub.is_focused():
		return
	state = "seat"
	_t = 0.0
	_seat_player()
	# Start the figure where the pilot stands, upright, then settle in.
	var lp := hip.to_local(hub.pilot.global_position)
	_seat_from = Vector3(lp.x, -0.9 + lp.y, lp.z)
	figure.position = _seat_from
	_yaw_from = hub.pilot.model_root.global_rotation.y - global_rotation.y
	figure.rotation.y = _yaw_from
	_pose(0.0)
	_refresh_status()
	hub.focus_view(self, side_view(), "Esc  stand up", _on_focus_exit, 0.8)


func side_view() -> Transform3D:
	return Hub.view(to_global(Vector3(1.9, 2.1, -2.5)), to_global(Vector3(0, 1.1, 0.2)))


func eye_view() -> Transform3D:
	var head := hip.to_global(Vector3(0, 0.84, -0.02))
	return Hub.view(head + global_basis * Vector3(0, 0.0, -0.12), to_global(Vector3(0, 1.8, -4.0)))


func _on_focus_exit() -> void:
	if state in ACTIVE:
		cancel()
	elif state == "link" or state == "done":
		_finish_cleanup()


## Esc before the flash: stand back up in front of the pod.
func cancel() -> void:
	if not state in ACTIVE:
		return
	state = "idle"
	hood.visible = true
	_clear_figure()
	_move_hood(HOOD_UP)
	hub.pilot.global_position = to_global(STAND_SPOT)
	hub.pilot.velocity = Vector3.ZERO
	module.call("show_link", 0.0, "")
	if hub.is_focused() and hub.focus_owner == self:
		hub.end_focus()
	_refresh_status()


func _unhandled_input(event: InputEvent) -> void:
	if (state == "link" or state == "done") and event.is_action_pressed("release_mouse"):
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_idle_t += delta
	if _hood_t < 1.0:
		_hood_t = minf(1.0, _hood_t + delta * speed / T_HOOD)
		hood.rotation.x = lerpf(_hood_from, _hood_to, smoothstep(0.0, 1.0, _hood_t))
	if state == "idle":
		if occupied and not figure_parts.is_empty():
			# Linked pilots twitch on the controls.
			var tw := sin(_idle_t * 2.3 + number) * 0.06
			(figure_parts["arm_r"] as Node3D).rotation.x = ARM_POSE + tw
			visor_mat.emission_energy_multiplier = 2.6 + 0.6 * sin(_idle_t * 3.0 + number)
		return
	var dt := delta * speed
	_t += dt
	match state:
		"seat":
			var k := smoothstep(0.0, 1.0, minf(1.0, _t / T_SEAT))
			var lift := sin(k * PI) * 0.12
			figure.position = _seat_from.lerp(Vector3(0, -0.9, 0), k) + Vector3(0, lift, 0)
			figure.rotation.y = lerp_angle(_yaw_from, 0.0, minf(1.0, k * 1.6))
			_pose(smoothstep(0.35, 1.0, k))
			if _t >= T_SEAT:
				state = "hood"
				_t = 0.0
				_move_hood(0.0)
		"hood":
			visor_mat.emission_energy_multiplier = lerpf(0.8, 4.0, minf(1.0, _t / T_HOOD))
			if _t >= T_HOOD:
				state = "push"
				_t = 0.0
				_cam_from = hub.focus_cam.global_transform
		"push":
			var k2 := minf(1.0, _t / T_PUSH)
			var mid := Hub.view(to_global(Vector3(0.0, 2.0, -1.3)), hip.to_global(Vector3(0, 0.8, 0)))
			var cam: Transform3D
			if k2 < 0.5:
				cam = _cam_from.interpolate_with(mid, smoothstep(0.0, 1.0, k2 / 0.5))
			else:
				var u := (k2 - 0.5) / 0.5
				cam = mid.interpolate_with(eye_view(), u * u * (3.0 - 2.0 * u))
			hub.move_focus(cam, 0.0, lerpf(60.0, 46.0, k2))
			if figure_parts.has("head"):
				(figure_parts["head"] as Node3D).visible = k2 < 0.8
			if _motion != null:
				_motion.head_hidden = k2 >= 0.8   # the camera is inside the visor now
			hood.visible = k2 < 0.72   # the camera is inside the visor now
			if k2 >= 1.0:
				state = "link"
				_t = 0.0
				hub.set_hint("")
		"link":
			var k3 := minf(1.0, _t / T_LINK)
			module.call("show_link", k3, "LINK ESTABLISHED")
			if _t >= T_LINK:
				state = "done"
				HubState.bump_stat("bay_pod_links")
				linked.emit()
				module.call("request_scene", "garage")
				if bool(module.get("stay_after_link")):
					hub.end_focus(0.0)
	if _motion != null:
		_motion.sample(_idle_t, 0.0, Vector3.ZERO)


func _finish_cleanup() -> void:
	state = "idle"
	hood.visible = true
	_clear_figure()
	_move_hood(HOOD_UP, true)
	module.call("show_link", 0.0, "")
	hub.pilot.global_position = to_global(STAND_SPOT)
	_refresh_status()
