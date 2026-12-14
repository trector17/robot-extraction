extends Node
## C84 pre-run loadout bag: spare stash parts packed in the mech bay ride in
## the cargo bag, can be worn mid-run, are LOST on a sever (death, quit,
## crash on relaunch) and come home on extract. The pre-deploy checklist's
## BAG pill and the LINK IN / gate "At stake" lines count them.
##
## Run headless:  godot --headless --path . res://tests/c84_loadout_bag_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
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
	GameState.save_path = "user://c84_loadout_bag_test_save.json"
	HubState.save_path = "user://c84_loadout_bag_test_hub.json"
	LootVault.save_path = "user://c84_loadout_bag_test_loot.json"
	GameState.new_game()
	LootVault.new_game()
	LootVault.run_reset()
	_test_rules()
	await _test_garage()
	await _test_sever()
	await _test_extract()
	_test_crash()
	await _test_tier_lock()
	await _test_cap_at_deploy()
	for path in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		if FileAccess.file_exists(path):
			SafeSave.remove_all(path)
	print("\n%d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _spare(id: String) -> String:
	for inst in GameState.instances_of(id):
		if not GameState.is_equipped(String(inst["uid"])):
			return String(inst["uid"])
	return GameState.add_part(id)


func _test_rules() -> void:
	print("-- packing rules")
	check(LoadoutBag.packed().is_empty() and String(LoadoutBag.pill()[0]).contains("empty"), "new pilot: bag empty, pill says so")
	var fitted := String(GameState.equipped["weapon_l"])
	check(LoadoutBag.pack(fitted) != "", "a fitted part can't be packed")
	var rifle := _spare("scrap_rifle")
	check(LoadoutBag.pack(rifle) == "" and LoadoutBag.is_packed(rifle), "a spare stash part packs")
	check(LoadoutBag.used_cells() == 2 and LoadoutBag.value() == HaulValue.part_value(GameState.get_instance(rifle)), "packed cells and value (Gearhead's price)")
	var cap := LoadoutBag.cell_cap()
	var d := LoadoutBag.dims()
	check(cap == int(floor(d.x * d.y * InvItems.num("loadout_bag_share", 0.5))) and cap > 0, "packed spares capped at loadout_bag_share of the bag (%d of %d cells)" % [cap, d.x * d.y])
	# Fill to the cap: the next part is refused with the limit reason.
	var refused := ""
	for i in 12:
		var u := GameState.add_part("scrap_rifle")
		var why := LoadoutBag.pack(u)
		if why != "":
			refused = why
			GameState.remove_part(u)
			break
	check(refused.contains("Bag limit") and LoadoutBag.used_cells() <= cap, "packing past the cap is refused: %s" % refused)
	# Equipping a packed part unpacks it.
	var last: String = LoadoutBag.packed()[-1]
	GameState.equip("weapon_l", last)
	check(not LoadoutBag.is_packed(last), "fitting a packed part takes it out of the bag")
	GameState.equip("weapon_l", fitted)
	LoadoutBag.clear()
	check(LoadoutBag.packed().is_empty(), "Unpack all empties the bag")
	# Save round-trip.
	LoadoutBag.pack(rifle)
	GameState.save_game()
	GameState.packed_bag = []
	GameState.load_game()
	check(LoadoutBag.packed() == [rifle], "the packed list survives save and load")


func _test_garage() -> void:
	print("-- mech bay: BAG pill, panel, At stake")
	LoadoutBag.clear()
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(3)
	var pill: Button = g.bag_pill
	check(pill != null and pill.get_parent() == g.stake_label.get_parent() and pill.text.contains("BAG: empty"), "BAG pill sits on the pre-deploy checklist, beside At stake (%s)" % pill.text)
	var before := String(g.stake_label.text)
	var panel: Control = g.open_loadout_bag()
	await _frames(2)
	var rifle := _spare("scrap_rifle")
	var btn := panel.find_child("Pack_" + rifle, true, false) as Button
	check(btn != null and btn.text == "PACK" and not btn.disabled, "the panel lists the spare with a PACK button")
	btn.pressed.emit()
	await _frames(1)
	check(LoadoutBag.is_packed(rifle), "PACK puts it in the bag")
	var grid: Control = panel.find_child("BagGrid", true, false)
	check(grid != null and (grid.get("entries") as Dictionary).has(rifle), "the bag grid shows the packed part")
	check(String((panel.find_child("BagStake", true, false) as Label).text).contains("packed"), "panel At stake line counts it")
	panel.call("close")
	await _frames(2)
	var k := LoadoutBag.value()
	check(pill.text.contains("BAG 1") and pill.text.contains(HaulValue.cr(k)), "pill shows count and value: %s" % pill.text)
	check(pill.tooltip_text.contains("LOST if the link is severed"), "pill tooltip says the bag is lost on a sever")
	var st := String(g.stake_label.text)
	check(st != before and st.contains("%s Cr packed" % HaulValue.cr(k)), "LINK IN At stake line counts the packed bag: %s" % st)
	check(String(g.stake_label.tooltip_text).contains("Packed bag"), "At stake tooltip names the packed spares")
	check((g.check_row as Control).get_combined_minimum_size().x <= 800.0, "pre-deploy strip still fits the centre column (min %d)" % int(g.check_row.get_combined_minimum_size().x))
	check((pill.get_parent() as Control).get_combined_minimum_size().x <= 800.0, "reason row with the BAG pill fits too (min %d)" % int((pill.get_parent() as Control).get_combined_minimum_size().x))
	g.queue_free()
	await _frames(2)


func _world() -> DeployWorld:
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	for i in 10:
		await get_tree().physics_frame
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	if w.events:
		w.events.auto_schedule = false
	await _frames(2)
	return w


func _in_bag(p: PlayerRobot, uid: String) -> bool:
	for inst in p.cargo_instances:
		if String((inst as Dictionary).get("uid", "")) == uid:
			return true
	return false


func _test_sever() -> void:
	print("-- deploy and sever: packed spares are lost")
	LoadoutBag.clear()
	var rifle := _spare("scrap_rifle")
	var legs := _spare("walker_legs")
	check(LoadoutBag.pack(rifle) == "" and LoadoutBag.pack(legs) == "", "pack a spare rifle and spare legs")
	var w := await _world()
	check(_in_bag(w.player, rifle) and _in_bag(w.player, legs), "both ride in the cargo bag at deploy")
	check(w.player.field_owned.has(rifle) and w.player.field_owned.has(legs), "they ride as your own parts (never banked twice)")
	check((GameState.active_run.get("packed", []) as Array).size() == 2, "the run record lists the packed spares (crash-safe)")
	check(HaulValue.haul(w.player) == 0, "packed spares aren't counted as haul")
	var gate := HaulValue.gate_line(w.map_id, w.player, false)
	check(gate.contains("packed %s" % HaulValue.cr(LoadoutBag.value([rifle, legs]))), "gate At stake line counts the packed bag: %s" % gate)
	# Wear the packed rifle mid-run, then die.
	var err := FieldSwap.wear(w.player, rifle, "weapon_l")
	check(err == "", "a packed spare can be worn mid-run (%s)" % err)
	w.end_run(false)
	await _frames(3)
	check(GameState.get_instance(rifle).is_empty() and GameState.get_instance(legs).is_empty(), "sever: both packed spares left the stash")
	check(GameState.last_report.contains("Packed bag lost"), "LAST RUN says the packed bag was lost")
	check(LoadoutBag.packed().is_empty(), "the bag is empty after the loss")
	check(String(GameState.loadout["weapon_l"]) == "scrap_rifle" and GameState.get_instance(String(GameState.equipped["weapon_l"])).size() > 0, "the deployed build is untouched by the packed loss")
	w.queue_free()
	await _frames(3)


func _test_extract() -> void:
	print("-- deploy and extract: packed spares come home")
	var rifle := _spare("scrap_rifle")
	var hull := _spare("brawler_hull")
	LoadoutBag.pack(rifle)
	var hp := LoadoutBag.pack(hull)
	var n := 2 if hp == "" else 1
	var w := await _world()
	w.end_run(true)
	await _frames(3)
	check(not GameState.get_instance(rifle).is_empty(), "extract: the packed rifle is back in the stash")
	check(GameState.instances_of("scrap_rifle").filter(func(i: Dictionary) -> bool: return String(i["uid"]) == rifle).size() == 1, "and not banked twice")
	check(LoadoutBag.packed().size() == n, "still packed for the next run")
	check(GameState.last_report.contains("Packed bag: %d of %d" % [n, n]), "LAST RUN: packed bag came home")
	w.queue_free()
	await _frames(3)
	# Junk runs leave the bag at home.
	GameState.deploying_junk = true
	w = await _world()
	check(not _in_bag(w.player, rifle) and (GameState.active_run.get("packed", []) as Array).is_empty(), "Junkyard Bot runs leave the bag at home")
	w.end_run(false)
	await _frames(3)
	check(not GameState.get_instance(rifle).is_empty(), "and a junk sever costs no packed spare")
	GameState.deploying_junk = false
	w.queue_free()
	await _frames(3)


func _test_crash() -> void:
	print("-- game closed mid-run")
	var rifle: String = LoadoutBag.packed()[0]
	GameState.begin_run({"map": MapDB.default_map(), "zone": "outer", "zone_name": "Outer Yard", "junk": false, "packed": [rifle]})
	check(GameState.settle_abandoned_run(), "the abandoned run settles")
	check(GameState.get_instance(rifle).is_empty() and GameState.last_report.contains("Packed bag lost"), "a crash mid-run loses the packed spares too")



func _weapon_of_tier(t: int) -> String:
	var ids: Array = PartDB.parts.keys()
	ids.sort()
	for id in ids:
		var p := PartDB.get_part(String(id))
		if String(p.get("slot", "")) == "weapon" and int(p.get("tier", 0)) == t and not bool(p.get("companion_only", false)) and not PartDB.is_junk(String(id)):
			return String(id)
	return ""


func _test_tier_lock() -> void:
	print("-- packed spares over your assembly tier: tier lock and jury-rig cost")
	LoadoutBag.clear()
	var top := HomeBase.max_part_tier()
	var t1 := _weapon_of_tier(top + 1)
	var t2 := _weapon_of_tier(top + 2)
	check(t1 != "" and t2 != "", "weapons one and two tiers over the assembly exist (%s, %s)" % [t1, t2])
	var u1 := GameState.add_part(t1)
	var u2 := GameState.add_part(t2)
	GameState.get_instance(u1)["jury"] = true  # stale stash flag: no receipt
	check(LoadoutBag.pack(u1) == "" and LoadoutBag.pack(u2) == "", "over-tier spares can be packed")
	var w := await _world()
	var p := w.player
	check(p.field_owned.has(u1) and p.field_packed.has(u1), "packed spares are marked packed, not just owned")
	var err := FieldSwap.wear(p, u2, "weapon_l")
	check(err.contains("jury-rig") and String(p.loadout["weapon_l"]) != t2, "two tiers over: a packed spare can't be worn (%s)" % err)
	var cost := int(HomeBase.jury_cost(top + 1).get("scrap", 0))
	GameState.scrap = cost + 5
	err = FieldSwap.wear(p, u1, "weapon_l")
	check(err != "" and FieldSwap.jury_offer and String(p.loadout["weapon_l"]) != t1, "one tier over: wearing it asks for a jury-rig first (%s)" % err)
	err = FieldSwap.wear(p, u1, "weapon_l", true)
	check(err == "" and String(p.loadout["weapon_l"]) == t1 and bool(p.part_instances["weapon_l"].get("jury", false)), "with jury = true it is worn jury-rigged (%s)" % err)
	check(GameState.scrap == 5, "the jury-rig cost was paid (%d of %d left)" % [GameState.scrap, cost + 5])
	w.end_run(true)
	await _frames(3)
	check(GameState.is_equipped(u1) and GameState.is_jury_rigged(u1), "extract: the worn spare stays fitted, jury-rigged")
	for slot in ["weapon_l", "weapon_r"]:
		if String(GameState.equipped.get(slot, "")) == u1:
			GameState.equip(slot, "")
	GameState.remove_part(u1)
	GameState.remove_part(u2)
	w.queue_free()
	await _frames(3)


func _test_cap_at_deploy() -> void:
	print("-- cell cap rechecked at deploy")
	LoadoutBag.clear()
	var chassis_uid := String(GameState.equipped["chassis"])
	var chassis_id := String(GameState.loadout["chassis"])
	# Big chassis in the bay: pack up to its cap.
	var big := GameState.add_part("siege_body")
	GameState.equipped["chassis"] = big
	GameState.loadout["chassis"] = "siege_body"
	var big_cap := LoadoutBag.cell_cap()
	for i in 20:
		var u := GameState.add_part("scrap_rifle")
		if LoadoutBag.pack(u) != "":
			GameState.remove_part(u)
			break
	var packed_n := LoadoutBag.packed().size()
	# Switch to a small chassis: the packed list stays, the cap shrinks.
	GameState.equipped["chassis"] = chassis_uid
	GameState.loadout["chassis"] = chassis_id
	var small_cap := LoadoutBag.cell_cap()
	check(small_cap < big_cap and LoadoutBag.used_cells() > small_cap, "packed %d spares (%d cells) on a Siege Body, cap now %d on a %s" % [packed_n, LoadoutBag.used_cells(), small_cap, PartDB.part_name(chassis_id)])
	var w := await _world()
	var carried: Array = GameState.active_run.get("packed", [])
	check(carried.size() < packed_n and LoadoutBag.used_cells(carried) <= small_cap, "deploy only takes what fits the cap (%d of %d, %d cells)" % [carried.size(), packed_n, LoadoutBag.used_cells(carried)])
	var stayed := 0
	for uid in LoadoutBag.packed():
		if not carried.has(uid):
			stayed += 1
			check(not w.player.field_owned.has(uid) and not _in_bag(w.player, String(uid)), "an over-cap spare is not in the cargo")
			break
	check(stayed > 0 and LoadoutBag.left_home.size() == packed_n - carried.size(), "the excess stays in the stash, still packed")
	check(LoadoutBag.left_home_text().contains("stayed in the stash"), "deploy says so: %s" % LoadoutBag.left_home_text())
	w.end_run(false)
	await _frames(3)
	check(LoadoutBag.packed().size() == packed_n - carried.size(), "a sever only costs the spares that rode along")
	GameState.loadout["chassis"] = chassis_id
	LoadoutBag.clear()
	w.queue_free()
	await _frames(3)
