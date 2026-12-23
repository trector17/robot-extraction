extends RefCounted
## Builds the whole InputMap in code: keyboard/mouse plus gamepad for every
## action. Called from GameState._setup_input() at startup.
##
## Actions (keyboard / mouse | gamepad). One pad button per action (C34
## removed the old duplicates L3 boost, RB dash and D-pad up camera, which
## freed D-pad up for the map, RB for gadgets, R3 for the crate drop and L3
## for the run log):
##   move_forward/back/left/right  W S A D        | left stick
##   look_left/right/up/down       mouse          | right stick
##   fire_left / fire_right        LMB / RMB      | LT / RT
##   boost (hold sprint)           Shift          | LB
##   dash  (burst)                 Space          | X
##   interact (tap / hold strip)   E              | A
##   vent  (manual heat dump)      R              | B
##   camera_toggle                 V              | Y
##   release_mouse                 Esc            | Start / Menu
##   inventory (cargo grid screen) Tab, I         | D-pad down
##   toggle_map (tactical map)     M              | D-pad up
##   drop_crate (carried crate)    G              | R3
##   log_history (hold: run log)   L              | L3
##   raid_info (raid clock panel)  Left Alt       | with L3
##   zoom_in / zoom_out (optic)    Wheel up/down  | none
## Registered elsewhere: flashlight T / View + R3 (Flashlight, PadChords), gadget_use RB, gadget_cycle D-pad right / left
## (GadgetInput), core_ability View tap (AbilityInput), and the View-hold
## layer for gadget slots 1-4 (PadChords). The full table with notes lives in
## data/mechanics/controls.json "pad_layout" and the README controls table.
## Pad A / B also drive ui_accept / ui_cancel, so focused menu buttons (mech
## bay, pause menu) work on a pad.

const ControlsConfig := preload("res://scripts/input/controls_config.gd")

const ALL_ACTIONS: Array[String] = [
	"move_forward", "move_back", "move_left", "move_right",
	"look_left", "look_right", "look_up", "look_down",
	"fire_left", "fire_right", "boost", "dash", "interact", "vent",
	"camera_toggle", "release_mouse", "inventory", "toggle_map", "drop_crate",
	"log_history",
]
## Actions that must work on a gamepad (the test checks each has a joypad event).
const GAMEPAD_ACTIONS: Array[String] = ALL_ACTIONS
## Keyboard / mouse only: every pad button already has a job.
const KBM_ACTIONS: Array[String] = ["raid_info", "zoom_in", "zoom_out"]


static func register_actions() -> void:
	var move_dz := ControlsConfig.num("input", "move_deadzone", 0.2)
	var trig_dz := ControlsConfig.num("input", "trigger_deadzone", 0.3)
	for a in ALL_ACTIONS + KBM_ACTIONS:
		_ensure(a)
	for a in ["move_forward", "move_back", "move_left", "move_right"]:
		InputMap.action_set_deadzone(a, move_dz)
	for a in ["look_left", "look_right", "look_up", "look_down"]:
		InputMap.action_set_deadzone(a, 0.02)  # radial deadzone + curve applied in code
	for a in ["fire_left", "fire_right"]:
		InputMap.action_set_deadzone(a, trig_dz)

	# Keyboard / mouse
	_key("move_forward", KEY_W)
	_key("move_back", KEY_S)
	_key("move_left", KEY_A)
	_key("move_right", KEY_D)
	_key("boost", KEY_SHIFT)
	_key("dash", KEY_SPACE)
	_key("interact", KEY_E)
	_key("vent", KEY_R)
	_key("camera_toggle", KEY_V)
	_key("release_mouse", KEY_ESCAPE)
	_key("inventory", KEY_TAB)
	_key("inventory", KEY_I)
	_key("toggle_map", KEY_M)
	_key("drop_crate", KEY_G)
	_key("log_history", KEY_L)
	_key("raid_info", KEY_ALT, KEY_LOCATION_LEFT)  # left only: right Alt is AltGr on many layouts
	_mouse("fire_left", MOUSE_BUTTON_LEFT)
	_mouse("fire_right", MOUSE_BUTTON_RIGHT)
	_mouse("zoom_in", MOUSE_BUTTON_WHEEL_UP)
	_mouse("zoom_out", MOUSE_BUTTON_WHEEL_DOWN)

	# Gamepad (device -1 = any pad)
	_axis("move_left", JOY_AXIS_LEFT_X, -1.0)
	_axis("move_right", JOY_AXIS_LEFT_X, 1.0)
	_axis("move_forward", JOY_AXIS_LEFT_Y, -1.0)
	_axis("move_back", JOY_AXIS_LEFT_Y, 1.0)
	_axis("look_left", JOY_AXIS_RIGHT_X, -1.0)
	_axis("look_right", JOY_AXIS_RIGHT_X, 1.0)
	_axis("look_up", JOY_AXIS_RIGHT_Y, -1.0)
	_axis("look_down", JOY_AXIS_RIGHT_Y, 1.0)
	_axis("fire_left", JOY_AXIS_TRIGGER_LEFT, 1.0)
	_axis("fire_right", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_button("boost", JOY_BUTTON_LEFT_SHOULDER)
	_button("dash", JOY_BUTTON_X)
	_button("interact", JOY_BUTTON_A)
	_button("vent", JOY_BUTTON_B)
	_button("camera_toggle", JOY_BUTTON_Y)
	_button("release_mouse", JOY_BUTTON_START)
	_button("inventory", JOY_BUTTON_DPAD_DOWN)
	_button("toggle_map", JOY_BUTTON_DPAD_UP)
	_button("drop_crate", JOY_BUTTON_RIGHT_STICK)
	_button("log_history", JOY_BUTTON_LEFT_STICK)

	# Menus on a pad: A accepts / B backs out of focused buttons.
	_button("ui_accept", JOY_BUTTON_A)
	_button("ui_cancel", JOY_BUTTON_B)

	# The gadget belt and core ability register their own actions; doing it
	# here too means they exist before Settings applies saved pad rebinds.
	GadgetInput.ensure_actions()
	AbilityInput.ensure_actions()
	Flashlight.ensure_actions()


## True if `action` has at least one gamepad (button or axis) event.
static func has_gamepad_event(action: String) -> bool:
	if not InputMap.has_action(action):
		return false
	for ev in InputMap.action_get_events(action):
		if ev is InputEventJoypadButton or ev is InputEventJoypadMotion:
			return true
	return false


static func _ensure(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)


static func _add(action: String, ev: InputEvent) -> void:
	_ensure(action)
	if not InputMap.action_has_event(action, ev):
		InputMap.action_add_event(action, ev)


static func _key(action: String, key: Key, location: KeyLocation = KEY_LOCATION_UNSPECIFIED) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	ev.location = location
	_add(action, ev)


static func _mouse(action: String, button: MouseButton) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	_add(action, ev)


static func _button(action: String, button: JoyButton) -> void:
	var ev := InputEventJoypadButton.new()
	ev.device = -1
	ev.button_index = button
	_add(action, ev)


static func _axis(action: String, axis: JoyAxis, direction: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = -1
	ev.axis = axis
	ev.axis_value = direction
	_add(action, ev)
