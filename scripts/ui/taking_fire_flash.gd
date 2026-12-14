class_name TakingFireFlash
extends Control
## "TAKING FIRE" warning drawn inside a full-screen HUD window (loot window,
## Tab inventory) when the player is hit while it is open (C17, playtest
## P M-7 / REDYARD-5: a tester died in the Red Yard with the loot window up
## and never saw it coming). A red edge flash plus a banner naming who hit
## which part and the chassis state. Fades out FADE_TIME after the last hit.
## The HUD adds it to the open window (Hud.on_player_damaged); it never takes
## the mouse, so dragging items keeps working under it.

const HOLD_TIME := 1.4    # full strength after the last hit
const FADE_TIME := 0.8
const EDGE := 46.0        # width of the red edge band, px
const BANDS := 10

var t: float = 0.0        # seconds since the last hit
var hits: int = 0
var banner: PanelContainer
var title: Label
var sub: Label


func _ready() -> void:
	name = "TakingFire"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 50
	banner = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.32, 0.02, 0.02, 0.92)
	sb.border_color = Color(1.0, 0.25, 0.2)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 2
	sb.content_margin_bottom = 3
	banner.add_theme_stylebox_override("panel", sb)
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.anchor_left = 0.5
	banner.anchor_right = 0.5
	banner.anchor_top = 0.0
	banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	banner.offset_top = 18  # over the window title bar, clear of the grids
	add_child(banner)
	var v := HBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 16)
	banner.add_child(v)
	title = Label.new()
	title.text = "TAKING FIRE"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color(1.0, 0.86, 0.8))
	v.add_child(title)
	sub = Label.new()
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sub.size_flags_vertical = Control.SIZE_FILL
	sub.add_theme_font_size_override("font_size", 15)
	sub.add_theme_color_override("font_color", Color(1.0, 0.7, 0.62))
	v.add_child(sub)
	visible = false


## A hit landed: restart the flash. detail is the small line under the title.
func ping(detail: String) -> void:
	t = 0.0
	hits += 1
	sub.text = detail
	visible = true
	queue_redraw()


## 0..1 strength of the warning right now.
func strength() -> float:
	if not visible:
		return 0.0
	if t <= HOLD_TIME:
		return 1.0
	return clampf(1.0 - (t - HOLD_TIME) / FADE_TIME, 0.0, 1.0)


func active() -> bool:
	return strength() > 0.0


func _process(delta: float) -> void:
	if not visible:
		return
	t += delta
	var s := strength()
	if s <= 0.0:
		visible = false
		return
	# The banner blinks hard for the first half second, then holds.
	var blink := 1.0 if t > 0.5 or A11y.steady() else (0.55 + 0.45 * absf(cos(t * 14.0)))  # C55
	banner.modulate.a = s * blink
	queue_redraw()


func _draw() -> void:
	var s := strength()
	if s <= 0.0:
		return
	var pulse := 0.75 + 0.25 * absf(cos(t * 9.0)) if t < 0.6 and not A11y.steady() else 0.85
	pulse *= 1.0 if not A11y.steady() else 0.5  # C55: a softer, steady edge
	var r := Rect2(Vector2.ZERO, size)
	var w := EDGE / BANDS
	for i in BANDS:
		var a := s * pulse * 0.55 * (1.0 - float(i) / BANDS)
		var c := Color(1.0, 0.08, 0.05, a)
		var o := w * i
		draw_rect(Rect2(o, o, r.size.x - 2 * o, w), c)                       # top
		draw_rect(Rect2(o, r.size.y - o - w, r.size.x - 2 * o, w), c)        # bottom
		draw_rect(Rect2(o, o + w, w, r.size.y - 2 * o - 2 * w), c)           # left
		draw_rect(Rect2(r.size.x - o - w, o + w, w, r.size.y - 2 * o - 2 * w), c)  # right
