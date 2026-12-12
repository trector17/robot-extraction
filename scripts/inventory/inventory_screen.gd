class_name InventoryScreen
extends Control
## Extraction-style inventory: the robot (3D model plus every equipped part
## and its attachment sockets) on the left, a grid on the right.
##
##   Mid-run (Tab / I):  the grid is the robot's cargo bag. Rearrange,
##                       rotate, drop, and mount attachments from the bag
##                       onto equipped or carried parts (or take them off).
##   Garage (INVENTORY): the grid is the stash. Equip parts straight from
##                       it, mount / remove attachments, scrap spare mods.
##
## Mouse: click an item to pick it up, click a cell to put it down, R to
## rotate, right-click (or Esc) to cancel. Right-click an item for its quick
## action (mount a mod on the first free socket, equip a part). Click a
## socket to mount the held mod there, or to take its mod off.

const Style := preload("res://scripts/garage/garage_style.gd")
const BayView := preload("res://scripts/garage/bay_view.gd")
const GridView := preload("res://scripts/inventory/grid_view.gd")

signal closed

const SLOT_TAGS := {"chassis": "CHASSIS", "head": "HEAD", "legs": "LOCOMOTION", "weapon_l": "L ARM", "weapon_r": "R ARM", "core": "CORE", "chip": "AI CHIP"}

var mode: String = "garage"       # "garage" or "run"
var player: PlayerRobot = null
var grid: Control                 # GridView
var bay: SubViewportContainer     # BayView
var slots_box: VBoxContainer
var details: RichTextLabel
var actions_box: HBoxContainer
var socket_box: HFlowContainer
var title_label: Label
var capacity_label: Label
var message_label: Label
var grid_title: Label

var held_key: String = ""
var selected_key: String = ""
var hover_key: String = ""
var last_message: String = ""
var _bag: GridBag
var map_card: MapCard
var _entries: Array = []


# ----------------------------------------------------------------- setup
func setup_garage() -> InventoryScreen:
	mode = "garage"
	return self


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
	add_child(dim)

	var frame := UiScale.frame(self)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 14
	root.offset_top = 14
	root.offset_right = -14
	root.offset_bottom = -14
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
	var sub := Style.label("FIELD LINK · CARGO BAG" if mode == "run" else "MECH BAY · STASH", 15, Style.TEXT_DIM)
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
	var close_btn := Style.accent_button("CLOSE  [Tab]" if mode == "run" else "BACK TO BAY", 15)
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
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 6)
	left.add_child(lv)
	lv.add_child(Style.header("Your robot"))
	bay = BayView.new()
	bay.custom_minimum_size = Vector2(0, 250)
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
	grid_title = Style.header("Cargo bag")
	rv.add_child(grid_title)
	var gs := ScrollContainer.new()
	gs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(gs)
	grid = GridView.new()
	grid.cell_px = 104 if mode == "run" else 88
	grid.min_cell = 80 if mode == "run" else 72
	grid.max_cell = 150 if mode == "run" else 110
	# Cells grow to fill the panel (the stash scrolls, so only its width counts).
	gs.resized.connect(func() -> void: grid.fit_into(gs.size - Vector2(14, 4), is_run()))
	grid.released.connect(_on_grid_released)
	grid.cell_clicked.connect(_on_cell_clicked)
	grid.cell_right_clicked.connect(_on_cell_right_clicked)
	grid.hover_changed.connect(func(k: String) -> void:
		hover_key = k
		_refresh_details())
	gs.add_child(grid)
	if mode == "garage":
		# Selected deployment map under the stash (same card as the bay's right column).
		map_card = MapCard.new()
		map_card.cycle_requested.connect(_cycle_map)
		rv.add_child(map_card)
		map_card.show_map(GameState.current_deploy_map())
	var dp := PanelContainer.new()
	dp.add_theme_stylebox_override("panel", Style.box(Style.PANEL_LIGHT, Style.BORDER, 1, 4, 8))
	dp.custom_minimum_size = Vector2(0, 130)
	rv.add_child(dp)
	var dv := VBoxContainer.new()
	dp.add_child(dv)
	details = Style.rich(16)
	dv.add_child(details)
	socket_box = HFlowContainer.new()
	socket_box.add_theme_constant_override("h_separation", 6)
	dv.add_child(socket_box)
	actions_box = HBoxContainer.new()
	actions_box.add_theme_constant_override("separation", 8)
	rv.add_child(actions_box)

	var hint := Style.label("Drag items to move them (or click to pick up, click to put down) · R rotate · Right-click: quick mount / equip · Click a socket to mount the held mod or take a mod off · Esc cancel", 12, Style.TEXT_FAINT)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(hint)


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
	if is_run() and player.is_junk:
		return {}
	return GameState.equipped_instances()


func entry(key: String) -> Dictionary:
	for e in _entries:
		if String(e["key"]) == key:
			return e
	return {}


func bag() -> GridBag:
	return _bag


func refresh() -> void:
	if is_run():
		_entries = player.cargo_entries()
		_bag = player.cargo_bag()
		capacity_label.text = "%d / %d cells · %d Scrap" % [_bag.used_cells(), _bag.total_cells(), player.cargo_scrap]
		grid_title.text = "CARGO BAG  %d x %d   (cargo %d)" % [_bag.width, _bag.height, player.cargo_capacity]
	else:
		_entries = InvItems.stash_entries()
		_bag = InvItems.stash_bag(_entries, GameState.stash_layout)
		GameState.stash_layout = _bag.layout_dict()
		capacity_label.text = "%d parts · %d mods · %d Scrap" % [GameState.inventory.size() - GameState.equipped_instances().size(), GameState.attachments.size(), GameState.scrap]
		grid_title.text = "STASH"
	if held_key != "" and not _bag.has(held_key):
		held_key = ""
	if selected_key != "" and not _bag.has(selected_key):
		selected_key = ""
	grid.set_bag(_bag, _entries)
	var gs := grid.get_parent() as Control
	if gs != null and gs.size.x > 0:
		grid.fit_into(gs.size - Vector2(14, 4), is_run())
	grid.held_key = held_key
	grid.selected_key = selected_key
	if held_key != "":
		var he := entry(held_key)
		grid.held_size = he["size"]
	bay.rebuild(current_loadout())
	_refresh_slots()
	_refresh_details()
	message_label.text = last_message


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
	for slot in PartDB.SLOTS:
		var id := String(lo.get(slot, ""))
		var row := PanelContainer.new()
		row.add_theme_stylebox_override("panel", Style.box(Style.PANEL_LIGHT, Style.BORDER, 1, 4, 6))
		slots_box.add_child(row)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 3)
		row.add_child(v)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		v.add_child(h)
		var tag := Style.label(String(SLOT_TAGS[slot]), 12, Style.TEXT_FAINT)
		tag.custom_minimum_size = Vector2(86, 0)
		h.add_child(tag)
		if id == "":
			h.add_child(Style.label("empty", 14, Style.TEXT_FAINT))
			continue
		var inst: Dictionary = insts.get(slot, {})
		h.add_child(ItemIconRect.make("part", id, Vector2(44, 34), InvItems.part_size(id)))
		var nm := Style.label(PartDB.part_name(id), 15, Style.tier_color(int(PartDB.get_part(id).get("tier", 0))))
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.clip_text = true
		h.add_child(nm)
		if not inst.is_empty() and String(PartDB.get_part(id).get("slot", "")) != "chip":
			var cond := float(inst.get("condition", 1.0))
			h.add_child(Style.label("%d%%" % int(cond * 100.0), 13, Style.condition_color(cond)))
		if is_run() and player.parts.has(slot) and bool(player.parts[slot]["destroyed"]):
			h.add_child(Style.label("DESTROYED", 12, Style.BAD))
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
		b.tooltip_text = "Empty %s socket. Pick up a %s mod and click here." % [Attachments.socket_label(socket), Attachments.socket_label(socket)]
		b.add_theme_color_override("font_color", Style.TEXT_FAINT)
	if not held.is_empty() and String(held["kind"]) == "attachment":
		var fits := Attachments.fit_error(String(held["id"]), String(inst["id"]), socket) == "" and a.is_empty()
		b.modulate = Color(0.75, 1.25, 0.8) if fits else Color(1, 1, 1, 0.45)
	b.pressed.connect(socket_clicked.bind(inst, socket, is_equipped))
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
	if e.is_empty():
		details.text = "[color=%s]Pick up an item to move it. Hover an item to inspect it.%s[/color]" % [Style.hex(Style.TEXT_DIM),
			"\nThings marked with an orange dot were found this run: extract to keep them." if is_run() else ""]
		return
	var lines := InvItems.describe(e).split("\n")
	var col := Style.tier_color(InvItems.tier_of(e))
	var txt := "[b][color=%s]%s[/color][/b]" % [Style.hex(col), lines[0]]
	for i in range(1, lines.size()):
		if lines[i] != "":
			txt += "\n[color=%s]%s[/color]" % [Style.hex(Style.TEXT_DIM), lines[i]]
	details.text = txt
	# Sockets of a carried / stashed part (selected only, so they're clickable)
	var sel := entry(selected_key)
	if not sel.is_empty() and String(sel["kind"]) == "part" and key == selected_key:
		var sockets := Attachments.sockets_for(String(sel["id"]))
		if not sockets.is_empty():
			socket_box.add_child(Style.label("Mods:", 12, Style.TEXT_DIM))
			for s in sockets:
				socket_box.add_child(_socket_button(sel["ref"], String(s), false, entry(held_key)))
	_build_actions(sel)


func _build_actions(sel: Dictionary) -> void:
	if sel.is_empty():
		return
	var kind := String(sel["kind"])
	if held_key != "":
		var rb := Style.button("Rotate [R]", 13)
		rb.pressed.connect(rotate_held)
		actions_box.add_child(rb)
	if kind == "attachment":
		var qb := Style.button("Mount on robot", 13)
		qb.tooltip_text = "Mount on the first equipped part with a free matching socket."
		qb.pressed.connect(quick_mount.bind(String(sel["key"])))
		actions_box.add_child(qb)
	if is_run():
		var db := Style.button("Drop", 13)
		db.tooltip_text = "Parts land on the ground. Valuables and mods are left behind."
		db.pressed.connect(drop_selected)
		actions_box.add_child(db)
	else:
		if kind == "part":
			var eb := Style.button("Equip", 13)
			eb.pressed.connect(equip_key.bind(String(sel["key"])))
			actions_box.add_child(eb)
		elif kind == "attachment":
			var sb := Style.button("Scrap it (+%d Scrap)" % Attachments.scrap_value(String(sel["id"])), 13)
			sb.pressed.connect(scrap_attachment.bind(String(sel["key"])))
			actions_box.add_child(sb)


# ----------------------------------------------------------------- actions
func pick_up(key: String) -> bool:
	if key == "" or not _bag.has(key):
		return false
	held_key = key
	var e := entry(key)
	# Picking up a mod keeps a selected part selected, so its sockets stay
	# clickable as mount targets.
	var sel := entry(selected_key)
	if not (String(e.get("kind", "")) == "attachment" and not sel.is_empty() and String(sel["kind"]) == "part"):
		selected_key = key
	grid.held_key = key
	grid.held_size = e["size"]
	grid.held_rot = bool(_bag.get_item(key).get("rot", false))
	grid.selected_key = selected_key
	_refresh_slots()
	_refresh_details()
	grid.queue_redraw()
	return true


func cancel_hold() -> void:
	held_key = ""
	grid.held_key = ""
	_refresh_slots()
	_refresh_details()
	grid.queue_redraw()


func rotate_held() -> void:
	if held_key == "":
		return
	grid.held_rot = not grid.held_rot
	grid.queue_redraw()


## Puts the held item down with its top-left at `cell`. Returns "" or an error.
func place_held(cell: Vector2i) -> String:
	if held_key == "":
		return "Nothing held."
	var key := held_key
	var rot: bool = grid.held_rot
	var err := ""
	if is_run():
		err = CargoOps.move(player, key, cell, rot)
	else:
		if _bag.place(key, cell.x, cell.y, rot):
			GameState.stash_layout = _bag.layout_dict()
			GameState.save_game()
		else:
			err = "It doesn't fit there."
	if err != "":
		_msg(err, false)
		return err
	held_key = ""
	grid.held_key = ""
	refresh()
	return ""


var _press_cell := Vector2i(-1, -1)


func _on_cell_clicked(cell: Vector2i, key: String) -> void:
	_press_cell = Vector2i(-1, -1)
	if held_key != "":
		place_held(grid.held_origin(cell))
	elif key != "":
		pick_up(key)
		_press_cell = cell


## Press-drag-release: dropping on a different cell places the item. A
## plain click (release on the same cell) keeps holding it for click-click.
func _on_grid_released(gpos: Vector2) -> void:
	if held_key == "" or _press_cell == Vector2i(-1, -1):
		return
	var c: Vector2i = grid.cell_at_global(gpos)
	var from := _press_cell
	_press_cell = Vector2i(-1, -1)
	if c != Vector2i(-1, -1) and grid.bag.key_at(c) != held_key and c != from:
		place_held(grid.held_origin(c))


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
			if not is_run():
				equip_key(key)
			else:
				refresh()


## Socket button: mount the held attachment, or take the mounted one off.
func socket_clicked(inst: Dictionary, socket: String, is_equipped: bool) -> String:
	var held := entry(held_key)
	var err := ""
	if not held.is_empty() and String(held["kind"]) == "attachment":
		err = mount(String(held["key"]), inst, socket, is_equipped)
		if err == "":
			held_key = ""
			grid.held_key = ""
	elif Attachments.mods_of(inst).has(socket):
		err = unmount(inst, socket, is_equipped)
	else:
		err = "Pick up a %s mod from the %s, then click this socket." % [Attachments.socket_label(socket), "bag" if is_run() else "stash"]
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
	var msg := CargoOps.drop(player, selected_key)
	held_key = ""
	selected_key = ""
	_msg(msg, msg != "")
	refresh()
	return msg


## Garage: fits a stash part into its slot (arms: the empty arm, else left).
func equip_key(key: String) -> String:
	var e := entry(key)
	if e.is_empty() or String(e["kind"]) != "part":
		return "Not a part."
	var ptype := String(PartDB.get_part(String(e["id"])).get("slot", ""))
	var slot := ptype
	if ptype == "weapon":
		slot = "weapon_r" if String(GameState.equipped.get("weapon_l", "")) != "" and String(GameState.equipped.get("weapon_r", "")) == "" else "weapon_l"
	var err := GameState.equip(slot, key)
	if err == "":
		GameState.save_game()
		_msg("Equipped %s (%s)." % [PartDB.part_name(String(e["id"])), PartDB.SLOT_LABELS[slot]])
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
	var err := GameState.equip(slot, "")
	if err == "":
		GameState.save_game()
		_msg("%s moved to the stash." % PartDB.SLOT_LABELS[slot])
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


# ----------------------------------------------------------------- keys
func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_R and held_key != "":
			rotate_held()
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("release_mouse"):
		if held_key != "":
			cancel_hold()
		else:
			close()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("inventory"):
		close()
		get_viewport().set_input_as_handled()
