class_name SyncBadge
extends Control
## The Link Sync badge on the Pilot screen header (C91). A hex plate in the
## tier colour with the rank number; the shape grows with the tier, not only
## the colour: Copper is a plain hex, Steel adds an inner ring, Gold adds
## side wings and Prism a halo of spikes. Tier pips (chevrons) sit under the
## number. Rank 0 (at Lv30, before the first Sync) draws a dim outline.

const PilotStyle := preload("res://scripts/progression/pilot_style.gd")

var rank: int = 0


func _init() -> void:
	custom_minimum_size = Vector2(112, 96)
	mouse_filter = Control.MOUSE_FILTER_PASS


func set_rank(r: int) -> void:
	rank = r
	var t := LinkSync.tier(r)
	var nxt := LinkSync.progress()
	tooltip_text = "Link Sync rank %d  ·  %s tier\nEvery %s XP past pilot level %d is one Sync rank.\nSync perk points: %d / %d" % [
		r, String(t.get("name", "")), PilotScreen._num(LinkSync.xp_per_rank()), Progression.max_level(),
		LinkSync.bonus_points(r), LinkSync.max_perk_points()]
	if int(nxt["need"]) > 0:
		tooltip_text += "\nNext rank: %s / %s XP" % [PilotScreen._num(int(nxt["into"])), PilotScreen._num(int(nxt["need"]))]
	queue_redraw()


func _hex(c: Vector2, rad: float, rot: float = 0.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 6:
		var a := rot + TAU * i / 6.0
		pts.append(c + Vector2(cos(a), sin(a)) * rad)
	return pts


func _draw() -> void:
	var t := LinkSync.tier(rank)
	var idx := int(t.get("index", -1))
	var col := LinkSync.tier_color(rank)
	var c := Vector2(size.x * 0.5, size.y * 0.5)
	var rad := minf(size.x, size.y) * 0.3
	var rot := PI / 6.0
	# Prism: halo of spikes behind the plate.
	if idx >= 3:
		for i in 12:
			var a := TAU * i / 12.0 + PI / 12.0
			var d := Vector2(cos(a), sin(a))
			var side := Vector2(-d.y, d.x) * rad * 0.12
			draw_colored_polygon(PackedVector2Array([c + d * rad * 0.9 + side, c + d * rad * 1.32, c + d * rad * 0.9 - side]), col.darkened(0.15))
	# Gold+: side wings.
	if idx >= 2:
		for s in [-1.0, 1.0]:
			var w := PackedVector2Array([c + Vector2(s * rad * 0.7, -rad * 0.35), c + Vector2(s * rad * 1.55, -rad * 0.55),
				c + Vector2(s * rad * 1.35, -rad * 0.1), c + Vector2(s * rad * 1.5, rad * 0.1), c + Vector2(s * rad * 0.7, rad * 0.3)])
			draw_colored_polygon(w, col.darkened(0.35))
			draw_polyline(w + PackedVector2Array([w[0]]), col, 1.5, true)
	var plate := _hex(c, rad, rot)
	if idx < 0:
		draw_colored_polygon(plate, Color(0.1, 0.11, 0.13))
		draw_polyline(plate + PackedVector2Array([plate[0]]), PilotStyle.TEXT_FAINT, 2.0, true)
	else:
		draw_colored_polygon(plate, col.darkened(0.6))
		draw_polyline(plate + PackedVector2Array([plate[0]]), col, 3.0, true)
		# Steel+: inner ring.
		if idx >= 1:
			var inner := _hex(c, rad * 0.8, rot)
			draw_polyline(inner + PackedVector2Array([inner[0]]), col.lightened(0.25), 1.5, true)
	var font := get_theme_default_font()
	var num := str(rank)
	var fs := 26 if num.length() < 3 else 20
	var tw := font.get_string_size(num, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	draw_string(font, c + Vector2(-tw.x * 0.5, fs * 0.36), num, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col.lightened(0.35) if idx >= 0 else PilotStyle.TEXT_FAINT)
	var cap := "SYNC"
	var cw := font.get_string_size(cap, HORIZONTAL_ALIGNMENT_LEFT, -1, 11)
	draw_string(font, Vector2(c.x - cw.x * 0.5, 11), cap, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, PilotStyle.TEXT_DIM)
	# Tier pips: one chevron per tier, under the plate.
	var pips := int(t.get("pips", 0))
	var py := minf(c.y + rad + 9.0, size.y - 4.0)
	for i in pips:
		var px := c.x + (i - (pips - 1) * 0.5) * 14.0
		draw_polyline(PackedVector2Array([Vector2(px - 5, py - 3), Vector2(px, py + 2), Vector2(px + 5, py - 3)]), col, 2.5, true)
