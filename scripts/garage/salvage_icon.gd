extends Control
## C80: small drawn icon for one typed-salvage item (Workshop Salvage tab).
## Each family's salvage has its own silhouette, in its item colour, on a
## dark plate: rods, a coil, a capacitor can, fins, a wire hank, a lens, a
## billet with a hot seam, a relay board. Greyed out when you have none.

var item_id: String = ""
var dim: bool = false


func _init(p_id: String = "", p_dim: bool = false, px: float = 34.0) -> void:
	item_id = p_id
	dim = p_dim
	custom_minimum_size = Vector2(px, px)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var s := size
	var c := Salvage.item_color(item_id)
	if dim:
		c = c.lerp(Color(0.35, 0.37, 0.42), 0.7)
	var steel := Color(0.62, 0.65, 0.7) if not dim else Color(0.32, 0.34, 0.38)
	var dark := Color(0.13, 0.14, 0.17)
	draw_rect(Rect2(Vector2.ZERO, s), Color(0.07, 0.075, 0.09))
	draw_rect(Rect2(Vector2.ZERO, s), c.darkened(0.45), false, 1.5)
	var m := s.x * 0.5
	var u := s.x / 34.0
	var fam := String(Loot.item_info(item_id).get("family", ""))
	match fam:
		"hydraulic":  # three chromed rods with brass collars
			for i in 3:
				var y := s.y * (0.3 + 0.2 * i)
				draw_line(Vector2(5 * u, y + 3 * u), Vector2(s.x - 5 * u, y - 3 * u), steel, 3.5 * u)
				draw_circle(Vector2(8 * u, y + 2.4 * u), 2.6 * u, c)
		"ion":  # coil windings round a core
			draw_line(Vector2(5 * u, m), Vector2(s.x - 5 * u, m), dark, 4 * u)
			for i in 7:
				var x := 8 * u + i * 3.0 * u
				draw_line(Vector2(x, m - 7 * u), Vector2(x + 2 * u, m + 7 * u), c, 2 * u)
		"tesla":  # capacitor can with terminals and a spark
			draw_rect(Rect2(10 * u, 10 * u, 14 * u, 18 * u), c.darkened(0.25))
			draw_rect(Rect2(10 * u, 10 * u, 14 * u, 4 * u), steel)
			draw_line(Vector2(14 * u, 10 * u), Vector2(14 * u, 5 * u), steel, 1.5 * u)
			draw_line(Vector2(20 * u, 10 * u), Vector2(20 * u, 5 * u), steel, 1.5 * u)
			draw_polyline(PackedVector2Array([Vector2(13 * u, 17 * u), Vector2(18 * u, 20 * u), Vector2(15 * u, 22 * u), Vector2(21 * u, 26 * u)]), Color(1, 1, 1, 0.9 if not dim else 0.3), 1.2 * u)
		"thermal":  # fin stack, hot at the root
			draw_rect(Rect2(6 * u, 24 * u, 22 * u, 4 * u), c)
			for i in 6:
				var x := 7 * u + i * 3.8 * u
				draw_rect(Rect2(x, 7 * u, 2 * u, 17 * u), steel.lerp(c, 0.25))
		"scavenger":  # tangled hank of wire with tape
			for i in 4:
				var r := (5.0 + i * 2.2) * u
				draw_arc(Vector2(m + (i % 2) * 2 * u, m), r, 0.3 * i, TAU - 0.6 + 0.3 * i, 14, [c, Color(0.85, 0.3, 0.2), steel, Color(0.25, 0.5, 0.9)][i].lerp(c, 0.5 if dim else 0.0), 1.6 * u)
			draw_rect(Rect2(m - 3 * u, 5 * u, 6 * u, 24 * u), Color(0.2, 0.2, 0.22, 0.85))
		"optics":  # lens in a ring with a glint
			draw_circle(Vector2(m, m), 11 * u, steel)
			draw_circle(Vector2(m, m), 9 * u, c.darkened(0.2))
			draw_circle(Vector2(m - 3 * u, m - 3 * u), 3 * u, Color(1, 1, 1, 0.75 if not dim else 0.2))
		"slagborn":  # dark billet with a molten seam
			draw_colored_polygon(PackedVector2Array([Vector2(6 * u, 22 * u), Vector2(11 * u, 12 * u), Vector2(28 * u, 12 * u), Vector2(24 * u, 22 * u)]), Color(0.22, 0.2, 0.19))
			draw_line(Vector2(9 * u, 18 * u), Vector2(25 * u, 16 * u), c, 2 * u)
			draw_rect(Rect2(6 * u, 22 * u, 18 * u, 5 * u), Color(0.16, 0.15, 0.14))
		"signal":  # relay board with traces and an antenna stub
			draw_rect(Rect2(6 * u, 12 * u, 22 * u, 15 * u), Color(0.08, 0.3, 0.17) if not dim else dark)
			for i in 3:
				draw_line(Vector2(8 * u, (15 + i * 4) * u), Vector2(22 * u, (15 + i * 4) * u), c, 1.0 * u)
			draw_rect(Rect2(20 * u, 14 * u, 6 * u, 6 * u), dark)
			draw_line(Vector2(10 * u, 12 * u), Vector2(10 * u, 4 * u), steel, 1.5 * u)
			draw_circle(Vector2(10 * u, 4 * u), 1.6 * u, c)
		_:
			draw_rect(Rect2(8 * u, 10 * u, 18 * u, 14 * u), c.darkened(0.3))
