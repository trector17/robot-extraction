extends RefCounted
## Home quarters stations (scripts/home/stations/*, scripts/home/decor/*):
## every station builds at level > 0 and shows a blueprint at 0; workbench
## crate opening with a picked tool; bunk rest bonus; intel once per day /
## run; fabricator once per day; planner decor + theme persistence.


static func _wait(t: Node, cond: Callable, max_frames: int = 400) -> bool:
	for i in max_frames:
		if cond.call():
			return true
		await t.frames(1)
	return bool(cond.call())


static func run(t: Node, hub: Hub) -> void:
	var room := hub.get_node_or_null("BaseRoom") as HubBaseRoom
	t.check(room != null and room.quarters != null, "quarters built in the Base")
	if room == null or room.quarters == null:
		return
	var q := room.quarters
	hub.end_focus(0.0)
	var flags0: Dictionary = HubState.flags.duplicate(true)
	var stats0: Dictionary = HubState.stats.duplicate(true)
	var vault0: Array = LootVault.vault.duplicate(true)
	var tools0: Dictionary = LootVault.tools.duplicate(true)
	var slots0 := LootVault.vault_slots
	var gadgets0: Dictionary = GameState.gadgets.duplicate(true)
	var vault_path0 := LootVault.save_path
	var scrap0 := GameState.scrap
	var credits0 := HubState.credits
	LootVault.save_path = "user://hub_test_loot.json"
	HomeWorkbench.time_scale = 0.0
	HomeBunk.time_scale = 0.0
	HomeFabricator.time_scale = 0.0

	# ------------------------------------------------ build / blueprint
	var ids: Array[String] = ["workbench", "bed", "intel_table", "fabricator", "planner"]
	for id in ids:
		var s := q.slot(id)
		t.check(s != null and s.level > 0 and not s.blueprint.visible and q.station(id) != null, "%s station is built at level %d" % [id, HomeBase.station_level(id)])
		t.check(s != null and s.content.find_children("*", "HubInteractable", true, false).size() >= 1, "%s station has a walk-up E prompt" % id)
	HomeBase.ignore_level = true
	(HomeBase.state()["stations"] as Dictionary)["intel_table"] = 0
	HomeBase.save()
	await t.frames(2)
	var it_slot := q.slot("intel_table")
	t.check(it_slot.blueprint.visible and it_slot.content.get_child_count() == 0 or it_slot.content.get_children().all(func(c: Node) -> bool: return c.is_queued_for_deletion()),
		"intel table shows a blueprint at level 0")
	HubState.credits += 10000
	GameState.scrap += 1000
	t.check(it_slot.try_build() == "" and HomeBase.station_level("intel_table") == 1, "building from the blueprint works")
	await t.frames(2)
	t.check(not it_slot.blueprint.visible and q.station("intel_table") is HomeIntelTable, "the real intel table replaces the blueprint")
	HomeBase.ignore_level = false

	# ---------------------------------------------------------- workbench
	var wb := q.station("workbench") as HomeWorkbench
	t.check(wb != null, "workbench station exists")
	LootVault.vault_slots = 8
	LootVault.vault.clear()
	LootVault.tools.clear()
	LootVault.add_crate(1)
	LootVault.add_crate(2)
	LootVault.add_tool("pry_bar")
	LootVault.add_tool("arc_cutter")
	wb.start()
	await t.frames(2)
	t.check(hub.focus_owner == wb, "workbench focuses")
	t.check(wb.crate_clicks.size() == 2, "both vault crates sit on the rack (%d)" % wb.crate_clicks.size())
	t.check(wb.tool_clicks.has("pry_bar") and wb.tool_clicks.has("arc_cutter") and not wb.tool_clicks.has("null_key"), "only tools with charges hang on the pegboard as models")
	wb.crate_clicks[1].click()
	t.check(wb.phase == "loaded" and wb.vice_index == 1 and wb._vice_tier() == 2, "clicking a crate puts it in the vice")
	var r0 := wb.use_tool("pry_bar")
	t.check(not bool(r0.get("ok", true)) and LootVault.vault.size() == 2 and LootVault.tool_charges("pry_bar") == 5, "a too-weak tool doesn't open the crate or spend a charge")
	var arc0 := LootVault.tool_charges("arc_cutter")
	var stash0 := LootVault.stash_part_ids().size()
	var cred0 := HubState.credits
	wb.tool_clicks["arc_cutter"].click()
	t.check(bool(wb.last_result.get("ok", false)), "the arc cutter opens the steel crate: %s" % String(wb.last_result.get("msg", "")))
	t.check(LootVault.tool_charges("arc_cutter") == arc0 - 1 and LootVault.vault.size() == 1, "opening spends one charge and removes the crate")
	t.check(LootVault.stash_part_ids().size() > stash0 or HubState.credits > cred0, "the loot is banked (parts / credits)")
	t.check(await _wait(t, func() -> bool: return wb.loot_root.get_child_count() >= 1, 30), "loot pops out onto the bench mat")
	# Picking the tool that fits the crate tier uses that tool and keeps the others (Tyler 12/19: tools are exact-tier).
	LootVault.add_crate(2)
	var pry0 := LootVault.tool_charges("pry_bar")
	var arc1 := LootVault.tool_charges("arc_cutter")
	var r1 := HomeWorkbench.open_with(LootVault.vault.size() - 1, "arc_cutter")
	t.check(bool(r1.get("ok", false)) and LootVault.tool_charges("arc_cutter") == arc1 - 1 and LootVault.tool_charges("pry_bar") == pry0,
		"open_with uses the tool you pick and keeps the others")
	hub.end_focus(0.0)
	t.check(wb.phase == "idle" and wb.loot_root.get_child_count() == 0 or wb.loot_root.get_children().all(func(c: Node) -> bool: return c.is_queued_for_deletion()), "leaving clears the bench")

	# -------------------------------------------------- bench side project
	t.check(room.bench.visible, "the pocket-drone corner sits on the built workbench")

	# --------------------------------------------------------------- bunk
	var bunk := q.station("bed") as HomeBunk
	HomeBase.state()["rested"] = false
	bunk.refresh()
	bunk.lie_down()
	t.check(bunk.sleeping and hub.focus_owner == bunk, "lying down takes the pillow camera")
	t.check(await _wait(t, func() -> bool: return HomeBase.is_rested(), 200), "sleeping arms the rested bonus")
	t.check(not bunk.sleeping and led_green(bunk), "the bunk LED shows RESTED")
	await t.frames(2)
	hub.end_focus(0.0)
	bunk.lie_down()
	t.check(not bunk.sleeping, "can't sleep again while rested (no stacking)")
	var m := HomeBase.take_rested_bonus()
	t.check(m > 1.0 and not HomeBase.is_rested() and is_equal_approx(m, 1.0 + HomeBase.station_value("bed", "xp_bonus")), "a run takes the bonus (x%.2f) once" % m)
	t.check(HomeBase.take_rested_bonus() == 1.0, "the bonus doesn't apply twice")
	bunk.refresh()
	t.check(not led_green(bunk), "LED goes back once the bonus is used")
	# Esc mid-sleep: no bonus.
	bunk.lie_down()
	HomeBunk.time_scale = 1.0
	if bunk.sleeping:
		hub.end_focus(0.0)
	t.check(not HomeBase.is_rested() and not bunk.sleeping, "getting up early (Esc) gives no bonus")
	HomeBunk.time_scale = 0.0

	# -------------------------------------------------------- intel table
	HomeBase.state().erase("intel")
	var a := HomeIntelTable.ensure_intel("2026-01-01", 5)
	var b := HomeIntelTable.ensure_intel("2026-01-01", 5)
	t.check(not a.is_empty() and a == b, "intel is made once per day/run")
	t.check(HomeBase.state()["intel"] == a and (a["crate_pos"] as Array).size() == 2 and String(a["weather"]) != "", "intel stored in HomeBase.state()['intel'] with weather + crate_pos")
	t.check(HomeIntelTable.patterns_for(String(a["map"])).has(String(a["weather"])), "forecast is a real weather pattern for the map")
	var c := HomeIntelTable.ensure_intel("2026-01-02", 5)
	t.check(String(c["day"]) == "2026-01-02", "a new day makes new intel")
	var d := HomeIntelTable.ensure_intel("2026-01-02", 6)
	t.check(int(d["run"]) == 6, "a finished run makes new intel")
	var tbl := q.station("intel_table") as HomeIntelTable
	tbl.refresh()
	t.check(tbl.crate_marker != null and tbl.crate_click != null and tbl.weather_click != null, "holo map shows the marked crate and the forecast")
	tbl.start()
	await t.frames(2)
	t.check(hub.focus_owner == tbl, "intel table focuses")
	hub.end_focus(0.0)

	# ---------------------------------------------------------- fabricator
	var fab := q.station("fabricator") as HomeFabricator
	var fab_lv := HomeBase.station_level("fabricator")
	(HomeBase.state()["stations"] as Dictionary)["fabricator"] = 1  # Mk I: one print a day
	HomeBase.state()["fab_day"] = ""
	HomeBase.state()["fab_tray"] = ""
	fab.refresh()
	var day := HomeKit.today()
	var owned0 := GadgetStock.owned("patch_nanites")
	fab.start()
	await t.frames(2)
	t.check(hub.focus_owner == fab, "fabricator focuses")
	fab.button_clicks[0].click()
	t.check(HomeFabricator.tray() == "patch_nanites" and String(HomeBase.state()["fab_day"]) == day, "a screen button prints today's supply into the tray")
	t.check(fab.item_node != null and fab.item_click != null, "the printed item sits in the tray")
	t.check(fab.choose("cryo_flask") != "", "only one print a day")
	fab.item_click.click()
	t.check(GadgetStock.owned("patch_nanites") == owned0 + 1 and HomeFabricator.tray() == "", "clicking the tray item collects it into the gadget stash")
	t.check(HomeFabricator.print_block_reason(day) != "" and HomeFabricator.print_block_reason("2099-01-01") == "", "next print unlocks the next day")
	t.check(HomeFabricator.start_print("cryo_flask", "2099-01-01") == "" and HomeFabricator.collect() == "cryo_flask", "a new day prints again")
	# C43: Fabricator Mk II prints twice a day.
	(HomeBase.state()["stations"] as Dictionary)["fabricator"] = 2
	var two := HomeFabricator.start_print("cryo_flask", "2099-01-02") == "" and HomeFabricator.collect() == "cryo_flask"
	two = two and HomeFabricator.print_block_reason("2099-01-02") == "" and HomeFabricator.start_print("patch_nanites", "2099-01-02") == "" and HomeFabricator.collect() == "patch_nanites"
	t.check(HomeFabricator.prints_per_day() == 2 and two and HomeFabricator.print_block_reason("2099-01-02") != "", "Fabricator Mk II prints twice a day, then waits for tomorrow")
	(HomeBase.state()["stations"] as Dictionary)["fabricator"] = fab_lv
	hub.end_focus(0.0)

	# ------------------------------------------------------------- planner
	var pl := q.station("planner") as HomePlanner
	var dec := q.decor
	pl.start()
	await t.frames(2)
	t.check(hub.focus_owner == pl and pl.planning, "planner takes the overhead camera")
	t.check(pl.marker_clicks.size() == HomeDecor.SOCKETS.size(), "every decor socket shows a marker (%d)" % pl.marker_clicks.size())
	HomeBase.set_decor("rug_center", "")
	var before := (dec.roots["rug_center"] as Node3D).get_child(0)
	(pl.marker_clicks["rug_center"] as HubClickable).click()
	var now := HomeDecor.item("rug_center")
	t.check(now == HomeDecorItems.OPTIONS["rug"][1] and HomeBase.decor("rug_center") == now, "clicking a socket cycles its item and saves it")
	var item_node := (dec.roots["rug_center"] as Node3D).get_child(0)
	t.check(item_node != before and String(item_node.get_meta("opt", "")) == now and item_node.get_child_count() > 0, "the decor item is rebuilt in the room")
	(pl.marker_clicks["rug_center"] as HubClickable).click(MOUSE_BUTTON_RIGHT)
	t.check(HomeDecor.item("rug_center") == "", "right-click cycles back (to empty)")
	var navy := -1
	for i in pl.swatch_clicks.size():
		if String(pl.swatch_clicks[i].payload) == "navy":
			navy = i
	t.check(navy >= 0, "wall swatches are shown")
	if navy >= 0:
		pl.swatch_clicks[navy].click()
	t.check(HomeBase.theme("wall") == "navy", "a wall swatch sets the theme")
	t.check(not dec._wall_mats.is_empty() and dec._wall_mats[0].albedo_color.is_equal_approx(HomeDecor.WALL_COLORS["navy"]), "the Base walls are recoloured")
	HomeDecor.set_floor("sand")
	t.check(not dec._floor_mats.is_empty() and dec._floor_mats[0].albedo_color.is_equal_approx(HomeDecor.FLOOR_COLORS["sand"]), "the floor is recoloured")
	HubState.save_game()
	HubState.load_game()
	t.check(HomeBase.theme("wall") == "navy" and HomeBase.theme("floor") == "sand", "theme survives save + load")
	hub.end_focus(0.0)
	await t.frames(2)
	t.check(not pl.planning and pl.markers == null, "leaving the planner hides the markers")

	# Restore.
	HomeWorkbench.time_scale = 1.0
	HomeBunk.time_scale = 1.0
	HomeFabricator.time_scale = 1.0
	HubState.flags = flags0
	HubState.stats = stats0
	LootVault.vault = vault0
	LootVault.tools = tools0
	LootVault.vault_slots = slots0
	GameState.gadgets = gadgets0
	GameState.scrap = scrap0
	HubState.credits = credits0
	LootVault.save_path = vault_path0
	HomeBase.debug_unlock_all()
	dec.refresh()
	await t.frames(2)


static func led_green(b: HomeBunk) -> bool:
	return b.led_mat.emission.g > 0.8 and b.led_mat.emission.r < 0.5
