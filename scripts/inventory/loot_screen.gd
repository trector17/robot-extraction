class_name LootScreen
extends Control
## Looter-shooter loot window: what you're looting on the left (a searched
## container, a loot bag, or a fallen robot's salvage), your cargo bag on
## the right. Press and drag items between them (a plain click only shows
## an item's details), double-click a loot item to put it straight in the
## bag, right-click to send an item straight across, F to take everything.
##
## Containers: loose items move instantly both ways (you can stash things
## back in a container). Scrap, gadgets and locked crates never take grid
## space; they're handed over when the container opens, as before.
## Fallen robots: parts come off instantly too (no strip timer), as long as
## there's room in the bag.
##
## Search: everything inside starts as a grey "?" tile in its real footprint.
## While the window is open the items are revealed one at a time, top-left
## first; each takes data/loot.json "reveal" seconds (base + per_tier x tier).
## A revealed item can be taken right away while the rest keep searching.
## Progress lives on the drop / salvage dicts themselves ("_seen" and
## "_search_t"), so closing pauses the search and reopening resumes it.
## Hidden items can't be taken, dragged, double-clicked or taken by Take All.
##
## The robot stops while the window is open (Tab / Esc / E closes it), and it
## closes by itself if you die, get knocked out of reach or the run ends.

const Style := preload("res://scripts/garage/garage_style.gd")
const GridView := preload("res://scripts/inventory/grid_view.gd")
const PadInputScript := preload("res://scripts/input/pad_input.gd")

signal closed

const REACH := 6.0
const LOOT_COLUMNS := 6

var player: PlayerRobot
var source: Node3D                # LootContainer or a wrecked Robot
var is_wreck: bool = false

var loot_grid: Control            # GridView
var bag_grid: Control             # GridView
var details: RichTextLabel
var title_label: Label
var bag_title: Label
var capacity_label: Label
var message_label: Label
var take_all_btn: Button
## C85: take the most valuable loot that fits; pack the cargo bag.
var best_btn: Button
var pack_btn: Button
## Drop button for the selected bag item (CargoOps.drop, like the Tab bag).
var drop_btn: Button
## Bag key selected by a click ("" = none). Drop acts on it.
var sel_key: String = ""
## Part clicked for the "vs fitted" panel: side ("loot" / "bag" / "hold") + key.
var cmp_side: String = ""
var cmp_key: String = ""
var compare_label: RichTextLabel
var _sel_id: String = ""

var _loot_bag: GridBag
var _loot_entries: Array = []
var _bag: GridBag
var _bag_entries: Array = []
## {side: "loot"|"bag", key, entry} while an item is held.
var held: Dictionary = {}
var held_rot: bool = false
var hover_side: String = ""
var hover_key: String = ""
## Active strip: {key, entry, t, need, cell, rot} (wrecks only).
var strip_job: Dictionary = {}
var _strip_queue: Array = []
## Wreck Take All batch: parts cut free so far and names of the ones that
## didn't fit (reported once the batch ends, like a container's Take All).
var _ta_active: bool = false
var _ta_done: int = 0
var _ta_left: Dictionary = {}       # loot key -> part name
var _press: Dictionary = {}       # {grid, cell} of the press that picked up

# Chassis hold (Holds): double-click a chassis in your bag to open it as a
# third grid, then drag loot straight into it.
var hold_grid: Control            # GridView
var hold_panel: Control
## C34: gamepad cursor over the loot, bag and hold grids.
var pad_nav: PadGridNav
var _hint_label: Label
var _hint_kbm: String = ""
var _hint_pad: bool = false
var hold_title: Label
var hold_key: String = ""         # bag key of the open chassis
var hold_inst: Dictionary = {}
var _hold_bag: GridBag
var _hold_entries: Array = []


func setup(p: PlayerRobot, src: Node3D) -> LootScreen:
	player = p
	source = src
	is_wreck = not (src is LootContainer)
	if src != null:
		src.set_meta(RaidCleanup.LOOTING_META, true)  # not cleared away while it's open
	return self


## Tyler 12/18: the list loose loot is put into and taken from: a
## container's contents, or what the player stashed in a wreck.
func _deposit_list() -> Array:
	return (source as Robot).stash if is_wreck else (source as LootContainer).contents


## After a container / stash transfer (containers refresh their label).
func _deposit_changed(list: Array) -> void:
	if not is_wreck:
		(source as LootContainer).keep_leftovers(list)


## True for a loot entry the player stashed in a wreck (not its salvage).
func _is_stash(e: Dictionary) -> bool:
	return is_wreck and bool(e.get("stash", false))


## Lets the source be cleared away now the window is done with it.
func _release_source() -> void:
	if source != null and is_instance_valid(source) and source.has_meta(RaidCleanup.LOOTING_META):
		source.remove_meta(RaidCleanup.LOOTING_META)
		RaidCleanup.request(source)


func _exit_tree() -> void:
	_release_source()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = Style.theme()
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	refresh()


# ----------------------------------------------------------------- layout
func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.025, 0.035, 0.94)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	var frame := UiScale.frame(self)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 18
	root.offset_top = 16
	root.offset_right = -18
	root.offset_bottom = -14
	root.add_theme_constant_override("separation", 10)
	frame.add_child(root)

	var top := Style.panel(Style.PANEL, 8)
	root.add_child(top)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 14)
	top.add_child(hb)
	hb.add_child(Style.label("LOOTING", 24, Style.ACCENT))
	message_label = Style.label("", 15, Style.TEXT_DIM)
	message_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	message_label.clip_text = true
	hb.add_child(message_label)
	capacity_label = Style.label("", 16, Style.SCRAP)
	capacity_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(capacity_label)
	var close_btn := Style.accent_button("CLOSE  [Tab]", 15)
	close_btn.custom_minimum_size = Vector2(150, 36)
	close_btn.pressed.connect(close)
	hb.add_child(close_btn)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 14)
	root.add_child(body)
	loot_grid = _grid_panel(body, "loot")
	bag_grid = _grid_panel(body, "bag")
	bag_grid.cell_double_clicked.connect(_on_bag_double_clicked)
	loot_grid.cell_double_clicked.connect(_on_loot_double_clicked)
	hold_grid = _grid_panel(body, "hold")
	hold_panel = hold_grid.get_parent().get_parent().get_parent()
	hold_panel.size_flags_stretch_ratio = 0.62
	hold_panel.visible = false

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 14)
	root.add_child(bottom)
	var dp := PanelContainer.new()
	dp.add_theme_stylebox_override("panel", Style.box(Style.PANEL_LIGHT, Style.BORDER, 1, 4, 10))
	dp.custom_minimum_size = Vector2(0, 118)
	dp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(dp)
	details = Style.rich(A11y.fs(16))  # C55: text size
	# Fixed height (no fit-to-text): a details box that grew on hover moved
	# the grids under the cursor and made the hover flicker.
	details.fit_content = false
	details.clip_contents = true
	dp.add_child(details)
	# "vs fitted" comparison for the clicked part (loot or bag), fixed size.
	var cs := ScrollContainer.new()
	cs.name = "CompareScroll"
	cs.custom_minimum_size = Vector2(400, 118)
	cs.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bottom.add_child(cs)
	compare_label = Style.rich(A11y.fs(14))
	compare_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cs.add_child(compare_label)
	drop_btn = Style.button("DROP  [G]", 14)
	drop_btn.custom_minimum_size = Vector2(150, 36)
	drop_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	drop_btn.tooltip_text = "Drop the selected bag item. Parts land on the ground; valuables and mods are left behind.\nOr drag it out of the window."
	drop_btn.disabled = true
	drop_btn.pressed.connect(func() -> void: drop_bag_item(sel_key))
	bottom.add_child(drop_btn)
	_hint_kbm = "Double-click loot to put it in your bag · Press and drag items to move them · Drag a bag item out of the window (or select it and press G) to drop it · Right-click: send it straight across · B best value that fits · P pack bag · Double-click a chassis in your bag to open its hold (drag things from it straight into the container or wreck) · Drop loot on a chassis to store it inside · R rotate · F take all · Tab / Esc close"
	var hint := Style.label(_hint_kbm, 13, Style.TEXT_FAINT)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(hint)
	_hint_label = hint
	_build_pad_nav()


## C34: D-pad / stick cursor, A pick / place, X send across, Y rotate or
## open a hold, View take all, B back. See PadGridNav.
func _build_pad_nav() -> void:
	pad_nav = PadGridNav.new()
	pad_nav.grids_fn = func() -> Array: return [loot_grid, bag_grid, hold_grid]
	pad_nav.is_holding_fn = func() -> bool: return not held.is_empty()
	pad_nav.on_rotate = rotate_held
	pad_nav.on_back = func() -> void:
		if hold_key != "":
			close_hold()
		else:
			close()
	pad_nav.on_extra = func(_g: Control, _c: Vector2i, _k: String) -> void: take_all()
	pad_nav.on_sort = func() -> void: take_best()
	pad_nav.on_pack = func() -> void: pack_bag()


func _input(event: InputEvent) -> void:
	if pad_nav != null and is_visible_in_tree() and pad_nav.handle(event):
		get_viewport().set_input_as_handled()


func _grid_panel(parent: Control, side: String) -> Control:
	var panel := Style.panel(Style.PANEL, 10)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = 1.0
	parent.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	var t := Style.label("", 19, Style.ACCENT if side == "loot" else Style.TEXT)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	if side == "loot":
		title_label = t
		take_all_btn = Style.accent_button("TAKE ALL  [F]", 15)
		take_all_btn.custom_minimum_size = Vector2(150, 34)
		take_all_btn.pressed.connect(take_all)
		head.add_child(take_all_btn)
		best_btn = Style.button("BEST VALUE  [B]", 15)
		best_btn.custom_minimum_size = Vector2(160, 34)
		best_btn.tooltip_text = "Take the loot worth the most Credits that still fits (repacks your bag if that makes room)."
		best_btn.pressed.connect(take_best)
		head.add_child(best_btn)
	elif side == "hold":
		hold_title = t
		t.add_theme_color_override("font_color", Style.ACCENT)
		var xb := Style.button("CLOSE", 13)
		xb.pressed.connect(close_hold)
		head.add_child(xb)
		panel.add_theme_stylebox_override("panel", Style.box(Style.PANEL, Style.ACCENT, 2, 6, 10))
	else:
		bag_title = t
		pack_btn = Style.button("PACK  [P]", 14)
		pack_btn.custom_minimum_size = Vector2(110, 34)
		pack_btn.tooltip_text = "Rearrange the bag to leave the biggest free space."
		pack_btn.pressed.connect(pack_bag)
		head.add_child(pack_btn)
	var area := ScrollContainer.new()
	area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	area.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(area)
	var g := GridView.new()
	g.min_cell = 52
	g.max_cell = 136
	g.cell_px = 100
	area.add_child(g)
	area.resized.connect(func() -> void:
		g.fit_into(area.size - Vector2(14, 2))
		_center(g, area))
	g.drag_to_move = true
	g.cell_clicked.connect(_on_clicked.bind(side))
	g.item_pressed.connect(_on_item_pressed.bind(side))
	g.drag_started.connect(_on_drag_started.bind(side))
	g.drag_released.connect(_on_drag_released.bind(side))
	g.cell_right_clicked.connect(_on_right_clicked.bind(side))
	g.hover_changed.connect(func(k: String) -> void:
		if k != "":
			hover_side = side
			hover_key = k
		elif hover_side == side:
			hover_side = ""
			hover_key = ""
		_refresh_details())
	g.released.connect(_on_released.bind(side))
	g.value_marks = _value_mark  # C29: value per cell + better/worse than fitted
	return g


## C29: per-cell Credits and the compare arrow for one tile (HaulValue).
func _value_mark(e: Dictionary) -> Dictionary:
	if e.has("src") and is_hidden(String(e.get("key", ""))):
		return {}
	return {"per_cell": HaulValue.per_cell(e), "cmp": HaulValue.compare(e, player.part_instances) if player != null else 0}


## Big grids shrink to min_cell, then the area scrolls.
func _center(g: Control, area: Control) -> void:
	g.size_flags_horizontal = Control.SIZE_SHRINK_CENTER


func grid_of(side: String) -> Control:
	return loot_grid if side == "loot" else (hold_grid if side == "hold" else bag_grid)


func bag_of(side: String) -> GridBag:
	return _loot_bag if side == "loot" else (_hold_bag if side == "hold" else _bag)


func _sides() -> Array:
	return ["loot", "bag", "hold"] if hold_key != "" else ["loot", "bag"]


func entry_of(side: String, key: String) -> Dictionary:
	for e in (_loot_entries if side == "loot" else (_hold_entries if side == "hold" else _bag_entries)):
		if String(e["key"]) == key:
			return e
	return {}


# ----------------------------------------------------------------- data
func source_valid() -> bool:
	return source != null and is_instance_valid(source) and source.is_inside_tree()


func source_name() -> String:
	if not source_valid():
		return "Gone"
	if is_wreck:
		return "%s (wreck)" % String(source.get("display_name"))
	return String((source as LootContainer).display_name)


## Grid entries for what's in the source. Keys stay stable across refreshes
## (part / mod uids, item id + occurrence) so the loot layout sticks.
func source_entries() -> Array:
	var out: Array = []
	if not source_valid():
		return out
	var list: Array = (source as Robot).salvage if is_wreck else (source as LootContainer).contents
	var n_salvage := list.size() if is_wreck else 0
	if is_wreck:
		list = list + (source as Robot).stash  # Tyler 12/18: stashed loot after the parts
	for i in list.size():
		var d: Dictionary = list[i]
		var e := {}
		if i < n_salvage:
			var id := String(d.get("id", ""))
			var inst: Dictionary = d.get("instance", {}) if d.get("instance") is Dictionary else {}
			e = {"kind": "part", "id": id, "size": InvItems.part_size(id), "ref": inst, "base": "ws:%s:%s" % [String(d.get("slot", "")), id]}
		else:
			match String(d.get("kind", "")):
				"part":
					var pinst: Dictionary = d.get("instance", {})
					var pid := String(pinst.get("id", ""))
					e = {"kind": "part", "id": pid, "size": InvItems.part_size(pid), "ref": pinst, "base": String(pinst.get("uid", "lp:" + pid))}
				"item":
					var iid := String(d["id"])
					e = {"kind": "item", "id": iid, "size": InvItems.item_size(iid), "ref": iid, "count": int(d.get("amount", 1)), "base": "li:" + iid}
				"attachment":
					var ainst: Dictionary = d.get("instance", {})
					var aid := String(ainst.get("id", ""))
					e = {"kind": "attachment", "id": aid, "size": InvItems.attachment_size(aid), "ref": ainst, "base": String(ainst.get("uid", "la:" + aid))}
				_:
					continue
			if is_wreck:
				e["stash"] = true
		if not d.has("_lk"):
			d["_lk"] = _new_lk()
		e["key"] = String(d["_lk"])
		e["src"] = d
		out.append(e)
	return out


static var _lk_counter: int = 0


## Stable key for a loot entry; stored on the drop / salvage dict itself so it
## survives LootContainer.keep_leftovers() copies and earlier removals.
static func _new_lk() -> String:
	_lk_counter += 1
	return "lk%d_%d" % [Time.get_ticks_usec() % 100000, _lk_counter]


## The live dict for a loot key in the source right now (or {}).
func _find_src(key: String) -> Dictionary:
	if not source_valid():
		return {}
	var list: Array = (source as Robot).salvage + (source as Robot).stash if is_wreck else (source as LootContainer).contents
	for d in list:
		if String((d as Dictionary).get("_lk", "")) == key:
			return d
	return {}


func _loot_layout() -> Dictionary:
	return source.get_meta("loot_layout", {}) if source_valid() else {}


func _save_loot_layout() -> void:
	if source_valid() and _loot_bag != null:
		source.set_meta("loot_layout", _loot_bag.layout_dict())


func _build_loot_bag() -> GridBag:
	var cells := 0
	for e in _loot_entries:
		var s: Vector2i = e["size"]
		cells += s.x * s.y
	var rows := maxi(4, int(ceil(float(cells) / LOOT_COLUMNS)))
	var saved := _loot_layout()
	for v in saved.values():
		if v is Array and (v as Array).size() >= 2:
			rows = maxi(rows, int(v[1]) + 1)
	var lb := GridBag.build(LOOT_COLUMNS, rows, _loot_entries, saved)
	var guard := 0
	while not lb.overflow.is_empty() and guard < 12:
		rows += 1
		guard += 1
		lb = GridBag.build(LOOT_COLUMNS, rows, _loot_entries, saved)
	return lb


func refresh() -> void:
	_loot_entries = source_entries()
	_loot_bag = _build_loot_bag()
	_save_loot_layout()
	_bag_entries = player.cargo_entries()
	_bag = player.cargo_bag()
	_refresh_hold()
	if not held.is_empty() and (bag_of(String(held["side"])) == null or not bag_of(String(held["side"])).has(String(held["key"]))):
		_clear_held()
	loot_grid.set_bag(_loot_bag, _loot_entries)
	bag_grid.set_bag(_bag, _bag_entries)
	var grids: Array = [loot_grid, bag_grid]
	if hold_key != "":
		hold_grid.set_bag(_hold_bag, _hold_entries)
		grids.append(hold_grid)
	for g in grids:
		var area := (g as Control).get_parent() as Control
		if area.size.x > 0:
			g.fit_into(area.size - Vector2(14, 2))
			_center(g, area)
	title_label.text = source_name().to_upper()
	bag_title.text = "CARGO BAG  %d x %d" % [_bag.width, _bag.height]
	capacity_label.text = "%d / %d cells · %d Scrap · %s" % [_bag.used_cells(), _bag.total_cells(), player.cargo_scrap, HaulValue.haul_text(player)]
	loot_grid.caption = "EMPTY" if _loot_entries.is_empty() else ""
	take_all_btn.disabled = _loot_entries.is_empty()
	best_btn.disabled = _loot_entries.is_empty()
	if cmp_key != "" and entry_of(cmp_side, cmp_key).is_empty():
		cmp_key = ""
	_refresh_compare()
	# Bag keys can shift after a transfer: keep the selection only if it
	# still names the same thing.
	if sel_key != "" and String(entry_of("bag", sel_key).get("id", "")) != _sel_id:
		_select_bag("")
	else:
		_select_bag(sel_key)
	_sync_held_view()
	_sync_progress()
	_refresh_details()


## Rebuilds the open hold; closes it if the chassis left the bag.
func _refresh_hold() -> void:
	var ce := entry_of("bag", hold_key) if hold_key != "" else {}
	if ce.is_empty() or not Holds.is_container(ce.get("ref")):
		hold_key = ""
		hold_inst = {}
		_hold_bag = null
		_hold_entries = []
		hold_panel.visible = false
		return
	hold_inst = ce["ref"]
	_hold_bag = Holds.bag(hold_inst)
	_hold_entries = Holds.entries(hold_inst)
	hold_title.text = "%s HOLD  %d / %d" % [PartDB.part_name(String(hold_inst["id"])).to_upper(), _hold_bag.used_cells(), _hold_bag.total_cells()]
	hold_panel.visible = true


## Opens the hold of a chassis in the cargo bag.
func open_hold(key: String) -> String:
	var e := entry_of("bag", key)
	if e.is_empty() or String(e.get("kind", "")) != "part" or not Holds.is_container(e.get("ref")):
		return "Only a chassis in your bag can be opened."
	_clear_held()
	hold_key = key
	refresh()
	_msg("Opened %s's hold. Drag loot straight in." % PartDB.part_name(String(e["id"])))
	return ""


func close_hold() -> void:
	_clear_held()
	hold_key = ""
	refresh()


## GridView sends a fast second click here instead of cell_clicked: only a
## chassis opens / closes its hold; anything else is a normal click.
func _on_bag_double_clicked(cell: Vector2i, key: String) -> void:
	var e := entry_of("bag", key)
	if held.is_empty() or String(held.get("key", "")) == key:
		if String(e.get("kind", "")) == "part" and Holds.is_container(e.get("ref")):
			_press = {}
			_clear_held()
			if hold_key == key:
				close_hold()
			else:
				open_hold(key)
			return
	if not held.is_empty():
		_on_clicked(cell, key, "bag")


## Double-click a loot item: straight into the bag if there's room.
func _on_loot_double_clicked(cell: Vector2i, key: String) -> void:
	if not held.is_empty():
		_on_clicked(cell, key, "loot")
		return
	if key == "":
		return
	quick_take(key)


## Takes one loot entry into the first free bag spot right away. Returns ""
## or an error (shown as the message, e.g. "No room in the bag").
func quick_take(key: String) -> String:
	_press = {}
	var err := take(key)
	if err != "":
		_msg(err, false)
	refresh()
	return err


## Left press on a tile (drag grids): just show it; no pick-up yet.
func _on_item_pressed(_cell: Vector2i, key: String, side: String) -> void:
	_press = {}
	hover_side = side
	hover_key = key
	_select_bag(key if side == "bag" else "")
	cmp_side = side
	cmp_key = key
	_refresh_compare()
	_refresh_details()


## Compares the clicked part (a revealed loot part or one in your bag) with
## the part your robot wears in that slot (RaidCompare).
func _refresh_compare() -> void:
	if compare_label == null:
		return
	var e := entry_of(cmp_side, cmp_key) if cmp_key != "" else {}
	if cmp_side == "loot" and cmp_key != "" and is_hidden(cmp_key):
		compare_label.text = "[color=%s]Still searching that one.[/color]" % Style.hex(Style.TEXT_FAINT)
		return
	if e.is_empty() or String(e.get("kind", "")) != "part":
		compare_label.text = "[color=%s]Click a part to compare it with the part you're wearing.[/color]" % Style.hex(Style.TEXT_FAINT)
		return
	var inst: Dictionary = e.get("ref", {}) if e.get("ref") is Dictionary else {}
	compare_label.text = RaidCompare.text(player, String(e["id"]), inst)


func _select_bag(key: String) -> void:
	sel_key = key
	_sel_id = String(entry_of("bag", key).get("id", "")) if key != "" else ""
	if bag_grid != null:
		bag_grid.selected_key = key
		bag_grid.queue_redraw()
	if drop_btn != null:
		drop_btn.disabled = key == "" or entry_of("bag", key).is_empty()


## Drops one of your own bag items (parts land on the ground beside you,
## valuables and mods are left behind), like Drop in the Tab inventory.
## Never touches the container or its search. Returns the log message.
func drop_bag_item(key: String) -> String:
	if key == "" or entry_of("bag", key).is_empty():
		return ""
	if not held.is_empty() and String(held["key"]) == key:
		_clear_held()
	var e := entry_of("bag", key)
	var inside := Holds.count(e.get("ref", {})) if Holds.is_container(e.get("ref")) else 0
	var msg := CargoOps.drop(player, key)
	if msg != "" and inside > 0:
		msg = msg.trim_suffix(".") + " with %d thing%s inside." % [inside, "" if inside == 1 else "s"]
	_select_bag("")
	if hover_side == "bag" and hover_key == key:
		hover_key = ""
		hover_side = ""
	_msg(msg, true)
	refresh()
	return msg


## The press moved far enough: lift the item so it follows the cursor.
func _on_drag_started(_cell: Vector2i, key: String, side: String) -> void:
	if held.is_empty():
		pick_up(side, key)


## End of a drag: drop on whichever grid is under the cursor. Outside every
## grid, or a spot that doesn't fit, puts it back where it was.
func _on_drag_released(gpos: Vector2, _inside: bool, _from_side: String) -> void:
	if held.is_empty():
		return   # cancelled mid-drag
	var err := drop_held_at(gpos)
	# A bag item dragged off every grid is dropped (parts on the ground).
	if err == OUTSIDE and String(held.get("side", "")) == "bag":
		var k := String(held["key"])
		_clear_held()
		drop_bag_item(k)
		return
	if not held.is_empty():
		_clear_held()
		_refresh_details()


func drop_held_at(gpos: Vector2) -> String:
	for side in _sides():
		var g: Control = grid_of(side)
		if not g.is_visible_in_tree():
			continue
		var c: Vector2i = g.cell_at_global(gpos)
		if c == Vector2i(-1, -1):
			continue
		return place_held(side, g.held_origin(c), c)
	return OUTSIDE


const OUTSIDE := "Dropped outside the grids."


func _msg(text: String, ok: bool = true) -> void:
	message_label.text = text
	message_label.add_theme_color_override("font_color", Style.GOOD if ok else Style.BAD)
	if not ok:
		SoundKit.ui("deny")  # C50


func _refresh_details() -> void:
	var e := {}
	if not held.is_empty():
		e = held["entry"]
	elif hover_key != "":
		if hover_side == "loot" and is_hidden(hover_key):
			details.text = "[color=%s][b]Unknown item[/b]\n%s[/color]" % [Style.hex(Style.TEXT_DIM),
				"Searching it now..." if hover_key == _search_key else "Waiting to be searched. Items are searched one at a time, top-left first."]
			return
		e = entry_of(hover_side, hover_key)
	if e.is_empty():
		var extra := "  You can also stash things in here." if is_wreck else "  You can also put things back in here."
		details.text = "[color=%s]Double-click loot to put it in your cargo bag, or drag it across.%s[/color]" % [Style.hex(Style.TEXT_DIM), extra]
		return
	var lines := InvItems.describe(e).split("\n")
	var col := Style.tier_color(InvItems.tier_of(e))
	var txt := "[b][color=%s]%s  %s[/color][/b]" % [Style.hex(col), A11y.pips(InvItems.tier_of(e)), lines[0]]  # C55 pips
	for i in range(1, lines.size()):
		if lines[i] != "":
			txt += "\n[color=%s]%s[/color]" % [Style.hex(Style.BAD if lines[i].begins_with("LOCKED") else Style.TEXT_DIM), lines[i]]
	var worth := HaulValue.detail_line(e, player.part_instances)  # C29
	if worth != "":
		var wc := HaulValue.compare(e, player.part_instances)
		txt += "\n[color=%s]%s[/color]" % [Style.hex(Style.GOOD if wc > 0 else (Style.BAD if wc < 0 else Style.SCRAP)), worth]
	details.text = txt


# ----------------------------------------------------------------- holding
func _sync_held_view() -> void:
	for side in _sides():
		var g: Control = grid_of(side)
		if held.is_empty():
			g.held_key = ""
			g.held_entry = {}
		else:
			g.held_key = String(held["key"]) if String(held["side"]) == side else ""
			g.held_entry = held["entry"]
			g.held_size = (held["entry"] as Dictionary)["size"]
			g.held_rot = held_rot
		g.queue_redraw()


func _clear_held() -> void:
	held = {}
	_press = {}
	_sync_held_view()


func pick_up(side: String, key: String) -> bool:
	if side == "loot" and is_hidden(key):
		_msg(STILL_SEARCHING, false)
		return false
	var e := entry_of(side, key)
	if e.is_empty() or (not strip_job.is_empty() and String(strip_job["key"]) == key):
		return false
	held = {"side": side, "key": key, "entry": e}
	held_rot = bool(bag_of(side).get_item(key).get("rot", false))
	_sync_held_view()
	_refresh_details()
	return true


func rotate_held() -> void:
	if held.is_empty():
		return
	held_rot = not held_rot
	_sync_held_view()


## Drops the held item on `side` with its top-left at `cell`. `cursor` is
## the cell under the mouse: dropping on a chassis tile in the bag stores
## the item inside that chassis.
func place_held(side: String, cell: Vector2i, cursor: Vector2i = Vector2i(-1, -1)) -> String:
	if held.is_empty():
		return "Nothing held."
	var from := String(held["side"])
	var key := String(held["key"])
	var err := ""
	var stored := _store_on_chassis_tile(side, from, key, cursor)
	if stored != "-":
		err = stored
	elif from == side:
		err = _move_within(side, key, cell, held_rot)
	elif side == "hold":
		err = take_into(key, hold_inst, cell, held_rot) if from == "loot" else CargoOps.bag_to_hold(player, key, hold_inst, cell, held_rot)
	elif from == "hold":
		err = CargoOps.hold_to_bag(player, hold_inst, key, cell, held_rot) if side == "bag" else hold_to_source(key, cell, held_rot)
	elif from == "loot":
		err = take(key, cell, held_rot)
	else:
		err = put_back(key, cell, held_rot)
	if err != "":
		_msg(err, false)
		return err
	_clear_held()
	refresh()
	return ""


## Dropped on a chassis tile in the bag: store it inside that chassis.
## Checked before normal placement, which could otherwise succeed by topping
## up a stack in the bag. Returns "-" when the cursor isn't on a chassis.
func _store_on_chassis_tile(side: String, from: String, key: String, cursor: Vector2i) -> String:
	if side != "bag" or cursor == Vector2i(-1, -1) or _bag == null:
		return "-"
	var ck := _bag.key_at(cursor)
	if ck == "" or (from == "bag" and ck == key):
		return "-"
	var ce := entry_of("bag", ck)
	if not Holds.is_container(ce.get("ref")):
		return "-"
	var target: Dictionary = ce["ref"]
	var err := ""
	if from == "loot":
		err = take_into(key, target)
	elif from == "bag":
		err = CargoOps.bag_to_hold(player, key, target)
	elif is_same(target, hold_inst):
		return "-"  # already inside this chassis: treat as a normal drop
	else:
		var hs := Holds.snapshot(hold_inst)
		var payload := Holds.take(hold_inst, key)
		err = Holds.put(target, payload)
		if err != "":
			Holds.restore(hold_inst, hs)
	if err == "":
		_msg("Stored it in %s." % PartDB.part_name(String(target["id"])))
	return err


func _move_within(side: String, key: String, cell: Vector2i, rot: bool) -> String:
	if side == "hold":
		return Holds.move(hold_inst, key, cell, rot)
	if side == "bag":
		return CargoOps.move(player, key, cell, rot)
	if not _loot_bag.place(key, cell.x, cell.y, rot):
		return "It doesn't fit there."
	_save_loot_layout()
	return ""


func _on_clicked(cell: Vector2i, key: String, side: String) -> void:
	_press = {}
	if not held.is_empty():
		place_held(side, grid_of(side).held_origin(cell), cell)
	elif key != "":
		if pick_up(side, key):
			_press = {"side": side, "cell": cell}


func _on_released(gpos: Vector2, _from_side: String) -> void:
	if held.is_empty() or _press.is_empty():
		return
	var press := _press
	_press = {}
	for side in _sides():
		var g: Control = grid_of(side)
		var c: Vector2i = g.cell_at_global(gpos)
		if c == Vector2i(-1, -1):
			continue
		if side == String(press["side"]) and c == press["cell"]:
			return  # a click: keep holding
		place_held(side, g.held_origin(c), c)
		return


func _on_right_clicked(_cell: Vector2i, key: String, side: String) -> void:
	if not held.is_empty():
		_clear_held()
		_refresh_details()
		return
	if key == "":
		return
	var err := ""
	if side == "hold":
		err = CargoOps.hold_to_bag(player, hold_inst, key)
	else:
		err = take(key) if side == "loot" else put_back(key)
	if err != "":
		_msg(err, false)
	refresh()


# ----------------------------------------------------------------- transfers
## Moves a loot entry into the cargo bag (at `cell` if given, else the first
## free spot; without a cell, valuables top up stacks in carried holds first).
## Wreck parts start a strip timer instead. Returns "" or an error.
## `new_cells` false only tops up stacks (valuables, no cell given).
func take(key: String, cell: Vector2i = Vector2i(-1, -1), rot: bool = false, new_cells: bool = true) -> String:
	var e := entry_of("loot", key)
	if e.is_empty():
		return "That's gone."
	if is_hidden(key):
		return STILL_SEARCHING
	var size: Vector2i = e["size"]
	var bag := player.cargo_bag()
	var at_cell := cell != Vector2i(-1, -1)
	var quick := not at_cell
	if at_cell and String(e["kind"]) == "item":
		# Tops up an existing stack (no new cells): the drop cell can be that
		# stack's own cell, so don't ask the grid about it.
		var iid0 := String(e["id"])
		if InvItems.item_cells_needed(iid0, int(LootVault.run_items.get(iid0, 0)), int(e.get("count", 1))) == 0:
			at_cell = false
			cell = Vector2i(-1, -1)
	if at_cell and not bag.can_place(size, cell.x, cell.y, rot):
		return "It doesn't fit there."
	if is_wreck and not _is_stash(e):
		# Say "no room" now, not after the whole strip timer.
		if strip_job.is_empty() and not player.can_stow_part(String(e["id"])):
			return "No room in the bag for %s." % PartDB.part_name(String(e["id"]))
		return _start_strip(e, cell, rot)
	var contents: Array = _deposit_list()
	var src := _find_src(key)
	if src.is_empty():
		return "That's gone."
	var new_key := ""
	match String(e["kind"]):
		"part":
			if not at_cell and not bag.fits(size):
				return "No room in the bag for %s." % PartDB.part_name(String(e["id"]))
			var before := _bag_keys()
			if not player.add_cargo(String(e["id"]), e["ref"]):
				return "No room in the bag for %s." % PartDB.part_name(String(e["id"]))
			new_key = _new_key(before)
			contents.erase(src)
		"attachment":
			var before2 := _bag_keys()
			if not player.add_cargo_attachment(e["ref"]):
				return "No room in the bag for %s." % Attachments.att_name(String(e["id"]))
			new_key = _new_key(before2)
			contents.erase(src)
		"item":
			var iid := String(e["id"])
			var n := int(e.get("count", 1))
			var before3 := _bag_keys()
			var where := ""
			var fit := 0
			if quick:
				var got := HoldStock.take_item(player, iid, n, new_cells)
				fit = int(got["total"])
				if int(got["hold"]) > 0:
					where = " (stacked in %s)" % String(got["where"])
					_msg("Stacked %s in %s." % [Loot.item_name(iid), String(got["where"])])
			else:
				fit = player.stowable_items(iid, n)
				if fit > 0:
					LootVault.run_add_item(iid, fit)
			if fit <= 0:
				return "No room in the bag for %s." % Loot.item_name(iid)
			player._log("+ %s x%d [%s]%s" % [Loot.item_name(iid), fit, Loot.tier_name(int(Loot.item_info(iid).get("tier", 1))), where])
			# Only the first time an item leaves the world (a treasure map put
			# back and taken again must not map another dig site).
			if not bool(src.get("returned", false)):
				player.get_tree().call_group("yard", "on_item_found", iid)
			new_key = _new_key(before3)
			if fit >= n:
				contents.erase(src)
			else:
				src["amount"] = n - fit
				if new_cells:
					_msg("Took %d of %d %s. The bag is full." % [fit, n, Loot.item_name(iid)], false)
	SoundKit.loot(InvItems.tier_of(e))  # C50: pickup chime by tier
	_deposit_changed(contents)
	if at_cell and new_key != "":
		CargoOps.move(player, new_key, cell, rot)
	return ""


## Moves a loot entry straight into a chassis hold (at `cell` if given).
## Containers move it at once; wreck parts start their strip timer and land
## in the hold when cut free. Returns "" or an error.
func take_into(key: String, container: Dictionary, cell: Vector2i = Vector2i(-1, -1), rot: bool = false) -> String:
	var e := entry_of("loot", key)
	if e.is_empty():
		return "That's gone."
	if is_hidden(key):
		return STILL_SEARCHING
	var why := Holds.accept_error(container, e)
	if why != "":
		return why
	var size: Vector2i = e["size"]
	var hb := Holds.bag(container)
	# Topping up a stack already inside needs no free cell.
	if cell != Vector2i(-1, -1) and String(e["kind"]) == "item" and Holds.merges_into_stack(container, {"kind": "item", "id": String(e["id"]), "count": int(e.get("count", 1))}):
		cell = Vector2i(-1, -1)
	if cell != Vector2i(-1, -1) and not hb.can_place(size, cell.x, cell.y, rot):
		return "It doesn't fit there."
	var cname := PartDB.part_name(String(container["id"]))
	if is_wreck and not _is_stash(e):
		# Already being cut free (or queued): send that strip to the hold.
		for job in ([strip_job] if not strip_job.is_empty() else []) + _strip_queue:
			if String((job as Dictionary).get("key", "")) == key:
				job["into"] = container
				job["cell"] = cell
				job["rot"] = rot
				return ""
		if cell == Vector2i(-1, -1) and not hb.fits(size):
			return "No room inside %s." % cname
		return _start_strip(e, cell, rot, container)
	var contents: Array = _deposit_list()
	var src := _find_src(key)
	if src.is_empty():
		return "That's gone."
	var payload := e.duplicate()
	var err := ""
	match String(e["kind"]):
		"part":
			var inst: Dictionary = e["ref"] if e.get("ref") is Dictionary and not (e["ref"] as Dictionary).is_empty() else LootInteract.plain_instance(String(e["id"]))
			payload["ref"] = inst
			err = Holds.put(container, payload, cell, rot)
			if err == "":
				player.note_codex_find(String(e["id"]), inst)  # C92
		"attachment":
			var a: Dictionary = (e["ref"] as Dictionary).duplicate(true)
			if String(a.get("uid", "")) == "":
				a["uid"] = Attachments.make(String(a.get("id", "")))["uid"]
			a["found"] = true
			payload["ref"] = a
			err = Holds.put(container, payload, cell, rot)
		"item":
			payload["count"] = int(e.get("count", 1))
			err = Holds.put(container, payload, cell, rot)
			if err == "" and not bool(src.get("returned", false)):
				player.get_tree().call_group("yard", "on_item_found", String(e["id"]))
	if err != "":
		return err
	contents.erase(src)
	_deposit_changed(contents)
	SoundKit.loot(InvItems.tier_of(e))  # C50
	player._log("+ %s stowed in %s" % [InvItems.display_name(e), cname])
	return ""


## Puts a cargo entry into the container, or stashes it in the wreck
## (Tyler 12/18: take it back out later in the same raid).
func put_back(key: String, cell: Vector2i = Vector2i(-1, -1), rot: bool = false) -> String:
	var e := entry_of("bag", key)
	if e.is_empty():
		return "That isn't in the bag."
	var size: Vector2i = e["size"]
	if cell != Vector2i(-1, -1) and not _loot_bag.can_place(size, cell.x, cell.y, rot):
		return "It doesn't fit there."
	var payload := CargoOps.take_out(player, key)
	if payload.is_empty():
		return "That isn't in the bag."
	_deposit(payload, cell, rot)
	return ""


## Tyler 12/23: moves something from the open chassis hold straight into the
## container or wreck, without a stop in the bag. Hold unchanged on error.
func hold_to_source(key: String, cell: Vector2i = Vector2i(-1, -1), rot: bool = false) -> String:
	if hold_key == "" or hold_inst.is_empty():
		return "No hold is open."
	var e := entry_of("hold", key)
	if e.is_empty():
		return "That isn't in the hold."
	var size: Vector2i = e["size"]
	if cell != Vector2i(-1, -1) and not _loot_bag.can_place(size, cell.x, cell.y, rot):
		return "It doesn't fit there."
	var payload := Holds.take(hold_inst, key)
	if payload.is_empty():
		return "That isn't in the hold."
	_deposit(payload, cell, rot)
	return ""


## Adds a payload {kind, id, ref, count} taken out of the bag or a hold to
## what the player has left in the container / wreck (at `cell` if given).
func _deposit(payload: Dictionary, cell: Vector2i, rot: bool) -> void:
	var contents: Array = _deposit_list()
	var d := {}
	match String(payload["kind"]):
		"part":
			var inst: Dictionary = payload["ref"] if payload.get("ref") is Dictionary and not (payload["ref"] as Dictionary).is_empty() else LootInteract.plain_instance(String(payload["id"]))
			if String(inst.get("uid", "")) == "":
				inst["uid"] = Loot.new_uid()
			d = {"kind": "part", "instance": inst}
		"attachment":
			d = {"kind": "attachment", "instance": payload["ref"]}
		"item":
			var iid := String(payload["id"])
			var n := int(payload.get("count", 1))
			# Merge with a stack you already put back; never with original loot
			# (taking a returned item again doesn't count as a new find).
			for o in contents:
				if String(o.get("kind", "")) == "item" and String(o.get("id", "")) == iid and bool(o.get("returned", false)):
					o["amount"] = int(o.get("amount", 1)) + n
					d = o
					break
			if d.is_empty():
				d = {"kind": "item", "id": iid, "amount": n, "returned": true}
	if not d.has("_lk"):
		d["_lk"] = _new_lk()
	d["_seen"] = true  # you know what you put back
	var new_base := String(d["_lk"])
	if not contents.has(d):
		contents.append(d)
	_deposit_changed(contents)
	if cell != Vector2i(-1, -1) and new_base != "":
		var lay := _loot_layout()
		lay[new_base] = [cell.x, cell.y, rot]
		source.set_meta("loot_layout", lay)


## Takes everything that fits (wreck parts queue up their strip timers).
func take_all() -> int:
	var n := 0
	var entries := source_entries().filter(func(x: Dictionary) -> bool: return not is_hidden(String(x["key"])))
	var still := source_entries().size() - entries.size()
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa: Vector2i = a["size"]
		var sb: Vector2i = b["size"]
		return sa.x * sa.y > sb.x * sb.y)
	if is_wreck:
		var got := 0
		for e in entries.filter(func(x: Dictionary) -> bool: return _is_stash(x)):
			_loot_entries = source_entries()
			if take(String(e["key"])) == "":
				got += 1
		return _take_all_wreck(entries.filter(func(x: Dictionary) -> bool: return not _is_stash(x))) + got
	var failed := 0
	for e in entries:
		_loot_entries = source_entries()
		if take(String(e["key"])) == "":
			n += 1
		else:
			failed += 1
	_msg("Took %d item%s.%s%s" % [n, "" if n == 1 else "s", "  %d didn't fit." % failed if failed > 0 else "", "  %d still being searched." % still if still > 0 else ""], failed == 0)
	refresh()
	return n


## Wreck Take All: works out (largest first) which parts the bag can hold,
## queues those and skips the rest instead of stopping at the first part
## that doesn't fit. Returns how many parts were queued.
func _take_all_wreck(entries: Array) -> int:
	# Pack a scratch copy of the bag, counting strips already under way.
	var sim := player.cargo_bag()
	var pending: Array = ([strip_job] if not strip_job.is_empty() else []) + _strip_queue
	for job in pending:
		if not ((job as Dictionary).get("into", {}) as Dictionary).is_empty():
			continue
		var je := entry_of("loot", String(job["key"]))
		if je.is_empty():
			continue
		# A strip dragged onto a cell lands there (see _finish_strip), so
		# reserve that spot; otherwise it auto-places like the real one will.
		var jsize: Vector2i = je["size"]
		var jcell: Vector2i = job.get("cell", Vector2i(-1, -1))
		var jrot := bool(job.get("rot", false))
		var bk := "ta_busy_" + String(job["key"])
		if jcell != Vector2i(-1, -1) and sim.can_place(jsize, jcell.x, jcell.y, jrot):
			sim.place(bk, jcell.x, jcell.y, jrot, jsize)
		else:
			sim.add(bk, jsize)
	if not _ta_active:
		_ta_active = true
		_ta_done = 0
		_ta_left = {}
	var queued := 0
	for e in entries:
		var k := String(e["key"])
		if (not strip_job.is_empty() and String(strip_job["key"]) == k) or _queued(k):
			continue
		if sim.add("ta_" + k, e["size"]):
			_strip_queue.append({"key": k, "cell": Vector2i(-1, -1), "rot": false, "all": true})
			_ta_left.erase(k)
			queued += 1
		else:
			_ta_left[k] = PartDB.part_name(String(e["id"]))
	_next_strip()
	if queued == 0:
		_ta_report()
	elif _ta_active and not _ta_left.is_empty():
		_msg("Stripping %d part%s. %s" % [queued, "" if queued == 1 else "s", _ta_left_text()], false)
	refresh()
	return queued


# ----------------------------------------------------------------- C85
## Rearranges the cargo bag to leave the biggest free space. Strips under
## way land wherever there's room when they finish. Returns true if moved.
func pack_bag() -> bool:
	if not held.is_empty() and String(held["side"]) == "bag":
		_clear_held()
	var bag := player.cargo_bag()
	var res := GridSort.auto_pack(bag.width, bag.height, player.cargo_entries(), player.cargo_layout)
	if not bool(res["changed"]):
		_msg("Bag already packed tight.")
		refresh()
		return false
	player.cargo_layout = (res["layout"] as Dictionary).duplicate(true)
	_msg("Packed the bag. Biggest free space: %d cells." % int(res["free"]))
	SoundKit.ui("confirm")
	refresh()
	return true


## "Best value that fits": takes the loot worth the most Credits that the bag
## can hold (repacking it first when that makes room for more), leaving junk
## and whatever doesn't fit. Wreck parts queue strips like Take All. Returns
## how many entries were taken / queued.
func take_best() -> int:
	if not held.is_empty():
		_clear_held()
	if not strip_job.is_empty() or not _strip_queue.is_empty():
		_msg("Finish stripping first.", false)
		return 0
	var loot := source_entries().filter(func(x: Dictionary) -> bool: return not is_hidden(String(x["key"])))  # still-searching items wait
	if loot.is_empty():
		return 0
	# Valuables that stack onto what's carried cost no cells: take those first.
	var topped := {}
	var topped_v := 0
	for e in loot:
		if not is_wreck and String(e["kind"]) == "item" and GridSort.value_of(e) > 0:
			_loot_entries = source_entries()
			if take(String(e["key"]), Vector2i(-1, -1), false, false) == "":
				topped[String(e["key"])] = true
				var rest := int(_find_src(String(e["key"])).get("amount", 0))
				topped_v += GridSort.value_of(e) * (int(e["count"]) - rest) / int(e["count"])
	if not topped.is_empty():
		loot = source_entries().filter(func(x: Dictionary) -> bool: return not is_hidden(String(x["key"])))
	var bag := player.cargo_bag()
	var pick := GridSort.best_fit(bag, player.cargo_entries(), loot, LootVault.run_items)
	var keys: Array = pick["keys"]
	if keys.is_empty() and topped.is_empty():
		_msg("Nothing worth taking fits." if not (pick["skipped"] as Array).is_empty() else "Nothing here is worth any Credits.", false)
		return 0
	if not (pick["layout"] as Dictionary).is_empty():
		player.cargo_layout = (pick["layout"] as Dictionary).duplicate(true)
	var chosen: Array = []
	for k in keys:
		for e in loot:
			if String(e["key"]) == String(k):
				chosen.append(e)
	var left := (pick["skipped"] as Array).size()
	var tail := ("  Left %d that didn't fit." % left) if left > 0 else ""
	var repacked := "  Repacked the bag." if not (pick["layout"] as Dictionary).is_empty() else ""
	if is_wreck:
		for e in chosen.filter(func(x: Dictionary) -> bool: return _is_stash(x)):
			_loot_entries = source_entries()
			take(String(e["key"]))
		var q := _take_all_wreck(chosen.filter(func(x: Dictionary) -> bool: return not _is_stash(x)))
		_msg("Stripping the best %d part%s (~%s Cr).%s%s" % [q, "" if q == 1 else "s", HaulValue.cr(int(pick["value"])), repacked, tail])
		return q
	for e in chosen:
		_loot_entries = source_entries()
		if take(String(e["key"])) == "":
			topped[String(e["key"])] = true
	var n := topped.size()
	_msg("Took the best %d (~%s Cr).%s%s" % [n, HaulValue.cr(int(pick["value"]) + topped_v), repacked, tail], true)
	refresh()
	return n


func _ta_left_text() -> String:
	var n := _ta_left.size()
	return "%d part%s didn't fit: %s." % [n, "" if n == 1 else "s", ", ".join(PackedStringArray(_ta_left.values()))]


## Ends a wreck Take All batch once nothing from it is left to cut.
func _ta_report() -> void:
	if not _ta_active or (not strip_job.is_empty() and bool(strip_job.get("all", false))):
		return
	if _strip_queue.any(func(q: Dictionary) -> bool: return bool(q.get("all", false))):
		return
	_ta_active = false
	if _ta_done == 0 and _ta_left.is_empty():
		return
	var head := "Stripped %d part%s." % [_ta_done, "" if _ta_done == 1 else "s"]
	if _ta_done == 0:
		head = "No room in the bag."
	_msg(head + ("  " + _ta_left_text() if not _ta_left.is_empty() else ""), _ta_left.is_empty())


func _bag_keys() -> Dictionary:
	var out := {}
	for e in player.cargo_entries():
		out[String(e["key"])] = true
	return out


func _new_key(before: Dictionary) -> String:
	for e in player.cargo_entries():
		if not before.has(String(e["key"])):
			return String(e["key"])
	return ""


# ----------------------------------------------------------------- search
const STILL_SEARCHING := "Still searching that one."
## Loot key being searched right now ("" = nothing hidden left).
var _search_key: String = ""


## True while a loot entry is still unidentified (grey "?" tile).
func is_hidden(key: String) -> bool:
	var src := _find_src(key)
	return not src.is_empty() and not bool(src.get("_seen", false))


static func reveal_cfg() -> Dictionary:
	return Loot.section("reveal")


## Seconds to identify one loot entry: base + per_tier x tier, sped up by
## the Quick Hands (search_speed) perk.
func reveal_time(e: Dictionary) -> float:
	var cfg := reveal_cfg()
	var t := float(cfg.get("base", 0.4)) + float(cfg.get("per_tier", 0.25)) * float(InvItems.tier_of(e))
	return t / maxf(0.05, Perks.mult("search_speed"))


## Hidden loot keys in search order: top-left first (row, then column).
func hidden_keys() -> Array:
	var out: Array = []
	if _loot_bag == null:
		return out
	for k in _loot_bag.items:
		if is_hidden(String(k)):
			out.append(String(k))
	out.sort_custom(func(a: String, b: String) -> bool:
		var ra := _loot_bag.rect_of(a).position
		var rb := _loot_bag.rect_of(b).position
		return ra.y < rb.y or (ra.y == rb.y and ra.x < rb.x))
	return out


## Advances the search of the next hidden item; reveals it when its time is
## up. Taking other (revealed) items never resets it: the timer lives on the
## item's own dict.
func _tick_reveal(delta: float) -> void:
	var order := hidden_keys()
	_search_key = String(order[0]) if not order.is_empty() else ""
	if _search_key == "":
		_sync_reveal_view()
		return
	var src := _find_src(_search_key)
	var e := entry_of("loot", _search_key)
	var need := reveal_time(e)
	var t := float(src.get("_search_t", 0.0)) + delta
	if t < need:
		src["_search_t"] = t
		_sync_reveal_view()
		return
	src["_seen"] = true
	src.erase("_search_t")
	var tier := InvItems.tier_of(e)
	if tier >= int(reveal_cfg().get("flash_tier", 3)):
		loot_grid.flash[_search_key] = 1.0
	SoundKit.loot(tier)  # C50: same chime as a pickup, by tier
	var revealed := _search_key
	_search_key = ""
	_sync_reveal_view()
	if hover_side == "loot" and hover_key == revealed:
		_refresh_details()
	if cmp_side == "loot" and cmp_key == revealed:
		_refresh_compare()
	# Any time left over carries into the next item.
	var spare := t - need
	if spare > 0.0 and not hidden_keys().is_empty():
		_tick_reveal(spare)


## Test / debug helper: reveals every hidden item at once.
func reveal_all() -> void:
	for k in hidden_keys():
		_find_src(String(k))["_seen"] = true
	_sync_reveal_view()


func _sync_reveal_view() -> void:
	if loot_grid == null:
		return
	var hid := {}
	for k in hidden_keys():
		hid[k] = true
	if _search_key != "" and not hid.has(_search_key):
		_search_key = ""
	loot_grid.unknown = hid
	loot_grid.searching_key = _search_key
	for pk in loot_grid.progress.keys():
		if not hid.has(pk):
			loot_grid.progress.erase(pk)
	if _search_key != "":
		loot_grid.progress[_search_key] = float(_find_src(_search_key).get("_search_t", 0.0)) / maxf(0.01, reveal_time(entry_of("loot", _search_key)))
	loot_grid.queue_redraw()


func _decay_flash(delta: float) -> void:
	if loot_grid == null or loot_grid.flash.is_empty():
		return
	for k in loot_grid.flash.keys():
		loot_grid.flash[k] = float(loot_grid.flash[k]) - delta * 1.6
		if float(loot_grid.flash[k]) <= 0.0:
			loot_grid.flash.erase(k)
	loot_grid.queue_redraw()


# ----------------------------------------------------------------- stripping
## Parts come off a wreck at once (no strip timer): looting is quick, the
## risk is standing in the open with the window up.
func strip_time() -> float:
	return 0.0


func _start_strip(e: Dictionary, cell: Vector2i, rot: bool, into: Dictionary = {}, batch: bool = false) -> String:
	if not strip_job.is_empty():
		if not _queued(String(e["key"])) and String(strip_job["key"]) != String(e["key"]):
			_strip_queue.append({"key": String(e["key"]), "cell": cell, "rot": rot, "into": into})
		return ""
	# `into`: a chassis hold the part lands in once it's cut free.
	strip_job = {"key": String(e["key"]), "entry": e, "t": 0.0, "need": strip_time(), "cell": cell, "rot": rot, "into": into, "all": batch}
	var note := ""
	if batch and not _ta_left.is_empty():
		note = "  (%d didn't fit)" % _ta_left.size()
	_msg("Stripping %s...%s" % [PartDB.part_name(String(e["id"])), note])
	_sync_progress()
	if float(strip_job["need"]) <= 0.0:
		_finish_strip()
	return ""


func _queued(key: String) -> bool:
	return _strip_queue.any(func(q: Dictionary) -> bool: return String(q["key"]) == key)


func _next_strip() -> void:
	while strip_job.is_empty() and not _strip_queue.is_empty():
		var q: Dictionary = _strip_queue.pop_front()
		var k := String(q["key"])
		var e := entry_of("loot", k)
		if e.is_empty():
			_loot_entries = source_entries()
			e = entry_of("loot", k)
		if e.is_empty():
			continue
		if (q.get("into", {}) as Dictionary).is_empty() and not player.can_stow_part(String(e["id"])):
			if bool(q.get("all", false)):
				# Take All: skip just this one, smaller parts may still fit.
				_ta_left[k] = PartDB.part_name(String(e["id"]))
				continue
			_msg("No room in the bag for %s." % PartDB.part_name(String(e["id"])), false)
			_drop_bag_bound_strips()
			continue
		var qc: Vector2i = q["cell"]
		var qi: Dictionary = q.get("into", {})
		if qi.is_empty() and qc != Vector2i(-1, -1) and not player.cargo_bag().can_place(e["size"], qc.x, qc.y, bool(q["rot"])):
			qc = Vector2i(-1, -1)
		_start_strip(e, qc, bool(q["rot"]), qi, bool(q.get("all", false)))
	_ta_report()


## Bag full: drop queued strips headed for the bag, keep those headed for a
## chassis hold (they may still fit).
func _drop_bag_bound_strips() -> void:
	_strip_queue = _strip_queue.filter(func(q: Dictionary) -> bool: return not (q.get("into", {}) as Dictionary).is_empty())


func _sync_progress() -> void:
	loot_grid.progress = {}
	_sync_reveal_view()
	if not strip_job.is_empty():
		loot_grid.progress[String(strip_job["key"])] = float(strip_job["t"]) / maxf(0.01, float(strip_job["need"]))
	loot_grid.queue_redraw()


func _finish_strip() -> void:
	var job := strip_job
	strip_job = {}
	var e: Dictionary = job["entry"]
	var wreck := source as Robot
	var src := _find_src(String(job["key"]))
	var i := wreck.salvage.find(src)
	if i < 0:
		_next_strip()
		refresh()
		return
	var cell: Vector2i = job["cell"]
	var bag := player.cargo_bag()
	var size: Vector2i = e["size"]
	# Headed for a chassis hold that's still in the bag: try it first.
	var into: Dictionary = job.get("into", {})
	if not into.is_empty():
		cell = Vector2i(-1, -1)  # a hold cell, never a bag cell
	if not into.is_empty() and player.cargo_instances.any(func(x: Variant) -> bool: return is_same(x, into)):
		var sinst: Dictionary = src.get("instance", {}) if src.get("instance") is Dictionary and not (src.get("instance") as Dictionary).is_empty() else LootInteract.plain_instance(String(e["id"]))
		var payload := {"kind": "part", "id": String(e["id"]), "ref": sinst, "size": size}
		var herr := Holds.put(into, payload, job["cell"], bool(job["rot"]))
		if herr != "":
			herr = Holds.put(into, payload)
		if herr == "":
			player.note_codex_find(String(e["id"]), sinst)  # C92
			wreck.salvage.remove_at(i)
			_hide_stripped_slot(wreck, src)
			RunTracker.notify(player, "strip")  # progression: strip counter
			player._log("+ %s stowed in %s" % [PartDB.part_name(String(e["id"])), PartDB.part_name(String(into["id"]))])
			_msg("Stripped %s into %s." % [PartDB.part_name(String(e["id"])), PartDB.part_name(String(into["id"]))])
			SoundKit.loot(InvItems.tier_of(payload))  # C50
			if bool(job.get("all", false)):
				_ta_done += 1
			_next_strip()
			refresh()
			return
	if cell != Vector2i(-1, -1) and not bag.can_place(size, cell.x, cell.y, bool(job["rot"])):
		cell = Vector2i(-1, -1)
	if not bag.fits(size):
		if bool(job.get("all", false)):
			_ta_left[String(job["key"])] = PartDB.part_name(String(e["id"]))
			_next_strip()
			refresh()
			return
		_msg("No room in the bag for %s. Stopped stripping." % PartDB.part_name(String(e["id"])), false)
		_drop_bag_bound_strips()
		_next_strip()
		refresh()
		return
	wreck.salvage.remove_at(i)
	_hide_stripped_slot(wreck, src)
	var before := _bag_keys()
	player.add_cargo(String(e["id"]), src.get("instance", {}) if src.get("instance") is Dictionary else {})
	RunTracker.notify(player, "strip")  # progression: strip counter
	var nk := _new_key(before)
	if cell != Vector2i(-1, -1) and nk != "":
		CargoOps.move(player, nk, cell, bool(job["rot"]))
	_msg("Stripped %s." % PartDB.part_name(String(e["id"])))
	SoundKit.loot(InvItems.tier_of({"kind": "part", "id": String(e["id"]), "ref": src.get("instance", {})}))  # C50
	if bool(job.get("all", false)):
		_ta_done += 1
	_next_strip()
	refresh()


## Hides a wreck's limb once its last salvage piece for that slot is gone.
func _hide_stripped_slot(wreck: Robot, src: Dictionary) -> void:
	var slot := String(src.get("slot", ""))
	var still := wreck.salvage.any(func(s: Dictionary) -> bool: return String(s.get("slot", "")) == slot)
	var pv: Node3D = wreck.pivots.get(slot)
	if pv and slot != "chassis" and not still:
		pv.visible = false


func _process(delta: float) -> void:
	if not _still_open_ok():
		close()
		return
	if pad_nav != null:
		pad_nav.process(delta)
	if _hint_label != null and PadInputScript.using_gamepad != _hint_pad:
		_hint_pad = PadInputScript.using_gamepad
		_hint_label.text = PadGridNav.hint("View take all · R3 best value · L3 pack bag") if _hint_pad else _hint_kbm
	_tick_reveal(delta)
	_decay_flash(delta)
	# Cutting only progresses while the robot can work (not staggered or in
	# thermal shutdown), same as the old hold-to-strip.
	if not strip_job.is_empty() and player.can_act():
		strip_job["t"] = float(strip_job["t"]) + delta
		if float(strip_job["t"]) >= float(strip_job["need"]):
			_finish_strip()
		else:
			_sync_progress()


func _still_open_ok() -> bool:
	if player == null or not is_instance_valid(player) or player.dead:
		return false
	if not source_valid():
		return false
	var yard := get_tree().get_first_node_in_group("yard")
	if yard != null and bool(yard.get("run_over")):
		return false
	var a := source.global_position
	var b := player.global_position
	return Vector2(a.x - b.x, a.z - b.z).length() <= REACH


func close() -> void:
	strip_job = {}
	_strip_queue.clear()
	_ta_active = false
	_release_source()
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_R and not held.is_empty():
			rotate_held()
			get_viewport().set_input_as_handled()
			return
		if event.physical_keycode == KEY_F:
			take_all()
			get_viewport().set_input_as_handled()
			return
		if event.physical_keycode == KEY_B:  # C85 (B: G drops the selected item)
			take_best()
			get_viewport().set_input_as_handled()
			return
		if event.physical_keycode == KEY_P:
			pack_bag()
			get_viewport().set_input_as_handled()
			return
	# Drop (G, the same key as dropping a crate; the robot is paused while
	# the window is open): the selected bag item, else the hovered one.
	if InputMap.has_action(LockedCrate.DROP_ACTION) and event.is_action_pressed(LockedCrate.DROP_ACTION) and held.is_empty():
		var dk := sel_key if sel_key != "" else (hover_key if hover_side == "bag" else "")
		if dk != "":
			drop_bag_item(dk)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("release_mouse"):
		if not held.is_empty():
			_clear_held()
		elif hold_key != "":
			close_hold()
		else:
			close()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("inventory") or event.is_action_pressed("interact"):
		close()
		get_viewport().set_input_as_handled()
