class_name LoadoutBagPanel
extends Control
## C84 mech bay overlay for the pre-run loadout bag. Opened from the BAG
## pill on the pre-deploy checklist. Left: the deployed build's cargo grid
## with the packed spares in it (rendered item art). Right: your spare
## stash parts with PACK / UNPACK. Rules live in LoadoutBag.

signal closed

const Style := preload("res://scripts/garage/garage_style.gd")
const GridView := preload("res://scripts/inventory/grid_view.gd")

var grid: GridView
var cells_label: Label
var stake_label: Label
var belt_label: Label
var status_label: Label
var list: VBoxContainer
var _garage: Node


## Opens the panel over the garage on its own CanvasLayer. Returns it.
static func open(garage: Node) -> LoadoutBagPanel:
	var layer := CanvasLayer.new()
	layer.layer = 10
	layer.name = "LoadoutBagLayer"
	garage.add_child(layer)
	var p := LoadoutBagPanel.new()
	p.name = "LoadoutBagPanel"
	p._garage = garage
	p.closed.connect(func() -> void:
		layer.queue_free()
		if is_instance_valid(garage) and garage.has_method("refresh_all"):
			garage.call("refresh_all"))
	layer.add_child(p)
	return p


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = Style.theme()
	_build()
	refresh()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()


func close() -> void:
	GameState.save_game()
	closed.emit()


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var frame := Style.panel(Style.PANEL, 14)
	frame.custom_minimum_size = Vector2(1060, 640)
	center.add_child(frame)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	frame.add_child(v)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	v.add_child(top)
	top.add_child(Style.label("LOADOUT BAG", 22, Style.ACCENT))
	var sub := Style.label("Spare parts packed into the cargo bag for the next run. Wear them mid-run from Tab. Kept if you extract, LOST if the link is severed.", 13, Style.TEXT_DIM)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(sub)
	var close_btn := Style.button("CLOSE", 14)
	close_btn.custom_minimum_size = Vector2(90, 32)
	close_btn.pressed.connect(close)
	top.add_child(close_btn)

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(body)

	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 8)
	left.custom_minimum_size = Vector2(430, 0)
	body.add_child(left)
	left.add_child(Style.header("Cargo bag (this build)"))
	grid = GridView.new()
	grid.name = "BagGrid"
	grid.min_cell = 48
	grid.max_cell = 70
	grid.cell_right_clicked.connect(func(_c: Vector2i, key: String) -> void:
		if key != "":
			toggle(key))
	grid.cell_clicked.connect(func(_c: Vector2i, key: String) -> void:
		if key != "":
			toggle(key))
	left.add_child(grid)
	cells_label = Style.label("", 14, Style.TEXT_DIM)
	cells_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(cells_label)
	stake_label = Style.label("", 15, Currency.color("credits"))
	stake_label.name = "BagStake"
	stake_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(stake_label)
	left.add_child(Style.hsep())
	var belt_row := HBoxContainer.new()
	belt_row.add_theme_constant_override("separation", 8)
	left.add_child(belt_row)
	belt_label = Style.label("", 13, Style.TEXT_DIM)
	belt_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	belt_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	belt_row.add_child(belt_label)
	var belt_btn := Style.button("GADGETS", 13)
	belt_btn.tooltip_text = "Repair kits and gadgets ride on the belt (same rule: lost on a sever)."
	belt_btn.pressed.connect(func() -> void:
		if is_instance_valid(_garage) and _garage.has_method("tab_screen"):
			var g := _garage
			close()  # the belt is a mech-bay tab now: step out to it
			GadgetBeltPanel.open(g)
		elif is_instance_valid(_garage):
			var bp := GadgetBeltPanel.open(_garage)
			bp.closed.connect(refresh))
	belt_row.add_child(belt_btn)
	var clear_btn := Style.button("Unpack all", 13)
	clear_btn.pressed.connect(func() -> void:
		LoadoutBag.clear()
		_status("Bag unpacked. Everything stays in the stash.")
		refresh())
	left.add_child(clear_btn)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 6)
	body.add_child(right)
	right.add_child(Style.header("Spare parts in the stash"))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(sc)
	list = VBoxContainer.new()
	list.name = "SpareList"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 5)
	sc.add_child(list)

	status_label = Style.label("Click PACK on a spare, or click a packed part in the bag to take it out.", 14, Style.TEXT_DIM)
	v.add_child(status_label)


func refresh() -> void:
	var b := LoadoutBag.bag()
	grid.set_bag(b, LoadoutBag.entries())
	grid.fit_into(Vector2(430, 300))
	var d := LoadoutBag.dims()
	cells_label.text = "%d / %d cells packed (spares may use up to %d of the bag's %d; the rest stays free for loot)." % [
		LoadoutBag.used_cells(), LoadoutBag.cell_cap(), LoadoutBag.cell_cap(), d.x * d.y]
	var k := LoadoutBag.value()
	stake_label.text = ("At stake: ~%s Cr packed (%s)" % [HaulValue.cr(k), LoadoutBag.names_text()]) if k > 0 else "Nothing packed: only the haul and the belt are at risk."
	belt_label.text = "Gadget belt: %s" % (_belt_text() if GadgetStock.belt_count() > 0 else "empty")
	for c in list.get_children():
		list.remove_child(c)
		c.queue_free()
	var cands := LoadoutBag.candidates()
	if cands.is_empty():
		list.add_child(Style.label("No spare parts: everything you own is fitted. Extract with loot to build a spare kit.", 14, Style.TEXT_FAINT))
	for inst in cands:
		list.add_child(_row(inst))


func _belt_text() -> String:
	var bits: Array[String] = []
	for s in GadgetStock.belt():
		if int(s.get("count", 0)) > 0:
			bits.append("%dx %s" % [int(s["count"]), GadgetDB.gadget_name(String(s["id"]))])
	return ", ".join(bits)


func _row(inst: Dictionary) -> Control:
	var uid := String(inst["uid"])
	var id := String(inst["id"])
	var packed := LoadoutBag.is_packed(uid)
	var tier := Style.part_tier(id, inst)
	var tc := Style.tier_color(tier)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Style.box(Style.PANEL_LIGHT if not packed else tc.darkened(0.78), tc.darkened(0.35) if packed else Style.BORDER, 2 if packed else 1, 5, 6))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	p.add_child(h)
	var size := InvItems.part_size(id)
	h.add_child(ItemIconRect.make("part", id, Vector2(52, 52), size))
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 0)
	h.add_child(col)
	var title := Style.rich(15)
	var ptype := String(PartDB.get_part(id).get("slot", ""))
	title.text = "[b][color=%s]%s[/color][/b]  [color=#8a90a0]%s · T%d · %dx%d cells · %d%% cond[/color]" % [
		Style.hex(tc), PartDB.part_name(id), Style.type_label(ptype), tier, size.x, size.y, int(round(float(inst.get("condition", 1.0)) * 100.0))]
	col.add_child(title)
	var val := Style.label("Worth ~%s Cr%s" % [HaulValue.cr(HaulValue.part_value(inst)), "  ·  PACKED" if packed else ""], 12, Style.WARN if packed else Style.TEXT_DIM)
	col.add_child(val)
	var why := "" if packed else LoadoutBag.pack_block(uid)
	var btn := Style.button("UNPACK" if packed else "PACK", 13)
	btn.name = "Pack_" + uid
	btn.custom_minimum_size = Vector2(96, 32)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.disabled = why != ""
	btn.tooltip_text = why if why != "" else ("Back to the stash." if packed else "Into the cargo bag for the next run (lost if the link is severed).")
	btn.pressed.connect(toggle.bind(uid))
	h.add_child(btn)
	return p


func toggle(uid: String) -> void:
	var was := LoadoutBag.is_packed(uid)
	var err := LoadoutBag.toggle(uid)
	var nm := PartDB.part_name(String(GameState.get_instance(uid).get("id", "")))
	if err != "":
		_status(err, true)
	else:
		_status(("%s back in the stash." if was else "%s packed. It rides in the cargo bag next run.") % nm)
	refresh()


func _status(t: String, bad: bool = false) -> void:
	status_label.text = t
	status_label.add_theme_color_override("font_color", Style.BAD if bad else Style.TEXT_DIM)
