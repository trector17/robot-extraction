extends RefCounted
## Guided first run (C22): the chain link -> loot -> extract -> crack ->
## sell -> home, its save, the FIRST SHIFT board, the holo-marker targets,
## the PA prompt right after registering, the in-run text and the permanent
## NEXT UNLOCK line.


static func run(t: Node, hub: Hub) -> void:
	var m: Node3D = hub.module("first_run")
	t.check(m != null, "first-run module loaded")
	if m == null:
		return
	hub.end_focus(0.0)
	# Save what the rest of the suite relies on.
	var flags0: Dictionary = HubState.flags.duplicate(true)
	var stats0: Dictionary = HubState.stats.duplicate(true)
	var profile0: Dictionary = HubState.profile.duplicate(true)
	var runs0 := GameState.runs
	var extracts0 := GameState.extracts
	var vault0: Array = LootVault.vault.duplicate(true)
	var xp0: Dictionary = Progression.to_dict()
	var fame0 := int(HubState.fame)

	# ------------------------------------------------------ fresh pilot
	HomeBase.debug_reset()
	HubState.flags.erase(FirstRun.FLAG)
	for k in ["crates_opened", "parts_sold", "valuables_sold", "collectibles_sold"]:
		HubState.stats.erase(k)
	GameState.runs = 0
	GameState.extracts = 0
	GameState.active_run = {}
	LootVault.vault = []
	Progression.reset()
	t.check(FirstRun.current() == "link" and FirstRun.done_count() == 0, "a new pilot starts the chain at 'link in'")
	m.call("refresh")
	var bt := String(m.call("board_text"))
	t.check(bt.contains("FIRST SHIFT") and bt.contains(">>  Build your bot, then link in") and bt.contains("0 / 6"), "board shows the checklist with link-in as the step to do now")
	t.check(bt.contains("NOW:  Sit in the glowing LINK POD"), "board says where to go now")
	t.check(bt.contains("NEXT UNLOCK:  Smelter Row map: 2 more extractions"), "board shows the next unlock (Smelter Row after 2 extractions)")
	m.call("_place_markers")
	var mk: Node3D = m.get("marker")
	t.check(mk.visible and String(m.get("marker_target")) == "pod", "holo-marker shows for the first step")
	t.check(hub.zone_at(mk.global_position) == "pilot_bay" and String((m.get("marker_tag") as Label3D).text) == "MECH BAY: SIT HERE", "marker stands at a pod in the Pilot Bay, tagged MECH BAY: SIT HERE")
	var bay: Node3D = hub.module("pilot_bay")
	var near_free := false
	for p in bay.call("free_pods"):
		if (p as Node3D).global_position.distance_to(mk.global_position) < 1.0:
			near_free = true
	t.check(near_free, "marker is over a FREE pod")
	t.check(not (m.get("door_marker") as Node3D).visible, "no door marker while the target is in the bay")

	# --------------------------------------- registering prompts a pod
	(m.get("pa_said") as Array).clear()
	HubState.profile["created"] = false
	HubState.set_profile({"created": true})
	HubState.profile_changed.emit()
	await t.frames(2)
	t.check(String(hub.announce_label.text) == "GO BUILD YOUR ROBOT: SIT IN THE GLOWING POD" and hub.announce_label.modulate.a > 0.5, "right after registering: a big GO BUILD YOUR ROBOT call")
	t.check(bool(HubState.flags[FirstRun.FLAG].get("intro", false)), "the intro is saved so it plays once")
	for i in 120:
		if not (m.get("pa_said") as Array).is_empty():
			break
		await t.frames(1)
	var said: Array = m.get("pa_said")
	t.check(not said.is_empty() and String(said[0]).contains("mech bay"), "the bay PA sends you to the mech bay")
	hub.announce_label.modulate.a = 0.0
	HubState.profile_changed.emit()
	await t.frames(2)
	t.check(hub.announce_label.modulate.a < 0.5, "later profile edits (mirror) don't replay the intro")
	m.call("_refresh_goal")
	var gp: PanelContainer = m.get("goal_panel")
	t.check(gp.visible and (m.get("goal_route") as Label).text.contains("MECH BAY") and (m.get("goal_route") as Label).text.contains("BUILD") and (m.get("goal_route") as Label).text.contains("DEPLOY"), "an always-on strip shows the route: MECH BAY > BUILD > DEPLOY")
	t.check((m.get("goal_text") as Label).text.contains("MECH BAY") and (m.get("goal_text") as Label).text.contains("LINK IN"), "the strip says what to do in plain words")

	# --------------------------------------------------- run steps
	GameState.active_run = {"map": "rustfield"}
	t.check(FirstRun.current() == "loot", "linking in (a run started) completes step 1")
	t.check(FirstRun.run_text(FirstRun.current()).begins_with("FIRST SHIFT 2/6") and FirstRun.run_text("loot").contains("press E"), "in-run HUD text: loot a wreck or container")
	var pilot := PlayerRobot.new()
	LootVault.run_items.clear()
	t.check(not FirstRun.has_looted(pilot), "empty cargo and no run items: not looted yet")
	LootVault.run_items["valuable_test"] = 1
	t.check(FirstRun.has_looted(pilot), "a valuable in LootVault.run_items alone counts as looting")
	LootVault.run_items.clear()
	pilot.cargo_scrap = 5
	t.check(FirstRun.has_looted(pilot), "scrap in the cargo counts as looting")
	pilot.free()
	GameState.active_run = {}
	GameState.runs = 1
	t.check(FirstRun.mark("loot") and FirstRun.current() == "extract", "looting (marked by the HUD) moves on to extract")
	t.check(FirstRun.run_text("extract").contains("EXTRACT beacon"), "in-run HUD text: extract at a green beacon")
	HubState.load_game()
	t.check(FirstRun.is_marked("loot") and FirstRun.current() == "extract", "loot mark survives save and load")
	GameState.extracts = 1
	t.check(FirstRun.current() == "crack", "an extraction moves on to crack a crate")
	m.call("_place_markers")
	t.check(String(m.get("marker_target")) == "pod" and FirstRun.hub_text("crack").contains("Haul a locked crate"), "no crate in the vault: marker stays on the pods, board says to haul one home")
	LootVault.vault = [{"uid": "c_fr", "tier": 1}]
	m.call("_place_markers")
	var counter: Node3D = bay.get("counter")
	t.check(String(m.get("marker_target")) == "counter" and mk.global_position.distance_to(counter.global_position) < 2.0, "with a crate in the vault the marker moves to the crate counter")
	t.check(String((m.get("marker_tag") as Label3D).text) == "CRACK CRATES HERE", "counter marker tag")
	HubState.stats["crates_opened"] = 1
	t.check(FirstRun.current() == "sell", "cracking a crate moves on to sell")
	hub.pilot.global_position = Hub.BAY_SPAWN
	await t.frames(2)
	m.call("_place_markers")
	t.check(String(m.get("marker_target")) == "gearhead" and hub.zone_at(mk.global_position) == "vendors", "sell: marker stands outside Gearhead's on Vendor Row")
	var dm: Node3D = m.get("door_marker")
	t.check(dm.visible and String((m.get("door_tag") as Label3D).text).contains("GEARHEAD"), "inside the bay a door marker points out to Gearhead's")
	HubState.stats["parts_sold"] = 1
	t.check(FirstRun.current() == "home", "selling a part moves on to the home lot")
	t.check(FirstRun.hub_text("home").contains("Reach pilot Lv %d" % HomeBase.unlock_level()), "below Lv 5 the board says to level up first")
	m.call("_place_markers")
	t.check(String(m.get("marker_target")) == "pod", "below Lv 5 the marker points back to the pods")
	Progression.award_xp(Progression.xp_for_level(HomeBase.unlock_level()))
	m.call("_place_markers")
	t.check(String(m.get("marker_target")) == "kiosk" and FirstRun.hub_text("home").contains("HOME PIPE kiosk"), "at Lv 5 the marker moves to the HOME PIPE kiosk")

	# ------------------------------------------------ PA on step change
	said.clear()
	m.set("last_step", "crack")
	m.set("_refresh_t", 0.0)
	for i in 90:
		if not said.is_empty():
			break
		await t.frames(1)
	t.check(not said.is_empty() and String(said[0]).contains("home lots"), "the PA reads out a new step when it changes")

	# -------------------------------------------------- chain complete
	HomeBase.debug_unlock_all()
	t.check(FirstRun.complete(), "buying a home lot completes the chain")
	m.call("refresh")
	bt = String(m.call("board_text"))
	t.check(bt.contains("SHIFT DONE") and bt.contains("NEXT UNLOCK:  ") and not bt.contains("NOW:"), "board keeps a permanent NEXT UNLOCK line once done")
	t.check(FirstRun.run_text("").begins_with("NEXT UNLOCK"), "in-run HUD shows NEXT UNLOCK once done")
	m.call("_place_markers")
	t.check(not mk.visible, "no holo-marker once the chain is done")
	# C65 ladder: Smelter Row is open at 5 extractions, Static Docks is not.
	GameState.extracts = 5
	t.check(GameState.map_unlocked("smelter_row") and not GameState.map_unlocked("static_docks"), "5 extractions open Smelter Row but not the Docks")
	t.check(FirstRun.next_unlock().begins_with("Static Docks map:") and not FirstRun.next_unlock().contains("Smelter Row"), "next unlock names the next locked rung, not an open map: %s" % FirstRun.next_unlock())
	# Meet every rung's rules (data/maps.json map ladder).
	GameState.extracts = 24
	HubState.fame = FameRank.threshold(3)
	Progression.xp = Progression.xp_for_level(18)
	HubState.stats["extracts_smelter_row"] = 3
	HubState.stats["extracts_static_docks"] = 3
	HubState.stats["boss_kills_static_docks"] = 1
	HubState.stats["extracts_the_crucible"] = 3     # biomes: The Underworks rung
	HubState.stats["extracts_the_underworks"] = 3   # biomes: Selene Breakers rung
	HubState.stats["boss_kills_the_underworks"] = 1
	var all_open := true
	for mid in MapDB.map_ids():
		all_open = all_open and GameState.map_unlocked(String(mid))
	t.check(all_open, "every ladder rung open once its rules are met")
	t.check(not FirstRun.next_unlock().contains(" map:"), "next unlock moves past maps once they are open: %s" % FirstRun.next_unlock())
	HubState.fame = fame0

	# ------------------------------------------------ older saves
	HomeBase.debug_reset()
	HubState.flags[FirstRun.FLAG] = {"done": []}
	GameState.extracts = 3
	HubState.stats.erase("crates_opened")
	HubState.stats.erase("parts_sold")
	t.check(FirstRun.current() == "crack" and FirstRun.is_done("loot") and FirstRun.is_done("link"), "an older save with extractions starts at crack (earlier steps follow)")
	FirstRun.sync()
	t.check(FirstRun.is_marked("extract") and FirstRun.is_marked("link"), "sync saves the steps the counters already show")

	# ---------------------------------------------------- read board
	m.call("read")
	await t.frames(2)
	t.check(hub.is_focused() and hub.focus_owner == m, "E on the floor plate pans up to the FIRST SHIFT board")
	hub.end_focus(0.0)

	# Restore.
	HubState.flags = flags0
	HubState.stats = stats0
	HubState.profile = profile0
	GameState.runs = runs0
	GameState.extracts = extracts0
	LootVault.vault = vault0
	Progression.from_dict(xp0)
	HubState.save_game()
	HomeBase.debug_unlock_all()
	m.call("refresh")
