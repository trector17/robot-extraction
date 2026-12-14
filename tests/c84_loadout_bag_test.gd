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
	GameState.new_game()
	LootVault.new_game()
	LootVault.run_reset()
	_test_rules()
	await _test_garage()
	await _test_sever()
	await _test_extract()
	_test_crash()
	SafeSave.remove_all(GameState.save_path)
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
