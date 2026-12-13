extends Node
## Field part swaps (FieldSwap + the Tab inventory): wear a part from the
## cargo bag mid-run, the old part goes into the bag, the robot rebuilds,
## and the run end banks found parts you are wearing without ever banking
## your own parts twice. Also the garage stash screen's drop-on-a-row equip.
##
## Run headless:  godot --headless --path . res://tests/field_swap_test.tscn

const YardScript := preload("res://scripts/yard/yard.gd")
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
		await get_tree().physics_frame


func _run() -> void:
	print("== Field swap test ==")
	GameState.save_path = "user://field_swap_test_save.json"
	LootVault.save_path = "user://field_swap_test_loot.json"
	GameState.deploying_junk = false
	await _test_extract()
	await _test_sever()
	await _test_garage_rows()
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


## A part of `ptype` that the pilot can fit, other than `not_id`.
func _fittable(ptype: String, not_id: String) -> String:
	var ids: Array = PartDB.parts.keys()
	ids.sort()
	for id in ids:
		var p := PartDB.get_part(String(id))
		if String(p.get("slot", "")) == ptype and String(id) != not_id and not bool(p.get("junk", false)) \
				and HomeBase.tier_block_reason(int(p.get("tier", 1))) == "":
			return String(id)
	return ""


func _start_yard() -> Node3D:
	GameState.new_game()
	LootVault.new_game()
	LootVault.run_reset()
	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
		(e as Node3D).global_position += Vector3(0, -60, 0)
	return yard


func _cargo_key(p: PlayerRobot, id: String) -> String:
	for e in p.cargo_entries():
		if String(e["kind"]) == "part" and String(e["id"]) == id:
			return String(e["key"])
	return ""


func _test_extract() -> void:
	var yard := await _start_yard()
	var player: PlayerRobot = yard.player
	var hud: Hud = yard.hud
	var old_legs_uid := String(GameState.equipped["legs"])
	var old_legs_id := String(GameState.loadout["legs"])
	var new_legs := _fittable("legs", old_legs_id)
	check(new_legs != "", "found a fittable locomotion part (%s)" % new_legs)
	player.add_cargo(new_legs)
	var inv_before := GameState.inventory.size()

	check(hud.open_inventory(), "Tab opens the inventory")
	await _frames(2)
	var scr := hud.inventory_screen
	var key := _cargo_key(player, new_legs)
	check(scr.pick_up(key), "pick up the found legs")
	check(scr.part_fits_slot(scr.entry(key), "legs") and not scr.part_fits_slot(scr.entry(key), "core"), "held legs light up only the Locomotion row")
	# Drop it on the Locomotion row (same handler as a click on the row)
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	scr._on_slot_row_input(ev, "legs")
	check(String(player.loadout["legs"]) == new_legs and String(player.parts["legs"]["id"]) == new_legs, "the robot wears the found legs right away")
	check(_cargo_key(player, old_legs_id) == old_legs_uid and player.field_owned.get(old_legs_uid, "") == "stash", "the old legs went into the bag, marked as yours")
	check(String(GameState.equipped["legs"]) == old_legs_uid, "the stash build is untouched mid-run")
	check(player.pivots.has("legs") and player.hitboxes.size() == player.parts.size(), "robot body rebuilt (hitboxes %d)" % player.hitboxes.size())
	check(scr.held_key == "" and _cargo_key(player, new_legs) == "", "found legs left the bag")

	# Weapon onto the right arm, with Wear (swap)
	var gun := _fittable("weapon", String(GameState.loadout["weapon_r"]))
	player.add_cargo(gun)
	scr.refresh()
	var gun_key := _cargo_key(player, gun)
	check(scr.wear_key(gun_key, "weapon_r") == "" and String(player.loadout["weapon_r"]) == gun, "Wear (swap) fits a found gun to the right arm")
	check(player.muzzles.has("weapon_r") and player.weapons.profile("weapon_r").size() > 0, "new gun has a muzzle and a weapon profile")

	# A destroyed part is left behind, not put in the bag
	player.parts["weapon_l"]["destroyed"] = true
	var core_gun := _fittable("weapon", gun)
	player.add_cargo(core_gun)
	scr.refresh()
	var n_cargo := player.cargo_parts.size()
	var left_uid := String(GameState.equipped["weapon_l"])
	check(scr.wear_key(_cargo_key(player, core_gun), "weapon_l") == "", "replace a destroyed left arm")
	check(player.cargo_parts.size() == n_cargo - 1 and not player.field_owned.has(left_uid) and not bool(player.parts["weapon_l"]["destroyed"]), "destroyed arm left behind, new arm is healthy")

	# Errors: wrong slot, and a part inside nothing
	player.add_cargo(new_legs)
	scr.refresh()
	check(FieldSwap.wear(player, _cargo_key(player, new_legs), "core") != "", "a part can't go in the wrong slot")
	CargoOps.drop(player, _cargo_key(player, new_legs))
	hud.close_inventory()
	await _frames(2)

	# Extract
	FieldSwap.settle(player, true)
	check(_cargo_key(player, old_legs_id) == "", "extract: your own legs are not in the haul")
	GameState.finish_run(true, LootInteract.haul_for_finish(player), 0, false)
	var worn_legs := GameState.get_instance(String(GameState.equipped["legs"]))
	check(String(worn_legs.get("id", "")) == new_legs and String(GameState.equipped["legs"]) != old_legs_uid, "extract: the found legs are yours and stay fitted")
	check(not GameState.get_instance(old_legs_uid).is_empty() and not GameState.is_equipped(old_legs_uid), "extract: your old legs are back in the stash, unequipped")
	check(String(GameState.get_instance(String(GameState.equipped["weapon_r"])).get("id", "")) == gun and String(GameState.get_instance(String(GameState.equipped["weapon_l"])).get("id", "")) == core_gun, "extract: both found arms stay fitted")
	check(GameState.inventory.size() == inv_before + 3, "extract: exactly the 3 worn finds were added (%d -> %d)" % [inv_before, GameState.inventory.size()])
	check(not bool(worn_legs.get("plain", false)) and float(worn_legs.get("condition", 1.0)) <= GameState.SALVAGE_CONDITION.y + 0.001, "extract: found parts get a salvage condition")
	yard.queue_free()
	await _frames(3)


func _test_sever() -> void:
	var yard := await _start_yard()
	var player: PlayerRobot = yard.player
	var lo_before := GameState.loadout.duplicate()
	var eq_before := GameState.equipped.duplicate()
	var inv_before := GameState.inventory.size()
	var new_legs := _fittable("legs", String(lo_before["legs"]))
	player.add_cargo(new_legs)
	check(FieldSwap.wear(player, _cargo_key(player, new_legs), "legs") == "", "wear found legs")
	# Swap the arms through the bag: right gun off, back on the left is refused? (left is full) -> wear on left swaps
	var right_id := String(lo_before["weapon_r"])
	var gun := _fittable("weapon", right_id)
	player.add_cargo(gun)
	check(FieldSwap.wear(player, _cargo_key(player, gun), "weapon_r") == "", "wear a found gun")
	# Put your own right gun back on the left arm
	var own_key := String(eq_before["weapon_r"])
	if own_key != "":
		check(FieldSwap.wear(player, own_key, "weapon_l") == "" and not player.field_owned.has(own_key), "re-wearing your own part clears its bag mark")
	FieldSwap.settle(player, false)
	check(player.loadout == GameState.active_loadout(), "sever: death rules see the build you deployed")
	for inst in player.cargo_instances:
		check(GameState.get_instance(String((inst as Dictionary).get("uid", ""))).is_empty(), "sever: none of your own parts are left in the lost haul")
	GameState.finish_run(false, LootInteract.haul_for_finish(player), 0, false)
	check(GameState.equipped == eq_before and GameState.inventory.size() == inv_before, "sever: found parts you wore are lost, your build comes home as deployed")
	yard.queue_free()
	await _frames(3)


func _test_garage_rows() -> void:
	GameState.new_game()
	LootVault.new_game()
	var garage: Node = GarageScript.new()
	add_child(garage)
	await _frames(3)
	var scr: InventoryScreen = garage.open_inventory()
	await _frames(2)
	var spare_gun := ""
	for inst in GameState.inventory:
		if String(PartDB.get_part(String(inst["id"])).get("slot", "")) == "weapon" and not GameState.is_equipped(String(inst["uid"])):
			spare_gun = String(inst["uid"])
			break
	check(spare_gun != "", "a spare gun in the stash")
	scr.pick_up(spare_gun)
	check(scr.part_fits_slot(scr.entry(spare_gun), "weapon_r"), "held gun lights up the arm rows")
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	scr._on_slot_row_input(ev, "weapon_r")
	check(String(GameState.equipped["weapon_r"]) == spare_gun, "garage: drop a stash part on the Right arm row to equip it there")
	scr.close()
	await _frames(2)
	garage.queue_free()
	await _frames(2)
