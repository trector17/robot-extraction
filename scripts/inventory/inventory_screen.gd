class_name InventoryScreen
extends Control
## Extraction-style inventory: the robot (3D model plus every equipped part
## and its attachment sockets) on the left, a grid on the right.
##
##   Mid-run (Tab / I):  the grid is the robot's cargo bag. Rearrange,
##                       rotate, drop, and mount attachments from the bag
##                       onto equipped or carried parts (or take them off).
##   Mech Bay and home hangar: the grid is the shared stash. Equip parts from
##                       it, mount / remove attachments, scrap spare mods.
##
## Mouse: click an item to select it. Press, hold and drag an item to move
## it (green = fits, red = blocked); let go to drop it. R rotates while
## dragging, right-click (or Esc) cancels. Right-click an item for its quick
## action (mount a mod on the first free socket, equip a part). Drag a mod
## onto a socket, or select it and click the socket, to mount it; click a
## filled socket to take its mod off.

const Style := preload("res://scripts/garage/garage_style.gd")
const BayView := preload("res://scripts/garage/bay_view.gd")
const GridView := preload("res://scripts/inventory/grid_view.gd")
const PadInputScript := preload("res://scripts/input/pad_input.gd")

signal closed

## Height of the item details box (text + mod sockets), fixed so hovering
## never reflows the screen.
const DETAILS_HEIGHT := 124.0
## In a raid the details box is taller and has the "vs fitted" panel beside it.
const DETAILS_HEIGHT_RUN := 176.0
const COMPARE_WIDTH := 400.0
## Height of the hold window around its grid (title, info line, tip, padding).
const HOLD_CHROME := 96.0
const SLOT_TAGS := {"chassis": "CHASSIS", "head": "HEAD", "legs": "LOCOMOTION", "weapon_l": "L ARM", "weapon_r": "R ARM", "core": "CORE", "chip": "AI CHIP"}

var mode: String = "garage"       # "garage" or "run"
var _home_hangar := false
var _storage_bay := -1
var player: PlayerRobot = null
var grid: Control                 # GridView
var bay: SubViewportContainer     # BayView
var slots_box: VBoxContainer
var details: RichTextLabel
## Raid only: "vs fitted" comparison for the clicked part (RaidCompare).
var compare_label: RichTextLabel
var actions_box: HBoxContainer
var socket_box: HFlowContainer
var title_label: Label
var capacity_label: Label
var message_label: Label
var grid_title: Label

var held_key: String = ""
var selected_key: String = ""
## Key of the over-tier part whose next Wear / Equip fits it jury-rigged
## (the first try explains the lock and offers it, like the mech bay).
var jury_offer_key: String = ""
var hover_key: String = ""
var last_message: String = ""
var _bag: GridBag
var map_card: MapCard
var _slot_rows: Dictionary = {}   # slot -> PanelContainer (drop / click target for parts)
var _entries: Array = []

# Chassis hold window (Holds): a carried / stashed chassis opened with a
# double-click shows its own small grid. Items drag between it and the bag.
var ui_frame: Control
## Set before adding: shown as a mech-bay tab under the top bar (no
## full-screen backdrop; the scaled frame fits this screen's rect).
var embedded: bool = false
var left_panel: Control
var hold_panel: PanelContainer
## Title bar of the hold window (drag handle).
var hold_bar: Control
var _hold_drag: bool = false
var _hold_drag_off: Vector2 = Vector2.ZERO
## Where the player last dragged the hold window (frame coords), kept for
## this play session. (-1, -1) = use the automatic spot.
static var hold_pos_memory: Vector2 = Vector2(-1, -1)
var hold_grid: Control            # GridView
var hold_title: Label
var hold_info: Label
## Main-grid key of the open chassis ("" = no hold window).
var hold_key: String = ""
var hold_inst: Dictionary = {}
## Where the held item comes from: "main" (bag / stash) or "hold".
var held_src: String = "main"
var _hold_entries: Array = []
var _hold_bag: GridBag
## C34: gamepad cursor over the bag / stash and the hold grid.
var pad_nav: PadGridNav
var _hint_label: Label
var _hint_kbm: String = ""
var _hint_pad: bool = false
## C85: Sort button (next mode to sort by) and Auto-pack.
var sort_btn: Button
var pack_btn: Button
var sort_mode: String = "value"


# ----------------------------------------------------------------- setup
func setup_garage() -> InventoryScreen:
	mode = "garage"
	return self


func setup_home_hangar(storage_bay: int = -1) -> InventoryScreen:
	_storage_bay = storage_bay
	_home_hangar = true
	return setup_garage()


func setup_run(p: PlayerRobot) -> InventoryScreen:
	mode = "run"
	player = p
	return self


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = Style.theme()
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	refresh()


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.025, 0.035, 0.9 if mode == "run" else 1.0)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.visible = not embedded
	add_child(dim)

	var frame := UiScale.frame(self, embedded)
	ui_frame = frame
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var pad := 0 if embedded else 14
	root.offset_left = pad
	root.offset_top = pad
	root.offset_right = -pad
	root.offset_bottom = -pad
	root.add_theme_constant_override("separation", 8)
	frame.add_child(root)

	# Top bar
	var top := Style.panel(Style.PANEL, 8)
	root.add_child(top)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 14)
	top.add_child(hb)
	title_label = Style.label("INVENTORY", 24, Style.ACCENT)
	hb.add_child(title_label)
	var location := "HOME HANGAR" if _home_hangar else "MECH BAY"
	if _storage_bay >= 0:
		location = "ROBOT STORAGE · BAY %02d" % (_storage_bay + 1)
	var sub := Style.label("FIELD LINK · CARGO BAG" if is_run() else location + " · STASH", 15, Style.TEXT_DIM)
	sub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(sub)
	capacity_label = Style.label("", 15, Style.SCRAP)
	capacity_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(capacity_label)
	message_label = Style.label("", 14, Style.TEXT_DIM)
	message_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	message_label.clip_text = true
	hb.add_child(message_label)
	var back_label := "BACK TO HANGAR" if _home_hangar else "BACK TO BAY"
	if _storage_bay >= 0:
		back_label = "BACK TO STORAGE"
	var close_btn := Style.accent_button("CLOSE  [Tab]" if is_run() else back_label, 15)
	close_btn.custom_minimum_size = Vector2(150, 34)
	close_btn.pressed.connect(close)
	hb.add_child(close_btn)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	root.add_child(body)

	# Left: robot model + equipped parts with sockets
	var left := Style.panel(Style.PANEL, 8)
	left.custom_minimum_size = Vector2(460, 0)
	body.add_child(left)
	left_panel = left
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 6)
	left.add_child(lv)
	lv.add_child(Style.header("Your robot"))
	bay = BayView.new()
	# Kept compact so every equipped slot (AI chip included) fits below it
	# without scrolling at 1600x900 virtual (any 16:9 window).
	bay.custom_minimum_size = Vector2(0, 200)
	bay.size_flags_vertical = Control.SIZE_FILL
	lv.add_child(bay)
	lv.add_child(Style.header("Equipped parts and attachments"))
	var ls := ScrollContainer.new()
	ls.custom_minimum_size = Vector2(0, 250)
	ls.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ls.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lv.add_child(ls)
	slots_box = VBoxContainer.new()
	slots_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slots_box.add_theme_constant_override("separation", 4)
	ls.add_child(slots_box)

	# Right: grid + details + actions
	var right := Style.panel(Style.PANEL, 8)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(right)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 6)
	right.add_child(rv)
	var gh := HBoxContainer.new()
	gh.add_theme_constant_override("separation", 8)
	rv.add_child(gh)
	grid_title = Style.header("Cargo bag")
	grid_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gh.add_child(grid_title)
	# C85: Sort (cycles value / tier / size / type) and Auto-pack.
	sort_btn = Style.button("", 13)
	sort_btn.custom_minimum_size = Vector2(150, 30)
	sort_btn.tooltip_text = "Sort the grid. Each press sorts by the mode shown, then moves on to the next mode."
	sort_btn.pressed.connect(func() -> void: sort_grid())
	gh.add_child(sort_btn)
	pack_btn = Style.button("AUTO-PACK  [P]", 13)
	pack_btn.custom_minimum_size = Vector2(140, 30)
	pack_btn.tooltip_text = "Rearrange everything to leave the biggest free space."
	pack_btn.pressed.connect(func() -> void: auto_pack())
	gh.add_child(pack_btn)
	_update_sort_btn()
	var gs := ScrollContainer.new()
	gs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(gs)
	grid = GridView.new()
	grid.cell_px = 104 if mode == "run" else 88
	grid.min_cell = 80 if mode == "run" else 72
	grid.max_cell = 150 if mode == "run" else 110
	# Cells grow to fill the panel (the stash scrolls, so only its width counts).
	gs.resized.connect(func() -> void: grid.fit_into(gs.size - Vector2(14, 4), is_run()))
	grid.drag_to_move = true
	grid.released.connect(_on_grid_released)
	grid.cell_clicked.connect(_on_cell_clicked)
	grid.item_pressed.connect(_on_item_pressed)
	grid.drag_started.connect(_on_drag_started)
	grid.drag_released.connect(_on_drag_released)
	grid.cell_right_clicked.connect(_on_cell_right_clicked)
	grid.cell_double_clicked.connect(_on_cell_double_clicked)
	grid.hover_changed.connect(func(k: String) -> void:
		hover_key = k
		_refresh_details())
	gs.add_child(grid)
	if mode == "garage" and not _home_hangar:
		# Selected deployment map under the stash (same card as the bay's right column).
		map_card = MapCard.new()
		map_card.cycle_requested.connect(_cycle_map)
		rv.add_child(map_card)
		map_card.show_map(GameState.current_deploy_map())
	var dp := PanelContainer.new()
	dp.add_theme_stylebox_override("panel", Style.box(Style.PANEL_LIGHT, Style.BORDER, 1, 4, 8))
	rv.add_child(dp)
	# Fixed-height details: the text, sockets and buttons change on hover,
	# and a panel that grew / shrank with them moved the grid under the
	# cursor (hover flicker). The content scrolls inside a fixed box instead.
	var dh := HBoxContainer.new()
	dh.add_theme_constant_override("separation", 12)
	dp.add_child(dh)
	var ds := ScrollContainer.new()
	ds.name = "DetailsScroll"
	ds.custom_minimum_size = Vector2(0, DETAILS_HEIGHT_RUN if is_run() else DETAILS_HEIGHT)
	ds.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	ds.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dh.add_child(ds)
	if is_run():
		# In a raid: a fixed-size "vs fitted" panel for the clicked part
		# (RaidCompare), beside the details, so it never reflows either.
		var cs := ScrollContainer.new()
		cs.name = "CompareScroll"
		cs.custom_minimum_size = Vector2(COMPARE_WIDTH, DETAILS_HEIGHT_RUN)
		cs.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		dh.add_child(cs)
		compare_label = Style.rich(A11y.fs(14))
		compare_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cs.add_child(compare_label)
	var dv := VBoxContainer.new()
	dv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ds.add_child(dv)
	details = Style.rich(A11y.fs(16))  # C55: text size
	dv.add_child(details)
	socket_box = HFlowContainer.new()
	socket_box.add_theme_constant_override("h_separation", 6)
	dv.add_child(socket_box)
	actions_box = HBoxContainer.new()
	actions_box.add_theme_constant_override("separation", 8)
	# Keep the button row's height when it's empty, for the same reason.
	var probe := Style.button("Rotate [R]", 13)
	actions_box.custom_minimum_size = Vector2(0, probe.get_combined_minimum_size().y)
	probe.free()
	rv.add_child(actions_box)

	_hint_kbm = ("Click an item to select it · Press and drag an item to move it · R rotate while dragging · T sort · P auto-pack · Right-click: quick mount / %s · Drag a part onto a row on the left to %s it · Double-click a chassis to open its hold · Drop an item on a chassis to store it inside · Drag a mod onto a socket (or select it and click the socket) to mount it · Click a filled socket to take its mod off · Esc / right-click cancels a drag" % (["wear", "wear"] if mode == "run" else ["equip", "equip"]))
	var hint := Style.label(_hint_kbm, 12, Style.TEXT_FAINT)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(hint)
	_hint_label = hint
	_build_hold_window(frame)
	_build_pad_nav()


## C34: D-pad / stick cursor, A pick / place, X quick action, Y rotate or
## open a hold, View drop (in a run), B back. See PadGridNav.
func _build_pad_nav() -> void:
	grid.set_meta("pad_default", true)
	pad_nav = PadGridNav.new()
	pad_nav.grids_fn = func() -> Array: return [grid, hold_grid]
	pad_nav.is_holding_fn = func() -> bool: return held_key != ""
	pad_nav.on_rotate = rotate_held
	pad_nav.on_back = func() -> void:
		if hold_key != "":
			close_hold()
		else:
			close()
	pad_nav.on_extra = func(_g: Control, _c: Vector2i, k: String) -> void:
		if is_run() and k != "" and held_key == "":
			selected_key = k
			drop_selected()
	pad_nav.on_sort = func() -> void: sort_grid()
	pad_nav.on_pack = func() -> void: auto_pack()


func _input(event: InputEvent) -> void:
	if pad_nav != null and is_visible_in_tree() and pad_nav.handle(event):
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if pad_nav != null:
		pad_nav.process(delta)
	var pad := PadInputScript.using_gamepad
	if _hint_label != null and pad != _hint_pad:
		_hint_pad = pad
		_hint_label.text = PadGridNav.hint(("View drop · " if is_run() else "") + "R3 sort · L3 auto-pack") if pad else _hint_kbm


## Floating window for a chassis hold, laid over the robot panel.
func _build_hold_window(frame: Control) -> void:
	hold_panel = PanelContainer.new()
	hold_panel.add_theme_stylebox_override("panel", Style.box(Style.PANEL, Style.ACCENT, 2, 6, 10))
	hold_panel.visible = false
	hold_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	frame.add_child(hold_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	hold_panel.add_child(v)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	# Title bar = drag handle: press and drag it to move the window.
	top.name = "HoldTitleBar"
	top.mouse_filter = Control.MOUSE_FILTER_STOP
	top.mouse_default_cursor_shape = Control.CURSOR_MOVE
	top.tooltip_text = "Drag to move this window"
	top.gui_input.connect(_on_hold_bar_input)
	hold_bar = top
	v.add_child(top)
	hold_title = Style.label("✥ HOLD", 17, Style.ACCENT)
	hold_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(hold_title)
	var xb := Style.button("CLOSE  [Esc]", 12)
	xb.pressed.connect(close_hold)
	top.add_child(xb)
	hold_info = Style.label("", 13, Style.TEXT_DIM)
	v.add_child(hold_info)
	hold_grid = GridView.new()
	hold_grid.drag_to_move = true
	hold_grid.cell_clicked.connect(_on_hold_cell_clicked)
	hold_grid.item_pressed.connect(_on_item_pressed)
	hold_grid.drag_started.connect(_on_drag_started)
	hold_grid.drag_released.connect(_on_drag_released)
	hold_grid.cell_right_clicked.connect(_on_hold_cell_right_clicked)
	hold_grid.released.connect(_on_grid_released)
	hold_grid.hover_changed.connect(func(k: String) -> void:
		hover_key = k
		_refresh_details())
	v.add_child(hold_grid)
	var tip := Style.label("Drag things in and out · Right-click: move to the %s" % ("bag" if is_run() else "stash"), 11, Style.TEXT_FAINT)
	v.add_child(tip)


func _place_hold_window() -> void:
	if hold_panel == null or not hold_panel.visible or left_panel == null:
		return
	hold_panel.reset_size()
	if hold_pos_memory != Vector2(-1, -1):
		hold_panel.position = _clamp_hold(hold_pos_memory)
		return
	hold_panel.position = _clamp_hold(default_hold_pos())


## Frame-space rect of a control (the hold window lives in the scaled frame).
func _frame_rect(c: Control) -> Rect2:
	var inv := ui_frame.get_global_transform().affine_inverse()
	var r := c.get_global_rect()
	return Rect2(inv * r.position, inv.basis_xform(r.size))


## Automatic spot for the hold window: over the robot view (it never covers
## the equipped-slot list or the bag grid). Falls back to whichever
## candidate overlaps those least.
func default_hold_pos() -> Vector2:
	var sz := hold_panel.size
	var keep: Array[Rect2] = [_frame_rect(slots_box.get_parent() as Control), _frame_rect(grid.get_parent() as Control)]
	var lp := _frame_rect(left_panel)
	var bv := _frame_rect(bay)
	var fs := ui_frame.size
	var cands: Array[Vector2] = [
		Vector2(lp.position.x + (lp.size.x - sz.x) * 0.5, bv.end.y - sz.y),     # over the robot view, bottom aligned
		Vector2(lp.position.x + (lp.size.x - sz.x) * 0.5, bv.position.y - 30),  # over the robot view, top
		Vector2(fs.x - sz.x - 12, fs.y - sz.y - 12),                             # bottom right (details area)
		Vector2(lp.end.x - sz.x * 0.5, 60),                                      # straddling the panels
	]
	var best := cands[0]
	var best_score := INF
	for c in cands:
		var r := Rect2(_clamp_hold(c), sz)
		var score := 0.0
		for k in keep:
			score += r.intersection(k).get_area() if r.intersects(k) else 0.0
		if score < best_score - 0.5:
			best_score = score
			best = c
	return best


func _clamp_hold(pos: Vector2) -> Vector2:
	var fs := ui_frame.size
	var sz := hold_panel.size
	return Vector2(clampf(pos.x, 0.0, maxf(0.0, fs.x - sz.x)), clampf(pos.y, 0.0, maxf(0.0, fs.y - sz.y)))


## Drag the hold window by its title bar. Only the bar moves it, so item
## drags inside the window never do, and a bar drag never lifts an item.
func _on_hold_bar_input(ev: InputEvent) -> void:
	var inv := ui_frame.get_global_transform().affine_inverse()
	if ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := ev as InputEventMouseButton
		if mb.pressed:
			_hold_drag = true
			_hold_drag_off = inv * mb.global_position - hold_panel.position
		else:
			_hold_drag = false
		hold_bar.accept_event()
	elif ev is InputEventMouseMotion and _hold_drag:
		var mm := ev as InputEventMouseMotion
		if not (mm.button_mask & MOUSE_BUTTON_MASK_LEFT):
			_hold_drag = false
			return
		move_hold_window(inv * mm.global_position - _hold_drag_off)
		hold_bar.accept_event()


## Moves the hold window (frame coords), kept on screen and remembered.
func move_hold_window(pos: Vector2) -> void:
	hold_panel.position = _clamp_hold(pos)
	hold_pos_memory = hold_panel.position


# ----------------------------------------------------------------- data
## Steps the deploy map through unlocked maps (dir 1 / -1), like the bay's MAP button.
func _cycle_map(dir: int) -> void:
	var ids := MapDB.map_ids()
	var i := ids.find(GameState.current_deploy_map())
	for step in range(1, ids.size() + 1):
		var nid := String(ids[posmod(i + step * (1 if dir >= 0 else -1), ids.size())])
		if GameState.map_unlocked(nid):
			GameState.set_deploy_map(nid)
			break
	if map_card:
		map_card.show_map(GameState.current_deploy_map())


func is_run() -> bool:
	return mode == "run"


func current_loadout() -> Dictionary:
	return player.loadout if is_run() else GameState.loadout


## slot -> instance for parts whose sockets can be used.
func equipped_instances() -> Dictionary:
	if is_run():
		return player.part_instances  # worn instances (field swaps included; {} on a junk bot)
	return GameState.equipped_instances()


func entry(key: String) -> Dictionary:
	for e in _entries:
		if String(e["key"]) == key:
			return e
	for e in _hold_entries:
		if String(e["key"]) == key:
			return e
	return {}


## Which grid a key lives in: "main", "hold" or "".
func side_of(key: String) -> String:
	if key == "":
		return ""
	if key.begins_with(Holds.KEY_PREFIX):
		return "hold" if _hold_bag != null and _hold_bag.has(key) else ""
	return "main" if _bag != null and _bag.has(key) else ""


func bag() -> GridBag:
	return _bag


func refresh() -> void:
	if is_run():
		_entries = player.cargo_entries()
		_bag = player.cargo_bag()
		capacity_label.text = "%d / %d cells · %d Scrap · %s" % [_bag.used_cells(), _bag.total_cells(), player.cargo_scrap, HaulValue.haul_text(player)]
		grid_title.text = "CARGO BAG  %d x %d   (cargo %d)" % [_bag.width, _bag.height, player.cargo_capacity]
	else:
		_entries = InvItems.stash_entries()
		_bag = InvItems.stash_bag(_entries, GameState.stash_layout)
		GameState.stash_layout = _bag.layout_dict()
		capacity_label.text = "%d parts · %d mods · %d Scrap" % [GameState.inventory.size() - GameState.equipped_instances().size(), GameState.attachments.size(), GameState.scrap]
		grid_title.text = "STASH"
	_refresh_hold()
	if held_key != "" and side_of(held_key) != held_src:
		held_key = ""
	if selected_key != "" and side_of(selected_key) == "":
		selected_key = ""
	grid.set_bag(_bag, _entries)
	var gs := grid.get_parent() as Control
	if gs != null and gs.size.x > 0:
		grid.fit_into(gs.size - Vector2(14, 4), is_run())
	if hold_key != "":
		# Same cell size as the bag, shrunk so the window fits over the robot
		# view (above the equipped-slot list) by default.
		var room := (left_panel.size.x - 44.0) / maxf(1.0, float(_hold_bag.width)) if left_panel != null and left_panel.size.x > 0 else float(grid.cell_px)
		if bay != null and bay.size.y > 0:
			room = minf(room, (bay.size.y + 40.0 - HOLD_CHROME) / maxf(1.0, float(_hold_bag.height)))
		hold_grid.cell_px = clampi(int(room), 34, grid.cell_px)
		hold_grid.set_bag(_hold_bag, _hold_entries)
		_place_hold_window.call_deferred()
	_sync_held()
	bay.rebuild(current_loadout())
	_refresh_slots()
	_refresh_details()
	message_label.text = last_message


## Rebuilds the open hold's grid; closes the window if its chassis is gone.
func _refresh_hold() -> void:
	if hold_key == "":
		_hold_entries = []
		_hold_bag = null
		return
	var ce: Dictionary = {}
	for e in _entries:
		if String(e["key"]) == hold_key:
			ce = e
	if ce.is_empty() or not Holds.is_container(ce.get("ref")):
		hold_key = ""
		hold_inst = {}
		hold_panel.visible = false
		_hold_entries = []
		_hold_bag = null
		if held_src == "hold":
			held_key = ""
			held_src = "main"
		return
	hold_inst = ce["ref"]
	_hold_bag = Holds.bag(hold_inst)
	_hold_entries = Holds.entries(hold_inst)
	var d := Holds.dims(hold_inst)
	hold_title.text = "✥  %s  ·  HOLD %d x %d" % [PartDB.part_name(String(hold_inst["id"])).to_upper(), d.x, d.y]
	hold_title.add_theme_color_override("font_color", Style.tier_color(InvItems.tier_of(ce)))
	hold_info.text = "%d / %d cells used · worn, this chassis gives a %d x %d cargo bag" % [_hold_bag.used_cells(), _hold_bag.total_cells(),
		InvItems.cargo_dims(int(PartDB.get_part(String(hold_inst["id"])).get("cargo", 0))).x, InvItems.cargo_dims(int(PartDB.get_part(String(hold_inst["id"])).get("cargo", 0))).y]
	hold_panel.visible = true


## Opens the hold of a chassis in the bag / stash (by its main-grid key).
func open_hold(key: String) -> String:
	var e := entry(key)
	if e.is_empty() or side_of(key) != "main" or String(e.get("kind", "")) != "part" or not Holds.is_container(e.get("ref")):
		return "Only a chassis can be opened."
	if held_key != "":
		cancel_hold()
	hold_key = key
	selected_key = key
	refresh()
	_msg("Opened %s's hold." % PartDB.part_name(String(e["id"])))
	return ""


func close_hold() -> void:
	if held_src == "hold":
		held_key = ""
		held_src = "main"
	hold_key = ""
	hold_inst = {}
	if hold_panel:
		hold_panel.visible = false
	refresh()


func is_hold_open() -> bool:
	return hold_key != ""


## Points both grids at the held item: its own grid hides the tile, the
## other one previews where it would land.
func _sync_held() -> void:
	var he := entry(held_key) if held_key != "" else {}
	var size: Vector2i = he.get("size", Vector2i.ONE)
	for g in [grid, hold_grid]:
		if g == null:
			continue
		var own: bool = held_key != "" and ((g == grid and held_src == "main") or (g == hold_grid and held_src == "hold"))
		g.held_key = held_key if own else ""
		g.held_entry = {} if own or held_key == "" else he
		g.held_size = size
		g.selected_key = selected_key
		g.queue_redraw()


func _msg(text: String, ok: bool = true) -> void:
	last_message = text
	if message_label:
		message_label.text = text
		message_label.add_theme_color_override("font_color", Style.GOOD if ok else Style.BAD)


# ----------------------------------------------------------------- slots
func _refresh_slots() -> void:
	for c in slots_box.get_children():
		slots_box.remove_child(c)
		c.queue_free()
	var lo := current_loadout()
	var insts := equipped_instances()
	var held := entry(held_key)
	_slot_rows.clear()
	for slot in PartDB.SLOTS:
		if slot == "weapon_r":
			slots_box.add_child(_swap_arms_button(lo))
		var id := String(lo.get(slot, ""))
		var row := PanelContainer.new()
		var target := part_fits_slot(held, slot)
		row.add_theme_stylebox_override("panel", Style.box(Color(0.17, 0.12, 0.07) if target else Style.PANEL_LIGHT, Style.ACCENT if target else Style.BORDER, 2 if target else 1, 4, 4))
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		row.gui_input.connect(_on_slot_row_input.bind(slot))
		if target:
			row.tooltip_text = "Drop here to %s %s" % ["wear" if is_run() else "equip", PartDB.part_name(String(held["id"]))]
		slots_box.add_child(row)
		_slot_rows[slot] = row
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 1)
		row.add_child(v)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		v.add_child(h)
		var tag := Style.label(String(SLOT_TAGS[slot]), 12, Style.TEXT_FAINT)
		tag.custom_minimum_size = Vector2(86, 0)
		h.add_child(tag)
		if id == "":
			h.add_child(Style.label("drop to wear here" if target and is_run() else ("drop to equip here" if target else "empty"), 14, Style.ACCENT if target else Style.TEXT_FAINT))
			continue
		var inst: Dictionary = insts.get(slot, {})
		h.add_child(ItemIconRect.make("part", id, Vector2(36, 28), InvItems.part_size(id)))
		# Same tier, pips and colour as the Mech Bay build slots (refines count).
		var shown_t := Style.part_tier(id, inst)
		var nm := Style.label("%s %s" % [A11y.pips(shown_t), PartDB.part_name(id)], 15, Style.tier_color(shown_t))
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.clip_text = true
		h.add_child(nm)
		if not inst.is_empty() and String(PartDB.get_part(id).get("slot", "")) != "chip":
			var jury := BuildStats.is_jury(id, inst)
			if jury:
				var jl := Style.label("JURY-RIG", 12, Style.WARN)
				jl.tooltip_text = "Jury-rigged: affixes off, condition capped at %d%%. %s, then it fits properly." % [int(HomeBase.JURY_CONDITION_CAP * 100.0), HomeBase.tier_lock_label(int(PartDB.get_part(id).get("tier", 0)))]
				jl.mouse_filter = Control.MOUSE_FILTER_PASS
				h.add_child(jl)
			if is_run() and player.parts.has(slot):
				# Mid-run: show the live damage the HUD shows, not the stored condition.
				var lp: Dictionary = player.parts[slot]
				var cond := 0.0 if bool(lp.get("destroyed", false)) else clampf(float(lp.get("hp", 0.0)) / maxf(1.0, float(lp.get("max_hp", 1.0))), 0.0, 1.0)
				h.add_child(Style.label("%d%%" % int(round(cond * 100.0)), 13, Style.condition_color(cond)))
			else:
				var cd := Style.cond_display(id, inst)  # C123: "95→60%" = real → what the robot runs at
				h.add_child(Style.label(String(cd["text"]), 13, cd["color"]))
		if is_run() and player.parts.has(slot) and bool(player.parts[slot]["destroyed"]):
			h.add_child(Style.label("DESTROYED", 12, Style.BAD))
		if target:
			h.add_child(Style.label("⇄ SWAP", 12, Style.ACCENT))
		if not is_run() and PartDB.OPTIONAL_SLOTS.has(slot):
			var ub := Style.button("Unequip", 12)
			ub.tooltip_text = "Move this part to the stash."
			ub.pressed.connect(unequip_slot.bind(slot))
			h.add_child(ub)
		if inst.is_empty():
			if is_run() and player.is_junk:
				v.add_child(Style.label("Junkyard parts have no mod sockets.", 12, Style.TEXT_FAINT))
			continue
		var sockets := Attachments.sockets_for(id)
		if sockets.is_empty():
			continue
		var sh := HFlowContainer.new()
		sh.add_theme_constant_override("h_separation", 6)
		v.add_child(sh)
		for s in sockets:
			sh.add_child(_socket_button(inst, String(s), true, held))


## Slim button between the L ARM and R ARM rows.
func _swap_arms_button(lo: Dictionary) -> Button:
	var b := Style.button("⇄ SWAP ARMS", 12)
	b.name = "SwapArms"
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	for st in ["normal", "hover", "pressed", "disabled"]:
		var sb: StyleBoxFlat = Style.box(Style.PANEL_LIGHT, Style.ACCENT if st == "hover" else Style.BORDER, 1, 4, 10)
		sb.content_margin_top = 0  # slim: every slot must still fit without scrolling
		sb.content_margin_bottom = 0
		b.add_theme_stylebox_override(st, sb)
	b.disabled = String(lo.get("weapon_l", "")) == "" and String(lo.get("weapon_r", "")) == ""
	b.tooltip_text = "No weapons fitted to swap." if b.disabled else "Trade the left and right arm. Mods, damage and cooldowns move with each weapon."
	b.pressed.connect(swap_arms)
	return b


## Trades the two arms: on the live robot in a raid, on the build in the bay.
func swap_arms() -> String:
	var err := FieldSwap.swap_arms(player) if is_run() else GameState.swap_arms()
	if err != "":
		_msg(err, false)
		return err
	if is_run():
		_msg(FieldSwap.last_message)
	else:
		GameState.save_game()
		_msg("Swapped the left and right arm.")
	SoundKit.cue("part_fit", -6.0, 0.9, 0.1)
	refresh()
	return ""


func _socket_button(inst: Dictionary, socket: String, is_equipped: bool, held: Dictionary) -> Button:
	var mods := Attachments.mods_of(inst)
	var a: Dictionary = mods.get(socket, {})
	var label := "%s: %s" % [Attachments.socket_label(socket), Attachments.att_name(String(a["id"])) if not a.is_empty() else "—"]
	var b := Style.button(label, 12)
	b.custom_minimum_size = Vector2(0, 26)
	if not a.is_empty():
		b.tooltip_text = "%s\n%s%s\nClick to take it off." % [Attachments.att_name(String(a["id"])), Attachments.describe(String(a["id"])),
			"\nFound this run: secured only if you extract." if bool(a.get("found", false)) else ""]
		b.add_theme_color_override("font_color", Style.tier_color(Attachments.tier(String(a["id"]))))
		if bool(a.get("found", false)):
			b.text += " *"
	else:
		b.tooltip_text = "Empty %s socket. Drag a %s mod here, or select one and click here." % [Attachments.socket_label(socket), Attachments.socket_label(socket)]
		b.add_theme_color_override("font_color", Style.TEXT_FAINT)
	if not held.is_empty() and String(held["kind"]) == "attachment":
		var fits := Attachments.fit_error(String(held["id"]), String(inst["id"]), socket) == "" and a.is_empty()
		b.modulate = Color(0.75, 1.25, 0.8) if fits else Color(1, 1, 1, 0.45)
	b.pressed.connect(socket_clicked.bind(inst, socket, is_equipped))
	b.set_meta("socket_target", [inst, socket, is_equipped])
	return b


# ----------------------------------------------------------------- details
func _refresh_details() -> void:
	if details == null:
		return
	var key := hover_key if hover_key != "" and held_key == "" else selected_key
	var e := entry(key)
	for c in socket_box.get_children():
		socket_box.remove_child(c)
		c.queue_free()
	for c in actions_box.get_children():
		actions_box.remove_child(c)
		c.queue_free()
	_refresh_compare()
	if e.is_empty():
		details.text = "[color=%s]Press and drag an item to move it. Hover an item to inspect it.%s[/color]" % [Style.hex(Style.TEXT_DIM),
			"\nThings marked with an orange dot were found this run: extract to keep them." if is_run() else ""]
		return
	var lines := InvItems.describe(e, "press %s twice" % ("Wear (swap)" if is_run() else "Equip")).split("\n")
	var col := Style.tier_color(InvItems.tier_of(e))
	var txt := "[b][color=%s]%s  %s[/color][/b]" % [Style.hex(col), A11y.pips(InvItems.tier_of(e)), lines[0]]  # C55 pips
	for i in range(1, lines.size()):
		if lines[i] != "":
			txt += "\n[color=%s]%s[/color]" % [Style.hex(Style.TEXT_DIM), lines[i]]
	details.text = txt
	# Sockets of a carried / stashed part (selected only, so they're clickable)
	var sel := entry(selected_key)
	if not sel.is_empty() and String(sel["kind"]) == "part" and key == selected_key and side_of(selected_key) == "main":
		var sockets := Attachments.sockets_for(String(sel["id"]))
		if not sockets.is_empty():
			socket_box.add_child(Style.label("Mods:", 12, Style.TEXT_DIM))
			for s in sockets:
				socket_box.add_child(_socket_button(sel["ref"], String(s), false, entry(held_key)))
	_build_actions(sel)


## Raid: compares the clicked part with what the robot wears in that slot.
func _refresh_compare() -> void:
	if compare_label == null:
		return
	var sel := entry(selected_key)
	if sel.is_empty() or String(sel.get("kind", "")) != "part" or player == null:
		compare_label.text = "[color=%s]Click a part in your bag to compare it with the part you're wearing.[/color]" % Style.hex(Style.TEXT_FAINT)
		return
	var inst: Dictionary = sel.get("ref", {}) if sel.get("ref") is Dictionary else {}
	compare_label.text = RaidCompare.text(player, String(sel["id"]), inst)


func _build_actions(sel: Dictionary) -> void:
	if sel.is_empty():
		return
	var kind := String(sel["kind"])
	if held_key != "":
		var rb := Style.button("Rotate [R]", 13)
		rb.pressed.connect(rotate_held)
		actions_box.add_child(rb)
	if side_of(String(sel["key"])) == "hold":
		var tb := Style.button("Take out", 13)
		tb.tooltip_text = "Move it to the %s." % ("bag" if is_run() else "stash")
		tb.pressed.connect(_on_hold_cell_right_clicked.bind(Vector2i.ZERO, String(sel["key"])))
		actions_box.add_child(tb)
		return
	if kind == "part" and Holds.is_container(sel.get("ref")):
		var ob := Style.button("Close hold" if hold_key == String(sel["key"]) else "Open hold", 13)
		ob.tooltip_text = "This chassis can carry loot inside it. Double-click it to open."
		ob.pressed.connect(_on_cell_double_clicked.bind(Vector2i.ZERO, String(sel["key"])))
		actions_box.add_child(ob)
	if kind == "attachment":
		var qb := Style.button("Mount on robot", 13)
		qb.tooltip_text = "Mount on the first equipped part with a free matching socket."
		qb.pressed.connect(quick_mount.bind(String(sel["key"])))
		actions_box.add_child(qb)
	if is_run():
		if kind == "part":
			var offered := jury_offer_key == String(sel["key"])
			var wb := Style.button("Jury-rig (swap)" if offered else "Wear (swap)", 13)
			wb.tooltip_text = "Fit it to your robot now. The part it replaces goes into the bag."
			if offered:
				wb.tooltip_text = "Wear it jury-rigged (%s): affixes off, condition capped at %d%%. The part it replaces goes into the bag." % [HomeBase.jury_cost_text(int(PartDB.get_part(String(sel["id"])).get("tier", 0))), int(HomeBase.JURY_CONDITION_CAP * 100.0)]
			wb.pressed.connect(wear_key.bind(String(sel["key"])))
			actions_box.add_child(wb)
		var db := Style.button("Drop", 13)
		db.tooltip_text = "Parts land on the ground. Valuables and mods are left behind."
		db.pressed.connect(drop_selected)
		actions_box.add_child(db)
	else:
		if kind == "part":
			var eb := Style.button("Jury-rig" if jury_offer_key == String(sel["key"]) else "Equip", 13)
			if jury_offer_key == String(sel["key"]):
				eb.tooltip_text = "Fit it jury-rigged: %s." % HomeBase.jury_cost_text(int(PartDB.get_part(String(sel["id"])).get("tier", 0)))
			eb.pressed.connect(equip_key.bind(String(sel["key"])))
			actions_box.add_child(eb)
		elif kind == "attachment":
			var sb := Style.button("Scrap it (+%d Scrap)" % Attachments.scrap_value(String(sel["id"])), 13)
			sb.pressed.connect(scrap_attachment.bind(String(sel["key"])))
			actions_box.add_child(sb)


# ----------------------------------------------------------------- actions
func pick_up(key: String) -> bool:
	var src := side_of(key)
	if src == "":
		return false
	if key != jury_offer_key:
		jury_offer_key = ""   # a jury-rig offer is for that one part only
	held_key = key
	held_src = src
	var e := entry(key)
	# Picking up a mod keeps a selected part selected, so its sockets stay
	# clickable as mount targets.
	var sel := entry(selected_key)
	if not (String(e.get("kind", "")) == "attachment" and not sel.is_empty() and String(sel["kind"]) == "part"):
		selected_key = key
	var rot := bool((_bag if src == "main" else _hold_bag).get_item(key).get("rot", false))
	grid.held_rot = rot
	if hold_grid:
		hold_grid.held_rot = rot
	_sync_held()
	_refresh_slots()
	_refresh_details()
	return true


func cancel_hold() -> void:
	held_key = ""
	held_src = "main"
	_sync_held()
	_refresh_slots()
	_refresh_details()


func rotate_held() -> void:
	if held_key == "":
		return
	grid.held_rot = not grid.held_rot
	if hold_grid:
		hold_grid.held_rot = grid.held_rot
	grid.queue_redraw()
	if hold_grid:
		hold_grid.queue_redraw()


## Puts the held item down with its top-left at `cell` in the `target` grid
## ("main" = bag / stash, "hold" = the open chassis). `cursor` is the cell
## under the mouse: dropping onto a chassis tile in the main grid stores the
## item inside that chassis. Returns "" or an error.
func place_held(cell: Vector2i, target: String = "main", cursor: Vector2i = Vector2i(-1, -1)) -> String:
	if held_key == "":
		return "Nothing held."
	var key := held_key
	var rot: bool = grid.held_rot
	var err := ""
	if target == "hold" and hold_key == "":
		return "No hold is open."
	# Dropped on a chassis tile: store it inside (checked first, since a
	# normal drop could succeed by topping up a stack in the bag).
	if target == "main" and cursor != Vector2i(-1, -1):
		var tk := _bag.key_at(cursor)
		var te := entry(tk)
		if tk != "" and tk != key and Holds.is_container(te.get("ref")) and not (held_src == "hold" and is_same(te["ref"], hold_inst)):
			return store_in_chassis(key, tk)
	if held_src == target:
		if target == "hold":
			err = Holds.move(hold_inst, key, cell, rot)
		elif is_run():
			err = CargoOps.move(player, key, cell, rot)
		else:
			if _bag.place(key, cell.x, cell.y, rot):
				GameState.stash_layout = _bag.layout_dict()
				GameState.save_game()
			else:
				err = "It doesn't fit there."
	elif target == "hold":
		err = _main_to_hold(key, hold_inst, cell, rot)
	else:
		err = _hold_to_main(key, cell, rot)
	if err != "":
		_msg(err, false)
		return err
	held_key = ""
	held_src = "main"
	_save_after_move()
	refresh()
	return ""


func _save_after_move() -> void:
	if not is_run():
		GameState.save_game()
		LootVault.save_game()


## Stores the held / given item inside a chassis in the main grid (first
## free spot). Returns "" or an error.
func store_in_chassis(key: String, chassis_key: String) -> String:
	var ce := entry(chassis_key)
	if ce.is_empty() or not Holds.is_container(ce.get("ref")):
		return "That can't hold anything."
	var inst: Dictionary = ce["ref"]
	var e := entry(key)
	var why := Holds.accept_error(inst, e)
	if why != "":
		_msg(why, false)
		return why
	var err := ""
	var src := side_of(key)
	if src == "main":
		err = _main_to_hold(key, inst, Vector2i(-1, -1), false)
	elif src == "hold":
		if is_same(inst, hold_inst):
			err = "It's already in there."
		else:
			var snap := Holds.snapshot(hold_inst)
			var payload := Holds.take(hold_inst, key)
			err = Holds.put(inst, payload)
			if err != "":
				Holds.restore(hold_inst, snap)
	if err != "":
		_msg(err, false)
		return err
	_msg("Stored %s in %s." % [InvItems.display_name(e), PartDB.part_name(String(inst["id"]))])
	held_key = ""
	held_src = "main"
	_save_after_move()
	refresh()
	return ""


## Moves a bag / stash entry into a chassis hold. Puts it back on failure.
func _main_to_hold(key: String, container: Dictionary, cell: Vector2i, rot: bool) -> String:
	var e := entry(key)
	var why := Holds.accept_error(container, e)
	if why != "":
		return why
	var it: Dictionary = _bag.get_item(key)
	var old := Vector2i(int(it.get("x", -1)), int(it.get("y", -1)))
	var old_rot := bool(it.get("rot", false))
	var snap := _main_snapshot()
	var payload := _main_take(key)
	if payload.is_empty():
		return "That isn't in the %s." % ("bag" if is_run() else "stash")
	var err := Holds.put(container, payload, cell, rot)
	if err != "":
		if is_run():
			_main_restore(snap)
		else:
			_main_put(payload, old, old_rot)  # the stash grows, so this always fits
	return err


## Moves a hold entry into the bag / stash. Puts it back on failure.
func _hold_to_main(key: String, cell: Vector2i, rot: bool) -> String:
	# Snapshot, not re-put: taking one of two same-item stacks renumbers the
	# other, so putting it back could miss its cell (or not fit at all).
	var snap := Holds.snapshot(hold_inst)
	var payload := Holds.take(hold_inst, key)
	if payload.is_empty():
		return "That isn't in the hold."
	var err := _main_put(payload, cell, rot)
	if err != "":
		Holds.restore(hold_inst, snap)
	return err


## Run bag state, to undo a failed move exactly (same entries, same spots).
func _main_snapshot() -> Dictionary:
	return CargoOps.snapshot(player) if is_run() else {}


func _main_restore(snap: Dictionary) -> void:
	CargoOps.restore(player, snap)


## Takes an entry out of the bag (run) or stash (garage) as a payload.
func _main_take(key: String) -> Dictionary:
	if is_run():
		return CargoOps.take_out(player, key)
	var e := entry(key)
	if e.is_empty():
		return {}
	var out := e.duplicate()
	match String(e["kind"]):
		"part":
			out["ref"] = GameState.remove_part(key, false)
		"attachment":
			out["ref"] = GameState.remove_attachment(key)
		"item":
			var iid := String(e["id"])
			var left := LootVault.item_count(iid) - int(e.get("count", 1))
			if left > 0:
				LootVault.items[iid] = left
			else:
				LootVault.items.erase(iid)
	GameState.stash_layout.erase(key)
	return out


## Puts a payload into the bag (run) or stash (garage), at a cell if given.
func _main_put(payload: Dictionary, cell: Vector2i, rot: bool) -> String:
	if is_run():
		return CargoOps.put_in(player, payload, cell, rot)
	var new_key := ""
	match String(payload.get("kind", "")):
		"part":
			new_key = GameState.add_part(payload["ref"])
		"attachment":
			new_key = GameState.add_attachment(payload["ref"])
		"item":
			var iid := String(payload["id"])
			var have := LootVault.item_count(iid)
			var n := int(payload.get("count", 1))
			LootVault.add_item(iid, n)
			if InvItems.item_cells_needed(iid, have, n) > 0:
				new_key = "item:%s:%d" % [iid, int(ceil(float(have) / InvItems.stack_size(iid)))]
	if new_key != "" and cell.x >= 0 and _bag.can_place(payload.get("size", Vector2i.ONE), cell.x, cell.y, rot):
		GameState.stash_layout[new_key] = [cell.x, cell.y, rot]
	return ""


var _press_cell := Vector2i(-1, -1)


var _press_grid: Control = null


func _on_cell_clicked(cell: Vector2i, key: String) -> void:
	_press_cell = Vector2i(-1, -1)
	if held_key != "":
		place_held(grid.held_origin(cell), "main", cell)
	elif key != "":
		pick_up(key)
		_press_cell = cell
		_press_grid = grid


func _on_hold_cell_clicked(cell: Vector2i, key: String) -> void:
	_press_cell = Vector2i(-1, -1)
	if held_key != "":
		place_held(hold_grid.held_origin(cell), "hold")
	elif key != "":
		pick_up(key)
		_press_cell = cell
		_press_grid = hold_grid


## Double-click a chassis: open its hold (Tarkov-style). GridView sends a
## fast second click here instead of cell_clicked, so anything else is
## handled as a normal click.
func _on_cell_double_clicked(cell: Vector2i, key: String) -> void:
	var e := entry(key)
	if (held_key == "" or held_key == key) and String(e.get("kind", "")) == "part" and Holds.is_container(e.get("ref")):
		_press_cell = Vector2i(-1, -1)
		if held_key != "":
			cancel_hold()
		if hold_key == key:
			close_hold()
		else:
			open_hold(key)
		return
	if held_key != "":
		_on_cell_clicked(cell, key)
	elif key != "":
		select_key(key)


## Selects an item (details, sockets, actions) without picking it up.
func select_key(key: String) -> void:
	if key != jury_offer_key:
		jury_offer_key = ""
	selected_key = key
	_sync_held()
	_refresh_slots()
	_refresh_details()


var _pre_press_sel: String = ""


## Left press on an item (drag-to-move grids): select only.
func _on_item_pressed(_cell: Vector2i, key: String) -> void:
	_press_cell = Vector2i(-1, -1)
	_pre_press_sel = selected_key
	select_key(key)


## The press became a drag: pick the item up so it follows the cursor.
func _on_drag_started(_cell: Vector2i, key: String) -> void:
	if held_key != "":
		return
	# Dragging a mod keeps the part selected before the press selected, so
	# that part's sockets stay on screen as drop targets.
	var e := entry(key)
	var prev := entry(_pre_press_sel)
	if String(e.get("kind", "")) == "attachment" and not prev.is_empty() and String(prev["kind"]) == "part":
		selected_key = _pre_press_sel
	pick_up(key)


## End of a drag: drop on the hold window, an equipped-part row, a socket or
## the main grid. Anywhere else, or a spot that doesn't fit, puts it back.
func _on_drag_released(gpos: Vector2, _inside: bool) -> void:
	if held_key == "":
		return   # cancelled mid-drag (Esc / right-click)
	drop_held_at(gpos)
	if held_key != "":
		cancel_hold()


## Drops the held item at a global mouse position. Returns "" or an error
## (the item stays held on an error; the caller cancels).
func drop_held_at(gpos: Vector2) -> String:
	if hold_key != "" and hold_panel.visible:
		var hc: Vector2i = hold_grid.cell_at_global(gpos)
		if hc != Vector2i(-1, -1):
			return place_held(hold_grid.held_origin(hc), "hold")
	var target := socket_target_at(gpos)
	if not target.is_empty() and String(entry(held_key).get("kind", "")) == "attachment":
		return socket_clicked(target[0], String(target[1]), bool(target[2]))
	var row_slot := slot_row_at(gpos)
	if row_slot != "":
		if part_fits_slot(entry(held_key), row_slot):
			return wear_held(row_slot)
		_msg("That part doesn't go in that slot.", false)
		return "That part doesn't go in that slot."
	var c: Vector2i = grid.cell_at_global(gpos)
	if c != Vector2i(-1, -1):
		return place_held(grid.held_origin(c), "main", c)
	return "Dropped outside the grid."


## Socket button under a global position: [inst, socket, is_equipped] or [].
func socket_target_at(gpos: Vector2) -> Array:
	for box in [slots_box, socket_box]:
		if box == null:
			continue
		var found := _find_socket_button(box, gpos)
		if not found.is_empty():
			return found
	return []


func _find_socket_button(n: Node, gpos: Vector2) -> Array:
	for c in n.get_children():
		if c is Button and c.has_meta("socket_target") and (c as Control).is_visible_in_tree() and (c as Control).get_global_rect().has_point(gpos):
			return c.get_meta("socket_target")
		var r := _find_socket_button(c, gpos)
		if not r.is_empty():
			return r
	return []


## Right-click in the hold: move the item straight to the bag / stash.
func _on_hold_cell_right_clicked(_cell: Vector2i, key: String) -> void:
	if held_key != "":
		cancel_hold()
		return
	if key == "":
		return
	var e := entry(key)
	var err := _hold_to_main(key, Vector2i(-1, -1), false)
	if err != "":
		_msg(err, false)
	else:
		_msg("Moved %s to the %s." % [InvItems.display_name(e), "bag" if is_run() else "stash"])
		_save_after_move()
	refresh()


## Press-drag-release: dropping on a different cell places the item. A
## plain click (release on the same cell) keeps holding it for click-click.
func _on_grid_released(gpos: Vector2) -> void:
	if held_key == "" or _press_cell == Vector2i(-1, -1):
		return
	var from := _press_cell
	var from_grid := _press_grid
	_press_cell = Vector2i(-1, -1)
	# The hold window floats over the robot panel: test it first.
	if hold_key != "" and hold_panel.visible:
		var hc: Vector2i = hold_grid.cell_at_global(gpos)
		if hc != Vector2i(-1, -1):
			if hold_grid.bag.key_at(hc) != held_key and not (from_grid == hold_grid and hc == from):
				place_held(hold_grid.held_origin(hc), "hold")
			return
	# Released over an equipped-part row: wear / equip the held part there.
	var row_slot := slot_row_at(gpos)
	if row_slot != "":
		if part_fits_slot(entry(held_key), row_slot):
			wear_held(row_slot)
		return
	var c: Vector2i = grid.cell_at_global(gpos)
	if c != Vector2i(-1, -1) and grid.bag.key_at(c) != held_key and not (from_grid == grid and c == from):
		place_held(grid.held_origin(c), "main", c)


func _on_cell_right_clicked(_cell: Vector2i, key: String) -> void:
	if held_key != "":
		cancel_hold()
		return
	var e := entry(key)
	if e.is_empty():
		return
	selected_key = key
	match String(e["kind"]):
		"attachment":
			quick_mount(key)
		"part":
			wear_key(key)


## Socket button: mount the held attachment, or take the mounted one off.
func socket_clicked(inst: Dictionary, socket: String, is_equipped: bool) -> String:
	var held := entry(held_key)
	var err := ""
	if held_src == "hold" and not held.is_empty():
		err = "Take it out of the hold first."
		_msg(err, false)
		refresh()
		return err
	if not held.is_empty() and String(held["kind"]) == "attachment":
		err = mount(String(held["key"]), inst, socket, is_equipped)
		if err == "":
			held_key = ""
			grid.held_key = ""
	elif Attachments.mods_of(inst).has(socket):
		err = unmount(inst, socket, is_equipped)
	elif held_key == "" and String(entry(selected_key).get("kind", "")) == "attachment" and side_of(selected_key) == "main":
		err = mount(selected_key, inst, socket, is_equipped)
	else:
		err = "Select or drag a %s mod from the %s onto this socket." % [Attachments.socket_label(socket), "bag" if is_run() else "stash"]
	if err != "":
		_msg(err, false)
	refresh()
	return err


func mount(att_key: String, inst: Dictionary, socket: String, is_equipped: bool) -> String:
	var err := ""
	var aname := Attachments.att_name(String(entry(att_key).get("id", "")))
	if is_run():
		err = CargoOps.mount_from_bag(player, att_key, inst, socket, is_equipped)
	else:
		err = GameState.attach_mod(String(inst["uid"]), socket, att_key)
	if err == "":
		_msg("Mounted %s on %s." % [aname, PartDB.part_name(String(inst["id"]))])
	return err


func unmount(inst: Dictionary, socket: String, is_equipped: bool) -> String:
	var a: Dictionary = Attachments.mods_of(inst).get(socket, {})
	var err := ""
	if is_run():
		err = CargoOps.unmount_to_bag(player, inst, socket, is_equipped)
	else:
		err = GameState.detach_mod(String(inst["uid"]), socket)
	if err == "" and not a.is_empty():
		_msg("Took %s off %s." % [Attachments.att_name(String(a["id"])), PartDB.part_name(String(inst["id"]))])
	return err


## Mounts an attachment on the first equipped part (then carried / stashed
## part) that has a free socket for it.
func quick_mount(att_key: String) -> String:
	var e := entry(att_key)
	if e.is_empty() or String(e["kind"]) != "attachment":
		return "Not an attachment."
	var aid := String(e["id"])
	var insts := equipped_instances()
	for slot in PartDB.SLOTS:
		if not insts.has(slot):
			continue
		var inst: Dictionary = insts[slot]
		var s := Attachments.socket_on(aid, String(inst["id"]))
		if s != "" and not Attachments.mods_of(inst).has(s):
			var err := mount(att_key, inst, s, true)
			held_key = ""
			if err != "":
				_msg(err, false)
			refresh()
			return err
	var msg := "No equipped part has a free %s socket." % Attachments.socket_label(String(Attachments.info(aid).get("socket", "")))
	_msg(msg, false)
	refresh()
	return msg


func drop_selected() -> String:
	if not is_run() or selected_key == "":
		return ""
	if side_of(selected_key) != "main":
		return ""
	var inside := Holds.count(entry(selected_key).get("ref", {})) if Holds.is_container(entry(selected_key).get("ref")) else 0
	var msg := CargoOps.drop(player, selected_key)
	if msg != "" and inside > 0:
		msg = msg.trim_suffix(".") + " with %d thing%s inside." % [inside, "" if inside == 1 else "s"]
	held_key = ""
	selected_key = ""
	_msg(msg, msg != "")
	refresh()
	return msg


## One-line offer for the message bar (the details panel has the full
## lock text, including how to get the assembly).
func _jury_offer_msg(id: String, verb: String) -> void:
	var t := int(PartDB.get_part(id).get("tier", 0))
	_msg("%s needs Assembly %s. %s it again to jury-rig it (%s; affixes off, condition max %d%%)." % [PartDB.part_name(id),
		HomeBase.tier_lock_badge(t), verb, HomeBase.jury_cost_text(t), int(HomeBase.JURY_CONDITION_CAP * 100.0)], false)


## Run: wears a bag part now (FieldSwap). Garage: equips a stash part.
## slot "" picks the slot. Returns "" or an error.
func wear_key(key: String, slot: String = "") -> String:
	if not is_run():
		return equip_key(key, slot)
	var e := entry(key)
	if side_of(key) != "main":
		var m := "Take it out of the hold first."
		_msg(m, false)
		return m
	var s2 := FieldSwap.slot_for(player, String(e.get("id", "")), slot)
	var err := FieldSwap.wear(player, key, s2, jury_offer_key == key)
	jury_offer_key = ""
	if err == "":
		_msg(FieldSwap.last_message)
		held_key = ""
		selected_key = ""
	elif FieldSwap.jury_offer:
		# Same rule as the mech bay: the first try explains, the second fits.
		jury_offer_key = key
		selected_key = key
		_jury_offer_msg(String(e["id"]), "Wear")
	else:
		_msg(err, false)
	refresh()
	return err


## True when the grid entry `e` is a part that fits `slot` (and can be
## worn from where it is: bag / stash, not inside a chassis hold).
## Wears the held part in `slot`. A part held from an open chassis hold is
## moved into the bag first (it needs a bag spot for that), then worn.
func wear_held(slot: String) -> String:
	if held_key == "":
		return "Nothing held."
	if held_src != "hold":
		return wear_key(held_key, slot)
	var e := entry(held_key)
	var before := {}
	for b in _entries:
		before[String(b["key"])] = true
	var err := _hold_to_main(held_key, Vector2i(-1, -1), false)
	if err != "":
		err = "No room in the bag to take it out of the hold." if err.begins_with("No room") or err.contains("fit") else err
		_msg(err, false)
		return err
	held_key = ""
	held_src = "main"
	refresh()
	var nk := ""
	for b in _entries:
		if not before.has(String(b["key"])) and String(b.get("kind", "")) == "part" and String(b.get("id", "")) == String(e.get("id", "")):
			nk = String(b["key"])
	if nk == "":
		return "That isn't in the bag."
	return wear_key(nk, slot)


func part_fits_slot(e: Dictionary, slot: String) -> bool:
	if e.is_empty() or String(e.get("kind", "")) != "part" or not (side_of(String(e.get("key", ""))) in ["main", "hold"]):
		return false
	return String(PartDB.get_part(String(e["id"])).get("slot", "")) == String(PartDB.SLOT_TYPES.get(slot, ""))


## Slot whose equipped-part row is under a global mouse position, or "".
func slot_row_at(gpos: Vector2) -> String:
	for slot in _slot_rows:
		var row: Control = _slot_rows[slot]
		if is_instance_valid(row) and row.is_visible_in_tree() and row.get_global_rect().has_point(gpos):
			return String(slot)
	return ""


## Click on an equipped-part row with a part held: wear / equip it there.
func _on_slot_row_input(ev: InputEvent, slot: String) -> void:
	var mb := ev as InputEventMouseButton
	if mb == null or not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	if part_fits_slot(entry(held_key), slot):
		accept_event()
		wear_held(slot)


## Garage: fits a stash part into `slot` ("" = its slot; arms: the empty
## arm, else left).
func equip_key(key: String, want_slot: String = "") -> String:
	var e := entry(key)
	if e.is_empty() or String(e["kind"]) != "part":
		return "Not a part."
	if side_of(key) != "main":
		return "Take it out of the hold first."
	var inside := Holds.count(e["ref"]) if Holds.is_container(e.get("ref")) else 0
	var ptype := String(PartDB.get_part(String(e["id"])).get("slot", ""))
	var slot := ptype
	if want_slot != "" and String(PartDB.SLOT_TYPES.get(want_slot, "")) == ptype:
		slot = want_slot
	elif ptype == "weapon":
		slot = "weapon_r" if String(GameState.equipped.get("weapon_l", "")) != "" and String(GameState.equipped.get("weapon_r", "")) == "" else "weapon_l"
	# Over-tier by one: the first try explains the lock and offers a
	# jury-rig; the second (same part) fits it that way, like the mech bay.
	var tier := int(PartDB.get_part(String(e["id"])).get("tier", 0))
	var jury := jury_offer_key == key and HomeBase.can_jury_rig(tier)
	jury_offer_key = ""
	var before := GameState.equipped.duplicate()
	var err := GameState.equip(slot, key, jury)
	if err != "" and not jury and err == HomeBase.tier_block_reason(tier) and HomeBase.can_jury_rig(tier) and GameState.equipped_slot(key) == "":
		jury_offer_key = key
		selected_key = key
		_jury_offer_msg(String(e["id"]), "Equip")
		refresh()
		return err
	if err == "":
		# Tyler 12/18: the part this one bumped goes to the stash without its mods.
		var moved := GameState.strip_removed_mods(before)
		var bumped := String(before.get(slot, ""))
		var mods_note := " Unequipped %s; %s." % [PartDB.part_name(String(GameState.get_instance(bumped).get("id", ""))), GameState.mods_moved_text(moved)] if moved > 0 and bumped != "" and bumped != key else ""
		GameState.save_game()
		_msg("%s %s (%s).%s%s" % ["Jury-rigged" if GameState.is_jury_rigged(key) else "Equipped", PartDB.part_name(String(e["id"])), PartDB.SLOT_LABELS[slot],
			" Its hold was emptied into the stash." if inside > 0 else (" Affixes off, condition capped at %d%%." % int(HomeBase.JURY_CONDITION_CAP * 100.0) if GameState.is_jury_rigged(key) else ""), mods_note])
		held_key = ""
		selected_key = ""
	else:
		_msg(err, false)
	refresh()
	return err


func unequip_slot(slot: String) -> String:
	if not PartDB.OPTIONAL_SLOTS.has(slot):
		var msg := "%s is required. Equip a replacement from the stash instead." % PartDB.SLOT_LABELS[slot]
		_msg(msg, false)
		return msg
	var uid := String(GameState.equipped.get(slot, ""))
	var before := GameState.equipped.duplicate()
	var err := GameState.equip(slot, "")
	if err == "":
		var moved := GameState.strip_removed_mods(before)  # Tyler 12/18: mods come off too
		GameState.save_game()
		var mods := GameState.mods_moved_text(moved)
		if uid == "":
			_msg("%s is already empty." % PartDB.SLOT_LABELS[slot])
		else:
			_msg("Unequipped %s%s." % [PartDB.part_name(String(GameState.get_instance(uid).get("id", ""))), "; " + mods if mods != "" else " to the stash"])
	else:
		_msg(err, false)
	refresh()
	return err


func scrap_attachment(key: String) -> int:
	var e := entry(key)
	var gain := GameState.break_down_attachment(key)
	if gain > 0:
		_msg("Scrapped %s for %d Scrap." % [Attachments.att_name(String(e.get("id", ""))), gain])
	held_key = ""
	selected_key = ""
	refresh()
	return gain


func close() -> void:
	closed.emit()


# ----------------------------------------------------------------- C85 sort / pack
## Grid size to pack into: the bag as it is, or the stash with room to grow
## (InvItems.stash_bag trims the spare rows again on refresh).
func _pack_dims() -> Vector2i:
	if is_run():
		return Vector2i(_bag.width, _bag.height)
	var cells := 0
	for e in _entries:
		cells += GridSort.area_of(e)
	return Vector2i(_bag.width, _bag.height + cells)


func _current_layout() -> Dictionary:
	return player.cargo_layout if is_run() else GameState.stash_layout


func _apply_layout(layout: Dictionary) -> void:
	if is_run():
		player.cargo_layout = layout.duplicate(true)
	else:
		GameState.stash_layout = layout.duplicate(true)
		_save_after_move()
	refresh()


func _update_sort_btn() -> void:
	if sort_btn != null:
		sort_btn.text = "SORT: %s  [T]" % GridSort.mode_name(sort_mode).to_upper()


## Sorts the bag / stash by `mode` (default: the mode on the button), then
## moves the button on to the next mode. Returns the mode used.
func sort_grid(mode: String = "") -> String:
	if held_key != "":
		cancel_hold()
	var m := mode if mode != "" else sort_mode
	if _entries.is_empty():
		_msg("Nothing to sort.")
		return m
	var d := _pack_dims()
	var res := GridSort.sort_layout(d.x, d.y, _entries, m, _current_layout())
	sort_mode = GridSort.next_mode(m)
	_update_sort_btn()
	if not bool(res["fits"]):
		_msg("Too full to rearrange.", false)
		return m
	_apply_layout(res["layout"])
	if bool(res["packed"]):
		_msg("Too full to sort by %s, so it was packed tight instead." % GridSort.mode_name(m).to_lower())
	else:
		_msg("Sorted by %s. Next press: %s." % [GridSort.mode_name(m).to_lower(), GridSort.mode_name(sort_mode).to_lower()])
	SoundKit.ui("confirm")
	return m


## Rearranges everything to leave the biggest free space. Returns true if
## the layout changed.
func auto_pack() -> bool:
	if held_key != "":
		cancel_hold()
	if _entries.is_empty():
		_msg("Nothing to pack.")
		return false
	var d := _pack_dims()
	var res := GridSort.auto_pack(d.x, d.y, _entries, _current_layout())
	if not bool(res["changed"]):
		_msg("Already packed tight.")
		return false
	_apply_layout(res["layout"])
	if is_run():
		_msg("Packed. Biggest free space: %d cells." % int(res["free"]))
	else:
		_msg("Packed the stash.")
	SoundKit.ui("confirm")
	return true


# ----------------------------------------------------------------- keys
func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_R and held_key != "":
			rotate_held()
			get_viewport().set_input_as_handled()
			return
		if event.physical_keycode == KEY_T:  # C85
			sort_grid()
			get_viewport().set_input_as_handled()
			return
		if event.physical_keycode == KEY_P:
			auto_pack()
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("release_mouse"):
		if held_key != "":
			cancel_hold()
		elif hold_key != "":
			close_hold()
		else:
			close()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("inventory"):
		close()
		get_viewport().set_input_as_handled()
