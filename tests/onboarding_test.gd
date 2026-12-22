extends Node
## New-player onboarding (Onboarding, scripts/progression/onboarding.gd): a fresh
## CAREER pilot sees only BUILD and a short first training, the minimal first-raid
## HUD, a lean registry and wallet; each raid opens more tabs, each tab keeps its
## lesson; saves that already raided, Free Play and skipped training keep it all.
## Run headless:  godot --headless --path . res://tests/onboarding_test.tscn

const GarageScript := preload("res://scripts/garage/garage.gd")
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var fails := 0
var passes := 0


func check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
		print("  PASS  ", what)
	else:
		fails += 1
		printerr("  FAIL  ", what)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _fresh() -> void:
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.flags.erase(Onboarding.FLAG)


func _run() -> void:
	print("== Onboarding test ==")
	var old_paths := [GameState.save_path, HubState.save_path, LootVault.save_path]
	GameState.save_path = "user://onb_t_save.json"
	HubState.save_path = "user://onb_t_hub.json"
	LootVault.save_path = "user://onb_t_loot.json"
	var old_profile: String = SaveProfile._active
	SaveProfile._active = SaveProfile.REAL

	# ---- stages
	_fresh()
	check(Onboarding.stage() == 0, "fresh career pilot starts at stage 0")
	check(Onboarding.tab_unlocked("build") and not Onboarding.tab_unlocked("workshop") and not Onboarding.tab_unlocked("pilot"), "stage 0: only BUILD")
	check(Onboarding.unlock_note("workshop") == "after your first raid" and Onboarding.unlock_note("gadgets") == "after your second raid", "unlock notes")
	check(Onboarding.first_raid(), "first_raid() before any raid")
	GameState.runs = 1
	check(Onboarding.stage() == 1 and Onboarding.tab_unlocked("workshop") and Onboarding.tab_unlocked("inventory") and Onboarding.tab_unlocked("salvage") and not Onboarding.tab_unlocked("gadgets"), "stage 1 after the first raid")
	check(not Onboarding.first_raid(), "no longer the first raid")
	GameState.runs = 2
	check(Onboarding.stage() == 2 and Onboarding.tab_unlocked("pilot") and Onboarding.tab_unlocked("paint") and Onboarding.tab_unlocked("gadgets"), "stage 2 after the second raid opens everything")

	_fresh()
	GameState.runs = 3
	check(Onboarding.everything_open(), "a save that had already raided keeps every tab")
	GameState.runs = 0
	check(Onboarding.everything_open(), "...and stays open (flag saved)")

	_fresh()
	Training.skip()
	check(Onboarding.everything_open(), "skipping training opens everything")

	SaveProfile._active = SaveProfile.PLAYTEST
	_fresh()
	check(Onboarding.everything_open() and Onboarding.tab_unlocked("pilot"), "Free Play (playtest profile) is never gated")
	SaveProfile._active = SaveProfile.REAL

	# ---- training: short core first, the rest as tabs unlock
	_fresh()
	check(Training.available_ids() == Training.CORE, "stage 0 trains only the CORE missions")
	check(Training.CORE.size() == 6, "core training is 6 steps")
	check(Training.current() == "purpose" and Training.shown_count() == 6, "starts on WHY YOU'RE HERE, 1 of 6")
	for id in Training.CORE:
		check(Training.ids().has(id), "core mission exists: " + id)
	for id in ["purpose", "slot", "fit", "budget", "budget_fix"]:
		Training.mark(id)
	check(Training.current() == "link", "core ends on LINK IN")
	GameState.runs = 1
	check(Training.is_done("link"), "LINK IN done after a raid")
	var groups := {}
	for id in Training.available_ids():
		groups[Training.group(id)] = true
	check(groups.has("WORKSHOP") and groups.has("INVENTORY") and groups.has("SALVAGE BAY") and not groups.has("GADGETS") and not groups.has("PILOT") and not groups.has("PAINT"), "stage 1 adds BUILD extras, WORKSHOP, INVENTORY, SALVAGE BAY")
	check(Training.current() == "hover", "next lesson after the first raid is the stats hover")
	GameState.runs = 2
	var all_groups := {}
	for id in Training.available_ids():
		all_groups[Training.group(id)] = true
	check(all_groups.has("GADGETS") and all_groups.has("PILOT") and all_groups.has("PAINT"), "stage 2 adds PAINT, GADGETS, PILOT: every tab is still taught")
	check(Training.available_ids().size() == Training.count(), "all 26 missions available at stage 2")

	# A pilot who linked in without the core steps does not get them after the raid.
	_fresh()
	Training.current()   # a new pilot's training state is set up at runs 0 (no legacy migration later)
	GameState.runs = 1
	check(Training.is_done("purpose") and Training.is_done("slot") and Training.current() == "hover", "skipped core steps are not replayed after a raid")

	# ---- mech bay
	_fresh()
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(6)
	check((g.get("mode_buttons") as Dictionary)["build"].visible, "BUILD tab visible")
	var hidden_ok := true
	for k in ["workshop", "paint", "inventory", "salvage", "gadgets", "pilot"]:
		if (g.get("mode_buttons") as Dictionary)[k].visible:
			hidden_ok = false
	check(hidden_ok, "other tabs hidden at stage 0")
	check(not (g.get("missions_button") as Button).visible, "MISSIONS hidden at stage 0")
	check(not (g.get("loadout_panel") as Control).visible and not (g.get("map_button") as Control).visible, "saved loadouts and map button hidden at stage 0")
	check((g.get("deploy_button") as Button).visible, "LINK IN stays")
	check(not (g.get("stats_panel") as Control).tile_grid.visible, "stat tiles hidden at stage 0 (budget bars stay)")
	check(not (g.get("bag_pill") as Control).visible and not (g.get("streak_pill") as Control).visible and not (g.get("recall_pill") as Control).visible, "bag, streak and recall pills hidden at stage 0")
	g.call("set_mode", "workshop")
	check(String(g.get("mode")) == "build", "a locked tab can't be opened (stays on BUILD)")
	GameState.runs = 1
	g.call("refresh_all")
	await _frames(2)
	check((g.get("mode_buttons") as Dictionary)["workshop"].visible and (g.get("missions_button") as Button).visible and (g.get("loadout_panel") as Control).visible, "after a raid WORKSHOP, MISSIONS and loadouts show")
	check((g.get("stats_panel") as Control).tile_grid.visible and (g.get("recall_pill") as Control).visible, "after a raid the stat tiles and pills show")
	check(not (g.get("mode_buttons") as Dictionary)["gadgets"].visible, "GADGETS still hidden after one raid")
	g.call("set_mode", "workshop")
	check(String(g.get("mode")) == "workshop", "WORKSHOP opens at stage 1")
	g.queue_free()
	await _frames(3)

	# Skipping training opens the tabs at once.
	_fresh()
	var g3: Node = GarageScript.new()
	add_child(g3)
	await _frames(6)
	var c3: TrainingCoach = g3.get_node("TrainingCoach")
	check(not (g3.get("mode_buttons") as Dictionary)["workshop"].visible, "WORKSHOP hidden before skipping")
	c3.skip_button.pressed.emit()
	c3.skip_button.pressed.emit()
	await _frames(2)
	check((g3.get("mode_buttons") as Dictionary)["workshop"].visible and (g3.get("mode_buttons") as Dictionary)["pilot"].visible, "Skip training shows every tab immediately")
	g3.queue_free()
	await _frames(3)

	# ---- first-raid HUD
	_fresh()
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	var w: DeployWorld = DeployWorldScript.new()
	w.set_meta("seed", 1222)
	add_child(w)
	await _frames(12)
	check(w.hud.minimal, "first raid uses the minimal HUD")
	check(w.hud.get_node_or_null("GadgetBeltWidget") == null and w.hud.get_node_or_null("AbilityWidget") == null, "no gadget belt or ability box in the first raid")
	check(not w.hud.heat_box.visible, "heat bar hidden until heat appears")
	w.player.heat = 20.0
	await _frames(4)
	check(w.hud.heat_box.visible, "heat bar shows once there is heat")
	w.queue_free()
	await _frames(5)
	GameState.runs = 1
	var w2: DeployWorld = DeployWorldScript.new()
	w2.set_meta("seed", 1223)
	add_child(w2)
	await _frames(12)
	check(not w2.hud.minimal and w2.hud.get_node_or_null("GadgetBeltWidget") != null and w2.hud.get_node_or_null("AbilityWidget") != null, "second raid has the full HUD")
	check(w2.hud.heat_box.visible, "heat bar always on after the first raid")
	w2.queue_free()
	await _frames(5)

	# ---- registry
	var creator := PlazaPilotCreator.new()
	add_child(creator)
	creator.setup("", true)
	await _frames(2)
	check(creator.more_button != null and creator.more_button.visible, "lean registry has a More options button")
	var full := PlazaPilotCreator.new()
	add_child(full)
	full.setup("", false)
	check(full.more_button == null, "the full creator has no fold")
	creator._show_more()
	check(not creator.more_button.visible, "More options reveals the rest")
	creator.queue_free()
	full.queue_free()

	SaveProfile._active = old_profile
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(p)
	GameState.save_path = old_paths[0]
	HubState.save_path = old_paths[1]
	LootVault.save_path = old_paths[2]
	print("== %d passed, %d failed ==" % [passes, fails])
	get_tree().quit(1 if fails > 0 else 0)


func _ready() -> void:
	_run.call_deferred()
