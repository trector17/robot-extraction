extends Control
## Draws a GridBag as a cell grid with item tiles and reports clicks. The
## screen that owns it does the logic; this only draws and maps the mouse to
## cells. Each tile shows the item's rendered art (ItemIcons) on a rarity
## glow, its name, and a count / condition tag.
##
## Held items: while something is held (by this grid or another one on the
## same screen) the grid under the cursor previews where it would land in
## green / red. Holding works by click-click or by press-drag-release; the
## owner listens to cell_clicked and released.
##
## drag_to_move (inventory screen): a left press on an item only selects it
## (item_pressed). Moving the mouse past DRAG_THRESHOLD with the button held
## starts a drag (drag_started) and letting go ends it (drag_released). A
## press + release that never passes the threshold is a plain click.

const Style := preload("res://scripts/garage/garage_style.gd")

signal cell_clicked(cell: Vector2i, item_key: String)
signal cell_right_clicked(cell: Vector2i, item_key: String)
signal hover_changed(item_key: String)
## Left double-click on a cell (sent instead of a second cell_clicked).
signal cell_double_clicked(cell: Vector2i, item_key: String)
## Left button released anywhere after a press on this grid (global mouse
## position). Lets the owner finish a drag onto another grid.
signal released(global_pos: Vector2)
## drag_to_move only: left press on an item (select, don't pick up).
signal item_pressed(cell: Vector2i, item_key: String)
## drag_to_move only: the press moved far enough to become a drag.
signal drag_started(cell: Vector2i, item_key: String)
## drag_to_move only: button let go after a drag (global mouse position;
## inside_grid = released over one of this grid's cells).
signal drag_released(global_pos: Vector2, inside_grid: bool)

## Pixels the mouse must travel with the button held before a drag starts.
const DRAG_THRESHOLD := 6.0
## Press-hold-drag to move (no click-to-pick-up). Set by the owner.
var drag_to_move: bool = false
var _press_key: String = ""
var _press_cell: Vector2i = Vector2i(-1, -1)
var _press_pos: Vector2 = Vector2.ZERO
var _dragging: bool = false

var cell_px: int = 54
## fit_into() keeps cells between these sizes.
var min_cell: int = 64
var max_cell: int = 132
var bag: GridBag
var entries: Dictionary = {}     # key -> entry (InvItems)
## Key of the held item when it comes from this grid (its tile is hidden).
var held_key: String = ""
## Entry being held (from this grid or another). Empty = nothing held.
var held_entry: Dictionary = {}
var held_size: Vector2i = Vector2i.ONE
var held_rot: bool = false
var selected_key: String = ""
var hover_cell: Vector2i = Vector2i(-1, -1)
## Optional per-key progress (0..1) drawn as a bar over a tile (stripping).
var progress: Dictionary = {}
## Keys of unidentified items (loot window search): drawn as grey "?" tiles
## in their real footprint, with no name, tier colour or value.
var unknown: Dictionary = {}
## Key being searched right now ("Searching..." on its tile).
var searching_key: String = ""
## Key -> 0..1 flash strength (a high-tier item was just revealed).
var flash: Dictionary = {}
## Dim tint + caption over the whole grid (e.g. "BAG FULL").
var caption: String = ""
## Optional (C29): e -> {"per_cell": Cr, "cmp": 1 better / -1 worse / 0}.
## When set, each tile shows its value per cell and a better/worse arrow
## (vs the part fitted in that slot) under its name.
var value_marks: Callable = Callable()
var _hover_key: String = ""
var _pressed: bool = false
## C34: gamepad cursor cell (PadGridNav), or (-1, -1) when the pad isn't
## steering this grid. It drives hover (details, drop preview) like the mouse.
var pad_cursor: Vector2i = Vector2i(-1, -1)

static var _glow_tex: GradientTexture2D = null


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE


func _ready() -> void:
	var n := ItemIcons.node()
	if n != null and not n.icon_ready.is_connected(_on_icon_ready):
		n.icon_ready.connect(_on_icon_ready)


func _on_icon_ready(_key: String) -> void:
	queue_redraw()


func set_bag(p_bag: GridBag, entry_list: Array) -> void:
	bag = p_bag
	entries.clear()
	for e in entry_list:
		entries[String(e["key"])] = e
	_apply_size()
	queue_redraw()


func _apply_size() -> void:
	if bag != null:
		custom_minimum_size = Vector2(bag.width * cell_px + 1, bag.height * cell_px + 1)


## Picks the biggest cell size (within min/max) that fits `avail` pixels.
## Height can be ignored (scrolling stash) with fit_height = false.
func fit_into(avail: Vector2, fit_height: bool = true) -> void:
	if bag == null:
		return
	var c := avail.x / bag.width
	if fit_height:
		c = minf(c, avail.y / bag.height)
	var px := clampi(int(floor(c)) - 1, min_cell, max_cell)
	if px != cell_px:
		cell_px = px
		_apply_size()
		queue_redraw()


func cell_at(pos: Vector2) -> Vector2i:
	return Vector2i(int(floor(pos.x / cell_px)), int(floor(pos.y / cell_px)))


func in_grid(cell: Vector2i) -> bool:
	return bag != null and cell.x >= 0 and cell.y >= 0 and cell.x < bag.width and cell.y < bag.height


## True if a global (canvas) point is on screen within the grid's clipping
## ancestor (ScrollContainer), so hidden rows can't be hovered or hit.
func visible_at_global(gpos: Vector2) -> bool:
	var p := get_parent()
	while p != null:
		if p is Control and ((p as Control).clip_contents or p is ScrollContainer):
			var pc := p as Control
			var r := Rect2(Vector2.ZERO, pc.size)
			return r.has_point(pc.get_global_transform_with_canvas().affine_inverse() * gpos)
		p = p.get_parent()
	return true


## Grid cell under a global (canvas) position, or (-1, -1).
func cell_at_global(gpos: Vector2) -> Vector2i:
	if not visible_at_global(gpos):
		return Vector2i(-1, -1)
	var local := get_global_transform_with_canvas().affine_inverse() * gpos
	var c := cell_at(local)
	return c if in_grid(c) else Vector2i(-1, -1)


func is_holding() -> bool:
	return not held_entry.is_empty() or held_key != ""


## Top-left cell the held item would use, centred on the hovered cell.
func held_origin(cell: Vector2i = hover_cell) -> Vector2i:
	var d := GridBag.dims(held_size, held_rot)
	return Vector2i(cell.x - (d.x - 1) / 2, cell.y - (d.y - 1) / 2)


func _set_hover(c: Vector2i) -> void:
	if c == hover_cell:
		return
	hover_cell = c
	var k := bag.key_at(c) if in_grid(c) else ""
	if k != _hover_key:
		_hover_key = k
		if k != "":
			SoundKit.tick(0.5)  # C106: a soft tick onto each tile
		hover_changed.emit(k)
	queue_redraw()


func _input(event: InputEvent) -> void:
	# Track the cursor even while another control holds the mouse (dragging
	# from a different grid), so the drop preview follows.
	if bag == null or not is_visible_in_tree():
		return
	if event is InputEventMouseMotion:
		if pad_cursor != Vector2i(-1, -1):
			if (event as InputEventMouseMotion).relative.length() <= 2.0:
				return
			pad_cursor = Vector2i(-1, -1)  # the mouse takes over again
		var local := get_local_mouse_position()
		var c := cell_at(local)
		var vis := visible_at_global(get_global_transform_with_canvas() * local)
		_set_hover(c if vis and Rect2(Vector2.ZERO, size).has_point(local) and in_grid(c) else Vector2i(-1, -1))
	elif event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT and _pressed:
		_pressed = false
		released.emit(event.global_position)


func is_dragging() -> bool:
	return _dragging


## drag_to_move: press / motion / release tracking. Returns true if handled.
func _drag_input(event: InputEvent) -> bool:
	if event is InputEventMouseMotion:
		if _press_key == "" or _dragging:
			return false
		if not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			_press_key = ""
			return false
		if event.position.distance_to(_press_pos) > DRAG_THRESHOLD:
			_dragging = true
			drag_started.emit(_press_cell, _press_key)
			_set_hover(cell_at(event.position) if in_grid(cell_at(event.position)) else Vector2i(-1, -1))
			accept_event()
			return true
		return false
	var mb := event as InputEventMouseButton
	if mb == null or mb.button_index != MOUSE_BUTTON_LEFT:
		return false
	if not mb.pressed:
		var was := _dragging
		_dragging = false
		_press_key = ""
		if was:
			var c := cell_at(mb.position)
			var gpos := get_global_transform_with_canvas() * mb.position
			drag_released.emit(gpos, in_grid(c) and visible_at_global(gpos))
			accept_event()
			return true
		return false
	var c2 := cell_at(mb.position)
	if not in_grid(c2):
		return false
	var k := bag.key_at(c2)
	if mb.double_click and not cell_double_clicked.get_connections().is_empty():
		cell_double_clicked.emit(c2, k)
	elif is_holding() or k == "":
		# Something held by the pad, or an empty cell: a plain click.
		cell_clicked.emit(c2, k)
	else:
		item_pressed.emit(c2, k)
	if k != "" and not is_holding():
		_press_key = k
		_press_cell = c2
		_press_pos = mb.position
	accept_event()
	return true


func _gui_input(event: InputEvent) -> void:
	if bag == null:
		return
	if drag_to_move and _drag_input(event):
		return
	if event is InputEventMouseButton and event.pressed:
		var c2 := cell_at(event.position)
		if not in_grid(c2):
			return
		if event.button_index == MOUSE_BUTTON_LEFT and event.double_click and not cell_double_clicked.get_connections().is_empty():
			cell_double_clicked.emit(c2, bag.key_at(c2))
			accept_event()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			_pressed = true
			cell_clicked.emit(c2, bag.key_at(c2))
			accept_event()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			cell_right_clicked.emit(c2, bag.key_at(c2))
			accept_event()


## C34: puts the gamepad cursor on `cell` (or clears it with (-1, -1)).
func set_pad_cursor(cell: Vector2i) -> void:
	pad_cursor = cell if in_grid(cell) else Vector2i(-1, -1)
	_set_hover(pad_cursor)
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT and not _pressed and not _dragging and pad_cursor == Vector2i(-1, -1):
		hover_cell = Vector2i(-1, -1)
		if _hover_key != "":
			_hover_key = ""
			hover_changed.emit("")
		queue_redraw()


# ------------------------------------------------------------------ draw
static func glow_tex() -> GradientTexture2D:
	if _glow_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 0.55))
		g.set_color(1, Color(1, 1, 1, 0.0))
		_glow_tex = GradientTexture2D.new()
		_glow_tex.gradient = g
		_glow_tex.fill = GradientTexture2D.FILL_RADIAL
		_glow_tex.fill_from = Vector2(0.5, 0.55)
		_glow_tex.fill_to = Vector2(1.05, 1.1)
		_glow_tex.width = 128
		_glow_tex.height = 128
	return _glow_tex


func _draw() -> void:
	if bag == null:
		return
	var font := get_theme_default_font()
	# Cells
	for y in bag.height:
		for x in bag.width:
			var r := Rect2(x * cell_px, y * cell_px, cell_px, cell_px)
			draw_rect(r, Color(0.06, 0.066, 0.08))
			draw_rect(r.grow(-3), Color(0.075, 0.082, 0.1))
			draw_rect(r, Color(0.16, 0.175, 0.21), false, 1.0)
	# Items
	for k in bag.items:
		var key := String(k)
		if key == held_key:
			continue
		if unknown.has(key):
			_draw_hidden_tile(key, bag.rect_of(key), font)
			continue
		_draw_tile(entries.get(key, {}), key, bag.rect_of(key), font, 1.0)
		if flash.has(key):
			var fr := Rect2(bag.rect_of(key).position * cell_px, bag.rect_of(key).size * cell_px).grow(-2.0)
			var fa := clampf(float(flash[key]), 0.0, 1.0)
			var fe: Dictionary = entries.get(key, {})
			var fc := Style.tier_color(InvItems.tier_of(fe)) if not fe.is_empty() else Color.WHITE
			draw_rect(fr, Color(fc.lightened(0.5), 0.45 * fa))
			draw_rect(fr, Color(fc.lightened(0.3), fa), false, 4.0)
	# Held item preview (from this grid or another one)
	var held: Dictionary = held_entry if not held_entry.is_empty() else entries.get(held_key, {})
	if not held.is_empty() and in_grid(hover_cell):
		var o := held_origin()
		var d := GridBag.dims(held_size, held_rot)
		var ok := bag.can_place(held_size, o.x, o.y, held_rot, held_key)
		var pr := Rect2(o.x * cell_px, o.y * cell_px, d.x * cell_px, d.y * cell_px)
		draw_rect(pr, Color(0.3, 0.9, 0.4, 0.22) if ok else Color(1.0, 0.3, 0.25, 0.25))
		_draw_tile(held, "", Rect2i(o, d), font, 0.8, held_rot)
		draw_rect(pr, Color(0.4, 1.0, 0.5) if ok else Color(1.0, 0.35, 0.3), false, 3.0)
	_draw_pad_cursor()
	if caption != "":
		draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.45))
		var fs := clampi(cell_px / 4, 14, 26)
		draw_string(font, Vector2(0, size.y * 0.5 + fs * 0.35), caption, HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, Style.TEXT_DIM)


## An unidentified item: grey box in its real footprint with a "?" (and
## "Searching..." plus the progress bar while it's the one being searched).
func _draw_hidden_tile(key: String, cells: Rect2i, font: Font) -> void:
	var pad := maxf(2.0, cell_px * 0.04)
	var r := Rect2(cells.position.x * cell_px + pad, cells.position.y * cell_px + pad, cells.size.x * cell_px - pad * 2, cells.size.y * cell_px - pad * 2)
	draw_rect(r, Color(0.2, 0.21, 0.23, 0.97))
	draw_rect(r.grow(-4), Color(0.25, 0.26, 0.28, 0.6), false, 1.0)
	var hovered := key == _hover_key
	draw_rect(r, Color(0.55, 0.56, 0.6) if hovered else Color(0.4, 0.41, 0.45), false, 2.0 if hovered else 1.5)
	var qs := clampi(int(minf(r.size.x, r.size.y) * 0.42), 16, 56)
	draw_string(font, Vector2(r.position.x, r.get_center().y + qs * 0.35), "?", HORIZONTAL_ALIGNMENT_CENTER, r.size.x, qs, Color(0.62, 0.63, 0.67))
	if key == searching_key:
		var fs := clampi(int(cell_px * 0.13), 10, 15)
		draw_string(font, Vector2(r.position.x + 4, r.position.y + fs + 3), "Searching...", HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 8, fs, Style.ACCENT)
		var f := clampf(float(progress.get(key, 0.0)), 0.0, 1.0)
		var bar := Rect2(r.position.x + 6, r.end.y - 12, r.size.x - 12, 6)
		draw_rect(bar, Color(0.08, 0.08, 0.1))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * f, bar.size.y)), Style.ACCENT)


## C34: the pad cursor, a bright bracket around the cell (or the whole
## item under it), so you always see where A will act.
func _draw_pad_cursor() -> void:
	if not in_grid(pad_cursor):
		return
	var cells := Rect2i(pad_cursor, Vector2i.ONE)
	var k := bag.key_at(pad_cursor)
	if k != "" and k != held_key and not is_holding():
		cells = bag.rect_of(k)
	var r := Rect2(cells.position * cell_px, cells.size * cell_px).grow(-1.0)
	draw_rect(r, Color(Style.ACCENT, 0.12))
	draw_rect(r, Style.ACCENT, false, 3.0)
	var arm := minf(18.0, cell_px * 0.28)
	var cw := Color(1, 0.95, 0.8)
	for c in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
		var sx := 1.0 if c.x == r.position.x else -1.0
		var sy := 1.0 if c.y == r.position.y else -1.0
		draw_line(c, c + Vector2(arm * sx, 0), cw, 4.0)
		draw_line(c, c + Vector2(0, arm * sy), cw, 4.0)


## Is this entry drawn rotated relative to its base footprint?
func _is_rotated(e: Dictionary, cells: Rect2i) -> bool:
	var s: Vector2i = e.get("size", Vector2i.ONE)
	return s.x != s.y and cells.size == Vector2i(s.y, s.x)


func _draw_tile(e: Dictionary, key: String, cells: Rect2i, font: Font, alpha: float, force_rot: Variant = null) -> void:
	var pad := maxf(2.0, cell_px * 0.04)
	var r := Rect2(cells.position.x * cell_px + pad, cells.position.y * cell_px + pad, cells.size.x * cell_px - pad * 2, cells.size.y * cell_px - pad * 2)
	var tier := InvItems.tier_of(e) if not e.is_empty() else 1
	var col := Style.tier_color(tier) if not e.is_empty() else Color.GRAY
	# Rarity backdrop: dark base, soft tier glow behind the art.
	draw_rect(r, Color(col.r * 0.16 + 0.03, col.g * 0.16 + 0.03, col.b * 0.16 + 0.035, 0.97 * alpha))
	draw_texture_rect(glow_tex(), r, false, Color(col, (0.38 + 0.08 * Loot.tier_glow(tier)) * alpha))
	var hovered := key != "" and key == _hover_key
	var border := col
	var bw := 1.5
	if key != "" and key == selected_key:
		border = Style.ACCENT
		bw = 3.0
	elif hovered:
		border = col.lightened(0.45)
		bw = 2.5
	if e.is_empty():
		draw_rect(r, Color(border, alpha), false, bw)
		return
	# Art
	var tex := ItemIcons.for_entry(e)
	var rot: bool = force_rot if force_rot != null else _is_rotated(e, cells)
	if tex != null:
		var inset := r.grow(-pad * 1.5)
		var ts := tex.get_size()
		var box := Vector2(inset.size.y, inset.size.x) if rot else inset.size
		var k := minf(box.x / ts.x, box.y / ts.y)
		var dsz := ts * k
		if hovered:
			dsz *= 1.05
		var center := inset.get_center()
		if rot:
			draw_set_transform(center, PI / 2, Vector2.ONE)
			draw_texture_rect(tex, Rect2(-dsz * 0.5, dsz), false, Color(1, 1, 1, alpha))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		else:
			draw_texture_rect(tex, Rect2(center - dsz * 0.5, dsz), false, Color(1, 1, 1, alpha))
	else:
		_draw_glyph(e, r, col, alpha)
	# Rarity bar along the bottom and the border.
	draw_rect(Rect2(r.position.x, r.end.y - 3, r.size.x, 3), Color(col, 0.9 * alpha))
	draw_rect(r, Color(border, alpha), false, bw)
	# C55: tier pips on the bar, so rarity never relies on colour alone.
	A11y.draw_pips(self, Vector2(r.get_center().x, r.end.y - 2.0), tier, col, clampf(cell_px * 0.085, 6.0, 9.0), alpha)
	# Name (top-left) with a shadow so it reads over the art.
	var fs := clampi(int(cell_px * 0.15), 11, 17)
	var title := InvItems.display_name(e)
	var room := r.size.x - 10
	# Shrink the font a little before shortening the name.
	var fs_min := maxi(11, fs - 4)
	while fs > fs_min and font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room:
		fs -= 1
	if font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room:
		title = InvItems.short_name(e, maxi(4, int(room / (fs * 0.55))))
	var tp := r.position + Vector2(5, fs + 2)
	draw_string(font, tp + Vector2(1, 1), title, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 8, fs, Color(0, 0, 0, 0.85 * alpha))
	draw_string(font, tp, title, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 8, fs, Color(Style.TEXT, alpha))
	if value_marks.is_valid():
		_draw_value_mark(value_marks.call(e), r, tp, font, alpha)
	var sub := ""
	var sub_col := Style.TEXT_DIM
	match String(e["kind"]):
		"part":
			var inst: Dictionary = e.get("ref", {}) if e.get("ref") is Dictionary else {}
			if not inst.is_empty() and not bool(inst.get("plain", false)):
				var cd := Style.cond_display(String(e.get("id", "")), inst)  # C123: jury-rigged reads "95→60%"
				sub = String(cd["text"])
				sub_col = cd["color"]
			var nm := Attachments.mods_of(inst).size()
			if nm > 0:
				sub += ("  " if sub != "" else "") + "+%d mod" % nm
			var lift := 0.0
			if Holds.is_container(inst):
				_draw_hold_badge(inst, r, font, alpha)
				lift = clampi(int(cell_px * 0.13), 10, 15) + 9.0
			var ptier := int(PartDB.get_part(String(e.get("id", ""))).get("tier", 0))
			if HomeBase.is_tier_locked(ptier):
				var mark := HomeBase.tier_lock_badge(ptier)
				# TIERS-11: on a narrow (1-cell) item the badge would run into the
				# right-aligned condition text; lift it above that line instead.
				if sub != "":
					var sfs := clampi(int(cell_px * 0.14), 11, 16)
					var bfs := clampi(int(cell_px * 0.13), 10, 15)
					var badge_w := font.get_string_size(mark, HORIZONTAL_ALIGNMENT_LEFT, -1, bfs).x + bfs * 0.8 + 14.0
					var sub_w := font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs).x
					if 4.0 + badge_w + 4.0 + sub_w > r.size.x - 4.0:
						lift += sfs + 2.0
				_draw_lock_badge(mark, r, font, alpha, lift)
		"item":
			sub = "x%d" % int(e.get("count", 1))
			sub_col = Style.TEXT
		"attachment":
			sub = Attachments.socket_label(String(Attachments.info(String(e["id"])).get("socket", ""))).to_upper()
			if bool((e.get("ref", {}) as Dictionary).get("found", false)):
				draw_circle(r.position + Vector2(r.size.x - 8, 8), 3.5, Color(Style.WARN, alpha))
	if sub != "":
		var sfs := clampi(int(cell_px * 0.14), 11, 16)
		var sp := Vector2(r.position.x + 4, r.end.y - 7)
		draw_string(font, sp + Vector2(1, 1), sub, HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 8, sfs, Color(0, 0, 0, 0.85 * alpha))
		draw_string(font, sp, sub, HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 8, sfs, Color(sub_col, alpha))
	# Strip / search progress
	if key != "" and progress.has(key):
		var f := clampf(float(progress[key]), 0.0, 1.0)
		draw_rect(r, Color(0, 0, 0, 0.45))
		var bar := Rect2(r.position.x + 6, r.get_center().y - 5, r.size.x - 12, 10)
		draw_rect(bar, Color(0.1, 0.1, 0.12))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * f, bar.size.y)), Style.ACCENT)
		draw_rect(bar, Style.ACCENT.darkened(0.3), false, 1.0)


## C29: an arrow and "60/c" under the name: green up = better than the fitted part,
## red down = worse; then Credits per cell in gold.
func _draw_value_mark(m: Dictionary, r: Rect2, tp: Vector2, font: Font, alpha: float) -> void:
	var per := int(m.get("per_cell", 0))
	var cmp := int(m.get("cmp", 0))
	if per <= 0 and cmp == 0:
		return
	var vfs := clampi(int(cell_px * 0.13), 10, 15)
	var y := tp.y + vfs + 4
	var x := tp.x
	if cmp != 0:
		var h := vfs * 0.8
		var c := Style.GOOD if cmp > 0 else Style.BAD
		var top := y - vfs * 0.85
		var pts := PackedVector2Array([Vector2(x, top + h), Vector2(x + h, top + h), Vector2(x + h * 0.5, top)]) if cmp > 0 \
			else PackedVector2Array([Vector2(x, top), Vector2(x + h, top), Vector2(x + h * 0.5, top + h)])
		draw_colored_polygon(pts, Color(c, alpha))
		x += h + 4
	if per > 0:
		var txt := "%d/c" % per
		draw_string(font, Vector2(x + 1, y + 1), txt, HORIZONTAL_ALIGNMENT_LEFT, r.end.x - x - 4, vfs, Color(0, 0, 0, 0.85 * alpha))
		draw_string(font, Vector2(x, y), txt, HORIZONTAL_ALIGNMENT_LEFT, r.end.x - x - 4, vfs, Color(Style.SCRAP, alpha))


## Chassis tiles: a small "HOLD used/total" tag (bottom-left) so you can
## see it's a container and how full it is. Double-click opens it.
func _draw_hold_badge(inst: Dictionary, r: Rect2, font: Font, alpha: float) -> void:
	var used := Holds.used_cells(inst)
	var total := Holds.total_cells(inst)
	var fs := clampi(int(cell_px * 0.13), 10, 15)
	var txt := "HOLD %d/%d" % [used, total]
	var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var box := Rect2(r.position.x + 4, r.end.y - fs - 12, tw + 10, fs + 6)
	var c := Style.ACCENT if used > 0 else Style.TEXT_DIM
	draw_rect(box, Color(0.02, 0.025, 0.035, 0.82 * alpha))
	draw_rect(box, Color(c, 0.9 * alpha), false, 1.0)
	if used > 0:
		var f := float(used) / maxf(1.0, float(total))
		draw_rect(Rect2(box.position.x, box.end.y - 2, box.size.x * f, 2), Color(c, alpha))
	draw_string(font, Vector2(box.position.x + 5, box.end.y - 5), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(c, alpha))


## Tier lock: a small padlock and the assembly mark that unlocks the part
## ("Mk II"), bottom-left (above the hold badge on a chassis).
func _draw_lock_badge(mark: String, r: Rect2, font: Font, alpha: float, lift: float) -> void:
	var fs := clampi(int(cell_px * 0.13), 10, 15)
	var tw := font.get_string_size(mark, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var lw := float(fs) * 0.8
	var box := Rect2(r.position.x + 4, r.end.y - fs - 12 - lift, tw + lw + 14, fs + 6)
	var c := Style.BAD
	draw_rect(box, Color(0.16, 0.03, 0.03, 0.88 * alpha))
	draw_rect(box, Color(c, 0.95 * alpha), false, 1.0)
	# Padlock: shackle arc over a body.
	var body := Rect2(box.position.x + 4, box.position.y + box.size.y * 0.45, lw, box.size.y * 0.42)
	draw_arc(Vector2(body.get_center().x, body.position.y), lw * 0.32, PI, TAU, 10, Color(c, alpha), 1.6)
	draw_rect(body, Color(c, alpha))
	draw_string(font, Vector2(body.end.x + 4, box.end.y - 5), mark, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(c.lightened(0.3), alpha))


## Fallback while the art renders (or in headless runs): a simple glyph.
func _draw_glyph(e: Dictionary, r: Rect2, col: Color, alpha: float) -> void:
	var c := r.get_center()
	var s := minf(r.size.x, r.size.y) * 0.22
	var gc := Color(col.lightened(0.2), 0.55 * alpha)
	match String(e.get("kind", "")):
		"part":
			draw_rect(Rect2(c - Vector2(s, s * 0.7), Vector2(s * 2, s * 1.4)), gc, false, 2.0)
			draw_circle(c, s * 0.3, gc)
		"attachment":
			draw_arc(c, s, 0, TAU, 6, gc, 2.0)
		_:
			draw_circle(c, s * 0.8, Color(gc, gc.a * 0.6))
