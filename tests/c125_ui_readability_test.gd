extends Node
## C125 (playtest 2 SCREEN-7..10) UI readability and small UI fixes:
##   - no mech bay / salvage bay / pilot screen text below UiFont.MIN_SIZE
##     (shared Style / PilotStyle / HubUI helpers clamp it)
##   - Esc closes the Salvage Bay (and doesn't fall through to the pause menu)
##   - the hub's "WASD walk" hint hides during a venue close-up
##   - a click on a blocked (disabled) LINK IN flashes the red checklist pills
##     and says what to fix in the message bar
## Run headless:  godot --headless --path . res://tests/c125_ui_readability_test.tscn

const GarageScript := preload("res://scripts/garage/garage.gd")
const HubScript := preload("res://scripts/hub/hub.gd")
const PilotScreenScript := preload("res://scripts/progression/pilot_screen.gd")
const Style := preload("res://scripts/garage/garage_style.gd")
const PilotStyle := preload("res://scripts/progression/pilot_style.gd")

var failures: int = 0
var checks: int = 0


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


func _run() -> void:
	print("== C125 UI readability test ==")
	GameState.save_path = "user://c125_test_save.json"
	HubState.save_path = "user://c125_test_hub.json"
	LootVault.save_path = "user://c125_test_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	GameState.set_deploy_map(MapDB.default_map())
	_test_helpers()
	await _test_garage()
	await _test_salvage_esc()
	await _test_hub_walk_hint()
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		if FileAccess.file_exists(p):
			SafeSave.remove_all(p)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


## Every Label/Button/RichTextLabel under `root` whose own font size is
## below the floor, as "path (size)".
static func small_text(root: Node) -> Array[String]:
	var out: Array[String] = []
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		var c := n as Control
		if c == null:
			continue
		var fs := -1
		if c is RichTextLabel:
			if c.has_theme_font_size_override("normal_font_size"):
				fs = c.get_theme_font_size("normal_font_size")
		elif (c is Label or c is Button) and c.has_theme_font_size_override("font_size"):
			fs = c.get_theme_font_size("font_size")
		if fs >= 0 and fs < UiFont.MIN_SIZE:
			out.append("%s (%d)" % [root.get_path_to(c), fs])
	return out


func _test_helpers() -> void:
	print("-- SCREEN-10: shared helpers clamp to the readable floor")
	check(UiFont.MIN_SIZE >= 13, "minimum UI text size is %d virtual px" % UiFont.MIN_SIZE)
	check(UiFont.size(9) == UiFont.MIN_SIZE and UiFont.size(20) == 20, "UiFont.size raises small sizes and keeps big ones")
	var l := Style.label("x", 11)
	check(l.get_theme_font_size("font_size") == UiFont.MIN_SIZE, "Style.label(…, 11) draws at %d" % UiFont.MIN_SIZE)
	var b := Style.button("x", 12)
	check(b.get_theme_font_size("font_size") == UiFont.MIN_SIZE, "Style.button(…, 12) draws at %d" % UiFont.MIN_SIZE)
	var r := Style.rich(10)
	check(r.get_theme_font_size("normal_font_size") == UiFont.MIN_SIZE, "Style.rich(10) draws at %d" % UiFont.MIN_SIZE)
	var pl := PilotStyle.label("x", 11)
	check(pl.get_theme_font_size("font_size") == UiFont.MIN_SIZE, "PilotStyle.label(…, 11) draws at %d" % UiFont.MIN_SIZE)
	var hl := HubUI.label("x", 10)
	check(hl.get_theme_font_size("font_size") == UiFont.MIN_SIZE, "HubUI.label(…, 10) draws at %d" % UiFont.MIN_SIZE)
	var big := Style.label("x", 22)
	check(big.get_theme_font_size("font_size") == 22, "bigger sizes are untouched")
	for n in [l, b, r, pl, hl, big]:
		n.free()


func _test_garage() -> void:
	print("-- SCREEN-10 / SCREEN-7: mech bay")
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(3)
	var small := small_text(g)
	check(small.is_empty(), "no mech bay text below %d px %s" % [UiFont.MIN_SIZE, str(small.slice(0, 8))])
	# The bigger text must not push the bay past its 1600 px canvas (C1).
	var row := (g.slot_rows["chassis"] as Control).get_parent().get_parent().get_parent().get_parent() as Control
	check(row is HBoxContainer and row.get_combined_minimum_size().x <= 1600.0, "mech bay columns still fit 1600 px (min %d)" % int(row.get_combined_minimum_size().x))
	check((g.check_row as Control).get_combined_minimum_size().x <= 800.0, "pre-deploy strip fits the centre column (min %d)" % int(g.check_row.get_combined_minimum_size().x))
	check(g.stake_label.get_parent() == g.deploy_reason.get_parent(), "the At stake line moved onto the reason row")
	var ps: Control = PilotScreenScript.new()
	add_child(ps)
	await _frames(2)
	small = small_text(ps)
	check(small.is_empty(), "no Pilot screen text below %d px %s" % [UiFont.MIN_SIZE, str(small.slice(0, 8))])
	ps.queue_free()

	# Blocked LINK IN: lose the weapons.
	for slot in ["weapon_l", "weapon_r"]:
		var uid := String(GameState.equipped.get(slot, ""))
		if uid != "":
			GameState.remove_part(uid)
	g.refresh_all()
	await _frames(1)
	check(g.deploy_button.disabled, "no weapon: LINK IN is disabled")
	g.message_label.text = "Fitted Rusty Claw."
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = g.deploy_button.size * 0.5
	g.deploy_button.gui_input.emit(click)
	await _frames(2)
	var weapon_pill: Button = g.check_pills["weapon"]
	check(weapon_pill.modulate != Color.WHITE, "click on blocked LINK IN flashes the red Weapon pill (modulate %s)" % str(weapon_pill.modulate))
	var core_pill: Button = g.check_pills["core"]
	check(core_pill.modulate == Color.WHITE, "green pills don't flash")
	check(String(g.message_label.text).begins_with("Build can't deploy yet") and String(g.message_label.text).containsn("weapon"),
		"message bar echoes the reason: %s" % g.message_label.text)
	var red: Array = g.flash_blocked()
	check(red.size() == 1 and red[0] == weapon_pill, "flash_blocked returns just the red pills")
	await get_tree().create_timer(1.0).timeout
	check(weapon_pill.modulate == Color.WHITE, "the flash ends and the pill returns to normal")
	# An enabled button's click doesn't trigger the flash path.
	GameState.new_game()
	g.refresh_all()
	await _frames(1)
	g.message_label.text = "unchanged"
	g._on_deploy_gui_input(click)
	check(not g.deploy_button.disabled and g.message_label.text == "unchanged", "a ready LINK IN doesn't flash or nag")
	g.queue_free()
	await _frames(2)


func _test_salvage_esc() -> void:
	print("-- SCREEN-9: Esc closes the Salvage Bay")
	var layer := CanvasLayer.new()
	add_child(layer)
	var bay := SalvageBay.new()
	var closed := [false]
	bay.closed.connect(func() -> void: closed[0] = true)
	layer.add_child(bay)
	await _frames(2)
	var small := small_text(bay)
	check(small.is_empty(), "no Salvage Bay text below %d px %s" % [UiFont.MIN_SIZE, str(small.slice(0, 8))])
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.physical_keycode = KEY_ESCAPE
	esc.pressed = true
	get_viewport().push_input(esc)
	await _frames(2)
	check(closed[0] and not is_instance_valid(bay), "Esc closes and frees the Salvage Bay")
	check(not PauseMenu.is_open, "the pause menu did not open on top")
	layer.queue_free()


func _test_hub_walk_hint() -> void:
	print("-- SCREEN-8: walk hint hides in hub close-ups")
	HubState.profile["created"] = true
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(10)
	check(hub.walk_hint != null and hub.walk_hint.visible, "walking: the WASD walk hint shows")
	hub.focus_view(self, Hub.view(Vector3(0, 1, 32), Vector3(0, 1, 30)), "Click your circle to bet   Esc: leave", Callable(), 0.0)
	await _frames(2)
	check(not hub.walk_hint.visible and hub.hint_label.visible, "close-up: the walk hint hides, the venue hint shows")
	hub.end_focus(0.0)
	await _frames(2)
	check(hub.walk_hint.visible and not hub.hint_label.visible, "leaving the close-up brings the walk hint back")
	hub.queue_free()
	await _frames(2)
