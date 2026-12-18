extends "res://scripts/inventory/grid_view.gd"
## Grid used by the trader screen (trader_screen.gd). Draws like the
## inventory grids (rarity glow, rendered art, name, count / condition) and
## adds trader marks on top: a price pill on each tile, a dark "why not"
## overlay (SOLD OUT, LOCKED, NO SALE), and an "IN DEAL" badge.
##
## Input is simpler than GridView's pick-up-and-place: a left click on a tile
## sends tile_clicked (the screen moves it into or out of the deal), a right
## click sends tile_clicked with MOUSE_BUTTON_RIGHT, and press-drag-release
## sends drag_begin / drag_end so the screen can drop it on the other grid.
##
## Entries use the InvItems format. Kind "trade" is a shop line that is not
## a part, item or mod (crates, gadget kits): it carries its own "title",
## "sub", "tier", "icon_kind" and "icon_id".

signal tile_clicked(key: String, button: int)
signal drag_begin(key: String)
signal drag_end(key: String, global_pos: Vector2)

## key -> {"text": String, "color": Color}: price pill.
var tags: Dictionary = {}
## key -> short reason: tile dimmed with the reason across it.
var blocked: Dictionary = {}
## key -> badge text (e.g. "x2 IN DEAL").
var badges: Dictionary = {}
## Tile being dragged out of this grid (drawn as an empty slot).
var drag_key: String = ""
var _down_key: String = ""
var _down_pos: Vector2 = Vector2.ZERO


func _gui_input(event: InputEvent) -> void:
	if bag == null:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var c := cell_at(mb.position)
		var k := bag.key_at(c) if in_grid(c) else ""
		if mb.pressed:
			if mb.button_index == MOUSE_BUTTON_LEFT:
				_down_key = k
				_down_pos = mb.position
				accept_event()
			elif mb.button_index == MOUSE_BUTTON_RIGHT and k != "":
				tile_clicked.emit(k, MOUSE_BUTTON_RIGHT)
				accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if drag_key != "":
				var dk := drag_key
				drag_key = ""
				queue_redraw()
				drag_end.emit(dk, mb.global_position)
			elif _down_key != "" and _down_key == k:
				tile_clicked.emit(k, MOUSE_BUTTON_LEFT)
			_down_key = ""
			accept_event()
	elif event is InputEventMouseMotion and _down_key != "" and drag_key == "":
		var mm := event as InputEventMouseMotion
		if (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) and mm.position.distance_to(_down_pos) > DRAG_THRESHOLD:
			drag_key = _down_key
			_down_key = ""
			queue_redraw()
			drag_begin.emit(drag_key)
			accept_event()


## Rect of a tile in local pixels (inset like the tile art).
func tile_rect(key: String) -> Rect2:
	var cells := bag.rect_of(key)
	var pad := maxf(2.0, cell_px * 0.04)
	return Rect2(cells.position.x * cell_px + pad, cells.position.y * cell_px + pad, cells.size.x * cell_px - pad * 2, cells.size.y * cell_px - pad * 2)


func _draw() -> void:
	super()
	if bag == null:
		return
	var font := get_theme_default_font()
	for k in bag.items:
		var key := String(k)
		var r := tile_rect(key)
		if key == drag_key:
			draw_rect(r, Color(0.02, 0.02, 0.03, 0.8))
			draw_rect(r, Color(Style.ACCENT, 0.6), false, 2.0)
			continue
		if blocked.has(key):
			draw_rect(r, Color(0.04, 0.02, 0.02, 0.6))
			var bfs := clampi(int(cell_px * 0.16), 11, 16)
			var txt := String(blocked[key])
			var bw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, bfs).x
			while bfs > 9 and bw > r.size.x - 6:
				bfs -= 1
				bw = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, bfs).x
			var band := Rect2(r.position.x, r.get_center().y - bfs * 0.75, r.size.x, bfs * 1.5)
			draw_rect(band, Color(0.35, 0.05, 0.04, 0.85))
			draw_string(font, Vector2(r.position.x, band.position.y + bfs * 1.08), txt, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, bfs, Style.BAD.lightened(0.35))
		if tags.has(key):
			var tg: Dictionary = tags[key]
			var tfs := clampi(int(cell_px * 0.17), 11, 17)
			var tt := String(tg.get("text", ""))
			var tw := font.get_string_size(tt, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs).x
			while tfs > 9 and tw > r.size.x - 10:
				tfs -= 1
				tw = font.get_string_size(tt, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs).x
			# One-cell-high tiles: on the bottom edge (the art needs the middle);
			# taller tiles: just above the count / condition line.
			var py := r.end.y - tfs - 11 if r.size.y < cell_px * 1.5 else r.end.y - tfs * 2.0 - 14
			var pill := Rect2(r.position.x + 3, py, tw + 8, tfs + 6)
			draw_rect(pill, Color(0.02, 0.03, 0.04, 0.88))
			var tc: Color = tg.get("color", Style.SCRAP)
			draw_rect(pill, Color(tc, 0.7), false, 1.0)
			draw_string(font, pill.position + Vector2(4, tfs + 1), tt, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs, tc)
		if badges.has(key):
			var bt := String(badges[key])
			var gfs := clampi(int(cell_px * 0.15), 10, 15)
			var gw := font.get_string_size(bt, HORIZONTAL_ALIGNMENT_LEFT, -1, gfs).x
			# Just under the name, right-aligned, so the title stays readable.
			var br := Rect2(r.end.x - gw - 10, r.position.y + clampi(int(cell_px * 0.15), 11, 17) + 8, gw + 8, gfs + 6)
			draw_rect(br, Style.ACCENT)
			draw_string(font, br.position + Vector2(4, gfs + 1), bt, HORIZONTAL_ALIGNMENT_LEFT, -1, gfs, Color(0.08, 0.06, 0.03))
			draw_rect(r, Style.ACCENT, false, 3.0)


## Shop lines that aren't parts, items or mods get their own simple tile.
func _draw_tile(e: Dictionary, key: String, cells: Rect2i, font: Font, alpha: float, force_rot: Variant = null) -> void:
	if String(e.get("kind", "")) != "trade":
		super(e, key, cells, font, alpha, force_rot)
		return
	var pad := maxf(2.0, cell_px * 0.04)
	var r := Rect2(cells.position.x * cell_px + pad, cells.position.y * cell_px + pad, cells.size.x * cell_px - pad * 2, cells.size.y * cell_px - pad * 2)
	var tier := int(e.get("tier", 1))
	var col := Style.tier_color(tier)
	draw_rect(r, Color(col.r * 0.16 + 0.03, col.g * 0.16 + 0.03, col.b * 0.16 + 0.035, 0.97 * alpha))
	draw_texture_rect(glow_tex(), r, false, Color(col, 0.4 * alpha))
	var tex := ItemIcons.icon(String(e.get("icon_kind", "item")), String(e.get("icon_id", "")), e.get("size", Vector2i.ONE))
	if tex != null:
		var inset := r.grow(-pad * 1.5)
		var ts := tex.get_size()
		var kf := minf(inset.size.x / ts.x, inset.size.y / ts.y)
		var dsz := ts * kf
		draw_texture_rect(tex, Rect2(inset.get_center() - dsz * 0.5, dsz), false, Color(1, 1, 1, alpha))
	else:
		_draw_glyph(e, r, col, alpha)
	var hovered := key != "" and key == _hover_key
	draw_rect(Rect2(r.position.x, r.end.y - 3, r.size.x, 3), Color(col, 0.9 * alpha))
	draw_rect(r, Color(col.lightened(0.45) if hovered else col, alpha), false, 2.5 if hovered else 1.5)
	A11y.draw_pips(self, Vector2(r.get_center().x, r.end.y - 2.0), tier, col, clampf(cell_px * 0.085, 6.0, 9.0), alpha)
	var fs := clampi(int(cell_px * 0.15), 11, 17)
	var title := String(e.get("title", "?"))
	var room := r.size.x - 10
	while fs > 10 and font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room:
		fs -= 1
	var tp := r.position + Vector2(5, fs + 2)
	draw_string(font, tp + Vector2(1, 1), title, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 8, fs, Color(0, 0, 0, 0.85 * alpha))
	draw_string(font, tp, title, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 8, fs, Color(Style.TEXT, alpha))
	var sub := String(e.get("sub", ""))
	if sub != "":
		var sfs := clampi(int(cell_px * 0.14), 11, 16)
		var sp := Vector2(r.position.x + 4, r.end.y - 7)
		draw_string(font, sp + Vector2(1, 1), sub, HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 8, sfs, Color(0, 0, 0, 0.85 * alpha))
		draw_string(font, sp, sub, HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 8, sfs, Color(Style.TEXT, alpha))
