class_name ControlHints
extends Label
## C19: the in-run controls line (bottom right of the HUD), built from the
## live InputMap instead of a hard-coded string.
## - Keys come from the player's actual bindings (Settings > Controls
##   rebinds rewrite the InputMap, so the next frame shows the new key).
## - When a gamepad was the last device used (PadInput.using_gamepad), pad
##   button names are shown instead. An action with no pad button keeps its
##   key label.
## - Raid hints show navigation shortcuts and the crate drop key when carrying.
##   Interaction prompts stay by the reticle. The Ring has its own control list.
## - Hidden (empty text) while a window or menu is up: Tab inventory, loot
##   window, full map, hack overlay, pause menu, death or run end.
## Settings > "Show control hints" still toggles the node's visibility (Hud).
##
## Hud adds one with ControlHints.create(hud); the Ring sets context "ring"
## (no yard-only keys there).

const PadInputScript := preload("res://scripts/input/pad_input.gd")

const FONT_SIZE := 13
const WIDTH := 600.0
const SEP := " · "

const PAD_BUTTONS := {
	JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
	JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
	JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3",
	JOY_BUTTON_BACK: "View", JOY_BUTTON_START: "Menu", JOY_BUTTON_GUIDE: "Guide",
	JOY_BUTTON_DPAD_UP: "D-pad up", JOY_BUTTON_DPAD_DOWN: "D-pad down",
	JOY_BUTTON_DPAD_LEFT: "D-pad left", JOY_BUTTON_DPAD_RIGHT: "D-pad right",
}
const MOUSE_BUTTONS := {
	MOUSE_BUTTON_LEFT: "LMB", MOUSE_BUTTON_RIGHT: "RMB", MOUSE_BUTTON_MIDDLE: "MMB",
	MOUSE_BUTTON_XBUTTON1: "Mouse4", MOUSE_BUTTON_XBUTTON2: "Mouse5",
	MOUSE_BUTTON_WHEEL_UP: "Wheel up", MOUSE_BUTTON_WHEEL_DOWN: "Wheel down",
}
const KEY_SHORT := {"Escape": "Esc", "Control": "Ctrl"}

## "yard" (raids) or "ring" (no inventory, map, run log, loot or crates).
var context: String = "yard"
## Null in tests that only use the static builders.
var hud: Node = null
## Testing / screenshots: force pad (true) or keyboard (false) labels; null
## follows PadInput.using_gamepad.
var force_pad: Variant = null

var _yard_key: Array = []
var _age := 0.0


static func create(p_hud: Node) -> ControlHints:
	var h := ControlHints.new()
	h.name = "ControlsHint"
	h.hud = p_hud
	return h


func _ready() -> void:
	# Keeps polling under the pause menu so the line is gone while it's up.
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_font_size_override("font_size", FONT_SIZE)
	add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	add_theme_constant_override("outline_size", 6)
	horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	autowrap_mode = TextServer.AUTOWRAP_OFF  # wrap_entries() breaks between entries
	custom_minimum_size = Vector2(WIDTH, 0)
	# Bottom-right corner; extra lines grow upward, toward the gadget belt.
	set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	offset_left = -16.0 - WIDTH
	offset_right = -16.0
	offset_top = -14.0
	offset_bottom = -14.0
	refresh()


func _process(delta: float) -> void:
	# The raid line only depends on the pad / crate / zoom state and the key
	# bindings, so re-lay it out when that changes (and twice a second for a
	# rebind), not every frame. The ring line reads more live state: always.
	if context == "yard" and not is_hidden():
		_age += delta
		var p := _player()
		var key: Array = [_pad(), p != null and p.get("carried_crate") != null, p is PlayerRobot and (p as PlayerRobot).can_zoom(), context]
		if key == _yard_key and _age < 0.5:
			return
		_yard_key = key
	else:
		_yard_key = []
	_age = 0.0
	refresh()


## Rebuilds the line from the current state (cheap; only re-lays out when
## the text actually changes).
func refresh() -> void:
	var t := ""
	if not is_hidden():
		var pad := _pad()
		if context == "yard":
			var p := _player()
			t = wrap_entries(_raid_text(p != null and p.get("carried_crate") != null, pad, p is PlayerRobot and (p as PlayerRobot).can_zoom(), Flashlight.of(p) != null))
		else:
			t = wrap_entries(build_text(gather_state(), pad, context))
	if t != text:
		text = t


static func _raid_text(carrying: bool, pad: bool, can_zoom: bool = false, has_flashlight: bool = false) -> String:
	var entries := [
		"%s Cargo" % key_for("inventory", pad),
		"%s Map" % key_for("toggle_map", pad),
		"hold %s log history" % key_for("log_history", pad),
	]
	if pad:
		entries[2] += " + raid clock"  # no pad button of its own
	else:
		entries.append("%s Raid clock" % key_for("raid_info", false))
		if can_zoom:
			entries.append("%s Zoom" % zoom_label())
	if has_flashlight:
		entries.append("%s Flashlight" % FlashlightChip.key_label(pad))
	if carrying:
		entries.push_front("%s Drop crate" % key_for("drop_crate", pad))
	return SEP.join(entries)


## Breaks each line only between entries (at the " · " separators), so a key
## never ends up on a different line from its action.
func wrap_entries(t: String) -> String:
	var font := get_theme_font("font")
	if font == null:
		return t
	var out: Array[String] = []
	for line in t.split("\n"):
		var cur := ""
		for e in line.split(SEP):
			var next := e if cur == "" else cur + SEP + e
			if cur != "" and font.get_string_size(next, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x > WIDTH - 8.0:
				out.append(cur)
				cur = e
			else:
				cur = next
		out.append(cur)
	return "\n".join(out)


func _pad() -> bool:
	return bool(force_pad) if force_pad != null else PadInputScript.using_gamepad


# ------------------------------------------------------------------ state
func _player() -> Node:
	if hud == null or not is_instance_valid(hud):
		return null
	var p: Variant = hud.get("player")
	return p if p is Node and is_instance_valid(p) else null


func _yard() -> Node:
	return get_tree().get_first_node_in_group("yard") if is_inside_tree() else null


## True while something covers the play view: a HUD window, the full map,
## a hack overlay, the pause menu, death or run end.
func is_hidden() -> bool:
	if is_inside_tree() and get_tree().paused:
		return true
	if hud != null and is_instance_valid(hud) and hud.has_method("modal_open") and bool(hud.call("modal_open")):
		return true
	var p := _player()
	if p != null and bool(p.get("dead")):
		return true
	var y := _yard()
	if y != null:
		if bool(y.get("run_over")):
			return true
		var mm: Variant = y.get("minimap")
		if mm is Node and is_instance_valid(mm) and bool((mm as Node).get("full_open")):
			return true
		var ev: Variant = y.get("events")
		if ev is Node and is_instance_valid(ev):
			var ov: Variant = (ev as Node).get("overlay")
			if ov is Node and is_instance_valid(ov) and bool((ov as Node).get("active")):
				return true
	return false


## What the player could do right now, read from the live game.
func gather_state() -> Dictionary:
	var st := {}
	var p := _player()
	if p == null:
		return st
	if p.get("carried_crate") != null:
		st["carrying"] = true
	var verb := interact_verb(p.call("interact_target") if p.has_method("interact_target") else {}, p.get("carried_crate") != null)
	if verb != "":
		st["interact"] = verb
	elif p.has_method("has_interact_target") and bool(p.call("has_interact_target")):
		st["interact"] = "interact"  # raid events (supply drop, hack terminal)
	var belt := p.get_node_or_null("GadgetBelt")
	if belt != null and belt.has_method("total") and int(belt.call("total")) > 0:
		st["gadgets"] = true
	var abl := p.get_node_or_null("CoreAbility")
	if abl != null and String(abl.get("ability_id")) != "" and bool(abl.call("is_ready")):
		st["ability"] = AbilityDB.ability_name(String(abl.get("ability_id")))
	var ws: Variant = p.get("weapons")
	var parts: Variant = p.get("parts")
	if ws is Object and ws.has_method("behaviour") and parts is Dictionary:
		for slot in ["weapon_l", "weapon_r"]:
			if parts.has(slot) and not bool(parts[slot].get("destroyed", false)) and String(ws.call("behaviour", slot)) == "charge":
				st["charge"] = true
			if parts.has(slot) and not bool(parts[slot].get("destroyed", false)) and String(ws.call("behaviour", slot)) in DashGuard.MELEE_BEHAVIOURS:
				st["guard"] = true  # C72
	return st


## The hint verb for PlayerRobot.interact_target() (the same target the
## Interact key drives), or "" when there is none.
static func interact_verb(t: Dictionary, carrying: bool) -> String:
	var n: Variant = t.get("node")
	if not (n is Node and is_instance_valid(n)):
		return ""
	match String(t.get("kind", "")):
		"pickup":
			return "pick up"
		"wreck":
			return "loot wreck"
		"world":
			if n is LockedCrate:
				return "" if carrying else "lift crate"
			if n is LootContainer:
				return "open container" if (n as LootContainer).current_search_time() <= 0.0 else "search container"
			return "interact"
	return ""


# ---------------------------------------------------------------- builders
## The whole line. Entries that matter right now come first, on their own
## line; the standing controls follow.
static func build_text(st: Dictionary, pad: bool, ctx: String = "yard") -> String:
	var now: Array[String] = []
	var base: Array[String] = []
	if st.has("interact"):
		now.append("%s %s" % [key_for("interact", pad), st["interact"]])
	if bool(st.get("carrying", false)) and ctx == "yard":
		now.append("%s drop crate" % key_for("drop_crate", pad))
	if st.has("ability"):
		now.append("%s %s" % [key_for("core_ability", pad), st["ability"]])
	if bool(st.get("gadgets", false)):
		now.append("%s gadget" % key_for("gadget_use", pad))
		now.append("%s next gadget" % key_for("gadget_cycle", pad))

	base.append("%s move" % move_label(pad))
	base.append("%s aim" % ("RS" if pad else "Mouse"))
	var fire := "%s/%s fire arms" % [key_for("fire_left", pad), key_for("fire_right", pad)]
	if bool(st.get("charge", false)):
		fire += " (hold to charge)"
	base.append(fire)
	base.append("%s boost" % key_for("boost", pad))
	base.append("%s dash" % key_for("dash", pad))
	if bool(st.get("guard", false)):
		base.append("hold %s guard" % ("LT+RT" if pad else key_for(DashGuard.ACTION, false)))  # C72
	base.append("%s vent" % key_for("vent", pad))
	base.append("%s camera" % key_for("camera_toggle", pad))
	if ctx == "yard":
		base.append("%s inventory" % key_for("inventory", pad))
		if InputMap.has_action("toggle_map"):
			base.append("%s map" % key_for("toggle_map", pad))
		# C18 run log (PR 110): shown once its action exists.
		if InputMap.has_action("log_history"):
			base.append("hold %s log history" % key_for("log_history", pad))
	base.append("%s pause%s" % [key_for("release_mouse", pad), " (forfeit)" if ctx == "ring" else ""])
	var out := SEP.join(base)
	if not now.is_empty():
		out = SEP.join(now) + "\n" + out
	return out


## "WASD" for the default keys; otherwise the four bound keys in
## forward-left-back-right order; "LS" on a pad.
static func move_label(pad: bool) -> String:
	if pad:
		return key_for("move_forward", true)
	var ks: Array[String] = []
	for a in ["move_forward", "move_left", "move_back", "move_right"]:
		ks.append(key_for(a, false))
	var joined := "".join(ks)
	return joined if joined.length() == 4 else "/".join(ks)


## "Wheel" for the default zoom bindings, else both keys.
static func zoom_label() -> String:
	var a := key_for("zoom_in", false)
	var b := key_for("zoom_out", false)
	return "Wheel" if a == "Wheel up" and b == "Wheel down" else "%s/%s" % [a, b]


## Display label of the first event bound to `action` for the device kind.
## Pad: a button / stick / trigger name, or the key label when the action
## has no pad input. Keyboard: the key or mouse button. "?" if unbound.
static func key_for(action: String, pad: bool) -> String:
	if not InputMap.has_action(action):
		return "?"
	var evs := InputMap.action_get_events(action)
	if pad:
		for ev in evs:
			var l := pad_label(ev)
			if l != "":
				return l
	for ev in evs:
		var l := kbm_label(ev)
		if l != "":
			return l
	if not pad:
		for ev in evs:
			var l := pad_label(ev)
			if l != "":
				return l
	return "?"


static func kbm_label(ev: InputEvent) -> String:
	if ev is InputEventKey:
		var k := ev as InputEventKey
		var code := k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
		var s := OS.get_keycode_string(code)
		if code == KEY_ALT and k.location == KEY_LOCATION_LEFT:
			return "Left Alt"
		return String(KEY_SHORT.get(s, s))
	if ev is InputEventMouseButton:
		var b := int((ev as InputEventMouseButton).button_index)
		return String(MOUSE_BUTTONS.get(b, "Mouse%d" % b))
	return ""


static func pad_label(ev: InputEvent) -> String:
	if ev is InputEventJoypadButton:
		var b := int((ev as InputEventJoypadButton).button_index)
		return String(PAD_BUTTONS.get(b, "Button %d" % b))
	if ev is InputEventJoypadMotion:
		match (ev as InputEventJoypadMotion).axis:
			JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y: return "LS"
			JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y: return "RS"
			JOY_AXIS_TRIGGER_LEFT: return "LT"
			JOY_AXIS_TRIGGER_RIGHT: return "RT"
	return ""
