class_name GadgetIcon
extends Control
## Small control that draws a gadget's procedural icon (used by the garage
## panel). The drawing code is shared with the HUD widget via draw_icon().

var gadget_id: String = ""
var dim: bool = false


static func make(id: String, size: float = 40.0) -> GadgetIcon:
	var g := GadgetIcon.new()
	g.gadget_id = id
	g.custom_minimum_size = Vector2(size, size)
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return g


func set_gadget(id: String, p_dim: bool = false) -> void:
	gadget_id = id
	dim = p_dim
	queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.03, 0.04, 0.05, 0.9)
	bg.set_corner_radius_all(5)
	bg.set_border_width_all(1)
	bg.border_color = GadgetDB.tier_color(gadget_id).darkened(0.2) if gadget_id != "" else Color(0.25, 0.27, 0.3)
	draw_style_box(bg, r)
	if gadget_id == "":
		return
	var c := GadgetDB.color(gadget_id)
	if GadgetDB.loot_only(gadget_id) and not dim:
		# Loot-only signature: tier-coloured inner frame, a soft glow behind
		# the glyph, and a rarity gem in the corner (two for Mystic).
		var tc := GadgetDB.tier_color(gadget_id)
		draw_circle(r.get_center(), minf(size.x, size.y) * 0.36, Color(c.r, c.g, c.b, 0.16))
		var inner := StyleBoxFlat.new()
		inner.draw_center = false
		inner.set_corner_radius_all(4)
		inner.set_border_width_all(1)
		inner.border_color = Color(tc.r, tc.g, tc.b, 0.85)
		draw_style_box(inner, r.grow(-2.5))
		var gs := maxf(3.0, size.x * 0.09)
		for k in (2 if GadgetDB.tier(gadget_id) >= PartDB.TIER_MYSTIC else 1):
			var gc := Vector2(size.x - gs * (1.6 + k * 2.1), gs * 1.6)
			draw_colored_polygon(PackedVector2Array([gc + Vector2(0, -gs), gc + Vector2(gs, 0), gc + Vector2(0, gs), gc + Vector2(-gs, 0)]), tc.lightened(0.2))
	draw_icon(self, gadget_id, r.get_center(), minf(size.x, size.y) * 0.3, c.darkened(0.55) if dim else c)


## Draws the glyph for `id` on canvas item `ci` (call from its _draw).
static func draw_icon(ci: CanvasItem, id: String, c: Vector2, s: float, col: Color) -> void:
	var w := maxf(2.0, s * 0.18)
	match GadgetDB.effect(id):
		"patch_nanites":
			ci.draw_rect(Rect2(c - Vector2(s * 0.22, s * 0.8), Vector2(s * 0.44, s * 1.6)), col)
			ci.draw_rect(Rect2(c - Vector2(s * 0.8, s * 0.22), Vector2(s * 1.6, s * 0.44)), col)
			for k in 3:
				var a := TAU * k / 3.0 + 0.5
				ci.draw_circle(c + Vector2(cos(a), sin(a)) * s * 1.05, s * 0.13, col)
		"murk_canister":
			ci.draw_circle(c + Vector2(-s * 0.45, s * 0.15), s * 0.5, col.darkened(0.15))
			ci.draw_circle(c + Vector2(s * 0.45, s * 0.2), s * 0.45, col.darkened(0.25))
			ci.draw_circle(c + Vector2(0, -s * 0.25), s * 0.6, col)
		"arc_snare":
			var pts := PackedVector2Array([c + Vector2(s * 0.25, -s), c + Vector2(-s * 0.35, s * 0.05), c + Vector2(s * 0.15, s * 0.05), c + Vector2(-s * 0.3, s)])
			ci.draw_polyline(pts, col, w * 1.3, true)
			ci.draw_arc(c, s * 0.95, 0.0, TAU, 24, Color(col.r, col.g, col.b, 0.5), maxf(1.5, w * 0.5), true)
		"shrapnel_puck":
			ci.draw_circle(c, s * 0.42, col)
			for k in 8:
				var a := TAU * k / 8.0
				ci.draw_line(c + Vector2(cos(a), sin(a)) * s * 0.55, c + Vector2(cos(a), sin(a)) * s * 1.0, col, w)
		"clamp_mine":
			ci.draw_circle(c, s * 0.55, col.darkened(0.35))
			ci.draw_circle(c, s * 0.2, col)
			for k in 4:
				var a := TAU * k / 4.0 + PI / 4.0
				ci.draw_line(c + Vector2(cos(a), sin(a)) * s * 0.5, c + Vector2(cos(a), sin(a)) * s * 0.95, col, w)
		"sentry_pod":
			ci.draw_rect(Rect2(c + Vector2(-s * 0.45, -s * 0.75), Vector2(s * 0.9, s * 0.55)), col)
			ci.draw_line(c + Vector2(s * 0.4, -s * 0.5), c + Vector2(s * 1.0, -s * 0.5), col, w)
			ci.draw_line(c + Vector2(0, -s * 0.2), c + Vector2(-s * 0.6, s * 0.9), col, w)
			ci.draw_line(c + Vector2(0, -s * 0.2), c + Vector2(s * 0.6, s * 0.9), col, w)
			ci.draw_line(c + Vector2(0, -s * 0.2), c + Vector2(0, s * 0.9), col, w)
		"lure_beacon":
			ci.draw_line(c + Vector2(0, s * 0.95), c + Vector2(0, -s * 0.1), col, w)
			ci.draw_circle(c + Vector2(0, -s * 0.25), s * 0.18, col)
			for k in 2:
				var rr := s * (0.55 + 0.35 * k)
				ci.draw_arc(c + Vector2(0, -s * 0.25), rr, -PI * 0.8, -PI * 0.2, 12, col, maxf(1.5, w * 0.7), true)
		"cryo_flask":
			for k in 3:
				var a := PI * k / 3.0
				var d := Vector2(cos(a), sin(a)) * s
				ci.draw_line(c - d, c + d, col, w)
			ci.draw_circle(c, s * 0.18, col)
		_:
			ci.draw_circle(c, s * 0.6, col)
