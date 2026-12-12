class_name CasinoWheelView
extends Control
## Top-down European roulette wheel drawn with _draw. wheel_angle rotates
## the pockets, ball_angle/ball_r place the ball (screen space, clockwise
## from 12 o'clock). highlight = number to ring after a spin (-1 = none).

var wheel_angle: float = 0.0
var ball_angle: float = 0.0
var ball_r: float = 1.08          # fraction of pocket radius
var show_ball: bool = false
var highlight: int = -1


func _init(px: float = 300.0) -> void:
	custom_minimum_size = Vector2(px, px)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


static func pocket_color(n: int) -> Color:
	match CasinoRoulette.color_of(n):
		"green": return Color(0.05, 0.55, 0.2)
		"red": return Color(0.78, 0.08, 0.1)
	return Color(0.08, 0.08, 0.1)


static func pt(c: Vector2, r: float, a: float) -> Vector2:
	return c + Vector2(sin(a), -cos(a)) * r


func _draw() -> void:
	var s := minf(size.x, size.y)
	var c := Vector2(size.x / 2, size.y / 2)
	var R := s * 0.48
	var step := TAU / CasinoRoulette.WHEEL.size()
	draw_circle(c, R, Color(0.35, 0.2, 0.08))                 # wooden rim
	draw_circle(c, R * 0.93, Color(0.15, 0.09, 0.04))         # ball track
	var outer := R * 0.84
	var inner := R * 0.58
	var font := ThemeDB.fallback_font
	for i in CasinoRoulette.WHEEL.size():
		var n := CasinoRoulette.WHEEL[i]
		var a0 := wheel_angle + (i - 0.5) * step
		var a1 := wheel_angle + (i + 0.5) * step
		var poly := PackedVector2Array([pt(c, inner, a0), pt(c, outer, a0), pt(c, outer, (a0 + a1) / 2), pt(c, outer, a1), pt(c, inner, a1)])
		var col := pocket_color(n)
		if n == highlight:
			col = col.lightened(0.45)
		draw_colored_polygon(poly, col)
		draw_line(pt(c, inner, a0), pt(c, outer, a0), Color(0.85, 0.7, 0.3), 1.0)
		var am := wheel_angle + i * step
		var tp := pt(c, (outer + inner) / 2 + R * 0.05, am)
		draw_set_transform(tp, am, Vector2.ONE)
		var fs := maxi(9, int(R * 0.075))
		var txt := str(n)
		var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font, Vector2(-w / 2, fs * 0.35), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	draw_arc(c, outer, 0, TAU, 64, Color(0.9, 0.75, 0.3), 2.0)
	draw_circle(c, inner, Color(0.45, 0.28, 0.1))
	draw_circle(c, inner * 0.55, Color(0.75, 0.6, 0.25))
	for k in 4:  # turret spokes
		var a := wheel_angle * 1.0 + k * PI / 2
		draw_line(c, pt(c, inner * 0.8, a), Color(0.95, 0.85, 0.45), 4.0)
	draw_circle(c, inner * 0.15, Color(0.95, 0.85, 0.45))
	if show_ball:
		draw_circle(pt(c, outer * ball_r, ball_angle), maxf(4.0, R * 0.035), Color(0.97, 0.97, 0.97))
	# pointer at the top
	draw_colored_polygon(PackedVector2Array([c + Vector2(-8, -R - 4), c + Vector2(8, -R - 4), c + Vector2(0, -R + 10)]), HubUI.ACCENT)
