extends Node
## Tier locks and jury-rigged fitting (improvements D4 / C9 / C11):
## the assembly tier gate holds in GameState.equip even with playtest's
## home_any_level, lock labels read "Needs Assembly Mk II (pilot Lv12)", one tier
## over can be fitted jury-rigged (affixes off, condition capped), the
## "Can't fit" stash filter, the debrief count and Gearhead's warning.
##
## Run headless:  godot --headless --path . res://tests/tier_lock_test.tscn

const GarageScript := preload("res://scripts/garage/garage.gd")
const Logic := preload("res://scripts/garage/garage_logic.gd")
const Tooltip := preload("res://scripts/garage/part_tooltip.gd")
const YardScript := preload("res://scripts/yard/yard.gd")
const LoadoutPanelScript := preload("res://scripts/garage/loadout_panel.gd")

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


func _weapon_of_tier(t: int) -> String:
	var ids: Array = PartDB.parts.keys()
	ids.sort()
	for id in ids:
		var p := PartDB.get_part(String(id))
		if String(p.get("slot", "")) == "weapon" and int(p.get("tier", 0)) == t and not bool(p.get("companion_only", false)):
			return String(id)
	return ""


func _set_home(unlocked: bool, assembly: int) -> void:
	var st := HomeBase.state()
	st["unlocked"] = unlocked
	(st["stations"] as Dictionary)["assembly"] = assembly


func _run() -> void:
	print("== Tier lock test ==")
	GameState.save_path = "user://tier_lock_test_save.json"
	HubState.save_path = "user://tier_lock_test_hub.json"
	LootVault.save_path = "user://tier_lock_test_loot.json"
	Customize.save_path = "user://tier_lock_test_custom.json"
	GameState.new_game()
	GameState.scrap = 5000  # C123: jury-rigging costs Scrap (covered in jury_cost_test)
	LootVault.new_game()
	GameState.deploying_junk = false
	var ignore0 := HomeBase.ignore_level
	HomeBase.ignore_level = true  # what playtest mode's home_any_level sets
	_set_home(false, 0)

	_test_labels()
	_test_equip_gate()
	_test_filter_and_counts()
	await _test_garage_clicks()
	_test_field_swap_settle()
	_test_assembly_upgrade()
	await _test_field_wear()
	await _test_inventory_equip_and_loadout()

	HomeBase.ignore_level = ignore0
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path, Customize.save_path]:
		if FileAccess.file_exists(p):
			SafeSave.remove_all(p)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_labels() -> void:
	check(HomeBase.max_part_tier() == HomeBase.bay_max_tier(), "no home: Pilot Bay frame sets the max tier")
	check(HomeBase.tier_lock_label(2) == "", "tier 2 fits the Pilot Bay: no lock")
	check(HomeBase.tier_lock_label(3) == "Needs Assembly Mk I: buy a home lot at the Plaza pipe station (pilot Lv5)", "no lot: tier 3 label says to buy a lot: %s" % HomeBase.tier_lock_label(3))
	_set_home(true, 1)
	check(HomeBase.tier_lock_label(4) == "Needs Assembly Mk II (pilot Lv12)", "home owner: tier 4 label: %s" % HomeBase.tier_lock_label(4))
	_set_home(false, 0)
	check(HomeBase.tier_lock_badge(5) == "Mk II" and HomeBase.tier_lock_badge(6) == "Mk III", "tier 5 badge says Mk II, tier 6 Mk III")
	check(HomeBase.tier_block_reason(3).begins_with("Needs Assembly Mk I: buy a home lot") and HomeBase.tier_block_reason(3).contains("home lot"), "no home: reason says to buy a lot")
	check(HomeBase.can_jury_rig(3) and not HomeBase.can_jury_rig(4) and not HomeBase.can_jury_rig(2), "only one tier over can be jury-rigged")


func _test_equip_gate() -> void:
	var t3 := _weapon_of_tier(3)
	var t4 := _weapon_of_tier(PartDB.TIER_LEGENDARY)
	check(t3 != "" and t4 != "", "found tier 3 and Legendary weapons (%s, %s)" % [t3, t4])
	var inst := GameState.make_instance(t3, 0.95)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	inst["affixes"] = Loot.roll_affixes(t3, rng, 2)
	var u3 := GameState.add_part(inst)
	var u4 := GameState.add_part(t4)
	var before := String(GameState.equipped["weapon_l"])
	var err := GameState.equip("weapon_l", u3)
	check(err.begins_with("Needs Assembly Mk I: buy a home lot"), "playtest (home_any_level) still can't fit tier 3 in the bay: %s" % err)
	check(String(GameState.equipped["weapon_l"]) == before, "the old part stays fitted")
	check(GameState.equip("weapon_l", u4, true).begins_with("Too far over"), "a Legendary can't be jury-rigged with the Pilot Bay frame")
	check(GameState.equip("weapon_l", u3, true) == "", "tier 3 fits jury-rigged")
	check(GameState.is_jury_rigged(u3), "it is marked jury-rigged")
	var p := BuildStats.effective_part(t3, GameState.get_instance(u3))
	var clean := GameState.get_instance(u3).duplicate(true)
	clean.erase("jury")
	clean["affixes"] = []
	clean["condition"] = HomeBase.JURY_CONDITION_CAP
	var ref := BuildStats.effective_part(t3, clean)
	check(bool(p.get("jury", false)) and is_equal_approx(float(p["condition"]), HomeBase.JURY_CONDITION_CAP), "jury-rigged condition counts as 60%")
	var jr := _with_jury(ref)
	var same := p.size() == jr.size()
	for k in p:
		if str(p[k]) != str(jr.get(k)):
			same = false
	check(same, "jury-rigged affixes are off (stats match an affix-free copy at 60%)")
	check(not (GameState.get_instance(u3)["affixes"] as Array).is_empty(), "the affixes are kept on the part for later")
	var tip := Tooltip.build_text(u3, "")
	var prev_slot := GameState.equipped_slot(u3)
	GameState.equip(prev_slot, before)
	var pv := Logic.preview_stats("weapon_l", u3)
	var raw := GameState.loadout.duplicate()
	raw["weapon_l"] = t3
	var raw_insts := GameState.equipped_instances().duplicate()
	raw_insts["weapon_l"] = GameState.get_instance(u3)
	var full := GameState.compute_stats(raw, raw_insts)
	check(float(pv["dps"]) < float(full["dps"]), "'if fitted' preview shows jury-rigged stats (dps %.1f < %.1f)" % [float(pv["dps"]), float(full["dps"])])
	check(GameState.equip("weapon_l", u3, true) == "", "re-jury-rig for the next checks")
	check(tip.contains("JURY-RIGGED"), "tooltip says JURY-RIGGED")
	check(GameState.equip("weapon_l", before) == "", "refit the old gun")
	check(not bool(GameState.get_instance(u3).get("jury", false)), "taking it off clears the jury-rig flag")
	var tip2 := Tooltip.build_text(u3, "weapon_l")
	check(tip2.contains("Needs Assembly Mk I: buy a home lot at the Plaza pipe station (pilot Lv5)") and not tip2.contains("Click to fit"), "stash tooltip shows the lock instead of 'Click to fit'")
	check(Tooltip.build_text(u4, "weapon_l").contains("Too far over"), "tier 4 tooltip says it is too far over to jury-rig")


func _with_jury(d: Dictionary) -> Dictionary:
	var c := d.duplicate(true)
	c["jury"] = true
	return c


func _test_filter_and_counts() -> void:
	var locked := Logic.stash("locked", "tier")
	var all_locked := true
	for inst in locked:
		if not HomeBase.is_tier_locked(int(PartDB.get_part(String(inst["id"])).get("tier", 0))) or GameState.is_equipped(String(inst["uid"])):
			all_locked = false
	check(locked.size() >= 2 and all_locked, "'Can't fit' filter shows only unfitted over-tier parts (%d)" % locked.size())
	var lines := RunDebrief.waiting_lines()
	check(lines.size() >= 2 and String(lines[0]).contains("waiting on Assembly Mk I (pilot Lv5)"), "debrief count: %s" % ", ".join(lines))


func _test_garage_clicks() -> void:
	var garage: Node = GarageScript.new()
	add_child(garage)
	await _frames(3)
	var u3 := ""
	for inst in Logic.stash("locked", "tier"):
		if int(PartDB.get_part(String(inst["id"])).get("tier", 0)) == 3 and String(PartDB.get_part(String(inst["id"])).get("slot", "")) == "weapon":
			u3 = String(inst["uid"])
	var ew: String = garage.equip_part(u3, "legs")
	check(ew.contains("doesn't fit") and not String(garage.message_label.text).contains("jury-rig"), "wrong-slot drop shows the real error, no jury-rig offer: %s" % ew)
	var e1: String = garage.equip_part(u3, "weapon_r")
	check(e1 != "" and not GameState.is_equipped(u3), "first click on a locked part explains, doesn't fit")
	check(String(garage.message_label.text).contains("Click it again to jury-rig"), "message offers the jury-rig: %s" % garage.message_label.text)
	var e2: String = garage.equip_part(u3, "weapon_r")
	check(e2 == "" and GameState.is_jury_rigged(u3) and String(GameState.equipped["weapon_r"]) == u3, "second click fits it jury-rigged")
	garage.queue_free()
	await _frames(2)


## A jury-rigged left-arm weapon swapped to the right arm mid-run must come
## home fitted (FieldSwap.settle re-equips with the jury authorisation).
func _test_field_swap_settle() -> void:
	GameState.swap_arms()  # jury-rigged gun (from _test_garage_clicks) to the left arm
	var j := String(GameState.equipped["weapon_l"])
	var l := String(GameState.equipped["weapon_r"])
	check(GameState.is_jury_rigged(j) and l != "", "setup: jury-rigged gun on the left, normal gun on the right")
	var p := PlayerRobot.new()
	for slot in GameState.equipped:
		var u := String(GameState.equipped[slot])
		if u != "":
			p.part_instances[slot] = GameState.get_instance(u).duplicate(true)
	# Mid-run the arms were swapped: the jury-rigged gun is now on the right.
	p.part_instances["weapon_r"] = GameState.get_instance(j).duplicate(true)
	p.part_instances["weapon_l"] = GameState.get_instance(l).duplicate(true)
	FieldSwap.settle(p, true)
	check(String(GameState.equipped["weapon_r"]) == j and String(GameState.equipped["weapon_l"]) == l, "extract after an arm swap: both guns come home fitted (L %s, R %s)" % [GameState.equipped["weapon_l"], GameState.equipped["weapon_r"]])
	check(GameState.is_jury_rigged(j), "the swapped part is still jury-rigged")
	p.free()


## Field swaps (TIERS-1): a found part one tier over can be worn
## jury-rigged mid-run and comes home fitted that way; further over is refused.
func _test_field_wear() -> void:
	GameState.new_game()
	GameState.scrap = 5000
	LootVault.new_game()
	LootVault.run_reset()
	_set_home(false, 0)
	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
		(e as Node3D).global_position += Vector3(0, -60, 0)
	var player: PlayerRobot = yard.player
	player.cargo_capacity = 12
	var t3 := _weapon_of_tier(3)
	var t4 := _weapon_of_tier(PartDB.TIER_LEGENDARY)
	player.add_cargo(t4)
	check(FieldSwap.wear(player, _cargo_key(player, t4), "weapon_r").begins_with("Too far over"), "field: tier 4 is refused in the Pilot Bay (too far over)")
	player.add_cargo(t3)
	var k3 := _cargo_key(player, t3)
	check(FieldSwap.wear(player, k3, "weapon_r") != "" and FieldSwap.jury_offer and String(player.loadout["weapon_r"]) != t3, "field: the first Wear explains the lock and offers the jury-rig")
	var hud: Hud = yard.hud
	hud.open_inventory()
	await _frames(2)
	var scr: InventoryScreen = hud.inventory_screen
	scr.selected_key = k3
	scr.refresh()
	check(String(scr.details.text).contains("press Wear (swap) twice"), "field: the details panel says how to jury-rig")
	var e1 := scr.wear_key(k3, "weapon_r")
	check(e1 != "" and String(player.loadout["weapon_r"]) != t3 and scr.jury_offer_key == k3, "field: Wear once on a locked part doesn't fit it")
	check(String(scr.last_message).contains("Wear it again to jury-rig"), "field: the message offers the jury-rig: %s" % scr.last_message)
	check(_has_button(scr, "Jury-rig (swap)"), "field: the Wear button now reads 'Jury-rig (swap)'")
	var err := scr.wear_key(k3, "weapon_r")
	check(err == "" and String(player.loadout["weapon_r"]) == t3, "field: Wear again wears the found tier 3 gun jury-rigged: %s" % err)
	hud.close_inventory()
	check(bool((player.part_instances["weapon_r"] as Dictionary).get("jury", false)) and FieldSwap.last_message.begins_with("Jury-rigged"), "field: it is marked jury-rigged (%s)" % FieldSwap.last_message)
	var paid := 5000 - GameState.scrap
	check(paid == int(HomeBase.jury_cost(3).get("scrap", 0)) and FieldSwap.last_message.contains("for %d Scrap" % paid), "field: the jury-rig cost was paid once (%d Scrap)" % paid)
	FieldSwap.settle(player, true)
	GameState.finish_run(true, LootInteract.haul_for_finish(player), 0, false)
	check(GameState.scrap == 5000 - paid, "field: settling after extract doesn't charge the jury-rig again")
	var u := String(GameState.equipped["weapon_r"])
	check(String(GameState.get_instance(u).get("id", "")) == t3 and GameState.is_jury_rigged(u), "field: after extract the gun is yours and still fitted jury-rigged")
	yard.queue_free()
	await _frames(3)


func _has_button(scr: InventoryScreen, text: String) -> bool:
	for c in scr.actions_box.get_children():
		if c is Button and (c as Button).text == text:
			return true
	return false


## Mech bay INVENTORY tab (TIERS-2): Equip on a part one tier over explains
## first and jury-rigs on the second press. Loadouts (TIERS-4): a saved part
## that is now blocked gets a "click again" offer that jury-rigs it.
func _test_inventory_equip_and_loadout() -> void:
	GameState.new_game()
	GameState.scrap = 5000
	_set_home(false, 0)
	var t3 := _weapon_of_tier(3)
	var u3 := GameState.add_part(GameState.make_instance(t3))
	var before := String(GameState.equipped["weapon_l"])
	var scr: InventoryScreen = InventoryScreen.new().setup_garage()
	add_child(scr)
	await _frames(2)
	var e1 := scr.equip_key(u3, "weapon_l")
	check(e1 != "" and not GameState.is_equipped(u3) and String(scr.last_message).contains("Equip it again to jury-rig"), "inventory tab: first Equip offers the jury-rig: %s" % scr.last_message)
	check(_has_button(scr, "Jury-rig"), "inventory tab: the Equip button now reads 'Jury-rig'")
	check(scr.equip_key(u3, "weapon_l") == "" and GameState.is_jury_rigged(u3), "inventory tab: second Equip fits it jury-rigged")
	scr.queue_free()
	await _frames(2)
	# Loadout saved with the part fitted normally-looking (no jury record).
	Customize.save_loadout(0)
	(Customize.get_loadout(0)["jury"] as Array).clear()
	GameState.equip("weapon_l", before)
	var panel: Node = LoadoutPanelScript.new()
	add_child(panel)
	await _frames(2)
	var msgs: Array = []
	panel.applied.connect(func(m: String, _ok: bool) -> void: msgs.append(m))
	panel.load_slot(0)
	check(not GameState.is_equipped(u3) and msgs.size() == 1 and String(msgs[0]).contains("Click loadout 1 again to jury-rig"), "loadout: a blocked one-tier-over part is offered: %s" % str(msgs))
	panel.load_slot(0)
	check(GameState.is_jury_rigged(u3) and String(GameState.equipped["weapon_l"]) == u3, "loadout: the second click fits it jury-rigged (%s)" % str(msgs))
	panel.queue_free()
	await _frames(2)


func _cargo_key(p: PlayerRobot, id: String) -> String:
	for e in p.cargo_entries():
		if String(e["kind"]) == "part" and String(e["id"]) == id:
			return String(e["key"])
	return ""


func _test_assembly_upgrade() -> void:
	_set_home(true, 2)
	check(HomeBase.max_part_tier() == PartDB.TIER_LEGENDARY, "home Assembly Mk II fits Elite and Legendary (tier 5)")
	var u3 := String(GameState.equipped["weapon_r"])
	var inst := GameState.get_instance(u3)
	check(int(PartDB.get_part(String(inst.get("id", ""))).get("tier", 0)) == 3, "the jury-rigged tier 3 gun is on the right arm")
	check(not BuildStats.is_jury(String(inst["id"]), inst), "after the upgrade the part works fully (no jury penalty)")
	check(not GameState.is_jury_rigged(u3), "lock lifted: no JURY-RIG pill after the upgrade")
	check(Logic.stash("locked", "tier").all(func(i: Dictionary) -> bool: return int(PartDB.get_part(String(i["id"])).get("tier", 0)) == PartDB.TIER_MYSTIC), "'Can't fit' now only holds Mystic (tier 6)")
	_set_home(false, 0)
