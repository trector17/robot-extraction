class_name RaidClockWidget
extends Control
## HUD raid timer. Hidden until the player asks for it (playtest 12/18): the
## raid_info action (Left Alt) shows it under the compass strip for
## show_seconds, then it fades; pressing again starts the time over. On a pad
## (no spare button) holding the run log does the same. Banners and log lines
## from DeployWorld carry the timed warnings, so nothing depends on it being
## open. Tuning: data/mechanics/controls.json "raid_panel".
##
## Tyler 12/21: for the last auto_show_seconds (30) of the raid it pops up on
## its own and stays until the raid ends, so the final countdown can't be
## missed. It sits in the same under-compass slot, not the screen centre.
##
## Shows the time left, one pip per Outer
## Yard extract (green open, flashing amber closing, grey closed) and what
## happens next: which beacon goes dark and when, or that only Red Yard
## lifts are left. Turns red and pulses in the last minutes.

const ControlsConfig := preload("res://scripts/input/controls_config.gd")
const PadInputScript := preload("res://scripts/input/pad_input.gd")
const ACTION := "raid_info"
const ALT_TAB_TIME := 1.0  # a focus loss this soon after the press was Alt+Tab
const W := 420.0
const H := 82.0  # C121: taller for the pip labels
const C_CYAN := Color(0.55, 0.95, 1.0)
const C_OPEN := Color("79ead4")
const C_AMBER := Color(1.0, 0.8, 0.15)
const C_RED := Color(1.0, 0.25, 0.18)
const C_GREY := Color(0.42, 0.42, 0.45)

var clock: RaidClock
var _font: Font
var _t: float = 0.0
var _left: float = 0.0          # seconds until it is gone, fade included
var _left_before: float = 0.0   # what _left was before the last press
var _since_press: float = INF


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = preload("res://art/barlow/BarlowCondensed-SemiBold.ttf")
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	offset_left = -W * 0.5
	offset_right = W * 0.5
	visible = false
	_place()


static func show_seconds() -> float:
	return ControlsConfig.num("raid_panel", "show_seconds", 10.0)


static func auto_show_seconds() -> float:
	return ControlsConfig.num("raid_panel", "auto_show_seconds", 30.0)


## True in the last auto_show_seconds of a running raid.
func in_final_stretch() -> bool:
	if clock == null or not is_instance_valid(clock):
		return false
	return clock.remaining > 0.0 and clock.remaining <= auto_show_seconds()


static func fade_seconds() -> float:
	return maxf(0.01, ControlsConfig.num("raid_panel", "fade_seconds", 0.8))


## Shows the panel, or starts its time over.
func reveal() -> void:
	_left_before = _left
	_left = show_seconds() + fade_seconds()
	_since_press = 0.0
	_apply()


func _process(delta: float) -> void:
	if _asked():
		reveal()
	tick(delta)


func _asked() -> bool:
	var hud := get_parent()
	if hud != null and hud.has_method("modal_open") and bool(hud.call("modal_open")):
		return false
	if InputMap.has_action(ACTION) and Input.is_action_just_pressed(ACTION):
		return true
	return PadInputScript.using_gamepad and InputMap.has_action("log_history") and Input.is_action_just_pressed("log_history")


func tick(delta: float) -> void:
	_t += delta
	_since_press += delta
	_left = maxf(0.0, _left - delta)
	_apply()
	if visible:
		queue_redraw()


## Fades through self_modulate: modulate belongs to Settings > HUD opacity.
func _apply() -> void:
	var auto := in_final_stretch()
	visible = _left > 0.0 or auto
	self_modulate.a = 1.0 if auto else clampf(_left / fade_seconds(), 0.0, 1.0)
	_place()


func _place() -> void:
	var top := CompassStrip.strip_bottom(get_parent())
	if not is_equal_approx(offset_top, top) or not is_equal_approx(offset_bottom, top + H):
		offset_top = top
		offset_bottom = top + H


## Alt+Tab: the Alt that left the window wasn't a request for the clock.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _since_press < ALT_TAB_TIME:
		_left = _left_before
		_since_press = INF
		_apply()


func _draw() -> void:
	if clock == null or not is_instance_valid(clock) or _font == null:
		return
	var rem := clock.remaining
	var nxt := clock.next_closure()
	var offline := clock.outer_open_count() == 0 and not clock.schedule.is_empty()
	var pulse := 0.5 + 0.5 * sin(_t * 6.0)
	var col := C_CYAN
	if rem <= clock.final_warning_seconds:
		col = C_RED.lerp(Color.WHITE, 0.35 * pulse)
	elif offline:
		col = C_RED
	elif not nxt.is_empty() and float(nxt["in"]) <= clock.warning_seconds:
		col = C_AMBER

	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.02, 0.05, 0.07, 0.72)
	bg.border_color = Color(col, 0.85)
	bg.set_border_width_all(2)
	bg.set_corner_radius_all(6)
	draw_style_box(bg, Rect2(Vector2.ZERO, Vector2(W, H)))

	# Line 1: RAID  23:41   [pips]. C121 (playtest 2, RAID-4): every pip is
	# labelled with its beacon (first word) and when it goes dark, so the
	# player can tell which pip is which and plan the route.
	_text(Vector2(14, 30), "RAID", 15, Color(col, 0.8))
	_text(Vector2(62, 33), RaidClock.fmt(rem), 30, col)
	var n := clock.schedule.size()
	var step := pip_step(n)
	if n > 0:
		# The heading sits left of the pip labels and must clear the timer (ends near x 150).
		var right := W - 30 - (n - 1) * step - step * 0.5 - 4.0
		var head := "OUTER EXITS" if right - 150.0 >= 88.0 else ("EXITS" if right - 150.0 >= 40.0 else "")
		if head != "":
			_text(Vector2(right - 100.0, 25), head, 13, Color(0.8, 0.85, 0.88), HORIZONTAL_ALIGNMENT_RIGHT, 100)
	for i in n:
		var e: Dictionary = clock.schedule[i]
		var at := Vector2(W - 30 - (n - 1 - i) * step, 20)
		var p: ExtractPoint = e["point"] if is_instance_valid(e["point"]) else null
		var pc := C_OPEN
		if e["done"] or p == null:
			pc = C_GREY
		elif p.closes_in >= 0.0:
			pc = C_AMBER if pulse > 0.4 else Color(C_AMBER, 0.25)
		draw_circle(at, 8.5, Color(0, 0, 0, 0.7))
		if e["done"]:
			draw_arc(at, 7.0, 0, TAU, 18, pc, 2.0)
			draw_line(at + Vector2(-4.5, -4.5), at + Vector2(4.5, 4.5), pc, 2.0)
			draw_line(at + Vector2(-4.5, 4.5), at + Vector2(4.5, -4.5), pc, 2.0)
		else:
			draw_circle(at, 7.0, pc)
		var tag := pip_label(e)
		var tcol := C_GREY if (e["done"] or p == null) else (C_AMBER if p.closes_in >= 0.0 else Color(0.85, 0.92, 0.92))
		_text(at + Vector2(-step * 0.5, 21), String(tag["name"]), 11, tcol, HORIZONTAL_ALIGNMENT_CENTER, step)
		_text(at + Vector2(-step * 0.5, 33), String(tag["when"]), 11, Color(tcol, 0.8), HORIZONTAL_ALIGNMENT_CENTER, step)

	# Line 2: what happens next
	var line := ""
	var lc := Color(0.9, 0.95, 0.95)
	if clock.schedule.is_empty():
		line = "Extract before the link times out"
	elif offline:
		var last := clock.last_call_in()
		if clock._lifts.is_empty():
			line = "OUTER EXITS DARK"
		elif last > 0.0:
			line = "OUTER EXITS DARK · LAST LIFT CALL %s" % RaidClock.fmt(last)
		else:
			line = "TOO LATE TO CALL A LIFT"
		lc = C_RED if pulse > 0.3 else Color(C_RED, 0.6)
	elif not nxt.is_empty():
		var p2: ExtractPoint = nxt["point"]
		line = "%s goes dark in %s" % [p2.display_name, RaidClock.fmt(float(nxt["in"]))]
		if float(nxt["in"]) <= clock.warning_seconds:
			lc = C_AMBER
	_text(Vector2(0, H - 10), line, 15, lc, HORIZONTAL_ALIGNMENT_CENTER, W)


## C121: horizontal distance between pip centres (wide enough for a label).
static func pip_step(n: int) -> float:
	if n <= 1:
		return 56.0
	return clampf((W - 200.0) / float(n - 1), 34.0, 56.0)


## C121: {name, when} under a pip: "RUST" / "at 20:00" while open,
## the countdown while it is closing, "DARK" once closed.
static func pip_label(e: Dictionary) -> Dictionary:
	var p: Variant = e.get("point")
	var nm := RaidClock.short_name(String((p as ExtractPoint).display_name)) if is_instance_valid(p) and p is ExtractPoint else "?"
	var when := "at " + RaidClock.fmt(float(e.get("at", 0.0)))
	if bool(e.get("done", false)) or not is_instance_valid(p):
		when = "DARK"
	elif (p as ExtractPoint).closes_in >= 0.0:
		when = RaidClock.fmt((p as ExtractPoint).closes_in)
	return {"name": nm, "when": when}


func _text(pos: Vector2, s: String, size: int, col: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0) -> void:
	draw_string_outline(_font, pos, s, align, width, size, 4, Color(0, 0, 0, 0.9))
	draw_string(_font, pos, s, align, width, size, col)
