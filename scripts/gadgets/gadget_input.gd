class_name GadgetInput
extends RefCounted
## Registers the gadget belt input actions at runtime (like LockedCrate's
## drop_crate), so scripts/input/input_setup.gd stays untouched.
##   gadget_1..gadget_4   keys 1-4    | hold View + D-pad up/right/down/left (PadChords)
##   gadget_cycle         Q           | D-pad right
##   gadget_cycle_back                | D-pad left
##   gadget_use           F           | RB (C34: was R3; R3 now drops a crate)

const ACTIONS: Array[String] = ["gadget_1", "gadget_2", "gadget_3", "gadget_4", "gadget_cycle", "gadget_cycle_back", "gadget_use"]


static func ensure_actions() -> void:
	# Once registered (at startup by InputSetup), leave the actions alone so a
	# pad rebind from Settings isn't undone when a belt spawns.
	var all := true
	for a in ACTIONS:
		all = all and InputMap.has_action(a)
	if all:
		return
	_key("gadget_1", KEY_1)
	_key("gadget_2", KEY_2)
	_key("gadget_3", KEY_3)
	_key("gadget_4", KEY_4)
	_key("gadget_cycle", KEY_Q)
	_key("gadget_use", KEY_F)
	_button("gadget_cycle", JOY_BUTTON_DPAD_RIGHT)
	_button("gadget_cycle_back", JOY_BUTTON_DPAD_LEFT)
	_button("gadget_use", JOY_BUTTON_RIGHT_SHOULDER)


static func _ensure(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)


static func _key(action: String, key: Key) -> void:
	_ensure(action)
	var ev := InputEventKey.new()
	ev.physical_keycode = key
	if not InputMap.action_has_event(action, ev):
		InputMap.action_add_event(action, ev)


static func _button(action: String, button: JoyButton) -> void:
	_ensure(action)
	var ev := InputEventJoypadButton.new()
	ev.device = -1
	ev.button_index = button
	if not InputMap.action_has_event(action, ev):
		InputMap.action_add_event(action, ev)


## Short key label for a slot, for the HUD ("1".."4").
static func slot_key(i: int) -> String:
	return str(i + 1)
