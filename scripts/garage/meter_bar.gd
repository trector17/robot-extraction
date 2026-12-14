extends Control
## A small drawn bar: fill (value / max_value) in `color`, optional marker
## line, optional overflow section in red, and text drawn on top.
## Used for budgets (tall, with text) and condition bars (thin, no text).

var value: float = 0.0
var max_value: float = 1.0
var color: Color = Color(0.4, 0.9, 0.5)
var back_color: Color = Color(0.13, 0.14, 0.17)
var left_text: String = ""
var right_text: String = ""
var font_size: int = UiFont.MIN_SIZE  # C125 readable floor
## Values above max_value are drawn as an overflow stripe up to this many times max.
var overflow_scale: float = 1.5
var ticks: int = 0


func _init(h: float = 6.0) -> void:
	custom_minimum_size = Vector2(24, h)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_values(v: float, mx: float, c: Color, ltxt: String = "", rtxt: String = "") -> void:
	value = v
	max_value = mx
	color = c
	left_text = ltxt
	right_text = rtxt
	queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r, back_color)
	var mx := maxf(max_value, 0.0001)
	var over := value > mx
	var full_w := size.x
	var cap_x := full_w
	if over:
		# Scale so the budget line sits inside the bar and overflow shows past it.
		cap_x = full_w / minf(value / mx, overflow_scale)
	var fill_w := clampf(value / mx, 0.0, 1.0) * cap_x
	draw_rect(Rect2(0, 0, fill_w, size.y), color)
	if over:
		draw_rect(Rect2(cap_x, 0, full_w - cap_x, size.y), Color(1.0, 0.25, 0.2))
		draw_line(Vector2(cap_x, 0), Vector2(cap_x, size.y), Color.WHITE, 2.0)
	for i in range(1, ticks):
		var x := cap_x * float(i) / ticks
		draw_line(Vector2(x, 0), Vector2(x, size.y), Color(0, 0, 0, 0.35), 1.0)
	draw_rect(r, Color(1, 1, 1, 0.08), false, 1.0)
	if left_text != "" or right_text != "":
		var font := get_theme_default_font()
		var y := (size.y + font_size * 0.72) * 0.5
		var shadow := Color(0, 0, 0, 0.85)
		if left_text != "":
			draw_string(font, Vector2(7, y + 1), left_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, shadow)
			draw_string(font, Vector2(6, y), left_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color.WHITE)
		if right_text != "":
			var w := font.get_string_size(right_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
			draw_string(font, Vector2(size.x - w - 5, y + 1), right_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, shadow)
			draw_string(font, Vector2(size.x - w - 6, y), right_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color.WHITE)
