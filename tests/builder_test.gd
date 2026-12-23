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
	# C76: repair/refine/fuse spend hub Credits, so keep the hub save throwaway too.
	HubState.save_path = "user://builder_test_hub.json"
	HubState.new_game()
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
	# Review fixes: chips aren't upgradable; fusion keeps the highest refine and spares refined copies.
	var chip_uid := String(GameState.equipped["chip"])
	check(not Workshop.can_refine(chip_uid) and Workshop.fuse(chip_uid) != "" and Workshop.repair_cost(chip_uid) == 0, "AI chips can't be refined, fused or repaired")
	var saws: Array[String] = []
	for i in 4:
		saws.append(GameState.add_part("buzz_saw"))
	GameState.get_instance(saws[1])["refine"] = 2
	check(Workshop.fuse_partners(saws[0]).back() == saws[1], "fusion uses unrefined copies first")
	for u in Workshop.fuse_partners(saws[0]):
		if u != saws[1] and u != saws[2]:
			GameState.remove_part(u)
	check(Workshop.fuse(saws[0]) == "" and int(GameState.get_instance(saws[0])["refine"]) == 2, "fusion keeps the highest refine level")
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
	check(GameState.owned("coolant_logic") == 1 and GameState.loadout["chip"] == "coolant_logic", "v1 migration grants and fits the starter AI chip")
	check(GameState.loadout["head"] == "scrap_visor", "v1 migration grants and fits the starter head")
	check(GameState.inventory.size() == 7 and GameState.loadout["weapon_r"] == "scrap_rifle" and GameState.equipped["weapon_l"] != GameState.equipped["weapon_r"], "version 1 save migrates to instances")

	# A v2 save from before heads existed gets the starter visor exactly once.
	GameState.save_game()
	var pre: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(GameState.save_path))
	var kept: Array = []
	for pinst in pre["inventory"]:
		if String(pinst["id"]) != "scrap_visor":
			kept.append(pinst)
	pre["inventory"] = kept
	pre["equipped"]["head"] = ""
	pre.erase("starters_granted")
	f = FileAccess.open(GameState.save_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(pre))
	f.close()
	GameState.load_game()
	check(GameState.owned("scrap_visor") == 1 and GameState.loadout["head"] == "scrap_visor", "old v2 save gets the starter head fitted")
	GameState.remove_part(String(GameState.equipped["head"]))
	GameState.save_game()
	GameState.load_game()
	check(GameState.owned("scrap_visor") == 0, "the starter head is granted only once")
	GameState.add_part("scrap_visor")
	GameState.equip_id("head", "scrap_visor")

	# A corrupt v2 save (wrong slot, one uid fitted twice) is repaired on load.
	var frame_uid := String(GameState.equipped["chassis"])
	var gun_uid := String(GameState.equipped["weapon_l"])
	GameState.save_game()
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(GameState.save_path))
	raw["equipped"]["core"] = frame_uid
	raw["equipped"]["weapon_r"] = gun_uid
	f = FileAccess.open(GameState.save_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(raw))
	f.close()
	GameState.load_game()
	var cs := GameState.compute_stats(GameState.loadout)
	check(GameState.loadout["core"] == "battery_core" and String(GameState.equipped["weapon_l"]) != String(GameState.equipped["weapon_r"]), "bad equipped data is re-validated on load")
	check((cs["errors"] as Array).is_empty(), "repaired build can still deploy %s" % [cs["errors"]])

	_test_bodies_and_heads()

	SafeSave.remove_all(GameState.save_path)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


## Body and head variety: every variant has a look and a tradeoff.
func _test_bodies_and_heads() -> void:
	check(PartDB.SLOTS.has("head") and PartDB.OPTIONAL_SLOTS.has("head"), "head is an optional slot")
	var heads := PartDB.ids_of_type("head")
	var tiers := {}
	var head_styles := {}
	var all_trade := true
	for id in heads:
		var p := PartDB.get_part(id)
		tiers[int(p["tier"])] = true
		head_styles[String(p.get("style", ""))] = true
		if not bool(p.get("junk", false)) and not _has_tradeoff(p.get("mods", {})):
			all_trade = false
			print("    no tradeoff: ", id)
	check(heads.size() >= 10, "at least 10 heads (%d)" % heads.size())
	check(tiers.has(1) and tiers.has(2) and tiers.has(3) and tiers.has(5) and tiers.has(6), "heads at tiers 1-3 and Legendary / Mystic")
	check(head_styles.size() >= 10, "heads have %d distinct looks" % head_styles.size())
	var body_styles := {}
	var bodies_ok := true
	for id in PartDB.ids_of_type("chassis"):
		var p := PartDB.get_part(id)
		if bool(p.get("companion_only", false)):
			continue
		if not p.has("style") or not p.has("mods"):
			continue  # parts added by other threads without a style use the default body
		body_styles[String(p["style"])] = true
		if not bool(p.get("junk", false)) and not _has_tradeoff(p["mods"]):
			bodies_ok = false
			print("    no tradeoff: ", id)
	check(body_styles.size() >= 9, "bodies have %d distinct looks" % body_styles.size())
	check(all_trade and bodies_ok, "every head and styled body has an upside and a downside")

	# Stats: armour, aim and scanner flow through BuildStats.
	var lo := {"chassis": "bastion_hull", "head": "bastion_cupola", "legs": "heavy_treads", "weapon_l": "scrap_rifle", "weapon_r": "", "core": "reactor_core", "chip": ""}
	var s := BuildStats.compute(lo)
	check(float(s["armor_mult"]) < 0.85, "Bastion hull + cupola armour cuts damage (x%.2f)" % float(s["armor_mult"]))
	var lo2 := lo.duplicate()
	lo2["head"] = "marksman_eye"
	var s2 := BuildStats.compute(lo2)
	check(float(s2["spread_mult"]) < 1.0 and float(s2["scanner_mult"]) < float(s["scanner_mult"]), "Marksman Eye tightens aim but shortens the scanner")
	lo2["head"] = "lookout_dome"
	check(float(BuildStats.compute(lo2)["scanner_mult"]) > 1.4, "Lookout Dome extends the scanner")
	var no_head := lo.duplicate()
	no_head["head"] = ""
	check(BuildStats.compute(no_head)["errors"].is_empty(), "a build without a head is still valid")

	# Visuals: every body and head style builds, and a fitted head gets its own hitbox slot.
	var root := Node3D.new()
	add_child(root)
	var ok := true
	for id in PartDB.ids_of_type("chassis"):
		for hid in [""] + heads:
			if hid != "" and id != "light_frame":
				continue
			var holder := Node3D.new()
			root.add_child(holder)
			var info := RobotBuilder.build(holder, {"chassis": id, "head": hid, "legs": "scout_wheels", "weapon_l": "scrap_rifle", "core": "battery_core"}, "player")
			if hid != "" and not (info["slots"] as Dictionary).has("head"):
				ok = false
			if hid == "" and (info["slots"] as Dictionary).has("head"):
				ok = false
	check(ok, "every body and head style builds; fitted heads get a hitbox")
	var hb := Node3D.new()
	root.add_child(hb)
	var hinfo := RobotBuilder.build(hb, {"chassis": "brawler_hull", "head": "bucket_helm", "legs": "scout_wheels", "core": "battery_core"}, "player")
	var cs: Dictionary = hinfo["slots"]["chassis"]
	var hs: Dictionary = hinfo["slots"]["head"]
	var chassis_top := float((cs["pos"] as Vector3).y) + float((cs["shape"] as BoxShape3D).size.y) * 0.5
	check(float((hs["pos"] as Vector3).y) > chassis_top, "head hitbox sits above the chassis hitbox (reachable)")
	var a := Node3D.new()
	root.add_child(a)
	RobotBuilder.build(a, {"chassis": "turtle_dome", "legs": "scout_wheels", "core": "battery_core"}, "player")
	var b := Node3D.new()
	root.add_child(b)
	RobotBuilder.build(b, {"chassis": "razorback_wedge", "legs": "scout_wheels", "core": "battery_core"}, "player")
	# Code-built bodies differ in mesh count; GLB bodies are told apart by their model id.
	var a_ch := a.get_node("chassis")
	var b_ch := b.get_node("chassis")
	var a_model := "" if not a_ch.find_children("*", "Node3D", true, false).any(func(n): return n.has_meta("part_model")) else String(a_ch.find_children("*", "Node3D", true, false).filter(func(n): return n.has_meta("part_model"))[0].get_meta("part_model"))
	var b_model := "" if not b_ch.find_children("*", "Node3D", true, false).any(func(n): return n.has_meta("part_model")) else String(b_ch.find_children("*", "Node3D", true, false).filter(func(n): return n.has_meta("part_model"))[0].get_meta("part_model"))
	check(_mesh_count(a_ch) != _mesh_count(b_ch) or (a_model != "" and a_model != b_model), "dome and wedge bodies are built differently")
	root.queue_free()


func _has_tradeoff(mods: Variant) -> bool:
	if not (mods is Dictionary):
		return false
	var up := false
	var down := false
	for k in mods:
		var v := float(mods[k])
		var good := (v > 0.0) != BuildStats.LOWER_IS_BETTER.has(String(k))
		if good:
			up = true
		else:
			down = true
	return up and down


func _mesh_count(n: Node) -> int:
	var c := 1 if n is MeshInstance3D else 0
	for ch in n.get_children():
		c += _mesh_count(ch)
	return c
