extends RefCounted
## Home hangar tests: the four hangar stations (Robot Assembly, Robot
## Storage, Repair Dock, Recycler) appear when built and show blueprints
## when not; the assembly upgrade plaque raises the part tier cap (a tier-4
## part can't be fitted at Mk I but can at Mk II) and OPEN STASH equips
## parts at home; storage store / make active / clear round trip (tier-capped
## parts skipped); repair math (capped, unequipped only); recycler payout
## with the bonus and refusal of equipped parts. Restores a full base after.


static func _part_of_tier(tier: int) -> String:
	var ids: Array = PartDB.parts.keys()
	ids.sort()
	for id in ids:
		var p: Dictionary = PartDB.parts[id]
		if int(p.get("tier", 0)) == tier and String(p.get("slot", "")) == "weapon" and not PartDB.is_boss_only(String(id)) \
				and not PartDB.is_junk(String(id)) and not bool(p.get("companion_only", false)):
			return String(id)
	return ""


static func _station(hangar: HomeHangar, id: String) -> Node:
	var s := hangar.slot(id)
	if s == null:
		return null
	for c in s.content.get_children():
		if not c.is_queued_for_deletion():
			return c
	return null


static func _fund() -> void:
	HubState.change("credits", 100000, "test_fund")
	GameState.scrap += 20000


static func run(t: Node, hub: Hub) -> void:
	var room := hub.get_node_or_null("BaseRoom") as HubBaseRoom
	var hangar: HomeHangar = room.hangar if room else null
	t.check(hangar != null, "hangar wing built")
	if hangar == null:
		return
	hub.end_focus(0.0)
	# Snapshot everything we touch.
	var inv0: Array = GameState.inventory.duplicate(true)
	var eq0: Dictionary = GameState.equipped.duplicate()
	var next0 := GameState.next_uid
	var scrap0 := GameState.scrap
	var credits0 := HubState.credits
	var stats0: Dictionary = HubState.stats.duplicate(true)
	var cust_path0 := Customize.save_path
	var cust0: Array = Customize.loadouts.duplicate(true)
	var paint0: Dictionary = Customize.robot_paint.duplicate(true)
	var ignore0 := HomeBase.ignore_level
	Customize.save_path = "user://hub_test_custom.json"

	# ------------------------------------------------ built at full level
	for id in ["assembly", "storage", "repair_dock", "recycler"]:
		var s := hangar.slot(id)
		t.check(s != null and s.level > 0 and not s.blueprint.visible and _station(hangar, id) != null, "%s station is built in the hangar" % id)
	var asm := _station(hangar, "assembly") as HomeAssembly
	t.check(asm != null and asm.mark == 3 and asm.arms.size() == 6 and asm.halo != null, "Mk III assembly: six arms and a halo ring")
	t.check(asm != null and asm.robot_root.get_child_count() > 0, "assembly shows your current robot")
	var sto := _station(hangar, "storage") as HomeStorage
	t.check(sto != null and HomeStorage.bay_count() == mini(6, Customize.LOADOUT_SLOTS), "storage at max level uses %d bays" % HomeStorage.bay_count())

	# ------------------------------------------------ blueprints at level 0
	HomeBase.debug_reset()
	HomeBase.ignore_level = true
	_fund()
	t.check(HomeBase.unlock() == "", "test pilot buys a fresh home lot")
	await t.frames(2)
	for id in ["storage", "repair_dock", "recycler"]:
		var s := hangar.slot(id)
		t.check(s.blueprint.visible and _station(hangar, id) == null, "%s shows a blueprint until built" % id)
	asm = _station(hangar, "assembly") as HomeAssembly
	t.check(asm != null and asm.mark == 1 and asm.arms.size() == 2, "lot comes with a Mk I assembly (two arms)")
	t.check(asm != null and asm.mark_label.text.contains("MK I"), "mark plate reads MK I")
	t.check(HomeBase.max_part_tier() == 3, "Mk I fits up to tier 3")

	# ------------------------------------------------ tier gate + upgrade
	var t4 := _part_of_tier(4)
	t.check(t4 != "", "found a tier-4 weapon (%s)" % t4)
	var u4 := GameState.add_part(t4)
	var old_wl := String(GameState.equipped.get("weapon_l", ""))
	t.check(GameState.equip("weapon_l", u4) != "", "a tier-4 part can't be fitted at Mk I")
	t.check(asm.plaque != null and asm.plaque.tooltip.begins_with("Upgrade"), "assembly has an upgrade plaque")
	t.check((asm.plaque.payload as Label3D).text.contains("MK II") and (asm.plaque.payload as Label3D).text.contains("tier 5") and (asm.plaque.payload as Label3D).text.contains("pilot Lv 12"), "plaque shows next mark, tier, cost and level gate")
	var arms1 := asm.arms.size()
	asm.plaque.click()
	await t.frames(2)
	t.check(HomeBase.station_level("assembly") == 2 and HomeBase.max_part_tier() == PartDB.TIER_LEGENDARY, "clicking the plaque builds Mk II (tier 5)")
	asm = _station(hangar, "assembly") as HomeAssembly
	t.check(asm != null and asm.mark == 2 and asm.arms.size() > arms1, "Mk II gantry has more arms")
	t.check(GameState.equip("weapon_l", u4) == "", "the tier-4 part fits at Mk II")
	# Save -> reload keeps a fitted tier-4 part (the tier gate must not run
	# while GameState re-fits a save, before home progress is known).
	GameState.save_game()
	GameState.load_game()
	t.check(String(GameState.equipped.get("weapon_l", "")) == u4, "a fitted tier-4 part survives save and reload")
	GameState.equip("weapon_l", old_wl)
	# A loadout with a part above the assembly tier reports it as blocked.
	var lv_keep := HomeBase.station_level("assembly")
	(HomeBase.state()["stations"] as Dictionary)["assembly"] = 1
	var saved0: Variant = Customize.loadouts[0]
	Customize.loadouts[0] = {"name": "Hot", "ids": {"weapon_l": t4}, "equipped": {"weapon_l": u4}, "paint": {}}
	var ar := Customize.apply_loadout(0, false)
	t.check((ar.get("blocked", []) as Array).size() == 1 and String(GameState.equipped.get("weapon_l", "")) == old_wl, "apply_loadout reports a tier-blocked part and keeps the fitted one")
	Customize.loadouts[0] = saved0
	(HomeBase.state()["stations"] as Dictionary)["assembly"] = lv_keep
	GameState.remove_part(u4)

	# ------------------------------------------------ shared stash at home
	var reqs: Array = []
	var on_req := func(scene: String) -> void: reqs.append(scene)
	GameState.scene_change_requested.connect(on_req)
	var swap_uid := GameState.add_part(t4)
	hub.pilot.global_position = asm.global_position + Vector3(3.4, 0, 0)
	await t.frames(2)
	asm.interact.trigger()
	await t.frames(2)
	t.check(hub.is_focused() and hub.focus_owner == asm, "E at the assembly focuses the robot")
	asm.open_button.click()
	await t.frames(2)
	var screen := hub.current_panel as InventoryScreen
	t.check(screen != null and not screen.is_run() and not hub.pilot.controls_enabled, "OPEN STASH shows the shared inventory at home")
	t.check(reqs.is_empty(), "opening the stash stays in the hangar")
	if screen != null:
		t.check(screen.entry(swap_uid).get("id") == t4 and screen.find_children("*", "MapCard", true, false).is_empty(), "home stash shows the same stored part without deployment controls")
		t.check(screen.equip_key(swap_uid, "weapon_l") == "" and GameState.equipped["weapon_l"] == swap_uid, "equipping from home updates the active robot")
		t.check(old_wl == "" or not screen.entry(old_wl).is_empty(), "the replaced part goes back to the shared stash")
		GameState.load_game()
		t.check(GameState.equipped["weapon_l"] == swap_uid, "home equipment swap survives a save reload")
		screen.close()
	await t.frames(2)
	t.check(not hub.is_panel_open() and not hub.is_focused() and hub.pilot.controls_enabled, "closing the stash returns control to the pilot in the hangar")
	# ------------------------------------------------ full mech bay at home
	reqs.clear()
	asm.interact.trigger()
	await t.frames(2)
	t.check(asm.mech_button != null and asm.robot_click != null, "home assembly has a MECH BAY button and a clickable robot")
	asm.mech_button.click()
	await t.frames(2)
	t.check(reqs == ["garage"], "home assembly opens the full mech bay (same garage as the public frame)")
	t.check(not hub.is_focused() and not hub.is_panel_open(), "opening the mech bay from home ends the assembly focus")
	t.check(HomeBase.max_part_tier() == maxi(HomeBase.bay_max_tier(), int(HomeBase.level_def("assembly", HomeBase.station_level("assembly")).get("max_tier", 0))), "home mech bay part cap follows the assembly mark")
	t.check(HomeBase.is_unlocked() and hub.zone_at(Hub.spawn_point()) == "base", "unplugging from the home mech bay lands in your Base")
	reqs.clear()
	asm.interact.trigger()
	await t.frames(2)
	var ev := InputEventAction.new()
	ev.action = "interact"
	ev.pressed = true
	asm._unhandled_input(ev)
	await t.frames(2)
	t.check(reqs == ["garage"], "E while focused on the home assembly opens the mech bay")
	GameState.scene_change_requested.disconnect(on_req)
	GameState.equip("weapon_l", old_wl)
	GameState.remove_part(swap_uid)

	# ------------------------------------------------ storage
	t.check(hangar.slot("storage").try_build() == "", "storage built from its blueprint")
	await t.frames(2)
	sto = _station(hangar, "storage") as HomeStorage
	t.check(sto != null and HomeStorage.bay_count() == 2, "storage Lv 1 has 2 bays")
	t.check(sto != null and String(sto.pods[2]["state"]) == "locked", "bays above the level are closed shutters")
	for i in Customize.LOADOUT_SLOTS:
		Customize.loadouts[i] = {}
	sto.refresh_all()
	t.check((sto.pods[0]["empty_label"] as Label3D).visible and (sto.pods[0]["empty_label"] as Label3D).text.contains("STORE CURRENT BUILD"), "empty bay reads EMPTY - STORE CURRENT BUILD")
	sto.start(0)
	await t.frames(2)
	t.check(hub.focus_owner == sto, "E at a pod focuses the storage lineup")
	(sto.pods[0]["click"] as HubClickable).click()
	await t.frames(1)
	t.check(sto.is_open(0) and (sto.pods[0]["bar"] as Node3D).visible, "clicking a pod opens it and shows its buttons")
	var lo_a: Dictionary = GameState.loadout.duplicate()
	var eq_a: Dictionary = GameState.equipped.duplicate()
	(sto.pods[0]["buttons"]["store"]["click"] as HubClickable).click()
	var e0 := Customize.get_loadout(0)
	t.check(not e0.is_empty() and String((e0["ids"] as Dictionary).get("chassis", "")) == String(lo_a.get("chassis", "")), "STORE CURRENT saves your robot into the bay")
	var robot_in_pod := false
	for c in (sto.pods[0]["turn"] as Node3D).get_children():
		if c.name == "Robot":
			robot_in_pod = true
	t.check(robot_in_pod, "the stored robot stands in its pod")
	# Change the active robot through the stash, keeping this saved bay open.
	var t1 := _part_of_tier(1)
	var u1 := GameState.add_part(t1)
	hub.move_focus(sto.view_xform(0), 0.0)
	await t.frames(2)
	var bay_view := hub.focus_cam.global_transform
	var stash_button := sto.pods[0]["buttons"]["stash"]["click"] as HubClickable
	var stash_point := hub.focus_cam.unproject_position(stash_button.global_position)
	t.check(hub.pick_clickable(stash_point).get("clickable") == stash_button, "OPEN STASH is clickable from the bay camera")
	stash_button.click()
	await t.frames(2)
	var bay_screen := hub.current_panel as InventoryScreen
	t.check(bay_screen != null and not bay_screen.is_run() and bay_screen.entry(u1).get("id") == t1, "Robot Storage shows the shared stash")
	t.check(hub.focus_owner == sto and sto.is_open(0) and hub.pick_clickable(stash_point).is_empty(), "stash keeps the bay open and blocks clicks behind it")
	if bay_screen != null:
		t.check(bay_screen.equip_key(u1, "weapon_r") == "", "equip a shared stash part from the Robot Storage bay")
		bay_screen.close()
	await t.frames(2)
	t.check(String(GameState.equipped.get("weapon_r", "")) == u1, "changed the active robot")
	t.check(Customize.get_loadout(0).get("equipped") == eq_a, "swapping parts leaves the saved build intact")
	t.check(not hub.is_panel_open() and hub.focus_owner == sto and sto.is_open(0) and sto.view_index == 0
		and hub.focus_cam.global_transform.is_equal_approx(bay_view) and not hub.pilot.controls_enabled, "closing the stash returns to the same open bay and camera")
	sto.move_to(1)
	sto.select(0)
	(sto.pods[0]["buttons"]["activate"]["click"] as HubClickable).click()
	t.check(String(GameState.equipped.get("weapon_r", "")) == String(eq_a.get("weapon_r", "")), "MAKE ACTIVE fits the stored build again")
	# A saved build with a part above the assembly's tier: that part is skipped.
	var t5 := _part_of_tier(PartDB.TIER_MYSTIC)
	if t5 != "":
		var u5 := GameState.add_part(t5)
		var ids5: Dictionary = (e0["ids"] as Dictionary).duplicate()
		var eqs5: Dictionary = (e0["equipped"] as Dictionary).duplicate()
		ids5["weapon_r"] = t5
		eqs5["weapon_r"] = u5
		Customize.loadouts[1] = {"name": "Too Hot", "ids": ids5, "equipped": eqs5, "paint": {}}
		var r5 := HomeStorage.activate(1)
		t.check(bool(r5["ok"]) and String(GameState.loadout.get("weapon_r", "")) != t5 and String(r5["msg"]).contains("Tier too high"), "MAKE ACTIVE skips parts above your assembly tier and says so")
		GameState.remove_part(u5)
	(sto.pods[0]["buttons"]["clear"]["click"] as HubClickable).click()
	t.check(Customize.get_loadout(0).is_empty() and (sto.pods[0]["empty_label"] as Label3D).visible, "CLEAR empties the bay")
	var stash_shortcut := InputEventAction.new()
	stash_shortcut.action = "inventory"
	stash_shortcut.pressed = true
	sto._unhandled_input(stash_shortcut)
	var empty_bay_screen := hub.current_panel as InventoryScreen
	t.check(empty_bay_screen != null and sto.is_open(0), "inventory shortcut opens the stash from an empty bay")
	if empty_bay_screen != null:
		empty_bay_screen.close()
	hub.end_focus(0.0)
	await t.frames(2)
	t.check(not sto.is_open(0), "leaving closes the pod")
	GameState.remove_part(u1)

	# ------------------------------------------------ repair dock
	t.check(hangar.slot("repair_dock").try_build() == "", "repair dock built from its blueprint")
	await t.frames(2)
	var dock := _station(hangar, "repair_dock") as HomeRepairDock
	t.check(dock != null, "repair dock station appears")
	var cap := HomeRepairDock.cap()
	var ph := HomeRepairDock.per_hour()
	t.check(cap > 0.0 and ph > 0.0, "dock rate %.2f/h, cap %.2f from data" % [ph, cap])
	var ua := GameState.add_part(t1, 0.3)
	var ub := GameState.add_part(t1, cap - 0.01)
	var uc := GameState.add_part(t1, 0.95)
	var eq_uid := String(GameState.equipped.get("chassis", ""))
	var eq_inst := GameState.get_instance(eq_uid)
	var eq_cond := float(eq_inst.get("condition", 1.0))
	eq_inst["condition"] = 0.2
	var now := HomeRepairDock.now_unix()
	# Register the stored parts at a tick 4 h ago (parts stored after a tick wait for the next one).
	HomeBase.state()["repair_t"] = now - 5 * 3600
	HomeRepairDock.apply_repairs(now - 4 * 3600)
	GameState.get_instance(ua)["condition"] = 0.3
	GameState.get_instance(ub)["condition"] = cap - 0.01
	HomeBase.state()["repair_t"] = now - 4 * 3600
	t.check(absf(HomeRepairDock.pending_amount(now) - ph * 4.0) < 0.001, "4 hours pending = 4 x per_hour")
	var rr := HomeRepairDock.apply_repairs(now)
	t.check(absf(float(GameState.get_instance(ua)["condition"]) - (0.3 + ph * 4.0)) < 0.001, "worn stored part gains per_hour x hours")
	t.check(absf(float(GameState.get_instance(ub)["condition"]) - cap) < 0.001, "repair never goes above the cap")
	t.check(absf(float(GameState.get_instance(uc)["condition"]) - 0.95) < 0.001, "parts above the cap are left alone")
	t.check(absf(float(eq_inst["condition"]) - 0.2) < 0.001, "equipped parts are not repaired")
	t.check(int(rr["restored"]) >= 2 and int(HomeBase.state()["repair_t"]) == now, "tick counts restored parts and resets the timer")
	var ud := GameState.add_part(t1, 0.3)
	HomeBase.state()["repair_t"] = now - 3600
	HomeRepairDock.apply_repairs(now)
	t.check(is_equal_approx(float(GameState.get_instance(ud)["condition"]), 0.3), "a part stored since the last tick waits for the next one (no back-dated repair)")
	GameState.remove_part(ud)
	HomeBase.state()["repair_t"] = now - 1000 * 3600
	HomeRepairDock.apply_repairs(now)
	t.check(absf(float(GameState.get_instance(ua)["condition"]) - cap) < 0.001, "a long absence still stops at the cap")
	eq_inst["condition"] = eq_cond
	(GameState.get_instance(ua) as Dictionary)["condition"] = 0.4
	HomeBase.state()["repair_t"] = HomeRepairDock.now_unix() - 2 * 3600
	hub.pilot.global_position = dock.global_position + Vector3(0.6, 0, -1.9)
	await t.frames(2)
	dock.start()
	await t.frames(2)
	t.check(hub.focus_owner == dock and dock.last_restored >= 1 and dock.screen_label.text.contains("Restored"), "using the dock runs a cycle and shows Restored N parts")
	hub.end_focus(0.0)
	await t.frames(2)
	for u in [ua, ub, uc]:
		GameState.remove_part(u)

	# ------------------------------------------------ recycler
	t.check(hangar.slot("recycler").try_build() == "", "recycler built from its blueprint")
	await t.frames(2)
	var rec := _station(hangar, "recycler") as HomeRecycler
	t.check(rec != null, "recycler station appears")
	var bonus := HomeRecycler.scrap_bonus()
	t.check(bonus > 0.0, "recycler bonus %.2f from data" % bonus)
	var t3 := _part_of_tier(3)
	var u3 := GameState.add_part(t3, 1.0)
	var inst3 := GameState.get_instance(u3)
	var normal := Loot.instance_scrap_value(inst3)
	t.check(HomeRecycler.scrap_for(inst3) == int(round(normal * (1.0 + bonus))) and HomeRecycler.scrap_for(inst3) > normal, "recycler pays breakdown value x (1 + bonus): %d vs %d" % [HomeRecycler.scrap_for(inst3), normal])
	var eqw := String(GameState.equipped.get("chassis", ""))
	var n_inv := GameState.inventory.size()
	var s0 := GameState.scrap
	t.check(not bool(HomeRecycler.recycle(eqw)["ok"]) and GameState.inventory.size() == n_inv and GameState.scrap == s0, "recycler refuses equipped parts")
	var junk_uid := GameState.add_part("junk_frame", 1.0)
	var junk_v := HomeRecycler.scrap_for(GameState.get_instance(junk_uid))
	t.check(junk_v > 0, "junk parts recycle for Scrap (%d)" % junk_v)
	rec.debug_fast = true
	hub.pilot.global_position = rec.global_position + Vector3(-0.6, 0, -1.6)
	await t.frames(2)
	rec.start()
	await t.frames(2)
	t.check(hub.focus_owner == rec, "E at the recycler focuses the feed belt")
	t.check(not rec.item_for(junk_uid).is_empty(), "spare junk part waits on the feed belt")
	s0 = GameState.scrap
	(rec.item_for(junk_uid)["click"] as HubClickable).click()
	t.check(GameState.get_instance(junk_uid).is_empty() and GameState.scrap == s0 + junk_v, "clicking a junk part recycles it (+%d Scrap)" % junk_v)
	await t.frames(2)
	s0 = GameState.scrap
	var it3 := rec.item_for(u3)
	if not it3.is_empty():
		(it3["click"] as HubClickable).click()
		t.check(not GameState.get_instance(u3).is_empty() and rec.armed_uid == u3, "a non-junk part asks for a second click")
		(rec.item_for(u3)["click"] as HubClickable).click()
	else:
		rec.feed(u3)
		rec.feed(u3)
	t.check(GameState.get_instance(u3).is_empty() and GameState.scrap == s0 + int(round(normal * (1.0 + bonus))), "second click recycles it with the bonus")
	var eq_item := rec.item_for(eqw)
	t.check(eq_item.is_empty(), "equipped parts never appear on the feed belt")
	hub.end_focus(0.0)
	await t.frames(2)

	# ------------------------------------------------ restore
	HomeBase.ignore_level = ignore0
	HomeBase.debug_unlock_all()
	GameState.inventory = inv0
	GameState.equipped = eq0
	GameState.next_uid = next0
	GameState.call("_sync_loadout")
	GameState.scrap = scrap0
	HubState.credits = credits0
	HubState.stats = stats0
	Customize.loadouts = cust0
	Customize.robot_paint = paint0
	Customize.save_path = cust_path0
	GameState.save_game()
	HubState.save_game()
	await t.frames(2)
	t.check(HomeBase.station_level("assembly") == 3 and _station(hangar, "storage") != null, "full base restored for later tests")
