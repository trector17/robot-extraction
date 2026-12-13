class_name PadFocus
extends Node
## C34: Godot focus navigation for a menu, but only while you're on a pad.
##
## Menu buttons are built with focus off (Style.button) so a mouse click
## never leaves a focused button that Space / Enter would press again. A
## PadFocus child turns focus on for every button, slider, option list and
## marked panel under `root` as soon as a gamepad button or stick is used
## (D-pad / left stick move, A presses, see InputSetup ui_accept / ui_cancel),
## grabs a sensible first control, and turns it all off again on the next
## mouse click or key press.
##
## Mark custom rows / cards with set_meta("pad_focus", true) (they must
## handle "ui_accept" in _gui_input), and anything to skip with
## set_meta("pad_skip", true).

const PadInputScript := preload("res://scripts/input/pad_input.gd")

var root: Control
## () -> Control : what to focus first (may return null: first focusable).
var first_fn: Callable
var active: bool = false


static func attach(p_root: Control, p_first: Callable = Callable()) -> PadFocus:
	var f := PadFocus.new()
	f.name = "PadFocus"
	f.root = p_root
	f.first_fn = p_first
	p_root.add_child(f)
	return f


func _ready() -> void:
	# Inherits pausing: the pause menu's own root runs while paused, the
	# mech bay's doesn't (so it never steals focus from the pause menu).
	get_tree().node_added.connect(_on_node_added)


func _exit_tree() -> void:
	if get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)


func _on_node_added(n: Node) -> void:
	if active and n is Control and is_instance_valid(root) and root.is_ancestor_of(n):
		_apply(n as Control, true)


static func _wants_focus(c: Control) -> bool:
	if c.has_meta("pad_skip"):
		return false
	return c.has_meta("pad_focus") or c is BaseButton or c is Range and not (c is ScrollBar or c is ProgressBar)


func _apply(c: Control, on: bool) -> void:
	if c is LineEdit or c is TextEdit:
		# Text boxes would trap the D-pad; reachable by mouse only.
		c.focus_mode = Control.FOCUS_CLICK
		return
	if _wants_focus(c):
		c.focus_mode = Control.FOCUS_ALL if on else Control.FOCUS_NONE


func set_active(on: bool) -> void:
	active = on
	_walk(root, on)
	if not on:
		var fo := get_viewport().gui_get_focus_owner() if get_viewport() else null
		if fo != null and root.is_ancestor_of(fo):
			fo.release_focus()


func _walk(n: Node, on: bool) -> void:
	if n is Control and n != root:
		_apply(n as Control, on)
	for ch in n.get_children():
		_walk(ch, on)


static func _is_pad(event: InputEvent) -> bool:
	if event is InputEventJoypadButton:
		return (event as InputEventJoypadButton).pressed
	if event is InputEventJoypadMotion:
		var m := event as InputEventJoypadMotion
		return (m.axis == JOY_AXIS_LEFT_X or m.axis == JOY_AXIS_LEFT_Y) and absf(m.axis_value) > 0.5
	return false


func _input(event: InputEvent) -> void:
	if root == null or not is_instance_valid(root) or not root.is_visible_in_tree():
		return
	if _is_pad(event):
		PadInputScript.note_event(event)
		if not active:
			set_active(true)
		var fo := get_viewport().gui_get_focus_owner()
		if fo == null or not root.is_ancestor_of(fo) or not fo.is_visible_in_tree():
			if focus_first():
				get_viewport().set_input_as_handled()
	elif active and ((event is InputEventMouseButton and event.pressed) or (event is InputEventKey and event.pressed)):
		set_active(false)


## Focuses first_fn's control, or the first focusable one. True if it did.
func focus_first() -> bool:
	var c: Control = null
	if first_fn.is_valid():
		c = first_fn.call() as Control
	if c == null or not c.is_visible_in_tree() or c.focus_mode == Control.FOCUS_NONE:
		c = _first_focusable(root)
	if c == null:
		return false
	c.grab_focus()
	return true


func _first_focusable(n: Node) -> Control:
	for ch in n.get_children():
		if ch is Control:
			var c := ch as Control
			if not c.is_visible_in_tree():
				continue
			if c.focus_mode == Control.FOCUS_ALL and c != root:
				return c
			var deeper := _first_focusable(c)
			if deeper != null:
				return deeper
	return null
