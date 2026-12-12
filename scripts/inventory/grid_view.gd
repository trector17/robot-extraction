extends Control
## Draws a GridBag as a cell grid with item tiles and reports clicks. The
## inventory screen owns the logic; this only draws and maps the mouse to
## cells. While an item is "held" it follows the cursor with a green / red
## preview of where it would land.

const Style := preload("res://scripts/garage/garage_style.gd")

signal cell_clicked(cell: Vector2i, item_key: String)
signal cell_right_clicked(cell: Vector2i, item_key: String)
signal hover_changed(item_key: String)

var cell_px: int = 54
var bag: GridBag
var entries: Dictionary = {}     # key -> entry (InvItems)
var held_key: String = ""
var held_size: Vector2i = Vector2i.ONE
var held_rot: bool = false
var selected_key: String = ""
var hover_cell: Vector2i = Vector2i(-1, -1)
var _hover_key: String = ""


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE


func set_bag(p_bag: GridBag, entry_list: Array) -> void:
	bag = p_bag
	entries.clear()
	for e in entry_list:
		entries[String(e["key"])] = e
	custom_minimum_size = Vector2(bag.width * cell_px + 1, bag.height * cell_px + 1)
	queue_redraw()


func cell_at(pos: Vector2) -> Vector2i:
	return Vector2i(int(floor(pos.x / cell_px)), int(floor(pos.y / cell_px)))


func in_grid(cell: Vector2i) -> bool:
	return bag != null and cell.x >= 0 and cell.y >= 0 and cell.x < bag.width and cell.y < bag.height


## Top-left cell the held item would use, centred on the hovered cell.
func held_origin(cell: Vector2i = hover_cell) -> Vector2i:
	var d := GridBag.dims(held_size, held_rot)
	return Vector2i(cell.x - (d.x - 1) / 2, cell.y - (d.y - 1) / 2)


func _gui_input(event: InputEvent) -> void:
	if bag == null:
		return
	if event is InputEventMouseMotion:
		var c := cell_at(event.position)
		if c != hover_cell:
			hover_cell = c
			var k := bag.key_at(c) if in_grid(c) else ""
			if k != _hover_key:
				_hover_key = k
				hover_changed.emit(k)
			queue_redraw()
	elif event is InputEventMouseButton and event.pressed:
		var c2 := cell_at(event.position)
		if not in_grid(c2):
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			cell_clicked.emit(c2, bag.key_at(c2))
			accept_event()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			cell_right_clicked.emit(c2, bag.key_at(c2))
			accept_event()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		hover_cell = Vector2i(-1, -1)
		if _hover_key != "":
			_hover_key = ""
			hover_changed.emit("")
		queue_redraw()


func _draw() -> void:
	if bag == null:
		return
	var font := get_theme_default_font()
	# Cells
	for y in bag.height:
		for x in bag.width:
			var r := Rect2(x * cell_px, y * cell_px, cell_px, cell_px)
			draw_rect(r, Color(0.07, 0.078, 0.095))
			draw_rect(r, Color(0.17, 0.185, 0.22), false, 1.0)
	# Items
	for k in bag.items:
		var key := String(k)
		if key == held_key:
			continue
		_draw_tile(key, bag.rect_of(key), font, 1.0)
	# Held item preview
	if held_key != "" and in_grid(hover_cell):
		var o := held_origin()
		var d := GridBag.dims(held_size, held_rot)
		var ok := bag.can_place(held_size, o.x, o.y, held_rot, held_key)
		var pr := Rect2(o.x * cell_px, o.y * cell_px, d.x * cell_px, d.y * cell_px)
		draw_rect(pr, Color(0.3, 0.9, 0.4, 0.22) if ok else Color(1.0, 0.3, 0.25, 0.25))
		_draw_tile(held_key, Rect2i(o, d), font, 0.75)
		draw_rect(pr, Color(0.4, 1.0, 0.5) if ok else Color(1.0, 0.35, 0.3), false, 2.0)


func _draw_tile(key: String, cells: Rect2i, font: Font, alpha: float) -> void:
	var e: Dictionary = entries.get(key, {})
	var r := Rect2(cells.position.x * cell_px + 2, cells.position.y * cell_px + 2, cells.size.x * cell_px - 4, cells.size.y * cell_px - 4)
	var col := Style.tier_color(InvItems.tier_of(e)) if not e.is_empty() else Color.GRAY
	draw_rect(r, Color(col.r * 0.22, col.g * 0.22, col.b * 0.22, 0.95 * alpha))
	var border := col
	var bw := 1.5
	if key == selected_key:
		border = Style.ACCENT
		bw = 3.0
	elif key == _hover_key:
		border = col.lightened(0.4)
		bw = 2.0
	draw_rect(r, Color(border, alpha), false, bw)
	if e.is_empty():
		return
	# Kind glyph strip on the left edge
	var strip := Color(col, 0.85 * alpha)
	draw_rect(Rect2(r.position, Vector2(4, r.size.y)), strip)
	var max_chars := maxi(4, int(r.size.x / 7.5))
	var title := InvItems.short_name(e, max_chars)
	draw_string(font, r.position + Vector2(7, 15), title, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 9, 12, Color(Style.TEXT, alpha))
	var sub := ""
	match String(e["kind"]):
		"part":
			var inst: Dictionary = e.get("ref", {})
			if not bool(inst.get("plain", false)):
				sub = "%d%%" % int(float(inst.get("condition", 1.0)) * 100.0)
			var nm := Attachments.mods_of(inst).size()
			if nm > 0:
				sub += ("  " if sub != "" else "") + "+%d mod" % nm
		"item":
			sub = "x%d" % int(e.get("count", 1))
		"attachment":
			sub = Attachments.socket_label(String(Attachments.info(String(e["id"])).get("socket", ""))).to_upper()
			if bool((e.get("ref", {}) as Dictionary).get("found", false)):
				draw_circle(r.position + Vector2(r.size.x - 7, 7), 3.0, Color(Style.WARN, alpha))
	if sub != "":
		draw_string(font, r.position + Vector2(7, r.size.y - 6), sub, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 9, 11, Color(Style.TEXT_DIM, alpha))
