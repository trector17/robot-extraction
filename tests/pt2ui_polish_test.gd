extends Node
## Playtest 2 LOW UI polish (SCREEN-5, TAGBJ-4, TAGBJ-11, TAGBJ-12):
##   - the red Power pill points at the hungriest part when no stash core
##     covers the draw, and at the cores when one does
##   - a Recall Tag clip left on an emptied slot says so (not "no tag left"),
##     and removing the part mentions the clip
##   - the spare Recall Tag item text matches the pickable clips
##   - the Build column shows a "Budgets & stats below" pill while clipped
## Run headless:  godot --headless --path . res://tests/pt2ui_polish_test.tscn

const GarageScript := preload("res://scripts/garage/garage.gd")
const Logic := preload("res://scripts/garage/garage_logic.gd")
const SlotRow := preload("res://scripts/garage/slot_row.gd")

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
	print("== Playtest 2 LOW UI polish ==")
	GameState.save_path = "user://pt2ui_test_save.json"
	HubState.save_path = "user://pt2ui_test_hub.json"
	LootVault.save_path = "user://pt2ui_test_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	GameState.set_deploy_map(MapDB.default_map())
	await _test_power_pill()
	await _test_empty_clip()
	_test_item_text()
	await _test_build_more()
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		if FileAccess.file_exists(p):
			SafeSave.remove_all(p)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _garage() -> Node:
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(3)
	return g


func _fit(slot: String, id: String) -> String:
	var uid := GameState.add_part(id)
	GameState.equip(slot, uid, false, false)
	return uid


func _test_power_pill() -> void:
	print("-- SCREEN-5: Power pill guidance")
	check(String(Logic.power_fix()["slot"]) == "core", "power within budget: the pill still means the core")
	# Two Ion Lasers on the starter Battery Core, no other core owned.
	_fit("weapon_l", "ion_laser")
	_fit("weapon_r", "ion_laser")
	var s := Logic.current_stats()
	check(float(s["power_draw"]) > float(s["power_output"]), "two Ion Lasers overload the Battery Core (%d / %d)" % [int(s["power_draw"]), int(s["power_output"])])
	var fix := Logic.power_fix()
	check(String(fix["slot"]) in ["weapon_l", "weapon_r"] and String(fix.get("name", "")) == "Ion Laser", "no bigger core owned: the fix points at an Ion Laser arm (%s)" % str(fix))
	GameState.add_part("junk_cell")
	check(String(Logic.power_fix()["slot"]) != "core", "a smaller spare core doesn't count as a fix")

	var g := await _garage()
	(g.check_pills["power"] as Button).pressed.emit()
	await _frames(2)
	check(String(g.selected_slot) in ["weapon_l", "weapon_r"], "clicking the red Power pill selects the hungry arm (%s)" % g.selected_slot)
	var msg := String(g.message_label.text)
	check(msg.contains("Ion Laser") and msg.contains("lighter part"), "message bar says which part to swap (%s)" % msg)
	(g.check_pills["power"] as Button).pressed.emit()
	await _frames(2)
	check(String(g.selected_slot) in ["weapon_l", "weapon_r"], "a second click keeps the slot selected")

	var reactor := GameState.add_part("reactor_core")
	var t := int(PartDB.get_part("reactor_core").get("tier", 0))
	var usable := not HomeBase.is_tier_locked(t) or HomeBase.can_jury_rig(t)
	if usable:
		check(String(Logic.power_fix()["slot"]) == "core", "a stash Reactor Core covers the draw: the pill goes to the cores")
		(g.check_pills["power"] as Button).pressed.emit()
		await _frames(2)
		check(g.selected_slot == "core", "pill click selects the core slot when a bigger core is owned")
	else:
		check(String(Logic.power_fix()["slot"]) != "core", "a tier-locked Reactor Core can't be fitted, so it isn't offered")
	GameState.remove_part(reactor)
	# A spare Reactor Core stored inside a stashed chassis hold counts too.
	if usable:
		check(String(Logic.power_fix()["slot"]) != "core", "with the Reactor Core gone the pill points at an arm again")
		var hull_uid := GameState.add_part("light_frame")
		var spare := GameState.remove_part(GameState.add_part("reactor_core"))
		var perr := Holds.put(GameState.get_instance(hull_uid), {"kind": "part", "id": "reactor_core", "ref": spare, "size": InvItems.part_size("reactor_core")})
		check(perr == "", "Reactor Core stored in a stashed chassis hold (%s)" % perr)
		check(String(Logic.power_fix()["slot"]) == "core", "a Reactor Core inside a chassis hold covers the draw: the pill goes to the cores")
		GameState.remove_part(hull_uid)
	g.queue_free()
	await _frames(2)
	# Back to the starter arms for the next tests.
	GameState.new_game()


func _test_empty_clip() -> void:
	print("-- TAGBJ-4: clip on an emptied slot")
	var g := await _garage()
	check(g.toggle_recall("weapon_r") == "", "tag the right arm")
	check(g.unequip_slot("weapon_r") == "", "remove the right-arm weapon")
	check(String(g.message_label.text).contains("Recall Tag clip stays"), "removal message mentions the clip that stays (%s)" % g.message_label.text)
	g.refresh_all()
	await _frames(2)
	var row: Node = g.slot_rows["weapon_r"]
	var tag: Button = row.get("_tag")
	check(tag.visible, "the clip still shows on the empty row")
	check(tag.tooltip_text == SlotRow.EMPTY_CLIP_TIP and not tag.tooltip_text.contains("No Recall Tag left"), "empty-slot clip has its own tooltip, not 'no tag left'")
	check(not tag.tooltip_text.contains("Quartermaster"), "it doesn't send you to buy a spare")
	g.toggle_recall("weapon_r")
	g.queue_free()
	await _frames(2)
	GameState.new_game()


func _test_item_text() -> void:
	print("-- TAGBJ-11: spare Recall Tag text")
	var f := FileAccess.open("res://data/loot.json", FileAccess.READ)
	var d: Dictionary = JSON.parse_string(f.get_as_text())
	var desc := String(d["items"]["recall_tag"]["desc"])
	check(not desc.contains("automatically"), "item text no longer says spares are used automatically")
	check(desc.contains("clip"), "item text points at the TAG clips (%s)" % desc)


func _test_build_more() -> void:
	print("-- TAGBJ-12: Build column 'more below' pill")
	get_window().size = Vector2i(1280, 720)  # headless starts at 64x64 (a 1600x1600 canvas)
	await _frames(2)
	var g := await _garage()
	await _frames(4)
	var more: Button = g.build_more
	var sc: ScrollContainer = g.build_scroll
	var bar := sc.get_v_scroll_bar()
	var clipped := bar.max_value - bar.page > 24.0
	check(more != null and more.visible == clipped, "pill shows exactly when the column is clipped (clipped=%s, visible=%s)" % [clipped, more.visible])
	if clipped:
		more.pressed.emit()
		await _frames(3)
		check(not more.visible, "clicking it scrolls to the bottom and the pill hides")
		sc.scroll_vertical = 0
		await _frames(3)
		check(more.visible, "scrolling back up brings it back")
	g.queue_free()
	await _frames(2)
