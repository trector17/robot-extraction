class_name VaultKeypad
extends Node3D
## The keypad beside the Vault Works door (vault_room.gd). The robot steps up,
## the view moves in on it and the pilot punches in the code: number keys, a
## click on the button itself, or the D-pad and A. A hit breaks it off.

signal code_entered(digits: String)

const KEYS := ["1", "2", "3", "4", "5", "6", "7", "8", "9", "C", "0", "<"]
const LENGTH := 4
const PITCH := Vector2(0.105, 0.098)
const TOP_KEY := Vector2(-0.105, 0.055)       # the middle of key "1"
const FACE := 0.075                           # front of the plate
const EYE := Vector3(0.12, 0.06, 1.12)
## Where that eye looks: low, so the pad sits above the raid HUD's bottom row.
const AIM := Vector3(0.0, -0.08, 0.06)
const GREEN := Color(0.35, 1.0, 0.45)
const AMBER := Color(1.0, 0.72, 0.25)
const RED := Color(1.0, 0.25, 0.18)

var entered := ""
var busy := false                             # showing OPEN or WRONG CODE
var user: PlayerRobot
var closed_msec := -1000                      # the E that leaves must not open it again
var note := ""                                # the code, if its slip is in the cargo

var _caps := {}
var _screen: Label3D
var _camera: Camera3D
var _hint: Label
var _pick := 4                                # D-pad selection
var _pad_used := false
var _message_left := 0.0
var _lamp: StandardMaterial3D


func _ready() -> void:
	name = "Keypad"
	var case := Color(0.17, 0.19, 0.19)
	RobotBuilder.add_plate(self, Vector3(0.44, 0.66, 0.13), Vector3(0, 0, 0), case, "none", Vector3.ZERO, 0.02)
	RobotBuilder.add_plate(self, Vector3(0.38, 0.60, 0.02), Vector3(0, 0, 0.065), Color(0.09, 0.10, 0.10), "none", Vector3.ZERO, 0.008)
	RobotBuilder.add_plate(self, Vector3(0.50, 0.05, 0.24), Vector3(0, 0.355, 0.05), Color(0.55, 0.32, 0.10), "none", Vector3.ZERO, 0.012)
	for x in [-0.195, 0.195]:
		for y in [-0.305, 0.30]:
			RobotBuilder.add_rod(self, 0.012, 0.02, Vector3(x, y, 0.07), Vector3(PI / 2, 0, 0), Color(0.6, 0.6, 0.58))
	RobotBuilder.add_rod(self, 0.022, 0.55, Vector3(-0.12, -0.58, 0.0), Vector3.ZERO, Color(0.12, 0.12, 0.13))
	var glass := RobotBuilder.add_box(self, Vector3(0.33, 0.12, 0.012), Vector3(0, 0.205, 0.076), Color(0.02, 0.05, 0.035))
	var tube := StandardMaterial3D.new()
	tube.albedo_color = Color(0.02, 0.05, 0.035)
	tube.emission_enabled = true
	tube.emission = Color(0.02, 0.09, 0.05)
	tube.roughness = 0.2
	glass.material_override = tube
	_screen = _text(Vector3(0, 0.205, 0.084), 60, GREEN)
	for i in KEYS.size():
		var cap := Node3D.new()
		cap.position = _key_at(i)
		add_child(cap)
		var tint := Color(0.62, 0.60, 0.54)
		if KEYS[i] == "C":
			tint = Color(0.55, 0.16, 0.10)
		elif KEYS[i] == "<":
			tint = Color(0.60, 0.42, 0.12)
		var mesh := RobotBuilder.add_plate(cap, Vector3(0.082, 0.076, 0.03), Vector3.ZERO, tint, "none", Vector3.ZERO, 0.010)
		var letter := _text(Vector3(0, 0, 0.0165), 44, Color(0.05, 0.05, 0.05))
		letter.shaded = true
		letter.text = KEYS[i]
		letter.reparent(cap, false)
		_caps[KEYS[i]] = {"node": cap, "mesh": mesh, "home": cap.position}
	var led := RobotBuilder.add_box(self, Vector3(0.05, 0.016, 0.01), Vector3(0.13, 0.283, 0.078), RED)
	_lamp = StandardMaterial3D.new()
	_lamp.emission_enabled = true
	led.material_override = _lamp
	for mi in find_children("*", "GeometryInstance3D", true, false):
		mi.set_meta("no_auto_surface", true)
		(mi as GeometryInstance3D).visibility_range_end = 45.0
	set_lamp(RED)
	_show()
	set_process(false)
	set_process_input(false)


func _key_at(i: int) -> Vector3:
	return Vector3(TOP_KEY.x + (i % 3) * PITCH.x, TOP_KEY.y - (i / 3) * PITCH.y, FACE + 0.012)


func _text(at: Vector3, size: int, color: Color) -> Label3D:
	var l := Label3D.new()
	l.font_size = size
	l.pixel_size = 0.0012
	l.outline_size = 0
	l.modulate = color
	l.double_sided = false
	l.position = at
	add_child(l)
	return l


func set_lamp(c: Color) -> void:
	_lamp.albedo_color = c
	_lamp.emission = c
	_lamp.emission_energy_multiplier = 2.5


# ---------------------------------------------------------------- session
func in_use() -> bool:
	return user != null


func open_for(robot: PlayerRobot, slip: String = "") -> void:
	if in_use():
		return
	user = robot
	note = slip
	entered = ""
	busy = false
	_message_left = 0.0
	_pad_used = false
	user.controls_enabled = false
	user.release_all_weapons()
	user.damaged.connect(_on_hit)
	if user.visual_root:
		user.visual_root.visible = false      # its arms would stand in the picture
	_camera = Camera3D.new()
	_camera.fov = user.camera.fov
	_camera.near = 0.03
	_camera.cull_mask = user.camera.cull_mask
	add_child(_camera)
	_camera.global_transform = user.camera.global_transform
	_camera.make_current()
	var glow := OmniLight3D.new()   # the pad is in the canopy's shade
	glow.light_color = Color(1.0, 0.93, 0.82)
	glow.light_energy = 0.7
	glow.light_specular = 0.0   # no glare on the screen
	glow.omni_range = 1.8
	glow.shadow_enabled = false
	glow.position = Vector3(-0.25, 0.3, 0.0)
	_camera.add_child(glow)
	var to := Transform3D(Basis(), EYE).looking_at(AIM)
	var tw := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_camera, "transform", to, 0.45)
	tw.tween_property(_camera, "fov", 48.0, 0.45)
	user._capture_mouse(false)
	_build_hint()
	get_tree().set_group("reticle", "visible", false)
	set_process(true)
	set_process_input(true)
	_show()


func close() -> void:
	if not in_use():
		return
	set_process_input(false)
	var robot := user
	user = null
	closed_msec = Time.get_ticks_msec()
	entered = ""
	if _hint:
		_hint.get_parent().queue_free()
		_hint = null
	if is_inside_tree():
		get_tree().set_group("reticle", "visible", true)
	if is_instance_valid(robot):
		if robot.damaged.is_connected(_on_hit):
			robot.damaged.disconnect(_on_hit)
		if robot.visual_root:
			robot.visual_root.visible = true
		robot.hold_fire_until_release = true   # the click on a key is no shot
		if is_instance_valid(robot.camera) and robot.is_inside_tree():
			robot.camera.make_current()
		var run := get_tree().get_first_node_in_group("yard") if is_inside_tree() else null
		if not robot.dead and not (run and bool(run.get("run_over"))):
			robot.controls_enabled = true
			robot._capture_mouse(not robot._input_released)
	if _camera:
		_camera.queue_free()
		_camera = null
	_show()


func _exit_tree() -> void:
	close()


func _on_hit(_slot: String, _attacker: Robot) -> void:
	close()


func _process(delta: float) -> void:
	for key: String in _caps:
		var cap: Dictionary = _caps[key]
		var node := cap.node as Node3D
		node.position = node.position.move_toward(cap.home, delta * 0.08)
		var hot: bool = in_use() and _pad_used and KEYS[_pick] == key
		node.scale = Vector3.ONE * (1.10 if hot else 1.0)
	if _message_left > 0.0:
		_message_left -= delta
		if _message_left <= 0.0:
			busy = false
			entered = ""
			_show()
	if in_use():
		if user.dead or not user.is_inside_tree():
			close()
	elif _message_left <= 0.0:
		set_process(false)


## `text` stays on the screen for `seconds`, then the keypad is ready again.
func say(text: String, color: Color, seconds: float) -> void:
	busy = true
	_message_left = seconds
	_screen.text = text
	_screen.modulate = color
	_screen.font_size = 38
	set_process(true)


func _show() -> void:
	if busy:
		return
	_screen.modulate = GREEN if entered != "" else AMBER
	_screen.font_size = 60
	var out := ""
	for i in LENGTH:
		out += (entered[i] if i < entered.length() else "_") + (" " if i < LENGTH - 1 else "")
	_screen.text = out


# ------------------------------------------------------------------ keys
func press(key: String) -> void:
	if busy or not _caps.has(key):
		return
	(_caps[key].node as Node3D).position = (_caps[key].home as Vector3) - Vector3(0, 0, 0.014)
	SoundKit.cue_at("arcade_blip", self, -10.0, 30.0, 0.0)
	match key:
		"C":
			entered = ""
		"<":
			entered = entered.left(-1)
		_:
			if entered.length() < LENGTH:
				entered += key
	_show()
	if entered.length() == LENGTH:
		code_entered.emit(entered)


func _input(event: InputEvent) -> void:
	if not in_use():
		return
	var used := false
	if event is InputEventKey and event.pressed and not event.echo:
		used = _key(event as InputEventKey)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var hit := key_under((event as InputEventMouseButton).position)
		if hit != "":
			press(hit)
		used = true
	elif event is InputEventJoypadButton and event.pressed:
		used = _joy((event as InputEventJoypadButton).button_index)
	if used and is_inside_tree():
		get_viewport().set_input_as_handled()


func _key(event: InputEventKey) -> bool:
	var code := event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
	if code >= KEY_0 and code <= KEY_9:
		press(str(code - KEY_0))
	elif code >= KEY_KP_0 and code <= KEY_KP_9:
		press(str(code - KEY_KP_0))
	elif code == KEY_BACKSPACE:
		press("<")
	elif code == KEY_DELETE or code == KEY_C:
		press("C")
	elif code == KEY_ESCAPE or code == KEY_E:
		close()
	else:
		return false
	return true


func _joy(button: int) -> bool:
	var row := _pick / 3
	var col := _pick % 3
	match button:
		JOY_BUTTON_DPAD_LEFT:
			col = posmod(col - 1, 3)
		JOY_BUTTON_DPAD_RIGHT:
			col = posmod(col + 1, 3)
		JOY_BUTTON_DPAD_UP:
			row = posmod(row - 1, 4)
		JOY_BUTTON_DPAD_DOWN:
			row = posmod(row + 1, 4)
		JOY_BUTTON_A:
			press(KEYS[_pick])
		JOY_BUTTON_X:
			press("<")
		JOY_BUTTON_B, JOY_BUTTON_START:
			close()
		_:
			return false
	_pad_used = true
	_pick = row * 3 + col
	return true


## The key under a point of the screen, "" when there is none.
func key_under(point: Vector2) -> String:
	if _camera == null:
		return ""
	var from := to_local(_camera.project_ray_origin(point))
	var way := (to_local(_camera.project_ray_origin(point) + _camera.project_ray_normal(point)) - from).normalized()
	if absf(way.z) < 0.001:
		return ""
	var at := from + way * ((FACE + 0.027 - from.z) / way.z)
	for i in KEYS.size():
		var d := at - _key_at(i)
		if absf(d.x) < PITCH.x * 0.48 and absf(d.y) < PITCH.y * 0.48:
			return KEYS[i]
	return ""


## One line at the bottom edge, clear of the fight.
func _build_hint() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 12
	add_child(layer)
	_hint = Label.new()
	_hint.text = ("Your code slip says %s.   " % note if note != "" else "The code is on a slip of paper somewhere in this yard.   ") \
		+ "[0-9] or click: type   [Backspace] undo   [E] step away"
	if user.PadInputScript.using_gamepad:
		_hint.text = _hint.text.get_slice("   ", 0) + "   D-pad and (A): type   (X) undo   (B) step away"
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_hint.offset_top = -176.0
	_hint.offset_bottom = -146.0
	_hint.add_theme_font_size_override("font_size", 18)
	_hint.add_theme_color_override("font_outline_color", Color.BLACK)
	_hint.add_theme_constant_override("outline_size", 6)
	layer.add_child(_hint)
