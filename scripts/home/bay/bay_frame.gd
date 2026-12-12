class_name BayFrame
extends Node3D
## The shared public assembly frame: a big gantry where your current robot
## stands (RobotBuilder + RobotPaint, rebuilt from GameState's loadout).
## Local front is -Z. Walk up, E: the camera eases onto the frame and its
## console; click the console (or the robot, or press Enter) and the clamp
## arms swing back, sparks fly and the mech bay opens (the module's
## request_scene, hookable in tests). The hanging plaque states the tier
## limit from HomeBase.bay_max_tier() and the home Robot Assembly level.

const T_OPEN := 0.9
const HINT := "Click the console or your robot / Enter: open the mech bay     Esc: leave"

var module: Node3D
var hub: Hub
var robot_root: Node3D
var robot_info: Dictionary = {}
var interact: HubInteractable
var console_click: HubClickable
var robot_click: HubClickable
var plaque: Label3D
var plaque_sub: Label3D
var rating_label: Label3D
var console_label: Label3D
var state: String = "idle"
var speed: float = 1.0
var arms: Array[Node3D] = []
var hook: Node3D
var _t: float = 0.0
var _idle_t: float = 0.0
var _console_mat: StandardMaterial3D
var _ring_mat: StandardMaterial3D


func setup(p_module: Node3D, p_hub: Hub) -> void:
	module = p_module
	hub = p_hub
	name = "AssemblyFrame"
	_build()
	rebuild_robot()
	interact = HubInteractable.make("Use the public assembly frame (mech bay)", start, 2.2)
	interact.position = Vector3(0, 0, -3.6)
	add_child(interact)


func _build() -> void:
	var dark := BayKit.steel(Color(0.17, 0.18, 0.2), 0.42)
	var yellow := BayKit.painted(Color(0.92, 0.66, 0.12), 0.45)
	var trim := BayKit.steel(Color(0.5, 0.52, 0.56), 0.3)
	# Floor pad: diamond plate disc in a hazard ring with a glowing rim.
	BayKit.mi(self, BayKit.cyl(2.75, 2.75, 0.03, 40), Vector3(0, 0.015, 0), BayKit.hazard())
	BayKit.mi(self, BayKit.cyl(2.4, 2.4, 0.06, 40), Vector3(0, 0.03, 0), BayKit.diamond_plate())
	_ring_mat = BayKit.glow_own(HubUI.CYAN, 1.2)
	BayKit.mi(self, BayKit.torus(2.4, 2.46), Vector3(0, 0.06, 0), _ring_mat)
	BayKit.blocker(self, Vector3(6.6, 3, 4.0), Vector3(0, 1.5, 0.45))
	# Two towers of paired I-beams with cross bracing.
	for sx in [-1.0, 1.0]:
		var x: float = sx * 2.7
		for z in [-0.2, 0.9]:
			BayKit.ibeam(self, Vector3(x, 0, z), 6.4, 0.34, false)
		for i in 4:
			var y0 := 0.6 + i * 1.4
			BayKit.rod(self, Vector3(x, y0, -0.2), Vector3(x, y0 + 1.4, 0.9), 0.03, dark)
			BayKit.rod(self, Vector3(x, y0, 0.9), Vector3(x, y0 + 1.4, -0.2), 0.03, dark)
			BayKit.bx(self, Vector3(0.12, 0.06, 1.1), Vector3(x, y0, 0.35), dark)
		# Clamp arm (swings back when the mech bay opens).
		var arm := Node3D.new()
		arm.position = Vector3(x - sx * 0.2, 1.7, 0.35)
		add_child(arm)
		BayKit.bb(arm, Vector3(0.36, 0.42, 0.42), Vector3.ZERO, yellow, Vector3.ZERO, 0.05)
		BayKit.bb(arm, Vector3(1.2, 0.18, 0.22), Vector3(-sx * 0.75, 0, 0), yellow, Vector3.ZERO, 0.03)
		BayKit.mi(arm, BayKit.cyl(0.07, 0.07, 1.0), Vector3(-sx * 0.7, 0.16, 0), BayKit.chrome(), Vector3(0, 0, PI / 2))
		BayKit.bb(arm, Vector3(0.12, 0.4, 0.34), Vector3(-sx * 1.36, 0, 0), dark, Vector3.ZERO, 0.03)
		BayKit.bx(arm, Vector3(0.02, 0.3, 0.3), Vector3(-sx * 1.43, 0, 0), BayKit.rubber())
		arm.set_meta("side", sx)
		arms.append(arm)
		BayKit.stencil(self, Vector3(x, 3.1, -0.39), "FRAME 1" if sx < 0 else "BAY A", Color(0.95, 0.9, 0.8, 0.85), 64, 0.005, Vector3(0, PI, 0))
	# Crossbeam with a hoist trolley, chain and hook block.
	BayKit.bb(self, Vector3(6.2, 0.55, 1.4), Vector3(0, 6.6, 0.35), yellow, Vector3.ZERO, 0.05)
	BayKit.bx(self, Vector3(6.2, 0.1, 0.02), Vector3(0, 6.42, -0.36), BayKit.hazard())
	BayKit.bb(self, Vector3(0.8, 0.4, 0.7), Vector3(0.4, 6.14, 0.35), dark, Vector3.ZERO, 0.05)
	hook = Node3D.new()
	hook.position = Vector3(0.4, 5.9, 0.35)
	add_child(hook)
	for i in 3:
		BayKit.mi(hook, BayKit.torus(0.03, 0.055), Vector3(0, -0.1 - i * 0.1, 0), trim, Vector3(0, (i % 2) * PI / 2, PI / 2))
	BayKit.bb(hook, Vector3(0.3, 0.32, 0.22), Vector3(0, -0.45, 0), yellow, Vector3.ZERO, 0.04)
	BayKit.mi(hook, BayKit.torus(0.06, 0.1), Vector3(0, -0.7, 0), dark, Vector3(PI / 2, 0, 0))
	# Catwalk behind the robot with railings and a ladder.
	BayKit.bb(self, Vector3(5.2, 0.08, 0.9), Vector3(0, 3.3, 1.5), BayKit.diamond_plate(), Vector3.ZERO, 0.01)
	BayKit.bx(self, Vector3(5.2, 0.14, 0.04), Vector3(0, 3.27, 1.04), BayKit.hazard())
	for xr in range(-5, 6):
		BayKit.rod(self, Vector3(xr * 0.5, 3.34, 1.92), Vector3(xr * 0.5, 4.3, 1.92), 0.02, yellow)
	BayKit.rod(self, Vector3(-2.6, 4.3, 1.92), Vector3(2.6, 4.3, 1.92), 0.03, yellow)
	BayKit.rod(self, Vector3(-2.6, 3.8, 1.92), Vector3(2.6, 3.8, 1.92), 0.022, yellow)
	for sxl in [-0.25, 0.25]:
		BayKit.rod(self, Vector3(2.95 + sxl, 0, 1.3), Vector3(2.95 + sxl, 3.4, 1.3), 0.025, trim)
	for r in 11:
		BayKit.rod(self, Vector3(2.7, 0.3 + r * 0.3, 1.3), Vector3(3.2, 0.3 + r * 0.3, 1.3), 0.018, trim)
	# Parts rack along the back: spare plates, wheels and a weapon on hooks.
	BayKit.bb(self, Vector3(4.6, 2.2, 0.12), Vector3(0, 1.3, 2.35), BayKit.painted(Color(0.13, 0.15, 0.19)), Vector3.ZERO, 0.02)
	for xp in [-1.6, -0.4, 0.8, 2.0]:
		BayKit.mi(self, BayKit.cyl(0.02, 0.02, 0.25), Vector3(xp, 1.9, 2.2), trim, Vector3(PI / 2, 0, 0))
	BayKit.bb(self, Vector3(0.7, 0.5, 0.08), Vector3(-1.6, 1.6, 2.2), BayKit.painted(BayKit.PAINT_ORANGE), Vector3(0, 0, 0.08), 0.02)
	BayKit.mi(self, BayKit.cyl(0.35, 0.35, 0.18, 20), Vector3(-0.4, 1.55, 2.18), BayKit.rubber(), Vector3(PI / 2, 0, 0))
	BayKit.mi(self, BayKit.cyl(0.18, 0.18, 0.2, 16), Vector3(-0.4, 1.55, 2.16), trim, Vector3(PI / 2, 0, 0))
	BayKit.bb(self, Vector3(0.9, 0.16, 0.16), Vector3(0.8, 1.6, 2.18), dark, Vector3.ZERO, 0.03)
	BayKit.mi(self, BayKit.cyl(0.05, 0.05, 0.6), Vector3(1.45, 1.6, 2.18), trim, Vector3(0, 0, PI / 2))
	BayKit.bb(self, Vector3(0.6, 0.6, 0.1), Vector3(2.0, 1.5, 2.2), BayKit.painted(BayKit.BAY_BLUE), Vector3(0, 0, -0.1), 0.02)
	# Tool cart beside the pad.
	_tool_cart(Vector3(-3.6, 0, -0.9))
	# Hanging plaque under the crossbeam.
	BayKit.rod(self, Vector3(-1.6, 6.33, -0.1), Vector3(-1.6, 5.0, -0.42), 0.012, trim)
	BayKit.rod(self, Vector3(1.6, 6.33, -0.1), Vector3(1.6, 5.0, -0.42), 0.012, trim)
	BayKit.bb(self, Vector3(4.2, 0.9, 0.06), Vector3(0, 4.6, -0.45), BayKit.steel(Color(0.1, 0.1, 0.11), 0.3), Vector3.ZERO, 0.02)
	BayKit.bx(self, Vector3(4.24, 0.03, 0.07), Vector3(0, 5.04, -0.45), BayKit.glow(HubUI.ACCENT, 2.0))
	BayKit.bx(self, Vector3(4.24, 0.03, 0.07), Vector3(0, 4.16, -0.45), BayKit.glow(HubUI.ACCENT, 2.0))
	var prv: Array = []
	for px in [-2.0, 2.0]:
		for py in [4.25, 4.95]:
			prv.append(Vector3(px, py, -0.485))
	BayKit.rivets(self, prv, 0.02, BayKit.chrome(), Vector3.FORWARD)
	plaque = BayKit.label(self, Vector3(0, 4.73, -0.485), BayData.frame_plaque(), HubUI.ACCENT, 64, 0.0052, PI)
	plaque_sub = BayKit.label(self, Vector3(0, 4.41, -0.485), BayData.frame_plaque_sub(), Color(0.85, 0.9, 1.0), 40, 0.0052, PI)
	rating_label = BayKit.label(self, Vector3(0, 3.3, -0.2), "", Color.WHITE, 36, 0.005, PI)
	rating_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	# Console podium front-right, angled at the walkway.
	var con := Node3D.new()
	con.position = Vector3(2.2, 0, -2.9)
	con.rotation.y = -0.5
	add_child(con)
	BayKit.solid(con, Vector3(0.9, 1.0, 0.6), Vector3(0, 0.5, 0), BayKit.painted(Color(0.14, 0.16, 0.2)), 0.04)
	BayKit.bb(con, Vector3(1.0, 0.08, 0.7), Vector3(0, 1.08, -0.02), dark, Vector3(-0.45, 0, 0), 0.02)
	_console_mat = BayKit.glow_own(Color(0.03, 0.14, 0.18), 1.2)
	var scr := BayKit.bx(con, Vector3(0.8, 0.012, 0.42), Vector3(0, 1.13, -0.04), _console_mat, Vector3(-0.45, 0, 0))
	console_label = BayKit.label(con, Vector3(0, 1.142, -0.046), "MECH BAY\nclick to open", Color(0.6, 1.0, 1.0), 32, 0.0035, 0.0)
	console_label.rotation = Vector3(-(PI / 2 - 0.45), PI, 0)   # lies on the sloped screen, reads from the front
	BayKit.mi(con, BayKit.cyl(0.07, 0.08, 0.05), Vector3(0.36, 1.2, 0.2), BayKit.glow(HubUI.GOOD, 2.0))
	BayKit.bx(con, Vector3(0.92, 0.05, 0.02), Vector3(0, 0.12, -0.31), BayKit.hazard())
	BayKit.label(con, Vector3(0, 0.72, -0.305), "PUBLIC FRAME\nTIER 1-%d" % HomeBase.bay_max_tier(), HubUI.ACCENT, 32, 0.004, PI)
	console_click = HubClickable.make(con, Vector3(0.9, 0.3, 0.6), Vector3(0, 1.1, 0), "Open the mech bay", func(_b: int, _p: Vector3) -> void: open_mech_bay())
	console_click.highlight = scr
	# Spot on the robot (no shadow, cheap).
	var spot := SpotLight3D.new()
	spot.position = Vector3(0, 6.0, -3.0)
	spot.rotation = Vector3(-1.05, PI, 0)
	spot.spot_angle = 32
	spot.spot_range = 10
	spot.light_energy = 4.0
	spot.light_color = Color(1.0, 0.93, 0.82)
	add_child(spot)


func _tool_cart(p: Vector3) -> void:
	var cart := Node3D.new()
	cart.position = p
	add_child(cart)
	var red := BayKit.painted(Color(0.65, 0.12, 0.1), 0.35)
	BayKit.solid(cart, Vector3(0.9, 0.85, 0.55), Vector3(0, 0.55, 0), red, 0.03)
	for i in 4:
		BayKit.bx(cart, Vector3(0.84, 0.01, 0.01), Vector3(0, 0.3 + i * 0.18, -0.28), BayKit.steel(Color(0.6, 0.6, 0.62), 0.25))
		BayKit.bx(cart, Vector3(0.3, 0.025, 0.02), Vector3(0, 0.38 + i * 0.18, -0.285), BayKit.chrome())
	for sx in [-0.38, 0.38]:
		for sz in [-0.22, 0.22]:
			BayKit.mi(cart, BayKit.cyl(0.05, 0.05, 0.04), Vector3(sx, 0.05, sz), BayKit.rubber(), Vector3(0, 0, PI / 2))
	BayKit.bb(cart, Vector3(0.95, 0.04, 0.6), Vector3(0, 1.0, 0), BayKit.rubber(Color(0.1, 0.1, 0.11)), Vector3.ZERO, 0.01)
	BayKit.mi(cart, BayKit.cyl(0.03, 0.03, 0.32), Vector3(-0.2, 1.04, 0.05), BayKit.chrome(), Vector3(0, 0.4, PI / 2))
	BayKit.bb(cart, Vector3(0.12, 0.1, 0.1), Vector3(-0.32, 1.06, 0.03), BayKit.painted(Color(0.95, 0.75, 0.15)), Vector3.ZERO, 0.02)
	BayKit.mi(cart, BayKit.cyl(0.05, 0.05, 0.14), Vector3(0.25, 1.09, -0.1), BayKit.painted(BayKit.BAY_BLUE))
	BayKit.mi(cart, BayKit.cyl(0.012, 0.012, 0.25), Vector3(0.1, 1.04, 0.14), BayKit.chrome(), Vector3(0, -0.3, PI / 2))


## Rebuilds the robot on the pad from GameState's current loadout.
func rebuild_robot() -> void:
	if robot_root and is_instance_valid(robot_root):
		robot_root.queue_free()
	robot_root = Node3D.new()
	robot_root.name = "Robot"
	robot_root.position = Vector3(0, 0.06, 0.2)
	add_child(robot_root)
	robot_info = RobotBuilder.build(robot_root, GameState.loadout, "player")
	RobotPaint.paint_pilot(robot_root, GameState.loadout)
	if robot_click and is_instance_valid(robot_click):
		robot_click.queue_free()
	robot_click = HubClickable.make(self, Vector3(2.2, 2.6, 1.8), Vector3(0, 1.4, 0.2), "Your robot: open the mech bay", func(_b: int, _p: Vector3) -> void: open_mech_bay())
	var stats := GameState.compute_stats(GameState.loadout, GameState.equipped_instances())
	rating_label.text = "YOUR BUILD  rating %d" % int(stats.get("rating", 0))


# ---------------------------------------------------------------- focus
func start() -> void:
	if hub.is_focused() or state != "idle":
		return
	rebuild_robot()
	hub.focus_view(self, focus_xform(), HINT, _on_exit, 0.9)


func focus_xform() -> Transform3D:
	return Hub.view(to_global(Vector3(2.2, 2.7, -7.4)), to_global(Vector3(0.2, 2.45, 0)))


func _on_exit() -> void:
	if state == "opening":
		state = "idle"
	_t = 0.0


func _unhandled_input(event: InputEvent) -> void:
	if hub == null or hub.focus_owner != self:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).keycode
		if k == KEY_ENTER or k == KEY_KP_ENTER or k == KEY_SPACE:
			get_viewport().set_input_as_handled()
			open_mech_bay()


## Clamps release, sparks, then the mech bay opens.
func open_mech_bay() -> void:
	if state != "idle":
		return
	state = "opening"
	_t = 0.0
	console_label.text = "RELEASING\nCLAMPS..."
	hub.announce("MECH BAY ONLINE", 1.6, HubUI.CYAN)
	for a in arms:
		HubBaseKit.sparks(self, a.position + Vector3(-float(a.get_meta("side")) * 1.3, 0, -0.1))


func _process(delta: float) -> void:
	_idle_t += delta
	_ring_mat.emission_energy_multiplier = 1.0 + 0.4 * sin(_idle_t * 1.5)
	hook.position.y = 6.0 + sin(_idle_t * 0.6) * 0.04
	if state == "idle":
		_console_mat.emission_energy_multiplier = 1.1 + 0.2 * sin(_idle_t * 2.0)
		for a in arms:
			a.rotation.y = lerpf(a.rotation.y, 0.0, minf(1.0, delta * 3.0))
		return
	_t += delta * speed
	var k := minf(1.0, _t / T_OPEN)
	for a in arms:
		a.rotation.y = -float(a.get_meta("side")) * 0.9 * smoothstep(0.0, 1.0, k)
	_console_mat.emission_energy_multiplier = 1.2 + 3.0 * k
	_ring_mat.emission_energy_multiplier = 1.0 + 4.0 * k
	if state == "opening" and _t >= T_OPEN:
		state = "done"
		HubState.bump_stat("bay_frame_uses")
		module.call("request_scene", "garage")
		if bool(module.get("stay_after_link")):
			state = "idle"
			console_label.text = "MECH BAY\nclick to open"
			if hub.is_focused() and hub.focus_owner == self:
				hub.end_focus(0.0)
