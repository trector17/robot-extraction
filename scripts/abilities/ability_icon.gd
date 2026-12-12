class_name AbilityIcon
extends RefCounted
## Procedural icons for the core abilities, drawn with CanvasItem primitives
## (no image assets). Used by the HUD widget.


static func draw_icon(ci: CanvasItem, id: String, c: Vector2, s: float, col: Color) -> void:
	var w := maxf(2.0, s * 0.13)
	match id:
		"bulwark":
			ci.draw_arc(c + Vector2(0, s * 0.35), s * 0.9, PI * 1.08, PI * 1.92, 24, col, w * 1.2, true)
			ci.draw_arc(c + Vector2(0, s * 0.35), s * 0.55, PI * 1.12, PI * 1.88, 18, col.darkened(0.15), w * 0.8, true)
			ci.draw_line(c + Vector2(-s * 0.9, s * 0.42), c + Vector2(s * 0.9, s * 0.42), col, w, true)
		"overclock":
			for k in 2:
				var y := c.y + s * (0.15 - 0.55 * k)
				ci.draw_polyline(PackedVector2Array([Vector2(c.x - s * 0.6, y + s * 0.4), Vector2(c.x, y - s * 0.15), Vector2(c.x + s * 0.6, y + s * 0.4)]), col, w * 1.2, true)
			ci.draw_line(c + Vector2(-s * 0.7, s * 0.8), c + Vector2(s * 0.7, s * 0.8), col.darkened(0.2), w * 0.7, true)
		"phase_step":
			ci.draw_arc(c + Vector2(-s * 0.5, s * 0.1), s * 0.32, 0, TAU, 16, col.darkened(0.35), w * 0.7, true)
			ci.draw_circle(c + Vector2(s * 0.5, -s * 0.1), s * 0.32, col)
			for k in 3:
				var x := c.x - s * 0.12 + k * s * 0.17
				ci.draw_line(Vector2(x, c.y + s * 0.05 - k * s * 0.05), Vector2(x + s * 0.08, c.y + s * 0.03 - k * s * 0.05), col, w * 0.8, true)
		"shock_pulse":
			ci.draw_circle(c, s * 0.18, col)
			ci.draw_arc(c, s * 0.48, 0, TAU, 24, col, w * 0.8, true)
			ci.draw_arc(c, s * 0.82, 0, TAU, 32, col.darkened(0.25), w * 0.6, true)
			for k in 4:
				var ang := TAU * k / 4.0 + PI / 4.0
				ci.draw_line(c + Vector2(cos(ang), sin(ang)) * s * 0.26, c + Vector2(cos(ang), sin(ang)) * s * 0.42, col, w * 0.7, true)
		"echo_ping":
			ci.draw_arc(c, s * 0.85, 0, TAU, 32, col.darkened(0.2), w * 0.6, true)
			ci.draw_arc(c, s * 0.5, 0, TAU, 24, col.darkened(0.35), w * 0.5, true)
			ci.draw_line(c, c + Vector2(s * 0.6, -s * 0.6), col, w, true)
			ci.draw_circle(c + Vector2(-s * 0.35, -s * 0.3), s * 0.11, col)
			ci.draw_circle(c + Vector2(s * 0.25, s * 0.45), s * 0.11, col)
			ci.draw_circle(c, s * 0.1, col)
		"mend_field":
			var a := s * 0.22
			var b := s * 0.75
			ci.draw_rect(Rect2(c.x - a, c.y - b, a * 2.0, b * 2.0), col)
			ci.draw_rect(Rect2(c.x - b, c.y - a, b * 2.0, a * 2.0), col)
			ci.draw_arc(c, s * 0.95, 0, TAU, 32, col.darkened(0.3), w * 0.5, true)
		"magnet_lure":
			ci.draw_arc(c + Vector2(0, -s * 0.05), s * 0.55, 0, PI, 20, col, w * 2.2, true)
			for sx in [-1.0, 1.0]:
				var x: float = c.x + sx * s * 0.55
				ci.draw_line(Vector2(x, c.y - s * 0.05), Vector2(x, c.y - s * 0.7), col, w * 2.2, true)
				ci.draw_line(Vector2(x, c.y - s * 0.58), Vector2(x, c.y - s * 0.78), Color(0.95, 0.95, 1.0), w * 2.2, true)
		"heat_purge":
			var pts := PackedVector2Array([c + Vector2(-s * 0.75, s * 0.6), c + Vector2(-s * 0.2, -s * 0.1),
				c + Vector2(-s * 0.35, -s * 0.75), c + Vector2(s * 0.15, -s * 0.25), c + Vector2(s * 0.25, -s * 0.85),
				c + Vector2(s * 0.75, s * 0.1), c + Vector2(s * 0.5, s * 0.6)])
			ci.draw_colored_polygon(pts, col)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.3, s * 0.6), c + Vector2(0, s * 0.05), c + Vector2(s * 0.3, s * 0.6)]), Color(1, 0.95, 0.7))
		_:
			ci.draw_circle(c, s * 0.5, col)
