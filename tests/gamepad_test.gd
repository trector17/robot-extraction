extends Node
## C34 gamepad parity: one pad button per action (no duplicates), pad
## buttons for the map, crate drop and gadgets (View layer), the bag / loot
## grids driven by the pad cursor, mech bay focus, and pad rebinding.
##
## Run headless:  godot --headless --path . res://tests/gamepad_test.tscn

const YardScript := preload("res://scripts/yard/yard.gd")
const GarageScript := preload("res://scripts/garage/garage.gd")
const InputSetup := preload("res://scripts/input/input_setup.gd")
const GridView := preload("res://scripts/inventory/grid_view.gd")

var failures: int = 0
var checks: int = 0


class FakeBot extends Node:
	var dead := false
	func input_active() -> bool:
		return true


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


static func _btn(b: JoyButton, pressed: bool = true) -> InputEventJoypadButton:
	var ev := InputEventJoypadButton.new()
	ev.device = 0
	ev.button_index = b
	ev.pressed = pressed
	return ev


func _run() -> void:
	GameState.save_path = "user://gamepad_test_save.json"
	Settings.save_path = "user://gamepad_test_settings.json"
	SafeSave.remove_all(Settings.save_path)
	Settings.reset_all()
	GameState.new_game()
	LootVault.new_game()
	_test_bindings()
	await _test_chords()
	_test_pad_rebind()
	await _test_inventory_grid()
	await _test_grid_scroll()
	await _test_garage_focus()
	await _test_loot_grid()
	SafeSave.remove_all(GameState.save_path)
	SafeSave.remove_all(Settings.save_path)
	print("\n== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


# ------------------------------------------------------------- bindings
func _test_bindings() -> void:
	var owner := {}   # button -> [actions]
	for a in InputMap.get_actions():
		var action := String(a)
		if action.begins_with("ui_"):
			continue
		for ev in InputMap.action_get_events(action):
			if ev is InputEventJoypadButton:
				var b := int((ev as InputEventJoypadButton).button_index)
				var list: Array = owner.get(b, [])
				list.append(action)
				owner[b] = list
	var dup := []
	for b in owner:
		if (owner[b] as Array).size() > 1:
			dup.append("%s: %s" % [Settings.pad_button_name(int(b)), owner[b]])
	check(dup.is_empty(), "every pad button has one gameplay job (%s)" % [dup])
	var per_action := {}
	for b in owner:
		for a in owner[b]:
			per_action[a] = int(per_action.get(a, 0)) + 1
	var multi := []
	for a in per_action:
		if int(per_action[a]) > 1:
			multi.append(a)
	check(multi.is_empty(), "no action has two pad buttons (%s)" % [multi])
	check(Settings.pad_buttons("toggle_map") == [JOY_BUTTON_DPAD_UP], "tactical map on D-pad up")
	check(Settings.pad_buttons("drop_crate") == [JOY_BUTTON_RIGHT_STICK], "crate drop on R3")
	check(Settings.pad_buttons("gadget_use") == [JOY_BUTTON_RIGHT_SHOULDER], "use gadget on RB")
	check(Settings.pad_buttons("core_ability") == [JOY_BUTTON_BACK], "core ability still on View")
	check(InputSetup.has_gamepad_event("toggle_map") and InputSetup.has_gamepad_event("drop_crate"), "map and crate drop are gamepad actions")
	check(InputMap.event_is_action(_btn(JOY_BUTTON_A), "ui_accept") and InputMap.event_is_action(_btn(JOY_BUTTON_B), "ui_cancel"), "pad A / B drive menus (ui_accept / ui_cancel)")
	check(Settings.prompt_tag("drop_crate", true) == "[R3]" and Settings.prompt_tag("drop_crate", false) == "[G]", "crate prompt names R3 on a pad, G on keys")
	check(Settings.pad_buttons("log_history") == [JOY_BUTTON_LEFT_STICK], "run log history on L3")
	var l_key := InputEventKey.new()
	l_key.physical_keycode = KEY_L
	check(InputMap.event_is_action(l_key, "log_history"), "run log history still on L")


# --------------------------------------------------------------- chords
func _test_chords() -> void:
	var bot := FakeBot.new()
	add_child(bot)
	var ch := PadChords.attach(bot)
	await _frames(1)
	# View tap: nothing on press, the ability on release.
	Input.action_press("core_ability")   # what the View press itself does
	ch._input(_btn(JOY_BUTTON_BACK, true))
	check(not Input.is_action_pressed("core_ability"), "View press alone holds the ability back (could be a chord)")
	ch._input(_btn(JOY_BUTTON_BACK, false))
	check(Input.is_action_pressed("core_ability"), "a View tap fires the core ability on release")
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(not Input.is_action_pressed("core_ability"), "the tap's ability press is let go again")
	# View + D-pad up: gadget slot 1, and the map does not open.
	ch._input(_btn(JOY_BUTTON_BACK, true))
	Input.action_press("toggle_map")     # what D-pad up itself does
	ch._input(_btn(JOY_BUTTON_DPAD_UP, true))
	check(Input.is_action_pressed("gadget_1"), "View + D-pad up uses gadget slot 1")
	check(not Input.is_action_pressed("toggle_map"), "the chord swallows D-pad up's map toggle")
	ch._input(_btn(JOY_BUTTON_DPAD_UP, false))
	check(not Input.is_action_pressed("gadget_1"), "letting go of D-pad up releases the slot (throws an aimed gadget)")
	ch._input(_btn(JOY_BUTTON_DPAD_LEFT, true))
	check(Input.is_action_pressed("gadget_4"), "View + D-pad left uses slot 4")
	ch._input(_btn(JOY_BUTTON_DPAD_LEFT, false))
	ch._input(_btn(JOY_BUTTON_BACK, false))
	check(not Input.is_action_pressed("core_ability"), "a chord never fires the ability on View release")
	# View + Start (bug-report capture) or any other button: no ability on release.
	for other in [JOY_BUTTON_START, JOY_BUTTON_A, JOY_BUTTON_RIGHT_SHOULDER]:
		ch._input(_btn(JOY_BUTTON_BACK, true))
		ch._input(_btn(other, true))
		ch._input(_btn(other, false))
		ch._input(_btn(JOY_BUTTON_BACK, false))
		check(not Input.is_action_pressed("core_ability"), "View + button %d during the hold never fires the ability on View release" % other)
	# The next plain tap still works.
	ch._input(_btn(JOY_BUTTON_BACK, true))
	ch._input(_btn(JOY_BUTTON_BACK, false))
	check(Input.is_action_pressed("core_ability"), "a plain View tap after a View+Start chord still fires the ability")
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	# A long View hold with no chord does nothing.
	ch._input(_btn(JOY_BUTTON_BACK, true))
	ch.view_time = 1.0
	ch._input(_btn(JOY_BUTTON_BACK, false))
	check(not Input.is_action_pressed("core_ability"), "a long View hold is not a tap")
	# Releases missed under the pause menu: the physical pad state wins.
	var down := {JOY_BUTTON_BACK: true, JOY_BUTTON_DPAD_RIGHT: true}
	ch.button_down = func(_dev: int, b: int) -> bool: return bool(down.get(b, false))
	ch._input(_btn(JOY_BUTTON_BACK, true))
	ch._input(_btn(JOY_BUTTON_DPAD_RIGHT, true))
	check(Input.is_action_pressed("gadget_2"), "View + D-pad right holds slot 2")
	get_tree().paused = true
	down.clear()                         # both let go while paused; no events
	await _frames(2)
	check(Input.is_action_pressed("gadget_2"), "(paused: nothing reconciles yet)")
	get_tree().paused = false
	await _frames(1)
	check(not Input.is_action_pressed("gadget_2"), "a slot released during pause is let go on resume")
	check(not ch.view_down, "a View released during pause leaves chord mode")
	check(ch._held_slots.is_empty(), "no chord slot is left tracked")
	bot.queue_free()
	await _frames(1)


# -------------------------------------------------------------- rebinding
func _test_pad_rebind() -> void:
	check(Settings.pad_binding_text("dash") == "X", "dash shows X")
	var sw := Settings.rebind_pad("dash", JOY_BUTTON_Y)
	check(sw == "camera_toggle", "binding Y to dash swaps it off the camera")
	check(Settings.pad_buttons("dash") == [JOY_BUTTON_Y] and Settings.pad_buttons("camera_toggle") == [JOY_BUTTON_X], "camera takes dash's old X")
	check(Settings.rebind_pad("dash", JOY_BUTTON_BACK) == "reserved" and Settings.pad_buttons("dash") == [JOY_BUTTON_Y], "View is reserved")
	Settings.load_settings()
	Settings.apply_all()
	check(Settings.pad_buttons("dash") == [JOY_BUTTON_Y], "pad bindings persist")
	var keys_ok := false
	for ev in InputMap.action_get_events("dash"):
		if ev is InputEventKey and (ev as InputEventKey).physical_keycode == KEY_SPACE:
			keys_ok = true
	check(keys_ok, "a pad rebind leaves the keyboard binding alone")
	GadgetInput.ensure_actions()
	var sw2 := Settings.rebind_pad("gadget_use", JOY_BUTTON_LEFT_STICK)
	GadgetInput.ensure_actions()   # a belt spawning must not undo it
	check(Settings.pad_buttons("gadget_use") == [JOY_BUTTON_LEFT_STICK], "gadget rebind survives a belt spawning")
	check(sw2 == "log_history" and Settings.pad_buttons("log_history") == [JOY_BUTTON_RIGHT_SHOULDER], "taking L3 swaps the run log onto the gadget's old RB")
	Settings.reset_pad_binds()
	check(Settings.pad_buttons("dash") == [JOY_BUTTON_X] and Settings.pad_buttons("camera_toggle") == [JOY_BUTTON_Y]
		and Settings.pad_buttons("gadget_use") == [JOY_BUTTON_RIGHT_SHOULDER], "reset restores the default pad layout")


# ---------------------------------------------------------- inventory grid
func _test_inventory_grid() -> void:
	GameState.new_game()
	LootVault.new_game()
	var scr := InventoryScreen.new().setup_garage()
	add_child(scr)
	await _frames(2)
	var nav: PadGridNav = scr.pad_nav
	check(nav != null, "the inventory has a pad cursor")
	nav.handle(_btn(JOY_BUTTON_DPAD_RIGHT))
	check(nav.grid == scr.grid and scr.grid.pad_cursor != Vector2i(-1, -1), "a D-pad press puts the cursor on the stash grid")
	var k := String(scr.bag().items.keys()[0])
	var r: Rect2i = scr.bag().rect_of(k)
	nav._set_grid(scr.grid, r.position)
	check(scr.grid.hover_cell == r.position and scr.hover_key == k, "the cursor drives hover (details panel)")
	nav.handle(_btn(JOY_BUTTON_A))
	check(scr.held_key == k, "A picks the item up")
	var rot0: bool = scr.grid.held_rot
	nav.handle(_btn(JOY_BUTTON_Y))
	check(scr.grid.held_rot != rot0, "Y rotates the held item")
	nav.handle(_btn(JOY_BUTTON_Y))
	# Find a free spot and walk the cursor there.
	var b: GridBag = scr.bag()
	var size: Vector2i = scr.entry(k).get("size", Vector2i.ONE)
	var target := Vector2i(-1, -1)
	for y in b.height:
		for x in b.width:
			var c := Vector2i(x, y)
			if c != r.position and b.can_place(size, scr.grid.held_origin(c).x, scr.grid.held_origin(c).y, scr.grid.held_rot, k) and b.key_at(c) == "":
				target = c
				break
		if target != Vector2i(-1, -1):
			break
	check(target != Vector2i(-1, -1), "found a free stash cell")
	nav._set_grid(scr.grid, target)
	var origin: Vector2i = scr.grid.held_origin(target)
	nav.handle(_btn(JOY_BUTTON_A))
	check(scr.held_key == "" and scr.bag().rect_of(k).position == origin, "A puts it down under the cursor")
	# B with something held cancels; B with nothing held closes.
	nav._set_grid(scr.grid, origin)
	nav.handle(_btn(JOY_BUTTON_A))
	nav.handle(_btn(JOY_BUTTON_B))
	check(scr.held_key == "" and scr.bag().rect_of(k).position == origin, "B cancels the held item")
	# D-pad steps over a multi-cell item in one press.
	nav._set_grid(scr.grid, Vector2i(0, 0))
	var k0 := scr.bag().key_at(Vector2i(0, 0))
	nav.handle(_btn(JOY_BUTTON_DPAD_RIGHT))
	nav.handle(_btn(JOY_BUTTON_DPAD_RIGHT, false))
	check(nav.cell.x >= 1 and (k0 == "" or scr.bag().key_at(nav.cell) != k0 or nav.cell.x == b.width - 1), "D-pad right leaves the item under the cursor (%s)" % nav.cell)
	# Left stick moves too.
	var before := nav.cell
	var m := InputEventJoypadMotion.new()
	m.axis = JOY_AXIS_LEFT_Y
	m.axis_value = 1.0
	Input.parse_input_event(m)
	await _frames(1)
	nav.handle(m)
	m.axis_value = 0.0
	Input.parse_input_event(m)
	await _frames(1)
	nav.handle(m)
	check(nav.cell.y > before.y or before.y == b.height - 1, "left stick down moves the cursor")
	var closed := [false]
	scr.closed.connect(func() -> void: closed[0] = true)
	nav.handle(_btn(JOY_BUTTON_B))
	check(closed[0], "B with nothing held closes the inventory")
	var mm := InputEventMouseMotion.new()
	mm.relative = Vector2(20, 0)
	scr.grid._input(mm)
	check(scr.grid.pad_cursor == Vector2i(-1, -1), "moving the mouse hides the pad cursor")
	scr.queue_free()
	await _frames(1)


# ------------------------------------------------------ scrolled grid
## The cursor scrolls a tall grid inside a ScrollContainer by the cell's
## content position (grid.position.y already includes the scroll offset).
func _test_grid_scroll() -> void:
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size = Vector2(300, 200)
	add_child(sc)
	var gv := GridView.new()
	gv.cell_px = 40
	gv.set_bag(GridBag.new(5, 20), [])
	sc.add_child(gv)
	var nav := PadGridNav.new()
	nav.grids_fn = func() -> Array: return [gv]
	await _frames(2)
	sc.scroll_vertical = 400
	await _frames(2)
	check(is_equal_approx(gv.position.y, -400.0), "grid scrolled (%s)" % gv.position.y)
	nav._set_grid(gv, Vector2i(0, 12))          # rows 10-14 are on screen
	check(sc.scroll_vertical == 400, "a visible cell does not scroll (%d)" % sc.scroll_vertical)
	nav._set_grid(gv, Vector2i(0, 15))          # one row below the view
	check(sc.scroll_vertical == 440, "a cell below scrolls just enough (%d)" % sc.scroll_vertical)
	nav._set_grid(gv, Vector2i(0, 9))           # above the view
	check(sc.scroll_vertical == 360, "a cell above scrolls up to it (%d)" % sc.scroll_vertical)
	sc.queue_free()
	await _frames(1)


# ------------------------------------------------------------- mech bay
func _test_garage_focus() -> void:
	GameState.new_game()
	var garage: Node = GarageScript.new()
	add_child(garage)
	await _frames(3)
	var pf := garage.ui.get_node_or_null("PadFocus") as PadFocus
	check(pf != null, "the mech bay has pad focus")
	var row: Control = garage.slot_rows["chassis"]
	check(row.focus_mode == Control.FOCUS_NONE, "no focus while on mouse / keyboard")
	pf._input(_btn(JOY_BUTTON_DPAD_DOWN))
	check(pf.active and row.focus_mode == Control.FOCUS_ALL, "a pad press turns focus on")
	check(get_viewport().gui_get_focus_owner() == row, "the first press focuses the chassis slot")
	var hits := [0]
	row.connect("selected", func(_s: String) -> void: hits[0] += 1)
	row._gui_input(_btn(JOY_BUTTON_A))
	check(hits[0] == 1, "A on a focused slot row selects it")
	var cards: Dictionary = garage.stash_panel.cards
	if not cards.is_empty():
		var card: Control = cards.values()[0]
		check(card.focus_mode == Control.FOCUS_ALL, "stash cards are focusable on a pad")
		var got := [""]
		card.connect("clicked", func(u: String) -> void: got[0] = u)
		card._gui_input(_btn(JOY_BUTTON_A))
		check(got[0] == String(card.get("uid")), "A on a focused stash card clicks it")
	var link_btn: Button = null
	for b in garage.ui.find_children("*", "Button", true, false):
		if (b as Button).is_visible_in_tree():
			link_btn = b
			break
	check(link_btn != null and link_btn.focus_mode == Control.FOCUS_ALL, "mech bay buttons are focusable on a pad")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	pf._input(click)
	check(not pf.active and row.focus_mode == Control.FOCUS_NONE and get_viewport().gui_get_focus_owner() == null, "a mouse click turns pad focus off again")
	garage.queue_free()
	await _frames(2)


# ------------------------------------------------------------- loot window
func _test_loot_grid() -> void:
	GameState.new_game()
	LootVault.new_game()
	LootVault.run_reset()
	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
	var player: PlayerRobot = yard.player
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var box := LootContainer.create("crate")
	box.prefill([
		{"kind": "part", "instance": Loot.make_instance("longsight_rifle", rng)},
		{"kind": "item", "id": "copper_coil", "amount": 3},
	])
	yard.add_child(box)
	box.global_position = player.global_position + Vector3(1.5, 0, 0)
	player.loot_interact.open_container(box)
	var ls := LootScreen.new().setup(player, box)
	add_child(ls)
	await _frames(2)
	ls.reveal_all()  # items start unidentified; skip the search here
	var nav: PadGridNav = ls.pad_nav
	nav.handle(_btn(JOY_BUTTON_DPAD_LEFT))
	check(nav.grid == ls.loot_grid, "the loot window's cursor starts on the loot")
	var rifle := ""
	for e in ls.source_entries():
		if String(e["id"]) == "longsight_rifle":
			rifle = String(e["key"])
	nav._set_grid(ls.loot_grid, ls.loot_grid.bag.rect_of(rifle).position)
	nav.handle(_btn(JOY_BUTTON_A))
	check(String(ls.held.get("key", "")) == rifle, "A picks up loot")
	nav.handle(_btn(JOY_BUTTON_RIGHT_SHOULDER))
	check(nav.grid == ls.bag_grid, "RB jumps to the cargo bag")
	var parts0 := player.cargo_parts.size()
	var bb: GridBag = ls.bag_grid.bag
	var spot := Vector2i(-1, -1)
	for y in bb.height:
		for x in bb.width:
			var o: Vector2i = ls.bag_grid.held_origin(Vector2i(x, y))
			if bb.key_at(Vector2i(x, y)) == "" and bb.can_place(ls.held["entry"]["size"], o.x, o.y, ls.held_rot, ""):
				spot = Vector2i(x, y)
				break
		if spot != Vector2i(-1, -1):
			break
	nav._set_grid(ls.bag_grid, spot)
	nav.handle(_btn(JOY_BUTTON_A))
	check(ls.held.is_empty() and player.cargo_parts.size() == parts0 + 1, "A drops it in the bag")
	# X sends an item straight across; walk right off the loot grid's edge.
	nav._set_grid(ls.loot_grid, Vector2i(ls.loot_grid.bag.width - 1, 0))
	nav.handle(_btn(JOY_BUTTON_DPAD_RIGHT))
	check(nav.grid == ls.bag_grid and nav.cell.x == 0, "D-pad right off the loot grid's edge lands in the bag")
	var coil := ""
	for e in ls.source_entries():
		if String(e["id"]) == "copper_coil":
			coil = String(e["key"])
	nav._set_grid(ls.loot_grid, ls.loot_grid.bag.rect_of(coil).position)
	nav.handle(_btn(JOY_BUTTON_X))
	ls.refresh()
	check(int(LootVault.run_items.get("copper_coil", 0)) == 3, "X sends it straight to the bag")
	box.keep_leftovers([{"kind": "item", "id": "brass_fittings", "amount": 2}])
	ls.refresh()
	ls.reveal_all()
	nav.handle(_btn(JOY_BUTTON_BACK))
	check(box.contents.is_empty(), "View takes all")
	var start := _btn(JOY_BUTTON_START)
	check(not nav.handle(start), "Start is left for the pause menu")
	var closed := [false]
	ls.closed.connect(func() -> void: closed[0] = true)
	nav.handle(_btn(JOY_BUTTON_B))
	check(closed[0], "B closes the loot window")
	ls.queue_free()
	yard.queue_free()
	await _frames(2)
