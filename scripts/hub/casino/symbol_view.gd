class_name CasinoSymbolView
extends Control
## One slot reel window showing a Bolt Bandit symbol drawn from primitives.

var symbol: int = 0
var blur: bool = false
var flash: float = 0.0


func _init(px: Vector2 = Vector2(130, 130)) -> void:
	custom_minimum_size = px
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_symbol(s: int, p_blur: bool = false) -> void:
	symbol = s
	blur = p_blur
	queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.95, 0.93, 0.86).lerp(Color(1.0, 0.95, 0.5), flash)
	sb.border_color = Color(0.85, 0.65, 0.2)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(10)
	draw_style_box(sb, r)
	var c := size / 2 - Vector2(0, 10)
	var s := minf(size.x, size.y) * 0.3
	var col: Color = CasinoSlots.COLORS[symbol].darkened(0.15)
	if blur:
		col.a = 0.55
	draw_symbol(self, symbol, c, s, col)
	var font := ThemeDB.fallback_font
	var sym_name := CasinoSlots.NAMES[symbol]
	var fs := 18
	var w := font.get_string_size(sym_name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(font, Vector2(size.x / 2 - w / 2, size.y - 12), sym_name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.15, 0.15, 0.18, 0.55 if blur else 1.0))


static func draw_symbol(ci: CanvasItem, sym: int, c: Vector2, s: float, col: Color) -> void:
	var dark := Color(0.1, 0.1, 0.12, col.a)
	match sym:
		CasinoSlots.GEAR:
			var pts := PackedVector2Array()
			for i in 32:
				var a := i * TAU / 32.0
				var rr := s * (1.0 if (i / 2) % 2 == 0 else 0.78)
				pts.append(c + Vector2(cos(a), sin(a)) * rr)
			ci.draw_colored_polygon(pts, col)
			ci.draw_circle(c, s * 0.32, Color(0.95, 0.93, 0.86))
		CasinoSlots.BOLT:
			ci.draw_colored_polygon(PackedVector2Array([
				c + Vector2(0.25, -1.1) * s, c + Vector2(-0.6, 0.15) * s, c + Vector2(-0.05, 0.15) * s,
				c + Vector2(-0.3, 1.1) * s, c + Vector2(0.65, -0.2) * s, c + Vector2(0.08, -0.2) * s]), col)
		CasinoSlots.CHIP:
			ci.draw_circle(c, s, col)
			for i in 8:
				var a := i * TAU / 8.0
				ci.draw_circle(c + Vector2(cos(a), sin(a)) * s * 0.82, s * 0.13, Color(1, 1, 1, col.a))
			ci.draw_circle(c, s * 0.55, col.darkened(0.3))
		CasinoSlots.SKULL:
			ci.draw_circle(c + Vector2(0, -0.15) * s, s * 0.8, col)
			ci.draw_rect(Rect2(c + Vector2(-0.45, 0.35) * s, Vector2(0.9, 0.5) * s), col)
			ci.draw_circle(c + Vector2(-0.32, -0.15) * s, s * 0.22, dark)
			ci.draw_circle(c + Vector2(0.32, -0.15) * s, s * 0.22, dark)
			for k in 3:
				ci.draw_rect(Rect2(c + Vector2(-0.3 + k * 0.24, 0.55) * s, Vector2(0.1, 0.3) * s), dark)
		CasinoSlots.CORE:
			var hex := PackedVector2Array()
			for i in 6:
				var a := i * TAU / 6.0 + PI / 6
				hex.append(c + Vector2(cos(a), sin(a)) * s)
			ci.draw_colored_polygon(hex, col)
			ci.draw_circle(c, s * 0.45, Color(1, 0.85, 1, col.a))
		_:
			var font := ThemeDB.fallback_font
			var fs := int(s * 2.4)
			var w := font.get_string_size("7", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			ci.draw_string(font, c + Vector2(-w / 2, fs * 0.36), "7", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
