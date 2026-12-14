class_name MilestoneMedal
extends Control
## A milestone medal drawn in code (C89). The tier changes the shape, not
## just the colour: locked = hollow grey ring; I bronze = plain struck disc;
## II silver adds an inner bevel ring; III gold adds a laurel of notches round
## the rim; IV platinum adds a star burst behind the disc and a glint.
## Pips under the centre count the tier.

var tier: int = 0:
	set(v):
		tier = v
		queue_redraw()
var glyph: String = ""


func _init(t: int = 0, px: float = 48.0, g: String = "") -> void:
	tier = t
	glyph = g
	custom_minimum_size = Vector2(px, px)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.5 - 2.0
	var col := Milestones.tier_color(tier)
	if tier <= 0:
		draw_arc(c, r * 0.82, 0, TAU, 40, col, 2.0, true)
		draw_arc(c, r * 0.55, 0, TAU, 32, col.darkened(0.3), 1.0, true)
		_glyph(c, r, col)
		return
	if tier >= 4:
		# platinum: star burst behind the disc
		var pts := PackedVector2Array()
		for i in 24:
			var a := TAU * i / 24.0 - PI * 0.5
			var rr := r if i % 2 == 0 else r * 0.72
			pts.append(c + Vector2(cos(a), sin(a)) * rr)
		draw_colored_polygon(pts, col.darkened(0.15))
	var disc := r * (0.78 if tier >= 4 else 0.92)
	draw_circle(c, disc, col.darkened(0.55))
	draw_circle(c, disc * 0.9, col)
	# struck face: lighter upper half
	draw_circle(c - Vector2(0, disc * 0.12), disc * 0.72, col.lightened(0.12))
	draw_circle(c, disc * 0.7, col.darkened(0.08))
	if tier >= 2:
		draw_arc(c, disc * 0.78, 0, TAU, 40, col.lightened(0.45), 1.6, true)
		draw_arc(c, disc * 0.62, 0, TAU, 40, col.darkened(0.35), 1.2, true)
	if tier >= 3:
		for i in 16:
			var a := TAU * i / 16.0
			var dir := Vector2(cos(a), sin(a))
			draw_line(c + dir * disc * 0.84, c + dir * disc * 0.97, col.darkened(0.45), 2.0, true)
	if tier >= 4:
		draw_line(c + Vector2(-disc * 0.45, -disc * 0.2), c + Vector2(-disc * 0.15, -disc * 0.5), Color(1, 1, 1, 0.75), 2.0, true)
	_glyph(c, disc, col.darkened(0.6))
	# tier pips
	var n := tier
	var w := 5.0
	var x0 := c.x - (n - 1) * w * 0.5
	for i in n:
		draw_circle(Vector2(x0 + i * w, c.y + disc * 0.48), 1.6, col.darkened(0.6))


func _glyph(c: Vector2, r: float, col: Color) -> void:
	if glyph == "":
		return
	var f := get_theme_default_font()
	var fs := int(r * 0.7)
	var sz := f.get_string_size(glyph, HORIZONTAL_ALIGNMENT_CENTER, -1, fs)
	draw_string(f, c + Vector2(-sz.x * 0.5, fs * 0.32), glyph, HORIZONTAL_ALIGNMENT_CENTER, -1, fs, col)
