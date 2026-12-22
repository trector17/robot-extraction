extends Node
## C61 (improvements H5): per-run yard conditions. Each map rolls one
## condition + one weather forecast per run number (repeatable, like the
## C47 exit roll); the Intel Table board, the map card and the yard agree;
## each condition really changes the yard.
## Run headless:  godot --headless --path . res://tests/yard_conditions_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const HubScript := preload("res://scripts/hub/hub.gd")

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
	await get_tree().process_frame
	await get_tree().process_frame


func _new_world(cond: String) -> DeployWorld:
	var w: DeployWorld = DeployWorldScript.new()
	w.set_meta("seed", 777)
	w.set_meta("condition", cond)
	add_child(w)
	await _frames(6)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	if w.events:
		w.events.process_mode = Node.PROCESS_MODE_DISABLED
	return w


func _roster_total(w: DeployWorld) -> int:
	var n := 0
	for z in w.director.spawned_by_zone:
		n += int(w.director.spawned_by_zone[z])
	return n


func _run() -> void:
	print("== Yard conditions test (C61) ==")
	GameState.save_path = "user://yard_cond_test_save.json"
	HubState.save_path = "user://yard_cond_test_hub.json"
	LootVault.save_path = "user://yard_cond_test_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	GameState.deploying_junk = false
	GameState.extracts = 99

	# 1. The roll: repeatable per map + run, varies, every condition comes up.
	var ids: Array = YardConditions.conditions().keys()
	check(ids.size() >= 5 and ids.has("quiet"), "data/yard_conditions.json has a quiet result and at least 4 real conditions")
	check(YardConditions.condition_id("rustfield", 0) == "quiet" and YardConditions.condition_id("smelter_row", 0) == "quiet", "the very first run is always a Quiet Yard (calm_runs)")
	for map_id in MapDB.map_ids():
		var seen := {}
		var repeat := true
		var wx_ok := true
		for runs in range(1, 201):
			var c := YardConditions.condition_id(String(map_id), runs)
			repeat = repeat and c == YardConditions.condition_id(String(map_id), runs)
			seen[c] = true
			var wx := YardConditions.weather_for(String(map_id), runs)
			wx_ok = wx_ok and wx == YardConditions.weather_for(String(map_id), runs) and HomeIntelTable.patterns_for(String(map_id)).has(wx)
		check(repeat, "%s: the condition roll repeats for the same run number" % map_id)
		check(seen.size() == ids.size(), "%s: every condition comes up over 200 runs (%d/%d)" % [map_id, seen.size(), ids.size()])
		check(wx_ok, "%s: the weather forecast is repeatable and a real pattern for the map" % map_id)
	var differs := false
	for runs in range(1, 30):
		if YardConditions.condition_id("rustfield", runs) != YardConditions.condition_id("smelter_row", runs):
			differs = true
	check(differs, "maps roll their conditions independently")

	# 2. Board, intel, map card and forecast agree.
	GameState.runs = 3
	GameState.set_deploy_map("rustfield")
	var board := YardConditions.board()
	check(board.size() == MapDB.map_ids().size(), "the conditions board has one row per map")
	HomeBase.debug_unlock_all()
	check(HomeBase.forecast_weather("smelter_row") == YardConditions.weather_for("smelter_row"), "the forecast exists for every map, not only the next one")
	HomeBase.state().erase("intel")
	var intel := HomeIntelTable.ensure_intel("2026-01-01", 3)
	check(String(intel["weather"]) == YardConditions.weather_for("rustfield", 3), "the intel holo forecast is the per-run forecast")
	# Intel cached today by an older build kept a random weather: it is corrected, crate kept.
	var stale_wx := ""
	for pid in HomeIntelTable.patterns_for("rustfield"):
		if String(pid) != String(intel["weather"]):
			stale_wx = String(pid)
	(HomeBase.state()["intel"] as Dictionary)["weather"] = stale_wx
	(HomeBase.state()["intel"] as Dictionary)["weather_name"] = "Stale"
	var crate0: Array = (intel["crate_pos"] as Array).duplicate()
	var fixed := HomeIntelTable.ensure_intel("2026-01-01", 3)
	check(stale_wx != "" and String(fixed["weather"]) == YardConditions.weather_for("rustfield", 3) and String(fixed["weather_name"]) != "Stale" \
			and fixed["crate_pos"] == crate0, "intel cached before the seeded forecast is corrected to it (crate kept)")
	var run_cond := -1
	for r in range(1, 40):
		if not YardConditions.is_quiet(YardConditions.condition("rustfield", r)):
			run_cond = r
			break
	GameState.runs = run_cond
	var cond := YardConditions.condition("rustfield")
	check(MapCard.info_text("rustfield").contains(String(cond["name"])), "the mech bay map card names this run's condition (%s)" % cond["name"])

	# 3. Effects, pure helpers.
	check(YardConditions.roster_count({"roster_mult": 1.4}, 5) == 7 and YardConditions.roster_count({}, 5) == 5, "Heavy Patrols scales roster counts")
	check(YardConditions.call_seconds({"call_mult": 1.6}, 60.0) == 96.0, "Lift Strike stretches lift call-in time")
	check(YardConditions.bounty({"bounty_bot": 15, "bounty_rival": 120}, 4, 1) == 180 and YardConditions.bounty({}, 4, 1) == 0, "Bounty Season pays per bot and per rival")
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var base := Loot.roll("e_heavy", rng, "rustfield", "outer")
	Loot.scrap_mult = 1.5
	rng.seed = 99
	var rush := Loot.roll("e_heavy", rng, "rustfield", "outer")
	Loot.scrap_mult = 1.0
	var s0 := 0
	var s1 := 0
	for d in base:
		if String(d["kind"]) == "scrap": s0 += int(d["amount"])
	for d in rush:
		if String(d["kind"]) == "scrap": s1 += int(d["amount"])
	check(s0 > 0 and s1 == roundi(s0 * 1.5), "Scrap Rush: the same roll gives 1.5x Scrap (%d -> %d)" % [s0, s1])

	# 4. In the yard.
	GameState.runs = 0
	var w := await _new_world("quiet")
	var quiet_bots := _roster_total(w)
	var quiet_rivals := int(w.director.rival_cfg["max_alive"])
	var quiet_call := 0.0
	for p in w.extract_points:
		if p.mode == "call_in":
			quiet_call = p.call_seconds
	check(Loot.scrap_mult == 1.0 and not w.weather.is_night(), "Quiet Yard: no Scrap bonus, normal drop-in time")
	check(w.hud.condition_chip != null and not w.hud.condition_chip.visible, "Quiet Yard: no HUD condition chip")
	w.queue_free()
	await _frames(4)

	w = await _new_world("heavy_patrols")
	check(_roster_total(w) > quiet_bots, "Heavy Patrols: more rogue bots in the yard (%d vs %d)" % [_roster_total(w), quiet_bots])
	w.queue_free()
	await _frames(4)

	w = await _new_world("scrap_rush")
	check(is_equal_approx(Loot.scrap_mult, 1.5), "Scrap Rush is live in the yard")
	check(w.hud.condition_chip.visible and w.hud.condition_chip.text.contains("SCRAP RUSH"), "Scrap Rush: HUD chip names the condition (%s)" % w.hud.condition_chip.text)
	var bot: Robot = null
	for r in w.director._robots:
		if is_instance_valid(r) and not (r as Robot).dead:
			bot = r
			break
	if bot:
		for c in bot.died.get_connections():  # loose wreck scrap only (no pocket roll)
			bot.died.disconnect(c["callable"])
		bot._scrap_from_destroyed = 2
		bot.die()
		check(bot.salvage_scrap == 15, "Scrap Rush: a wreck's loose Scrap is 1.5x too (10 -> %d)" % bot.salvage_scrap)
	else:
		check(false, "Scrap Rush yard has a rogue bot to wreck")
	w.queue_free()
	await _frames(4)
	check(Loot.scrap_mult == 1.0, "Scrap Rush ends when the yard closes")

	w = await _new_world("lift_strike")
	var strike_call := 0.0
	for p in w.extract_points:
		if p.mode == "call_in":
			strike_call = p.call_seconds
	check(quiet_call > 0.0 and is_equal_approx(strike_call, quiet_call * 1.6), "Lift Strike: Red Yard lifts take 60%% longer (%.0fs -> %.0fs)" % [quiet_call, strike_call])
	w.queue_free()
	await _frames(4)

	w = await _new_world("blackout")
	check(w.weather.is_night(), "Blackout: you drop in at night (hour %.1f)" % w.weather.hour)
	w.queue_free()
	await _frames(4)

	w = await _new_world("bounty_season")
	check(int(w.director.rival_cfg["max_alive"]) == quiet_rivals + 1, "Bounty Season: one more rival allowed")
	var cr0 := HubState.credits
	HubState.stats["bots_destroyed"] = int(HubState.stats.get("bots_destroyed", 0)) + 3
	HubState.stats["rival_kills"] = int(HubState.stats.get("rival_kills", 0)) + 1
	w._pay_bounty()
	check(HubState.credits == cr0 + 165 and w.bounty_paid == 165, "Bounty Season pays 3x15 + 120 Credits on extract (got %d)" % (HubState.credits - cr0))
	w.queue_free()
	await _frames(4)

	# 5. Intel Table board in the hub.
	GameState.runs = run_cond
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(10)
	var tables := hub.find_children("*", "HomeIntelTable", true, false)
	check(not tables.is_empty(), "the hub has an intel table")
	if not tables.is_empty():
		var t: HomeIntelTable = tables[0]
		t.refresh()
		check(t.cond_board != null and t.cond_rows.size() == MapDB.map_ids().size(), "the Intel Table shows a conditions row per map")
		var row: Dictionary = t.cond_rows[0]
		check(String(row["map"]) == "rustfield" and (row["label"] as Label3D).text.contains(String(cond["name"]).to_upper()), "the Rustfield row names this run's condition")
		check(row["click"] is HubClickable and String(row["text"]).contains(String(cond["description"])), "clicking a row gives the full description")
	hub.queue_free()
	await _frames(4)

	SafeSave.remove_all(GameState.save_path)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
