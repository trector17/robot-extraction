extends Node
## Robot builder tests: unique part instances, build stats (chips, set
## bonuses, condition, stars, refine), workshop actions and save migration.
##
## Run headless:  godot --headless --path . res://tests/builder_test.tscn
## Uses its own save file, so your real save is untouched.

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


func _run() -> void:
	print("== Robot builder test ==")
	GameState.save_path = "user://builder_test_save.json"
	GameState.new_game()

	# 1. Data
	check(PartDB.SLOTS.has("chip"), "AI chip slot exists")
	check(PartDB.families.size() >= 2, "part families loaded (%d)" % PartDB.families.size())
	check(PartDB.ids_of_type("chip").size() >= 2, "AI chips loaded")
	for id in PartDB.parts:
		var p: Dictionary = PartDB.parts[id]
		var ok := p.has("name") and p.has("slot") and PartDB.PART_TYPES.has(String(p["slot"])) and p.has("tier")
		if String(p.get("slot", "")) == "weapon":
			ok = ok and p.has("damage") and p.has("fire_rate") and p.has("kind") and p.has("dmg_type")
		if not ok:
			check(false, "part %s has required fields" % id)
		if p.has("family") and not PartDB.families.has(String(p["family"])):
			check(false, "part %s family %s is defined" % [id, p["family"]])
		if p.has("fab_research") and not PartDB.research.has(String(p["fab_research"])):
			check(false, "part %s research %s is defined" % [id, p["fab_research"]])

	# 2. Instances
	check(GameState.inventory.size() > 0 and GameState.inventory[0].has("uid"), "stash holds part instances")
	check(GameState.loadout["chassis"] == "light_frame", "starter loadout mirrored as ids")
	var uids := {}
	for inst in GameState.inventory:
		uids[inst["uid"]] = true
	check(uids.size() == GameState.inventory.size(), "every instance has a unique uid")
	var rifle_uid := String(GameState.equipped["weapon_l"])
	check(GameState.equip("weapon_r", rifle_uid) == "" and GameState.equipped["weapon_l"] == "", "moving a part between arms unequips the old arm")
	check(GameState.equip("chassis", rifle_uid) != "", "a rifle can't go in the chassis slot")
	GameState.equip("weapon_l", rifle_uid)
	GameState.equip_id("weapon_r", "buzz_saw")
	var loot_uid := GameState.add_part({"id": "ion_laser", "condition": 0.5, "stars": 0, "refine": 0, "affixes": []})
	check(GameState.get_instance(loot_uid)["condition"] == 0.5, "add_part accepts a Loot-style instance dict")
	var none := GameState.add_part("not_a_part")
	check(none == "", "unknown part ids are rejected")

	# 3. Stats
	var lo := GameState.loadout
	var base := GameState.compute_stats(lo)
	check(base["errors"].is_empty(), "starter build valid with chip")
	check(base["part_data"].has("chip") and base["mods"].has("cooling_pct"), "chip mods applied")
	var no_chip := lo.duplicate()
	no_chip["chip"] = ""
	check(GameState.compute_stats(no_chip)["cooling"] < base["cooling"], "Coolant Logic raises cooling")
	var hyd := {"chassis": "brawler_hull", "legs": "heavy_treads", "weapon_l": "power_fist", "weapon_r": "", "core": "reactor_core", "chip": ""}
	var hs := GameState.compute_stats(hyd)
	check(hs["sets"].has("hydraulic"), "3 Hydraulic parts activate the set bonus")
	check(is_equal_approx(hs["hp_mult"], 1.1), "Hydraulic set gives +10% part health")
	var worn := BuildStats.effective_part("scrap_rifle", {"condition": 0.0, "stars": 0, "refine": 0})
	var mint := BuildStats.effective_part("scrap_rifle", {"condition": 1.0, "stars": 0, "refine": 0})
	var starred := BuildStats.effective_part("scrap_rifle", {"condition": 1.0, "stars": 2, "refine": 1})
	check(float(worn["health"]) < float(mint["health"]), "worn parts have less health")
	check(float(starred["damage"]) > float(mint["damage"]) and int(starred["tier"]) == int(mint["tier"]) + 1, "stars and refine boost stats and tier")
	check(base["overheat_secs"] != 0.0 and base["dps"] > 0.0, "heat and DPS readouts computed")

	# 4. Workshop
	GameState.scrap = 1000
	var inst := GameState.get_instance(loot_uid)
	var rc := Workshop.repair_cost(loot_uid)
	check(rc > 0 and Workshop.repair(loot_uid) == "" and inst["condition"] == 1.0 and GameState.scrap == 1000 - rc, "repair restores condition for Scrap")
	check(Workshop.fabricate("scrap_rifle") == "", "fabricate a Scrap Rifle")
	check(Workshop.fabricate("walker_legs") != "", "Walker Legs locked behind research")
	check(Workshop.do_research("servo_mechanics") == "" and Workshop.fabricate("walker_legs") == "", "research unlocks the Walker Legs recipe")
	Workshop.fabricate("scrap_rifle")
	var rifles := GameState.owned("scrap_rifle")
	check(Workshop.fuse(rifle_uid) == "", "fuse three Scrap Rifles")
	check(GameState.owned("scrap_rifle") == rifles - 2 and int(GameState.get_instance(rifle_uid)["stars"]) == 1, "fusion keeps one rifle at 1 star")
	check(GameState.equipped["weapon_l"] == rifle_uid, "fused part stays equipped")
	check(Workshop.refine(rifle_uid) == "" and int(GameState.get_instance(rifle_uid)["refine"]) == 1, "refine raises a part one tier")
	var before := GameState.scrap
	var val := Workshop.breakdown_value(loot_uid)
	check(Workshop.breakdown(loot_uid) == "" and GameState.scrap == before + val and GameState.get_instance(loot_uid).is_empty(), "break down a part into Scrap")
	check(Workshop.breakdown(rifle_uid) != "", "can't break down an equipped part")

	# 5. Runs: salvage arrives worn, equipped parts wear
	var cond_before := float(GameState.get_instance(rifle_uid)["condition"])
	GameState.finish_run(true, ["slug_cannon"], 10, false)
	var cannon: Dictionary = GameState.instances_of("slug_cannon")[0]
	check(float(cannon["condition"]) < 1.0, "salvaged part comes home worn (%.2f)" % float(cannon["condition"]))
	check(float(GameState.get_instance(rifle_uid)["condition"]) < cond_before, "equipped parts wear after a run")

	# 6. Save round trip and v1 migration
	GameState.save_game()
	var count := GameState.inventory.size()
	var eq := GameState.equipped.duplicate()
	GameState.load_game()
	check(GameState.inventory.size() == count and GameState.equipped == eq, "save round trip keeps instances and equipped uids")
	var f := FileAccess.open(GameState.save_path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": 1, "inventory": {"light_frame": 1, "scout_wheels": 1, "scrap_rifle": 2, "battery_core": 1},
		"loadout": {"chassis": "light_frame", "legs": "scout_wheels", "weapon_l": "scrap_rifle", "weapon_r": "scrap_rifle", "core": "battery_core"}, "scrap": 5}))
	f.close()
	GameState.load_game()
	check(GameState.inventory.size() == 5 and GameState.loadout["weapon_r"] == "scrap_rifle" and GameState.equipped["weapon_l"] != GameState.equipped["weapon_r"], "version 1 save migrates to instances")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameState.save_path))
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
