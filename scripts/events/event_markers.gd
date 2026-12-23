class_name EventMarkers
extends RefCounted
## Draws raid event markers on the minimap and the tactical map. The Minimap
## calls RaidEvents.draw_minimap(), which forwards here with a world->screen
## mapping, so the minimap needs no knowledge of event types.
##
## Marker dicts: {pos: Vector2 world xz, kind, color, label, radius (m,
## optional), pin (clamp to the corner map's rim), from (optional line start)}


static func draw(c: CanvasItem, markers: Array, to_screen: Callable, ppm: float, clip: Rect2, full: bool, time: float, font: Font) -> void:
	# Areas first so icons sit on top.
	for m in markers:
		if m.has("radius"):
			var at: Vector2 = to_screen.call(m["pos"])
			var col: Color = m.get("color", Color.WHITE)
			var r := float(m["radius"]) * ppm
			c.draw_circle(at, r, Color(col, 0.13 + 0.05 * sin(time * 3.0)))
			c.draw_arc(at, r, 0, TAU, 48, Color(col, 0.85), 2.0)
	for m in markers:
		if m.has("from") and full:
			var a: Vector2 = to_screen.call(m["from"])
			var b: Vector2 = to_screen.call(m["pos"])
			_dashed(c, a, b, m.get("color", Color.WHITE))
	for m in markers:
		var kind := String(m.get("kind", ""))
		if kind == "route_end" and not full:
			continue
		var at: Vector2 = to_screen.call(m["pos"])
		var col: Color = m.get("color", Color.WHITE)
		var pinned := false
		if not full and clip.size != Vector2.ZERO and not clip.has_point(at):
			if not bool(m.get("pin", false)):
				continue
			at = _clamp(clip, at)
			pinned = true
		_icon(c, at, kind, col, time, 0.85 if pinned else (1.15 if full else 1.0))
		var label := String(m.get("label", ""))
		if label != "" and font and (full or not pinned) and kind not in ["reveal", "terminal"] and (full or kind != "repair"):
			var fs := 13 if full else 10
			c.draw_string_outline(font, at + Vector2(-80, -12), label, HORIZONTAL_ALIGNMENT_CENTER, 160, fs, 4, Color(0, 0, 0, 0.9))
			c.draw_string(font, at + Vector2(-80, -12), label, HORIZONTAL_ALIGNMENT_CENTER, 160, fs, col)


## C103: the same icon, for the tactical map's legend.
static func draw_icon(c: CanvasItem, at: Vector2, kind: String, col: Color, time: float, s: float = 1.0) -> void:
	_icon(c, at, kind, col, time, s)


static func _icon(c: CanvasItem, at: Vector2, kind: String, col: Color, time: float, s: float) -> void:
	var pulse := 0.5 + 0.5 * sin(time * 6.0)
	match kind:
		"drop":
			c.draw_arc(at, (8.0 + pulse * 5.0) * s, 0, TAU, 20, Color(col, 0.8 - pulse * 0.5), 1.5)
			var r := 6.0 * s
			c.draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), Color(0, 0, 0, 0.7))
			c.draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), col, false, 2.0)
			c.draw_line(at + Vector2(-r, 0), at + Vector2(r, 0), col, 1.5)
		"hauler":
			var r := 7.0 * s
			var pts := PackedVector2Array([at + Vector2(-r, -r * 0.6), at + Vector2(r, -r * 0.6), at + Vector2(r, r * 0.6), at + Vector2(-r, r * 0.6)])
			c.draw_colored_polygon(pts, Color(0, 0, 0, 0.7))
			pts.append(pts[0])
			c.draw_polyline(pts, col, 2.0)
			c.draw_circle(at + Vector2(-r * 0.5, r * 0.6), 2.0 * s, col)
			c.draw_circle(at + Vector2(r * 0.5, r * 0.6), 2.0 * s, col)
		"route_end":
			c.draw_arc(at, 5.0 * s, 0, TAU, 16, col, 1.5)
			c.draw_line(at + Vector2(-3, -3) * s, at + Vector2(3, 3) * s, col, 1.5)
			c.draw_line(at + Vector2(-3, 3) * s, at + Vector2(3, -3) * s, col, 1.5)
		"storm":
			var r := 6.0 * s
			var bolt := PackedVector2Array([at + Vector2(1, -r), at + Vector2(-3, 1), at + Vector2(0, 1), at + Vector2(-1, r), at + Vector2(3, -1), at + Vector2(0, -1)])
			c.draw_circle(at, r + 2.0, Color(0, 0, 0, 0.6))
			c.draw_colored_polygon(bolt, col.lightened(0.3))
		"bounty":
			var r := 7.0 * s
			c.draw_circle(at, r + 1.5, Color(0, 0, 0, 0.7))
			c.draw_arc(at, r, 0, TAU, 20, col, 2.0)
			c.draw_arc(at, r * 0.45, 0, TAU, 12, col, 2.0)
			for k in 4:
				var d := Vector2.from_angle(k * PI * 0.5)
				c.draw_line(at + d * r * 0.6, at + d * (r + 3.0), col, 2.0)
		"vault":
			var r := 7.0 * s
			var pts := PackedVector2Array([at + Vector2(0, -r), at + Vector2(r, 0), at + Vector2(0, r), at + Vector2(-r, 0)])
			c.draw_colored_polygon(pts, Color(0, 0, 0, 0.7))
			pts.append(pts[0])
			c.draw_polyline(pts, col, 2.0)
			c.draw_rect(Rect2(at - Vector2(2.5, 1.5) * s, Vector2(5, 4) * s), col)
		"terminal":
			# C103: a monitor on a stand (wide screen + foot), apart from the square crates / rooms.
			var r := 4.2 * s
			var scr := Rect2(at + Vector2(-r, -r * 0.85), Vector2(r * 2.0, r * 1.25))
			c.draw_rect(scr.grow(1.0), Color(0, 0, 0, 0.75))
			c.draw_rect(scr, col, false, 1.5)
			c.draw_line(at + Vector2(-r * 0.5, -r * 0.25), at + Vector2(r * 0.3, -r * 0.25), col, 1.5)
			c.draw_line(at + Vector2(0, r * 0.4), at + Vector2(0, r * 0.85), col, 1.5)
			c.draw_line(at + Vector2(-r * 0.55, r * 0.9), at + Vector2(r * 0.55, r * 0.9), col, 1.5)
		"uplink":
			# C59 Courier Uplink: a dish with signal arcs.
			var r := 6.5 * s
			c.draw_circle(at, r + 2.0, Color(0, 0, 0, 0.7))
			c.draw_arc(at + Vector2(0, r * 0.2), r * 0.75, PI * 0.15, PI * 0.85, 10, col, 2.5)
			c.draw_line(at + Vector2(0, r * 0.2), at + Vector2(0, -r * 0.3), col, 2.0)
			c.draw_line(at + Vector2(0, r * 0.95), at + Vector2(0, r * 0.2), col, 2.0)
			for k in 2:
				var rr := r * (0.55 + 0.35 * k) + pulse * 2.0
				c.draw_arc(at + Vector2(0, -r * 0.3), rr, -PI * 0.75, -PI * 0.25, 8, Color(col, 0.9 - 0.3 * k), 1.5)
		"repair":  # repair links: green cross in a dark disc
			var r := 6.5 * s
			c.draw_circle(at, r + 1.5, Color(0, 0, 0, 0.7))
			c.draw_arc(at, r, 0, TAU, 20, col, 1.5)
			c.draw_rect(Rect2(at - Vector2(r * 0.6, r * 0.2), Vector2(r * 1.2, r * 0.4)), col)
			c.draw_rect(Rect2(at - Vector2(r * 0.2, r * 0.6), Vector2(r * 0.4, r * 1.2)), col)
		"reveal":
			# Survey Terminal: a bright filled box with a dark rim, easy to spot on the corner map.
			var r := 3.2 * s
			c.draw_rect(Rect2(at - Vector2(r + 1.0, r + 1.0), Vector2(r + 1.0, r + 1.0) * 2.0), Color(0, 0, 0, 0.75))
			c.draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), col)
		_:
			c.draw_circle(at, 4.0 * s, col)


static func _dashed(c: CanvasItem, a: Vector2, b: Vector2, col: Color) -> void:
	var d := b - a
	var n := int(d.length() / 8.0)
	for i in n:
		if i % 2 == 0:
			c.draw_line(a + d * (float(i) / n), a + d * (float(i + 1) / n), Color(col, 0.6), 1.5)


static func _clamp(r: Rect2, p: Vector2) -> Vector2:
	var ctr := r.get_center()
	var d := p - ctr
	var t := 1.0
	if d.x != 0.0:
		t = minf(t, (r.size.x * 0.5) / absf(d.x))
	if d.y != 0.0:
		t = minf(t, (r.size.y * 0.5) / absf(d.y))
	return ctr + d * t
