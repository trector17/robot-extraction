class_name CasinoCardView
extends Control
## One playing card drawn from primitives: rank in the corners and a
## procedurally drawn suit pip (spade, heart, diamond, club). Red or black.

const W := 70.0
const H := 100.0

var card: int = 0
var face_down: bool = false


func _init(p_card: int = 0, p_face_down: bool = false) -> void:
	card = p_card
	face_down = p_face_down
	custom_minimum_size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, Vector2(W, H))
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(7)
	sb.set_border_width_all(2)
	if face_down:
		sb.bg_color = Color(0.55, 0.1, 0.12)
		sb.border_color = Color(1.0, 0.8, 0.3)
		draw_style_box(sb, r)
		for i in 5:
			var y := 16.0 + i * 17.0
			draw_line(Vector2(10, y), Vector2(W - 10, y + 8), Color(1.0, 0.8, 0.3, 0.5), 2.0)
		_draw_bolt(Vector2(W / 2, H / 2), 16.0, Color(1.0, 0.85, 0.3))
		return
	sb.bg_color = Color(0.97, 0.96, 0.92)
	sb.border_color = Color(0.25, 0.25, 0.3)
	draw_style_box(sb, r)
	var col := Color(0.82, 0.1, 0.12) if CasinoBlackjack.is_red(card) else Color(0.08, 0.08, 0.1)
	var font := ThemeDB.fallback_font
	var txt := CasinoBlackjack.rank_text(card)
	draw_string(font, Vector2(6, 22), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, col)
	draw_string(font, Vector2(W - 6 - font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x, H - 8), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, col)
	draw_suit(self, CasinoBlackjack.suit_of(card), Vector2(12, 34), 7.0, col)
	draw_suit(self, CasinoBlackjack.suit_of(card), Vector2(W / 2, H / 2 + 2), 17.0, col)


func _draw_bolt(c: Vector2, s: float, col: Color) -> void:
	var pts := PackedVector2Array([
		c + Vector2(0.2, -1.2) * s, c + Vector2(-0.6, 0.15) * s, c + Vector2(-0.05, 0.15) * s,
		c + Vector2(-0.25, 1.2) * s, c + Vector2(0.6, -0.2) * s, c + Vector2(0.05, -0.2) * s,
	])
	draw_colored_polygon(pts, col)


## Draws a suit pip of radius-ish s centred at c on any CanvasItem.
static func draw_suit(ci: CanvasItem, suit: int, c: Vector2, s: float, col: Color) -> void:
	match suit:
		0:  # spade: inverted heart + stem
			ci.draw_circle(c + Vector2(-0.45, 0.15) * s, 0.5 * s, col)
			ci.draw_circle(c + Vector2(0.45, 0.15) * s, 0.5 * s, col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.93, 0.0) * s, c + Vector2(0.93, 0.0) * s, c + Vector2(0, -1.0) * s]), col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, 0.3) * s, c + Vector2(0.35, 1.0) * s, c + Vector2(-0.35, 1.0) * s]), col)
		1:  # heart
			ci.draw_circle(c + Vector2(-0.45, -0.3) * s, 0.5 * s, col)
			ci.draw_circle(c + Vector2(0.45, -0.3) * s, 0.5 * s, col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-0.93, -0.15) * s, c + Vector2(0.93, -0.15) * s, c + Vector2(0, 1.0) * s]), col)
		2:  # diamond
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -1.0) * s, c + Vector2(0.7, 0) * s, c + Vector2(0, 1.0) * s, c + Vector2(-0.7, 0) * s]), col)
		_:  # club: three lobes + stem
			ci.draw_circle(c + Vector2(0, -0.45) * s, 0.42 * s, col)
			ci.draw_circle(c + Vector2(-0.48, 0.15) * s, 0.42 * s, col)
			ci.draw_circle(c + Vector2(0.48, 0.15) * s, 0.42 * s, col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -0.1) * s, c + Vector2(0.35, 1.0) * s, c + Vector2(-0.35, 1.0) * s]), col)
