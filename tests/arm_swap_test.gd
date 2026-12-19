extends Node
## SWAP ARMS on the inventory screen (feedback 12/18 #8).
##   - raid: the live robot trades arms: instances, mods, health, destroyed
##     state, cooldown and bloom move with each weapon; nothing is healed,
##     reloaded or repaired; HUD rows follow; extract and sever keep the swap
##   - one empty arm moves across, two empty arms disable the button
##   - a found gun worn mid-run swaps too and is banked on the right arm
##   - junkyard bot: the stash build is left alone
##   - mech bay: swaps the build (and the Recall Tag) and saves
## Run headless:  godot --headless --path . res://tests/arm_swap_test.tscn

const YardScript := preload("res://scripts/yard/yard.gd")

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
		await get_tree().physics_frame


func _run() -> void:
	print("== Arm swap test ==")
	GameState.save_path = "user://arm_swap_test_save.json"
	LootVault.save_path = "user://arm_swap_test_loot.json"
	GameState.deploying_junk = false
	await _test_raid()
	await _test_found_gun()
	await _test_empty()
	await _test_junk()
	await _test_bay()
	for p in ["user://arm_swap_test_save.json", "user://arm_swap_test_loot.json"]:
		SafeSave.remove_all(p)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _start_yard(junk: bool = false) -> Node3D:
	GameState.new_game()
	LootVault.new_game()
	LootVault.run_reset()
	GameState.deploying_junk = junk
	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
		(e as Node3D).global_position += Vector3(0, -60, 0)
	return yard


func _button(scr: InventoryScreen) -> Button:
	return scr.slots_box.get_node_or_null("SwapArms") as Button


func _ratio(p: Robot, slot: String) -> float:
	return float(p.parts[slot]["hp"]) / float(p.parts[slot]["max_hp"])


func _test_raid() -> void:
	print("-- raid")
	var yard := await _start_yard()
	var p: PlayerRobot = yard.player
	var hud: Hud = yard.hud
	var lid := String(p.loadout["weapon_l"])
	var rid := String(p.loadout["weapon_r"])
	var luid := String(GameState.equipped["weapon_l"])
	var ruid := String(GameState.equipped["weapon_r"])
	check(lid != "" and rid != "" and lid != rid, "starter build has two different arms (%s, %s)" % [lid, rid])
	var owned := GameState.inventory.size()
	var sock := String(Attachments.sockets_for(lid)[0])
	p.part_instances["weapon_l"]["mods"] = {sock: {"uid": "a_t", "id": "test_mod"}}
	GameState.recall_slots = ["weapon_l"]
	p.parts["weapon_l"]["hp"] = float(p.parts["weapon_l"]["max_hp"]) * 0.4
	p.parts["legs"]["hp"] = float(p.parts["legs"]["max_hp"]) * 0.7
	p._destroy_part("weapon_r", "kinetic")
	p.heat = 37.0
	check(hud.open_inventory(), "Tab opens the inventory")
	await _frames(2)
	var scr := hud.inventory_screen
	p.set_physics_process(false)  # freeze timers so the numbers compare exactly
	p.cooldowns = {"weapon_l": 0.9, "weapon_r": 0.2}
	p.weapons._st("weapon_l")["bloom"] = 3.5
	p.heat = 37.0
	var heavy_max := float(p.parts["weapon_l"]["max_hp"])
	var btn := _button(scr)
	check(btn != null and not btn.disabled, "SWAP ARMS button is there and enabled")
	check(btn.get_index() == scr._slot_rows["weapon_l"].get_index() + 1 and btn.get_index() == scr._slot_rows["weapon_r"].get_index() - 1, "it sits between the L ARM and R ARM rows")
	var ls := scr.slots_box.get_parent() as Control
	print("  info  list needs %.0f px, has %.0f px, button %.0f px" % [scr.slots_box.get_combined_minimum_size().y, ls.size.y, btn.size.y])
	btn.pressed.emit()
	check(String(p.loadout["weapon_l"]) == rid and String(p.loadout["weapon_r"]) == lid, "loadout swapped")
	check(String(p.parts["weapon_l"]["id"]) == rid and String(p.parts["weapon_r"]["id"]) == lid, "live part records swapped")
	check(String(p.part_instances["weapon_r"]["uid"]) == luid and String(p.part_instances["weapon_l"]["uid"]) == ruid, "instances swapped")
	check(Attachments.mods_of(p.part_instances["weapon_r"]).has(sock), "mods moved with the weapon")
	check(absf(_ratio(p, "weapon_r") - 0.4) < 0.001 and is_equal_approx(float(p.parts["weapon_r"]["max_hp"]), heavy_max), "damaged arm is still at 40% (no healing)")
	check(bool(p.parts["weapon_l"]["destroyed"]) and float(p.parts["weapon_l"]["hp"]) == 0.0 and not p.has_weapon("weapon_l"), "broken arm is still broken on the other side")
	check(not (p.pivots["weapon_l"] as Node3D).visible and (p.pivots["weapon_r"] as Node3D).visible, "broken arm hidden, working arm shown")
	check(absf(_ratio(p, "legs") - 0.7) < 0.001 and is_equal_approx(p.heat, 37.0), "other damage and heat untouched")
	check(is_equal_approx(float(p.cooldowns["weapon_r"]), 0.9) and is_equal_approx(float(p.cooldowns["weapon_l"]), 0.2), "cooldowns moved with their weapons")
	check(is_equal_approx(float(p.weapons._st("weapon_r")["bloom"]), 3.5) and float(p.weapons._st("weapon_l")["bloom"]) == 0.0, "spread bloom moved too")
	check(is_equal_approx(float(p._last_hp["weapon_r"]), float(p.parts["weapon_r"]["hp"])), "damage feedback baseline follows")
	check(p.hitboxes.size() == p.parts.size() and p.muzzles.has("weapon_r"), "body rebuilt once (%d hitboxes)" % p.hitboxes.size())
	check(String(p.weapon_data("weapon_r").get("name", "")) == PartDB.part_name(lid), "right mouse now fires the old left weapon")
	check(String(GameState.equipped["weapon_r"]) == luid and GameState.recall_slots == ["weapon_r"], "build and Recall Tag follow the weapon")
	await get_tree().process_frame
	await get_tree().process_frame
	check((hud.part_rows["weapon_l"]["label"] as Label).text == "L ARM ×" and (hud.part_rows["weapon_r"]["label"] as Label).text == "R ARM", "HUD arm rows follow (L ARM broken)")
	check((hud.part_rows["weapon_r"]["pct"] as Label).text == "40%", "HUD shows 40%% on the right arm (%s)" % (hud.part_rows["weapon_r"]["pct"] as Label).text)
	scr.swap_arms()
	check(String(p.loadout["weapon_l"]) == lid and absf(_ratio(p, "weapon_l") - 0.4) < 0.001 and bool(p.parts["weapon_r"]["destroyed"]) and is_equal_approx(float(p.cooldowns["weapon_l"]), 0.9), "swapping back restores the same state, nothing gained")
	scr.swap_arms()
	p.set_physics_process(true)
	# the working arm really fires from its new side
	p.cooldowns["weapon_r"] = 0.0
	p.heat = 0.0
	var shots: Array = []
	p.weapon_fired.connect(func(s: String, _a: Vector3, _b: Vector3) -> void: shots.append(s))
	for i in 5:
		p.fire_weapon("weapon_r", p.global_position + Vector3(0, 1, -20))
		p.fire_weapon("weapon_l", p.global_position + Vector3(0, 1, -20))
		await _frames(1)
	p.release_weapon("weapon_r", p.global_position + Vector3(0, 1, -20))
	check(shots.has("weapon_r") and not shots.has("weapon_l"), "only the working arm fires, from the right side (%s)" % str(shots))
	hud.close_inventory()
	FieldSwap.settle(p, true)
	check(String(GameState.equipped["weapon_l"]) == ruid and String(GameState.equipped["weapon_r"]) == luid and GameState.inventory.size() == owned, "extract keeps the swap, no duplicates")
	yard.queue_free()
	await _frames(3)

	yard = await _start_yard()
	p = yard.player
	luid = String(GameState.equipped["weapon_l"])
	check(FieldSwap.swap_arms(p) == "", "swap before a sever")
	FieldSwap.settle(p, false)
	check(String(GameState.equipped["weapon_r"]) == luid and String(p.loadout["weapon_r"]) == lid, "sever: build, death rules and worn arms agree after the swap")
	p.dead = true
	check(FieldSwap.swap_arms(p) != "", "a downed robot can't swap")
	yard.queue_free()
	await _frames(3)


func _test_found_gun() -> void:
	print("-- found gun worn mid-run")
	var yard := await _start_yard()
	var p: PlayerRobot = yard.player
	var luid := String(GameState.equipped["weapon_l"])
	var ruid := String(GameState.equipped["weapon_r"])
	var gun := ""
	for id in PartDB.parts:
		var d := PartDB.get_part(String(id))
		if String(d.get("slot", "")) == "weapon" and not bool(d.get("junk", false)) and not GameState.loadout.values().has(String(id)) and HomeBase.tier_block_reason(int(d.get("tier", 1))) == "":
			gun = String(id)
			break
	p.cargo_capacity = 16
	p.add_cargo(gun)
	var key := ""
	for e in p.cargo_entries():
		if String(e["id"]) == gun:
			key = String(e["key"])
	check(FieldSwap.wear(p, key, "weapon_l") == "", "wear a found %s on the left arm" % gun)
	check(FieldSwap.swap_arms(p) == "" and String(p.loadout["weapon_r"]) == gun, "swap it to the right arm")
	FieldSwap.settle(p, true)
	check(String(GameState.loadout["weapon_r"]) == gun and String(GameState.equipped["weapon_l"]) == ruid, "extract: found gun fitted right, your own gun left")
	check(not GameState.get_instance(luid).is_empty() and GameState.instances_of(gun).size() == 1, "replaced gun is in the stash, found gun banked once")
	yard.queue_free()
	await _frames(3)


func _test_empty() -> void:
	print("-- empty arms")
	GameState.new_game()
	var yard := await _start_yard()
	yard.queue_free()
	await _frames(3)
	GameState.equip("weapon_r", "")
	var y2: Node3D = YardScript.new()
	add_child(y2)
	await _frames(5)
	var p: PlayerRobot = y2.player
	var hud: Hud = y2.hud
	var lid := String(p.loadout["weapon_l"])
	p.parts["weapon_l"]["hp"] = float(p.parts["weapon_l"]["max_hp"]) * 0.5
	hud.open_inventory()
	await _frames(2)
	var btn := _button(hud.inventory_screen)
	check(not btn.disabled, "one empty arm: button enabled")
	btn.pressed.emit()
	check(String(p.loadout["weapon_l"]) == "" and String(p.loadout["weapon_r"]) == lid and not p.parts.has("weapon_l") and absf(_ratio(p, "weapon_r") - 0.5) < 0.001, "the weapon moves across at the same health")
	FieldSwap.settle(p, true)
	check(String(GameState.loadout["weapon_r"]) == lid and String(GameState.loadout["weapon_l"]) == "", "and stays there after extract")
	y2.queue_free()
	await _frames(3)


func _test_junk() -> void:
	print("-- junkyard bot")
	var yard := await _start_yard(true)
	var p: PlayerRobot = yard.player
	var before := GameState.equipped.duplicate()
	var l := String(p.loadout["weapon_l"])
	var r := String(p.loadout["weapon_r"])
	check(FieldSwap.swap_arms(p) == "" and String(p.loadout["weapon_l"]) == r and String(p.loadout["weapon_r"]) == l, "junk bot swaps its arms (%s, %s)" % [l, r])
	check(GameState.equipped == before, "your own build is left alone")
	GameState.deploying_junk = false
	yard.queue_free()
	await _frames(3)


func _test_bay() -> void:
	print("-- mech bay")
	GameState.new_game()
	var scr := InventoryScreen.new().setup_garage()
	add_child(scr)
	await _frames(2)
	var l := String(GameState.equipped["weapon_l"])
	var r := String(GameState.equipped["weapon_r"])
	GameState.recall_slots = ["weapon_r"]
	_button(scr).pressed.emit()
	check(String(GameState.equipped["weapon_l"]) == r and String(GameState.equipped["weapon_r"]) == l and GameState.recall_slots == ["weapon_l"], "bay: build and Recall Tag swapped")
	GameState.load_game()
	check(String(GameState.equipped["weapon_l"]) == r, "bay: swap is saved")
	GameState.equip("weapon_l", "")
	GameState.equip("weapon_r", "")
	scr.refresh()
	check(_button(scr).disabled and scr.swap_arms() != "", "both arms empty: button disabled")
	scr.queue_free()
	await _frames(2)
