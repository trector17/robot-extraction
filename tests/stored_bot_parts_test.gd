extends Node
## Robot Storage owns its parts (Tyler 12/17): a part fitted to a robot in a
## storage bay is hidden from the stash and can't be sold, fenced, broken
## down, recycled, used as fuse fodder or fitted to another robot until its
## bay is made active or cleared. Old saves where two robots shared a part
## are repaired on load.

const GarageLogic := preload("res://scripts/garage/garage_logic.gd")

var checks := 0
var failed := 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failed += 1
		print("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _in_stash(uid: String) -> bool:
	for e in InvItems.stash_entries():
		if String(e.get("key", "")) == uid:
			return true
	return false


func _in_garage(uid: String) -> bool:
	for inst in GarageLogic.stash("all", "tier"):
		if String(inst["uid"]) == uid:
			return true
	return false


## No part on two robots: each uid in at most one bay, and fitted parts are
## claimed by no bay or by the active robot's bay.
func _one_owner() -> bool:
	var seen := {}
	for i in Customize.LOADOUT_SLOTS:
		var eq: Dictionary = Customize.get_loadout(i).get("equipped", {})
		for s in eq:
			var u := String(eq[s])
			if u == "":
				continue
			if seen.has(u):
				return false
			seen[u] = i
	var home := GameState.active_bay()
	for s in GameState.equipped:
		var u := String(GameState.equipped[s])
		if seen.has(u) and int(seen[u]) != home:
			return false
	return true


## A loadout saved under a number with no built bay is a template: its parts
## stay in the stash, free to fit or sell, and it never takes parts from a bay.
func _templates() -> void:
	HomeBase.state()["unlocked"] = false
	check(GameState.is_template(0), "no storage built: every saved loadout is a template")
	var gun := String(GameState.equipped["weapon_r"])
	var gun_id := String(GameState.get_instance(gun)["id"])
	Customize.save_loadout(0)
	check(not _in_stash(gun) and not _in_garage(gun), "a part fitted to the current robot is in neither stash list")
	check(GarageLogic.stash("all", "tier", true).any(func(i: Dictionary) -> bool: return String(i["uid"]) == gun), "the workshop list still has it")
	GameState.equip("weapon_r", "")
	check(not GameState.is_stored(gun) and _in_stash(gun) and _in_garage(gun), "taken off, a part named by a template shows in both stash lists")
	check(VendorLogic.sell_block_reason_uid(gun) == "", "and it isn't locked")
	var r := Customize.apply_loadout(0, false)
	check(bool(r["ok"]) and String(GameState.equipped["weapon_r"]) == gun, "loading the template fits the same copy again")
	# Two bays built: bay 1 is a robot, loadout 5 is still a template.
	HomeBase.state()["unlocked"] = true
	(HomeBase.state()["stations"] as Dictionary)["storage"] = 1
	Customize.save_loadout(4)
	check(not Customize.get_loadout(0).is_empty() and GameState.stored_bay(gun) == 0, "saving a template leaves bay 1's robot whole")
	GameState.equip("weapon_r", "")
	check(not _in_stash(gun) and not _in_garage(gun), "bay 1's robot keeps its part out of both stash lists")
	# Another robot active: the template can't pull the part out of bay 1.
	for s in PartDB.SLOTS:
		var cur := String(GameState.equipped.get(s, ""))
		if cur != "":
			GameState.equip(s, GameState.add_part(String(GameState.get_instance(cur)["id"])))
	check(GameState.active_bay() == -1, "a robot built from spares belongs to no bay")
	Customize.apply_loadout(4, false)
	check(String(GameState.equipped.get("weapon_r", "")) != gun and GameState.stored_bay(gun) == 0, "loading the template leaves bay 1's %s in bay 1" % gun_id)
	for i in Customize.LOADOUT_SLOTS:
		Customize.loadouts[i] = {}
	GameState.new_game()


func _run() -> void:
	GameState.save_path = "user://stored_parts_test_save.json"
	Customize.save_path = "user://stored_parts_test_custom.json"
	HubState.save_path = "user://stored_parts_test_hub.json"
	for i in Customize.LOADOUT_SLOTS:
		Customize.loadouts[i] = {}
	GameState.new_game()
	_templates()
	# All six bays built from here on, so every saved loadout is a real robot.
	HomeBase.state()["unlocked"] = true
	(HomeBase.state()["stations"] as Dictionary)["storage"] = 3
	check(not GameState.is_template(5), "six bays built: no loadout is a template")
	var slot := "chassis"
	var u := String(GameState.equipped.get(slot, ""))
	var pid := String(GameState.get_instance(u).get("id", ""))
	check(u != "", "starter robot has a chassis")

	# Store the robot in bay 1, then fit a spare chassis in its place.
	Customize.save_loadout(0)
	var spare := GameState.add_part(pid)
	check(GameState.equip(slot, spare) == "", "fit a spare chassis on the active robot")
	check(GameState.is_stored(u) and GameState.stored_bay(u) == 0, "the swapped-off chassis stays with the robot in bay 1")
	check(not _in_stash(u) and _in_stash(spare) == false, "stored part is not in the stash (and the fitted one isn't either)")
	check(not _in_garage(u), "stored part is not in the garage parts list")
	check(VendorLogic.sell_block_reason_uid(u) != "" and VendorLogic.sell_uid(u) == 0 and not GameState.get_instance(u).is_empty(), "Gearhead won't buy a stored part")
	var copies := VendorLogic.stash_copies().filter(func(c: Dictionary) -> bool: return String(c["uid"]) == u)
	check(copies.is_empty(), "stored part isn't on the SELL mat")
	check(VendorLogic.cheapest_spare(pid) != u, "selling by id never picks the stored copy")
	check(not bool(LootVault.fence_part(u).get("ok", false)) and not GameState.get_instance(u).is_empty(), "the fence won't take a stored part")
	check(Workshop.breakdown(u) != "" and not GameState.get_instance(u).is_empty(), "Workshop won't break down a stored part")
	check(not HomeRecycler.candidates().any(func(d: Dictionary) -> bool: return String(d["uid"]) == u), "recycler belt skips the stored part")
	var spare2 := GameState.add_part(pid)
	check(not Workshop.fuse_partners(spare2).has(u), "stored part isn't fuse fodder")
	GameState.remove_part(spare2)

	# Same robot (bay 1 is still the active robot's bay): it can go back on.
	check(GameState.active_bay() == 0, "active robot came from bay 1")
	check(GameState.equip(slot, u) == "", "the stored part refits to its own robot")
	check(GameState.equip(slot, spare) == "", "swap the spare back on")

	# Store the active robot in bay 2: its parts move there; bay 1 keeps the chassis.
	var e2 := Customize.save_loadout(1)
	check((e2.get("moved_from", []) as Array).has(0), "storing in bay 2 moves the shared parts out of bay 1")
	check(GameState.stored_bay(u) == 0 and GameState.active_bay() == 1, "bay 1 keeps only its chassis, the active robot is bay 2's")
	check(_one_owner(), "no part sits on two robots")
	var why := GameState.equip(slot, u)
	check(why.contains("storage bay 1"), "another robot can't take bay 1's chassis: " + why)
	check(GameState.equip_id(slot, pid) == "" and String(GameState.equipped[slot]) != u, "equip by id never grabs the stored copy")

	# Storing an unchanged robot into a second bay moves it (bay empties).
	Customize.loadouts[2] = {}
	Customize.save_loadout(2)
	check(Customize.get_loadout(1).is_empty() and _one_owner(), "storing the same robot in another bay moves it there")

	# MAKE ACTIVE bay 1: its chassis goes on, no part ends up on two robots.
	var r := Customize.apply_loadout(0, false)
	check(bool(r.get("ok", false)) and String(GameState.equipped[slot]) == u, "MAKE ACTIVE fits bay 1's own chassis")
	check(_one_owner(), "after MAKE ACTIVE no part sits on two robots")
	check(GameState.fit_bay == -1, "fit_bay resets after applying")

	# Old saves: two bays sharing a part get repaired on load.
	for i in Customize.LOADOUT_SLOTS:
		Customize.loadouts[i] = {}
	GameState.equip(slot, spare)
	for inst in GameState.instances_of(pid).duplicate():
		if not GameState.is_equipped(String(inst["uid"])):
			GameState.remove_part(String(inst["uid"]))
	var x := GameState.add_part(pid)
	var x_spare := GameState.add_part(pid)
	var ids := GameState.loadout.duplicate()
	Customize.loadouts[3] = {"name": "A", "ids": ids.duplicate(), "equipped": {slot: x}, "paint": {}}
	Customize.loadouts[4] = {"name": "B", "ids": ids.duplicate(), "equipped": {slot: x}, "paint": {}}
	Customize.loadouts[5] = {"name": "C", "ids": ids.duplicate(), "equipped": {slot: x}, "paint": {}}
	Customize.save_custom()
	Customize.load_custom()
	var eq3 := String((Customize.get_loadout(3)["equipped"] as Dictionary)[slot])
	var eq4 := String((Customize.get_loadout(4)["equipped"] as Dictionary)[slot])
	var eq5 := String((Customize.get_loadout(5)["equipped"] as Dictionary)[slot])
	check(eq3 == x, "load keeps the shared part on the first bay")
	check(eq4 == x_spare, "the second bay gets a free spare copy")
	check(eq5 == "" and HomeStorage.missing_parts(5) >= 1, "with no spare left the slot reads missing")
	check(_one_owner(), "loaded save has one owner per part")
	# A part on the active robot also claimed by a bay that isn't the active robot's.
	for i in Customize.LOADOUT_SLOTS:
		Customize.loadouts[i] = {}
	Customize.save_loadout(1)
	Customize.loadouts[0] = {"name": "Old", "ids": ids.duplicate(), "equipped": {slot: String(GameState.equipped[slot])}, "paint": {}}
	Customize.save_custom()
	Customize.load_custom()
	check(_one_owner(), "a part on the active robot and another bay is repaired on load")

	for i in Customize.LOADOUT_SLOTS:
		Customize.loadouts[i] = {}
	Customize.save_custom()
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)
