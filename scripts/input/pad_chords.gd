class_name PadChords
extends Node
## C34: the gamepad's View-button layer. Every pad button already has a job,
## so the gadget belt slots ride on View:
##   tap View                  core ability (fires on release, see below)
##   hold View + D-pad up      gadget slot 1   (key 1)
##   hold View + D-pad right   gadget slot 2   (key 2)
##   hold View + D-pad down    gadget slot 3   (key 3)
##   hold View + D-pad left    gadget slot 4   (key 4)
##   hold View + R3            flashlight      (key T)
## A slot press works like its number key: it selects the slot and uses it
## (a throwable aims while the D-pad direction is held and flies on release).
## While View is held the D-pad's own jobs (map, inventory, gadget cycle) are
## suppressed, so a chord never also opens the map. Any other pad button
## pressed during a View hold (e.g. View+Start) also counts as a chord: it
## keeps its own job, but the View release then fires no ability.
##
## Because View doubles as the modifier, the core ability fires when View is
## released after a short tap (data/mechanics/controls.json
## pad_chords.tap_max), not on press. The keyboard C key is unchanged.
##
## One per PlayerRobot (attach()). Works on InputMap actions only, so
## everything downstream (GadgetBelt, CoreAbility, ControlHints) is untouched.

const ControlsConfig := preload("res://scripts/input/controls_config.gd")
const PadInputScript := preload("res://scripts/input/pad_input.gd")
const NODE_NAME := "PadChords"
const MODIFIER := JOY_BUTTON_BACK
const ABILITY_ACTION := "core_ability"
## D-pad direction -> gadget slot action while View is held. Right stick
## click -> flashlight (its own R3 job, the crate drop, is suppressed then).
const SLOT_FOR := {
	JOY_BUTTON_DPAD_UP: "gadget_1",
	JOY_BUTTON_DPAD_RIGHT: "gadget_2",
	JOY_BUTTON_DPAD_DOWN: "gadget_3",
	JOY_BUTTON_DPAD_LEFT: "gadget_4",
	JOY_BUTTON_RIGHT_STICK: "flashlight",
}

var robot: Node = null
var view_down: bool = false
var view_time: float = 0.0
## True once a chord was used during this View hold (no ability on release).
var chorded: bool = false
## D-pad button -> {action, device} pressed through a chord (released with it).
var _held_slots: Dictionary = {}
## Physical button check, (device, button) -> bool. Swappable in tests (no
## real pad there); the reconcile below trusts it over the event stream.
var button_down: Callable = func(device: int, button: int) -> bool:
	return Input.is_joy_button_pressed(device, button)
## Frames left before a tap-fired ability press is released again.
var _ability_frames: int = 0
var _view_device: int = 0


static func attach(r: Node) -> PadChords:
	var existing := r.get_node_or_null(NODE_NAME) as PadChords
	if existing != null:
		return existing
	var c := PadChords.new()
	c.name = NODE_NAME
	c.robot = r
	r.add_child(c)
	return c


static func tap_max() -> float:
	return ControlsConfig.num("pad_chords", "tap_max", 0.35)


func _active() -> bool:
	if robot == null or not is_instance_valid(robot):
		return false
	if bool(robot.get("dead")):
		return false
	return not robot.has_method("input_active") or bool(robot.call("input_active"))


func _process(delta: float) -> void:
	if view_down:
		view_time += delta
	reconcile()


func _notification(what: int) -> void:
	if what == NOTIFICATION_UNPAUSED:
		reconcile()


## Drop anything we think is held but the pad says is not: a release we
## never saw (paused under the pause menu, pad unplugged) must neither leave
## the D-pad stuck in chord mode nor a gadget slot action held down.
func reconcile() -> void:
	if view_down and not bool(button_down.call(_view_device, MODIFIER)):
		view_down = false
	for btn in _held_slots.keys():
		var h: Dictionary = _held_slots[btn]
		if not bool(button_down.call(int(h.device), int(btn))):
			Input.action_release(String(h.action))
			_held_slots.erase(btn)


func _physics_process(_delta: float) -> void:
	# Keep a tap-fired ability "pressed" for two physics ticks so both
	# _process and _physics_process pollers see is_action_just_pressed.
	if _ability_frames > 0:
		_ability_frames -= 1
		if _ability_frames == 0 and InputMap.has_action(ABILITY_ACTION):
			Input.action_release(ABILITY_ACTION)


func _input(event: InputEvent) -> void:
	var b := event as InputEventJoypadButton
	if b == null:
		return
	if b.button_index == MODIFIER:
		_view_device = b.device
		_on_view(b.pressed)
		return
	if not SLOT_FOR.has(b.button_index):
		# Any other button pressed during a View hold (Start for the
		# View+Start bug-report capture, a face button...) makes the hold a
		# chord too, so letting go of View never also fires the ability.
		# The button keeps its own job; only the tap is cancelled.
		if b.pressed and view_down:
			chorded = true
		return
	if b.pressed and view_down and _active():
		var action := String(SLOT_FOR[b.button_index])
		chorded = true
		_suppress(b)
		get_viewport().set_input_as_handled()
		if InputMap.has_action(action):
			Input.action_press(action)
			_held_slots[b.button_index] = {"action": action, "device": b.device}
	elif not b.pressed and _held_slots.has(b.button_index):
		Input.action_release(String(_held_slots[b.button_index].action))
		_held_slots.erase(b.button_index)
		get_viewport().set_input_as_handled()


func _on_view(pressed: bool) -> void:
	if pressed:
		view_down = true
		view_time = 0.0
		chorded = false
		# The ability waits for the release (it might be a chord).
		if InputMap.has_action(ABILITY_ACTION):
			Input.action_release(ABILITY_ACTION)
		return
	var was_tap := view_down and not chorded and view_time <= tap_max()
	view_down = false
	if was_tap and _active() and InputMap.has_action(ABILITY_ACTION):
		Input.action_press(ABILITY_ACTION)
		_ability_frames = 2


## Undo whatever the D-pad press itself did to the InputMap actions bound to
## it (toggle_map, inventory, gadget_cycle...), so the chord is the only
## thing that happens.
func _suppress(b: InputEventJoypadButton) -> void:
	for action in InputMap.get_actions():
		var a := String(action)
		if a.begins_with("ui_"):
			continue
		if InputMap.event_is_action(b, a, true):
			Input.action_release(a)


## Label for docs / hints: "View + D-pad up" for slot i (0-based).
static func slot_label(i: int) -> String:
	var dirs := ["D-pad up", "D-pad right", "D-pad down", "D-pad left"]
	return "View + %s" % dirs[i] if i >= 0 and i < dirs.size() else ""
