class_name AbilityInput
extends RefCounted
## Registers the core ability input action at runtime (like GadgetInput), so
## scripts/input/input_setup.gd stays untouched.
##   core_ability   C   | View / Back (gamepad)
## Every face button, shoulder, stick click and D-pad direction is taken by
## core controls or the gadget belt, so the ability takes the View/Back
## button (camera stays on Y). C34: View is also the modifier for the gadget
## slot chords (PadChords), so on a pad the ability fires on a View tap.

const ACTION := "core_ability"


static func ensure_actions() -> void:
	if not InputMap.has_action(ACTION):
		InputMap.add_action(ACTION)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_C
	if not InputMap.action_has_event(ACTION, key):
		InputMap.action_add_event(ACTION, key)
	var pad := InputEventJoypadButton.new()
	pad.device = -1
	pad.button_index = JOY_BUTTON_BACK
	if InputMap.has_action("camera_toggle"):
		for ev in InputMap.action_get_events("camera_toggle"):
			if ev is InputEventJoypadButton and (ev as InputEventJoypadButton).button_index == JOY_BUTTON_BACK:
				InputMap.action_erase_event("camera_toggle", ev)
	if not InputMap.action_has_event(ACTION, pad):
		InputMap.action_add_event(ACTION, pad)


## Short label for the HUD.
static func key_label(gamepad: bool) -> String:
	return "View" if gamepad else "C"
