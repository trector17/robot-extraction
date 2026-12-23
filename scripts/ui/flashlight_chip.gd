class_name FlashlightChip
extends Control
## HUD chip for the flashlight: a small torch icon, the key and a battery bar.
## Sits on the left edge, below the middle of the screen (raid UI stays out of
## the centre). Shown only when it has something to say: the light is on, the
## cell is not full, it ran dry, or it is dark and the light is still off.
## Redraws only when its state changes (docs: raid UI redraw rule).

const W := 150.0
const H := 34.0
const C_ON := Color(1.0, 0.9, 0.55)
const C_OFF := Color(0.62, 0.68, 0.74)
const C_LOW := Color(1.0, 0.45, 0.3)

var flashlight: Flashlight = null
var _sig: String = ""


static func attach(hud: Node, f: Flashlight) -> FlashlightChip:
	var c := FlashlightChip.new()
	c.name = "FlashlightChip"
	c.flashlight = f
	hud.add_child(c)
	return c


## "T" on keyboard, "View+R3" on a pad.
static func key_label(pad: bool) -> String:
	return "View+R3" if pad else ControlHints.key_for(Flashlight.ACTION, false)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(W, H)
	set_anchors_preset(Control.PRESET_CENTER_LEFT)
	offset_left = 16.0
	offset_right = 16.0 + W
	offset_top = 108.0
	offset_bottom = 108.0 + H
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS


func should_show() -> bool:
	if flashlight == null or not is_instance_valid(flashlight):
		return false
	var f := flashlight
	# A new pilot's first raid keeps the minimal HUD: no chip until they use the light.
	if not f.on and bool(get_parent().get("minimal")):
		return false
	return f.on or f.locked_out or f.fraction() < 0.995 or f.wants_hint()


func _process(_delta: float) -> void:
	var show_it := should_show()
	if show_it != visible:
		visible = show_it
	if not show_it:
		_sig = ""
		return
	var f := flashlight
	var pad := ControlHints.PadInputScript.using_gamepad
	var sig := "%d|%d|%d|%d|%s" % [int(f.on), int(f.locked_out), roundi(f.fraction() * 50.0), int(f.fraction() < 0.15 and f.on and int(Time.get_ticks_msec() / 160) % 2 == 0), key_label(pad)]
	if sig != _sig:
		_sig = sig
		queue_redraw()


func _draw() -> void:
	if flashlight == null:
		return
	var f := flashlight
	var font := ThemeDB.fallback_font
	var col := C_ON if f.on else C_OFF
	if f.locked_out or (f.on and f.fraction() < 0.15):
		col = C_LOW
	draw_rect(Rect2(Vector2.ZERO, Vector2(W, H)), Color(0, 0, 0, 0.5))
	draw_rect(Rect2(Vector2.ZERO, Vector2(W, H)), Color(1, 1, 1, 0.12), false, 1.0)
	# Torch: body, head, and a beam wedge while lit.
	draw_rect(Rect2(8, 14, 12, 7), col)
	draw_rect(Rect2(20, 12, 5, 11), col.darkened(0.2))
	if f.on:
		draw_colored_polygon(PackedVector2Array([Vector2(26, 17.5), Vector2(40, 8), Vector2(40, 27)]), Color(col, 0.55))
	var pad := ControlHints.PadInputScript.using_gamepad
	var label := "[%s]" % key_label(pad)
	if f.locked_out:
		label += " CHARGING"
	elif f.on:
		label += " ON"
	draw_string(font, Vector2(46, 14), label, HORIZONTAL_ALIGNMENT_LEFT, W - 50.0, 12, col)
	# Battery bar.
	var bar := Rect2(46, 21, W - 56.0, 6)
	draw_rect(bar, Color(0, 0, 0, 0.6))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * f.fraction(), bar.size.y)), col)
