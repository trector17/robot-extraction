extends Node
## Playtest 1 LOW (polish) fixes:
##   - Grammar: no "the The Crucible" / "a Arc Cutter" in crate and tool lines
##   - Tools tab leads with charges ("51 charges (17 tools)")
##   - Pilot Bay frame plaque says Mk I adds tier 3 only
##   - pause subtitle says "PAUSED" outside a run (no link to pause)
##   - GADGETS button warns when the belt is empty
##   - stash header drops a stale "Fitting:" when the filter changes
##   - loadout rename: Esc / no edit keeps a long name whole
##   - reset save also resets paint and saved loadouts
##   - RATING tile explains itself
##   - casino cashier: ALL asks once, a 0-Credit stack is refused with a line
##   - Red Yard: no DROP ZONE COVER line; indoor crates sit off the wall
## Run headless:  godot --headless --path . res://tests/pt1_polish_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const BayData := preload("res://scripts/home/bay/bay_data.gd")
const SalvageBayScript := preload("res://scripts/loot/salvage_bay.gd")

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
	GameState.save_path = "user://pt1_polish_save.json"
	Customize.save_path = "user://pt1_polish_custom.json"
	HubState.save_path = "user://pt1_polish_hub.json"
	GameState.new_game()

	# --- Grammar
	check(Grammar.a_("Arc Cutter") == "an Arc Cutter", "a_: an Arc Cutter")
	check(Grammar.a_("Steel Crate") == "a Steel Crate", "a_: a Steel Crate")
	check(Grammar.a_("Encrypted Crate", true) == "An Encrypted Crate", "a_: capitalised An")
	check(Grammar.the_("The Crucible") == "the Crucible", "the_: no double article (%s)" % Grammar.the_("The Crucible"))
	check(Grammar.the_("Red Yard") == "the Red Yard", "the_: the Red Yard")
	var credits0 := LootVault.credits()
	LootVault.change("credits", -credits0, "test")
	var r: Dictionary = LootVault.buy_tool("arc_cutter")
	check(not bool(r["ok"]) and String(r["msg"]).contains("for an Arc Cutter"), "buy line reads 'an Arc Cutter' (%s)" % r["msg"])
	LootVault.change("credits", credits0, "test")

	# --- Tools tab
	check(SalvageBayScript.owned_tools_text(17, 51) == "51 charges (17 tools)", "tools: charges first")
	check(SalvageBayScript.owned_tools_text(1, 1) == "1 charge (1 tool)", "tools: singular")
	check(SalvageBayScript.owned_tools_text(0, 0) == "Not owned", "tools: none owned")

	# --- Pilot Bay frame plaque
	var sub := BayData.frame_plaque_sub()
	check(sub.begins_with("Tier 3:") and sub.contains("Mk I") and sub.contains("4+: upgrade"), "frame plaque says Mk I adds tier 3 only (%s)" % sub)

	# --- Pause subtitle outside a run
	PauseMenu._refresh_profile()
	check(PauseMenu._sub != null and PauseMenu._sub.text.begins_with("PAUSED"), "pause subtitle outside a run: %s" % (PauseMenu._sub.text if PauseMenu._sub else "?"))

	# --- Customize.new_game (reset save)
	Customize.set_paint(RobotPaint.default_paint())
	Customize.save_loadout(0)
	var p := Customize.robot_paint.duplicate(true)
	p["primary"] = "#123456"
	p["scheme"] = "custom"
	Customize.set_paint(p)
	Customize.new_game()
	var any_saved := false
	for i in Customize.LOADOUT_SLOTS:
		any_saved = any_saved or not Customize.get_loadout(i).is_empty()
	check(not any_saved and Customize.robot_paint == RobotPaint.default_paint(), "reset: no saved loadouts, factory paint")

	# --- Garage: belt button, stash header, rename, RATING tile
	GadgetStock.new_game()
	var g: Node = load("res://scripts/garage/garage.gd").new()
	add_child(g)
	await _frames(2)
	var gb := g.find_child("GadgetsButton", true, false) as Button
	check(gb != null and gb.text == "GADGETS", "belt loaded: plain GADGETS button")
	GameState.gadget_belt = GadgetStock.empty_belt()
	GadgetBeltPanel.refresh_button(gb)
	check(gb.text == "GADGETS: EMPTY" and gb.tooltip_text.contains("empty"), "empty belt: the button says so")
	GadgetStock.grant_starters()

	var sp: Node = g.stash_panel
	g.set("selected_slot", "legs")
	sp.call("refresh")
	check(String(sp.hint_l.text).begins_with("Fitting:"), "slot picked: stash header says Fitting")
	sp.call("set_type_filter", "weapon")
	check(String(g.get("selected_slot")) == "" and String(sp.hint_l.text) == "", "filter change clears the stale Fitting header (%s)" % sp.hint_l.text)

	var long_name := "Brawler Hull · Scrap Rifle + Buzz Saw + Extra"
	Customize.save_loadout(0, long_name)
	var lp: Node = g.loadout_panel
	lp.call("_start_rename", 0)
	var edit: LineEdit = lp._rename_edit
	check(edit != null and edit.text == long_name, "rename box holds the whole long name")
	edit.text = "Typed but cancelled"
	var esc := InputEventAction.new()
	esc.action = "ui_cancel"
	esc.pressed = true
	edit.gui_input.emit(esc)
	await _frames(1)
	check(String(Customize.get_loadout(0).get("name", "")) == long_name, "Esc cancels the rename (%s)" % Customize.get_loadout(0).get("name", ""))
	lp.call("_start_rename", 0)
	edit = lp._rename_edit
	edit.release_focus()
	edit.focus_exited.emit()
	await _frames(1)
	check(String(Customize.get_loadout(0).get("name", "")) == long_name, "closing without an edit keeps the long name whole")
	Customize.clear_loadout(0)

	var rating_tip := ""
	for pc in g.stats_panel.find_children("*", "PanelContainer", true, false):
		if (pc as Control).tooltip_text.begins_with("Build rating"):
			rating_tip = (pc as Control).tooltip_text
	check(rating_tip.contains("tier") and rating_tip.contains("stars"), "RATING tile has a tooltip")
	g.queue_free()
	await _frames(2)

	# --- Casino cashier
	check(CasinoCashier.payout_for(1) == 0 and CasinoCashier.min_cashout() == 2, "1 Chip pays 0 after the fee; 2 is the minimum")
	var cash := CasinoCashier.new()
	HubState.chips = 5
	var cr0 := HubState.credits
	check(cash.cash_out(1) == 0 and HubState.chips == 5 and cash.last_line.contains("worth nothing"), "1 Chip is refused with a line, not swallowed")
	check(cash.cash_out(-1) == 0 and HubState.chips == 5 and cash.last_line.contains("again"), "ALL asks to confirm first")
	cash.free()
	HubState.chips = 0
	HubState.credits = cr0

	# --- Deploy world: DROP ZONE COVER, crate spots off the wall
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	for i in 10:
		await get_tree().physics_frame
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	w.safe_timer = 20.0
	w.player_zone = "outer"
	check(w._objective_text().contains("DROP ZONE COVER"), "outer yard: drop zone cover line shows")
	w.player_zone = "red"
	check(not w._objective_text().contains("DROP ZONE COVER"), "red yard: no drop zone cover line")
	w.player_zone = "outer"
	var red: Dictionary = MapDB.zone(w.map_id, "red")
	var b: Dictionary = red.get("bounds", {})
	var near_wall := 0
	var indoor := 0
	if b.has("z"):
		var rr := Rect2(float(b["x"][0]), float(b["z"][0]), float(b["x"][1]) - float(b["x"][0]), float(b["z"][1]) - float(b["z"][0])).grow(-5.9)
		for c in w.world_info.get("crate_spots", []):
			if bool(c.get("indoor", false)):
				indoor += 1
				var cp: Vector3 = c["pos"]
				if not rr.has_point(Vector2(cp.x, cp.z)):
					near_wall += 1
	check(near_wall == 0, "indoor Red Yard crates sit 6 m+ inside the wall (%d indoor)" % indoor)
	w.queue_free()
	await _frames(5)

	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
