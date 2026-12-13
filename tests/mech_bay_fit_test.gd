extends Node
## Mech bay screen fit (C1-C3) and the Recall Tag picker (C7):
##   - the project stretches the canvas (canvas_items + expand), so every
##     screen lays out on at least 1600x900 virtual pixels at any window size
##   - the message bar is full width (no more "Fit" / "Re" / "Tie")
##   - the pre-deploy checklist says why LINK IN is blocked, next to it
##   - Recall Tags clip onto slots; a Red Yard death keeps the picked parts
##     first, an empty/junk pick wastes no tag, and the pick is saved
## Run headless:  godot --headless --path . res://tests/mech_bay_fit_test.tscn

const GarageScript := preload("res://scripts/garage/garage.gd")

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
	GameState.save_path = "user://test_fit_save.json"
	HubState.save_path = "user://test_fit_hub.json"
	LootVault.save_path = "user://test_fit_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	GameState.set_deploy_map(MapDB.default_map())
	_test_stretch()
	await _test_garage_fit()
	_test_recall_logic()
	await _test_recall_ui()
	await _test_playtest2()
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		if FileAccess.file_exists(p):
			SafeSave.remove_all(p)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_stretch() -> void:
	print("-- C1 stretch mode")
	check(String(ProjectSettings.get_setting("display/window/stretch/mode")) == "canvas_items", "window/stretch/mode = canvas_items")
	check(String(ProjectSettings.get_setting("display/window/stretch/aspect")) == "expand", "window/stretch/aspect = expand")
	check(is_equal_approx(UiScale.factor(Vector2(1600, 900)), 1.0) and is_equal_approx(UiScale.factor(Vector2(1600, 1000)), 1.0), "scaled menu frames don't double-scale on the stretched canvas")


func _garage() -> Node:
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(3)
	return g


func _test_garage_fit() -> void:
	print("-- C2/C3 message bar and pre-deploy checklist")
	var g := await _garage()
	var bar: Label = g.message_label
	check(bar.get_parent() is PanelContainer and bar.get_parent().get_parent() != g.mode_buttons["build"].get_parent(), "message bar is its own strip, not squeezed into the top bar")
	check(g.mode_buttons["build"].get_parent() is HFlowContainer, "top bar wraps onto a second row when space runs out")
	check(g.check_row != null and g.check_pills.size() == g.CHECKS.size(), "checklist strip sits above LINK IN with one pill per requirement")
	var jn := g.find_child("JunkNote", true, false) as Label
	check(jn != null and jn.text.contains("Junkyard bot: half XP") and String(g.junk_button.tooltip_text).contains("half XP"), "C41: checklist and the junk button say the Junkyard bot earns half XP")
	check(not g.deploy_button.disabled and String(g.deploy_reason.text).contains("Ready"), "starter build: checklist all green, Ready to link in")
	var all_ok := true
	for k in g.check_pills:
		if (g.check_pills[k] as Button).visible and String((g.check_pills[k] as Button).text).begins_with("✗"):
			all_ok = false
	check(all_ok, "starter build: no red pills")
	# Lose the chassis and legs, like a Red Yard death.
	for slot in ["chassis", "legs"]:
		GameState.remove_part(String(GameState.equipped[slot]))
	g.refresh_all()
	check(g.deploy_button.disabled, "no chassis/legs: LINK IN disabled")
	check(String(g.check_pills["chassis"].text).begins_with("✗") and String(g.check_pills["legs"].text).begins_with("✗"), "chassis and locomotion pills turn red")
	check(String(g.check_pills["core"].text).begins_with("✓"), "core pill stays green")
	check(String(g.deploy_reason.text).contains("fit a chassis") and String(g.deploy_reason.text).contains("fit locomotion"), "reason next to the button: %s" % g.deploy_reason.text)
	check(String(g.deploy_button.text).contains("fix 2 items"), "button says what's wrong: %s" % g.deploy_button.text)
	g.check_pills["legs"].emit_signal("pressed")
	check(g.selected_slot == "legs", "clicking a red pill selects the slot that fixes it")
	g._on_deploy()
	check(String(bar.text).contains("No chassis fitted"), "pressing LINK IN anyway explains in the message bar: %s" % bar.text)
	g.queue_free()
	await _frames(2)
	GameState.new_game()


func _test_recall_logic() -> void:
	print("-- C7 Recall Tag rules")
	GameState.new_game()
	LootVault.new_game()
	var mid := GameState.current_deploy_map()
	var free := int(MapDB.death_rules(mid, "red").get("recall_tags", 0))
	check(free == 1 and GameState.recall_capacity() == 1, "Red Yard gives 1 free Recall Tag (capacity %d)" % GameState.recall_capacity())
	# Make the chassis the highest-tier part, so the auto pick would take it.
	var hull := ""
	for id in PartDB.parts:
		var p := PartDB.get_part(String(id))
		if String(p.get("slot", "")) == "chassis" and int(p.get("tier", 0)) >= 2 and not bool(p.get("junk", false)):
			hull = String(id)
			break
	var uid := GameState.add_part(hull, 1.0)
	GameState.equip("chassis", uid)
	var auto := RunGuard.death_losses(mid, "red", GameState.loadout)["lost"] as Array
	check(not auto.any(func(c: Dictionary) -> bool: return c["slot"] == "chassis"), "no pick: the tag keeps the best part (%s)" % hull)
	check(GameState.toggle_recall("weapon_r") == "", "clip a tag onto the right arm")
	check(GameState.toggle_recall("core") != "", "a second tag is refused with only 1 tag")
	var picked := RunGuard.death_losses(mid, "red", GameState.loadout)["lost"] as Array
	check(not picked.any(func(c: Dictionary) -> bool: return c["slot"] == "weapon_r"), "picked: the right arm is kept")
	check(picked.any(func(c: Dictionary) -> bool: return c["slot"] == "chassis"), "picked: the better chassis is lost instead")
	check(RunGuard.risk_line(mid, "red").contains("(Right arm)") or RunGuard.risk_line(mid, "red").contains("(Right Arm)"), "gate risk line names the tagged slot: %s" % RunGuard.risk_line(mid, "red"))
	# Saved and loaded.
	GameState.save_game()
	GameState.recall_slots = []
	GameState.load_game()
	check(GameState.recall_slots == ["weapon_r"], "the pick is saved with the pilot")
	# A spare tag from the Quartermaster adds a second clip.
	LootVault.add_item("recall_tag", 1)
	check(GameState.recall_capacity() == 2 and GameState.toggle_recall("core") == "", "a spare tag allows a second clip")
	var two := RunGuard.death_losses(mid, "red", GameState.loadout)
	check(not (two["lost"] as Array).any(func(c: Dictionary) -> bool: return c["slot"] in ["weapon_r", "core"]), "both picked parts are kept")
	check(int(two["spare_used"]) == 1 and LootVault.item_count("recall_tag") == 0, "the spare tag is used up")
	# An emptied pick doesn't waste the tag.
	GameState.recall_slots = ["weapon_l"]
	GameState.equip("weapon_l", "")
	var lost_empty := MapDB.equipped_losses({"lose_equipped": true, "recall_tags": 1}, GameState.loadout, GameState.active_recall_slots())
	check(not lost_empty.any(func(c: Dictionary) -> bool: return c["slot"] == "chassis"), "a tag on an empty slot falls back to the best part")
	GameState.recall_slots = ["weapon_l"]
	check(GameState.toggle_recall("weapon_r") == "" and GameState.recall_slots == ["weapon_r"], "a dead clip (empty slot) doesn't block a new clip, and is pruned")
	GameState.recall_slots = ["weapon_l"]
	check(GameState.toggle_recall("weapon_l") == "", "unclipping works")
	check(GameState.toggle_recall("weapon_l") != "", "can't clip a tag to an empty slot")
	# Junk deploys and Outer Yard deaths ignore tags.
	check((RunGuard.death_losses(mid, "outer", GameState.loadout)["lost"] as Array).is_empty(), "Outer Yard death loses no equipped parts, tags or not")


func _test_playtest2() -> void:
	print("-- playtest 2 follow-ups")
	# SCREEN-1: UI scale can't go above 1.0 (it would shrink the 1600x900 canvas).
	var old_scale: Variant = Settings.values.get("ui_scale", 1.0)
	Settings.values["ui_scale"] = 1.5
	check(is_equal_approx(float(Settings.get_value("ui_scale")), 1.0), "a saved 150% UI scale is clamped to 100%")
	Settings.values["ui_scale"] = old_scale
	check(Settings.UI_SCALE_MAX <= 1.0, "UI scale slider tops out at 100%")
	# NEWBIE-1: worn parts warn on the checklist, and a broke pilot gets a free patch.
	GameState.new_game()
	LootVault.new_game()
	var g := await _garage()
	for inst in GameState.equipped_instances().values():
		inst["condition"] = 0.0
	GameState.scrap = 5
	g.refresh_all()
	var cp: Button = g.check_pills["condition"]
	check(String(cp.text).begins_with("!") and String(cp.text).contains("0%"), "worn parts: Condition pill warns: %s" % cp.text)
	check(not g.deploy_button.disabled, "worn parts warn but don't block LINK IN")
	check(not String(g.deploy_reason.text).begins_with("Ready to link in") and String(g.deploy_reason.text).contains("worn"), "reason no longer says plain Ready: %s" % g.deploy_reason.text)
	check(String(cp.tooltip_text).contains("FREE FIELD PATCH"), "tooltip points to the free field patch")
	check(g.deploy_reason.mouse_filter == Control.MOUSE_FILTER_STOP, "reason label takes the mouse so its tooltip shows (SCREEN-2)")
	cp.emit_signal("pressed")
	check(g.mode == "workshop", "clicking the Condition pill opens the Workshop repairs")
	check(Workshop.field_patch_block() == "", "broke pilot with 0% parts can use the free field patch")
	check(Workshop.field_patch() == "", "field patch applies")
	var all_half := true
	for inst in GameState.equipped_instances().values():
		if Workshop.is_upgradable(inst) and not is_equal_approx(float(inst["condition"]), Workshop.FIELD_PATCH_LEVEL):
			all_half = false
	check(all_half and GameState.scrap == 5, "every fitted part is at 50%, no Scrap spent")
	check(Workshop.field_patch_block() != "", "nothing left below 50%: patch not offered again")
	for inst in GameState.equipped_instances().values():
		inst["condition"] = 0.1
	GameState.scrap = 99999
	check(Workshop.field_patch_block() != "", "a pilot who can afford repairs pays for them")
	g.set_mode("build")
	# SCREEN-3: no core counts once, not also as power over budget.
	GameState.equip("core", "")
	g.refresh_all()
	check(String(g.check_pills["power"].text).begins_with("✓") and String(g.deploy_button.text).contains("fix 1 item"), "no core: one item to fix, power pill not double-counted (%s)" % g.deploy_button.text)
	# SCREEN-6: switching mode or filter from code lights exactly one button.
	g.set_mode("build")
	g.set_mode("workshop")
	g.set_mode("build")
	var lit_modes: Array = g.mode_buttons.keys().filter(func(k: String) -> bool: return (g.mode_buttons[k] as Button).button_pressed)
	check(lit_modes == ["build"], "only BUILD is lit after build > workshop > build (%s)" % str(lit_modes))
	var sp = g.stash_panel
	sp.set_type_filter("weapon")
	sp.set_type_filter("core")
	var lit_f: Array = sp.filter_buttons.keys().filter(func(k: String) -> bool: return (sp.filter_buttons[k] as Button).button_pressed)
	check(lit_f == ["core"], "only the last stash filter is lit (%s)" % str(lit_f))
	g.queue_free()
	await _frames(2)
	# TAGBJ-2: a tag on an arm follows its weapon when you swap arms.
	GameState.new_game()
	LootVault.new_game()
	GameState.toggle_recall("weapon_r")
	GameState.swap_arms()
	check(GameState.recall_slots == ["weapon_l"], "swap arms moves the Recall Tag with the weapon")
	# TAGBJ-1: LAST RUN names what the Recall Tag saved.
	var saved_id := String(GameState.loadout["weapon_l"])
	var lost := RunGuard.death_losses(GameState.current_deploy_map(), "red", GameState.loadout)["lost"] as Array
	GameState.finish_run(false, [], 0, false, lost, "Red Yard")
	check(String(GameState.last_report).contains("Recall Tag saved: %s (Left arm)" % PartDB.part_name(saved_id)), "LAST RUN names the saved part: %s" % GameState.last_report)


func _test_recall_ui() -> void:
	print("-- C7 Recall Tag in the mech bay")
	GameState.new_game()
	LootVault.new_game()
	var g := await _garage()
	var row: Control = g.slot_rows["weapon_r"]
	var tag: Button = row.get("_tag")
	check(tag != null and tag.visible and tag.text == "TAG", "each fitted slot has a TAG clip")
	tag.emit_signal("pressed")
	check(GameState.recall_slots == ["weapon_r"], "clicking TAG clips the Recall Tag")
	check(String(g.message_label.text).contains("Recall Tag clipped to"), "message bar confirms: %s" % g.message_label.text)
	check(String(g.recall_pill.text).contains("RECALL 1/1"), "checklist shows the tag: %s" % g.recall_pill.text)
	await _frames(2)
	check(g.bay.get("_tag_nodes").size() == 1, "a physical tag hangs on the robot in the bay")
	(g.slot_rows["core"] as Control).get("_tag").emit_signal("pressed")
	check(GameState.recall_slots == ["weapon_r"] and String(g.message_label.text).contains("already clipped on"), "a second clip with one tag is refused: %s" % g.message_label.text)
	# A clip with no tag left (spare used up) must not look protected.
	GameState.recall_slots = ["core", "weapon_r"]
	g.refresh_all()
	check(not String(tag.tooltip_text).contains("keeps this part") and String(tag.tooltip_text).contains("NOT protected"), "a clip beyond the tag count doesn't promise protection")
	GameState.recall_slots = ["weapon_r"]
	g.refresh_all()
	tag.emit_signal("pressed")
	check(GameState.recall_slots.is_empty() and String(g.recall_pill.text).contains("best part"), "unclip: tags go back to keeping your best part")
	await _frames(2)
	check(g.bay.get("_tag_nodes").is_empty(), "the tag comes off the robot")
	g.queue_free()
	await _frames(2)
