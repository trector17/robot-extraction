extends Node
## C65 map ladder: Rustfield -> Smelter Row -> Static Docks -> The Crucible.
## Unlock rules from data/maps.json (extractions, Fame rank, pilot level,
## extractions on the previous map, boss key) are read and enforced, the
## mech bay map card lists every rung with its rules, and the two new maps
## build through WorldGen with their own theme (harbour / slag) and hazard.
##
## Run headless:  godot --headless --path . res://tests/map_ladder_test.tscn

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


func _keys(map_id: String) -> Array:
	var out: Array = []
	for r in MapAccess.requirements(map_id):
		out.append(String(r["key"]))
	return out


func _run() -> void:
	print("== Map ladder test (C65) ==")
	GameState.save_path = "user://c65_test_save.json"
	HubState.save_path = "user://c65_test_hub.json"
	GameState.new_game()
	HubState.new_game()
	HubState.fame = 0
	HubState.stats = {}
	Progression.reset()

	# 1. The ladder in data.
	check(MapDB.map_ids() == ["rustfield", "smelter_row", "static_docks", "the_crucible", "the_underworks", "moon_breakers"], "ladder order: %s" % [MapDB.map_ids()])
	var lad := MapAccess.ladder()
	check(lad.size() == 6 and String(lad[2]["name"]) == "Static Docks" and String(lad[3]["name"]) == "The Crucible", "ladder names the new maps")
	check(_keys("rustfield").is_empty(), "Rustfield has no unlock rules")
	check(_keys("static_docks") == ["extracts", "rank", "level", "map_extracts"], "Static Docks rules: %s" % [_keys("static_docks")])
	check(_keys("the_crucible") == ["extracts", "rank", "level", "map_extracts", "boss_key"], "The Crucible rules: %s" % [_keys("the_crucible")])
	var prev_rec := 0
	var prev_fee := -1
	for id in MapDB.map_ids():
		var rec := MapAccess.recommended_rating(String(id))
		var fee := MapAccess.entry_fee(String(id))
		check(rec > prev_rec and fee > prev_fee, "%s: rating %d and fee %d climb the ladder" % [id, rec, fee])
		prev_rec = rec
		prev_fee = fee

	# 2. A new pilot: only Rustfield.
	check(GameState.map_unlocked("rustfield") and not GameState.map_unlocked("static_docks") and not GameState.map_unlocked("the_crucible"), "new pilot: Rustfield open, Docks and Crucible locked")
	check(not GameState.set_deploy_map("static_docks"), "a locked ladder map can't be picked")
	var lt := MapAccess.lock_text("static_docks")
	check(lt.begins_with("Locked: ") and lt.contains("0/6 extractions") and lt.contains("Fame rank Regular") and lt.contains("pilot Lv 6") and lt.contains("0/3 extractions on Smelter Row"), "Docks lock text names every rule: %s" % lt)

	# 3. Meet the Docks rules one by one.
	GameState.extracts = 6
	HubState.fame = FameRank.threshold(1)
	Progression.xp = Progression.xp_for_level(6)
	check(not GameState.map_unlocked("static_docks"), "extractions, rank and level alone don't open the Docks")
	lt = MapAccess.lock_text("static_docks")
	check(lt == "Locked: 0/3 extractions on Smelter Row", "only the previous-map rule is left: %s" % lt)
	HubState.stats["extracts_smelter_row"] = 3
	check(GameState.map_unlocked("static_docks") and MapAccess.lock_text("static_docks") == "", "3 Smelter Row extractions open Static Docks")
	check(GameState.set_deploy_map("static_docks") and GameState.current_deploy_map() == "static_docks", "Static Docks can be picked")

	# 4. The Crucible: previous map + boss key.
	GameState.extracts = 12
	HubState.fame = FameRank.threshold(2)
	Progression.xp = Progression.xp_for_level(10)
	HubState.stats["extracts_static_docks"] = 3
	lt = MapAccess.lock_text("the_crucible")
	check(not GameState.map_unlocked("the_crucible") and lt.contains("boss key") and lt.contains("Static Docks") and not lt.contains("extractions on"), "the boss key still locks The Crucible: %s" % lt)
	HubState.bump_stat("boss_kills_static_docks")
	check(GameState.map_unlocked("the_crucible"), "downing a Docks boss opens The Crucible")

	# 5. Mech bay map card shows the ladder with each rule.
	GameState.extracts = 0
	HubState.fame = 0
	HubState.stats = {}
	Progression.xp = 0
	GameState.set_deploy_map("rustfield")
	var lt_text := MapCard.ladder_text("rustfield")
	check(lt_text.contains("MAP LADDER") and lt_text.contains("Rustfield[/b] · [color=") and lt_text.contains("OPEN"), "ladder marks Rustfield open")
	check(lt_text.contains("Static Docks") and lt_text.contains("The Crucible") and lt_text.contains("The Underworks") and lt_text.contains("Selene Breakers") and lt_text.count("LOCKED") == 5, "ladder lists the 5 locked maps")
	check(lt_text.contains("0/3 extractions on Smelter Row") and lt_text.contains("boss key"), "ladder names each rung's rules")
	var garage: Node = GarageScript.new()
	add_child(garage)
	await _frames(4)
	garage.refresh_all()
	var card: MapCard = garage.map_card
	check(card.ladder != null and card.ladder.is_visible_in_tree() and String(card.ladder.text).contains("Static Docks"), "the mech bay map card shows the ladder")
	check(String(card.count_label.text) == "1/6 unlocked", "map card counts 1/6 unlocked (%s)" % card.count_label.text)
	check(String(garage.map_button.tooltip_text).contains("Static Docks (Locked:"), "MAP button tooltip lists Static Docks' lock")
	garage.queue_free()
	await _frames(2)

	# 6. Distinct themes and hazards.
	var dk := MapDB.get_map("static_docks")
	var cr := MapDB.get_map("the_crucible")
	check(String(dk["hazard"]) == "static" and String(dk["weather"]["start_pattern"]) == "static_squall", "Static Docks drops in under a static squall")
	check(String(dk["terrain"]["water"][0]["style"]) == "harbour" and TerrainFeatures.WATER_STYLE.has("harbour") and TerrainFeatures.STYLE.has("seawall") and TerrainFeatures.HILL_STYLE.has("coal"), "Docks has its own water, wall and hill palette")
	check(String(cr["hazard"]) == "heat" and float(cr["heat_hazard"]["heat_per_second"]) > float(MapDB.get_map("smelter_row")["heat_hazard"]["heat_per_second"]), "The Crucible runs hotter than Smelter Row")
	var w := Weather.new()
	add_child(w)
	var rng := RandomNumberGenerator.new()
	rng.seed = 65
	w.setup("static_docks", rng)
	check(w.current == "static_squall" and float(w.current_visual.get("lightning", 0.0)) >= 0.5, "the squall uses the lightning look (%s)" % w.current)
	w.queue_free()
	check(Loot.zone_cap("static_docks", "red") == PartDB.TIER_LEGENDARY and Loot.zone_cap("the_crucible", "red") == PartDB.TIER_MYSTIC, "loot caps climb: Docks red Legendary, Crucible red Mystic")
	var bosses := 0
	for mid in ["static_docks", "the_crucible"]:
		for zid in ["outer", "red"]:
			for e in MapDB.zone(mid, zid).get("roster", []):
				if bool(e.get("boss", false)) and Loot.section("tables").has(String(e.get("loot", ""))):
					bosses += 1
	check(bosses == 4, "each new map has an Outer Yard and a Red Yard boss with a loot table (%d)" % bosses)

	# 7. Both new maps build and are playable ground.
	for mid in ["static_docks", "the_crucible"]:
		var cfg := WorldGen.config(mid)
		var sp := MapDB.v3(cfg["spawn"])
		var keep: Array = [{"pos": sp, "radius": 18.0}]
		for e in MapDB.extracts(mid):
			keep.append({"pos": MapDB.v3(e["pos"]), "radius": MapDB.extract_radius() + 8.0})
		var world := Node3D.new()
		add_child(world)
		var r2 := RandomNumberGenerator.new()
		r2.seed = 6565
		var info := WorldGen.build(world, mid, r2, keep)
		var bad: Array = []
		for e in MapDB.extracts(mid):
			if not WorldGen.is_walkable(info, MapDB.v3(e["pos"]), 0.5):
				bad.append(String(e["id"]))
		if not WorldGen.is_walkable(info, sp, 0.5):
			bad.append("spawn")
		check(not bool(cfg.get("from_defaults", true)) and bad.is_empty(), "%s builds its own layout; spawn and extracts are open ground %s" % [mid, bad])
		var styles: Array = []
		for wd in info.get("water", []):
			styles.append(String(wd["style"]))
		check(styles == (["harbour"] if mid == "static_docks" else ["slag", "slag"]), "%s water: %s" % [mid, styles])
		check((info.get("bridges", []) as Array).size() >= 3, "%s has bridges over its water" % mid)
		world.queue_free()
		await _frames(2)

	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
