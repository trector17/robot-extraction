extends Node
## Pilot progression test: XP curve and level-ups, XP counted from real
## DeployWorld runs (kills, searches, salvage, extract) and the death
## fraction, perk buying / prerequisites / respec, every perk changing its
## number in the real system, daily challenges (tracking + payout), save and
## load (including saves from before progression), and the Pilot screen and
## run debrief opening from the hub terminal and the mech bay.
## Uses separate save files, so your real saves are untouched.
##
## Run headless:  godot --headless --path . res://tests/progression_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const HubScript := preload("res://scripts/hub/hub.gd")
const GarageScript := preload("res://scripts/garage/garage.gd")
const DAY := "2026-12-12"

var failures: int = 0
var checks: int = 0
var noise_log: Array = []


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Spy in the "yard" group: records loot noise sent by LootInteract.
func on_loot_noise(_pos: Vector3, noise: float) -> void:
	noise_log.append(noise)


func log_msg(_t: String) -> void:
	pass


func spawn_part_pickup(_id: String, _pos: Vector3, _inst: Dictionary = {}) -> void:
	pass


func _new_world() -> DeployWorld:
	GameState.deploying_junk = false
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await frames(10)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	return w


func _free_world(w: DeployWorld) -> void:
	w.queue_free()
	await frames(3)


func _enemy(zone: String, exclude: Array = []) -> EnemyRobot:
	for e in get_tree().get_nodes_in_group("enemies"):
		var en := e as EnemyRobot
		if en and not en.dead and not (en is RivalRobot) and not en.has_meta("boss") and String(en.get_meta("zone", "")) == zone and not exclude.has(en):
			return en
	return null


func _set_challenges(ids: Array) -> void:
	var list: Array = []
	for id in ids:
		list.append({"id": id, "progress": 0, "done": false, "paid": false})
	Progression.challenges = {"day": DAY, "list": list}


func _entry(id: String) -> Dictionary:
	for e in Progression.active_challenges():
		if String(e["id"]) == id:
			return e
	return {}


func _all_perks_maxed() -> Dictionary:
	var d := {}
	for p in Progression.perk_defs():
		d[String(p["id"])] = int(p["ranks"])
	return d


func _run() -> void:
	print("== Pilot progression test ==")
	GameState.save_path = "user://progression_test_save.json"
	HubState.save_path = "user://progression_test_hub.json"
	LootVault.save_path = "user://progression_test_loot.json"
	HubState.new_game()
	LootVault.new_game()
	GameState.new_game()
	Progression.today_override = DAY
	add_to_group("test_spy")

	_test_curve()
	await _test_level_toast()
	_test_perk_rules()
	await _test_xp_run()
	await _test_melee_source()
	await _test_death_run()
	await _test_junk_run()
	await _test_perk_effects()
	_test_challenge_roll()
	_test_level_rewards()
	_test_save_load()
	await _test_hub_screen()
	await _test_garage_screen()

	for p in ["user://progression_test_save.json", "user://progression_test_hub.json", "user://progression_test_loot.json", "user://progression_test_old.json"]:
		SafeSave.remove_all(p)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


# ---------------------------------------------------------- C43 rewards
func _test_level_rewards() -> void:
	print("-- Lv13-30 unlocks, softer top, map and boss XP multipliers (C43)")
	var empty: Array[int] = []
	for L in range(13, 31):
		if LevelRewards.at(L).is_empty():
			empty.append(L)
	check(empty.is_empty(), "every level 13-30 unlocks something (empty: %s)" % str(empty))
	var names := LevelRewards.at(18).map(func(r: Dictionary) -> String: return String(r["name"]))
	check(names.has("Repair Dock Mk II"), "Lv18 opens Repair Dock Mk II: %s" % str(names))
	check(LevelRewards.at(22).any(func(r: Dictionary) -> bool: return String(r["name"]) == "Supply Fabricator Mk II"), "Lv22 opens Fabricator Mk II")
	check(LevelRewards.at(30).any(func(r: Dictionary) -> bool: return String(r["kind"]) == "title") and LevelRewards.at(30).any(func(r: Dictionary) -> bool: return String(r["kind"]) == "emblem"), "Lv30 gives a title and a decal")
	check(LevelRewards.title(7) == "" and LevelRewards.title(25) == "Red Yard Legend" and LevelRewards.title(30) == "Scrapline Ace", "titles follow the level (Lv25 %s)" % LevelRewards.title(25))
	check(LevelRewards.bonus_points(30) == 4 and LevelRewards.points_at(15) == 2 and LevelRewards.points_at(16) == 1, "4 bonus perk points by Lv30 (Lv15 grants 2)")
	var up := LevelRewards.upcoming(12, 3)
	check(up.size() == 3 and int(up[0]["level"]) == 13, "upcoming after Lv12 starts at Lv13: %s" % str(up.map(func(r: Dictionary) -> String: return LevelRewards.line(r))))
	check(Progression.xp_for_level(30) < 125000, "softer top: Lv30 needs %d XP (was 143,420)" % Progression.xp_for_level(30))
	# Paint: level-locked finishes and emblems.
	var Paint := preload("res://scripts/custom/robot_paint.gd")
	var keep_xp := Progression.xp
	Progression.xp = Progression.xp_for_level(20)
	check(Paint.unlocked(Paint.FINISHES["anodized"]["unlock"]) and not Paint.unlocked(Paint.FINISHES["gold_leaf"]["unlock"]), "Lv20 has the Anodized finish, not Gold leaf yet")
	check(Paint.unlock_text(Paint.EMBLEMS["ace"]["unlock"]) == "Unlocks at pilot level 30", "level-locked emblem says the level")
	check(Progression.points_total() == 19 + 1, "Lv20 perk points include the Lv15 bonus (%d)" % Progression.points_total())
	Progression.xp = keep_xp
	# XP multipliers.
	var c := {"kills": {"normal": 4}, "searches": {"default": 5}, "crates": [], "parts": [2, 2], "seconds": 300.0, "visited_red": false, "map": "rustfield"}
	var rust := RunTracker.compute_breakdown(c, true)
	var cs := c.duplicate(true)
	cs["map"] = "smelter_row"
	var smelt := RunTracker.compute_breakdown(cs, true)
	check(int(smelt["run_xp"]) > int(rust["run_xp"]) and is_equal_approx(float(smelt["map_mult"]), 1.25), "Smelter Row pays more XP than Rustfield (%d vs %d)" % [int(smelt["run_xp"]), int(rust["run_xp"])])
	var cb := c.duplicate(true)
	cb["kills"] = {"normal": 4, "boss": 1}
	var boss1 := RunTracker.compute_breakdown(cb, true)
	cb["kills"] = {"normal": 4, "boss": 5}
	var boss5 := RunTracker.compute_breakdown(cb, true)
	check(is_equal_approx(float(boss1["boss_mult"]), 1.2) and int(boss1["run_xp"]) == int(round(int(boss1["subtotal"]) * 1.2)), "a boss kill multiplies the run XP (x%.1f)" % float(boss1["boss_mult"]))
	check(is_equal_approx(float(boss5["boss_mult"]), 1.4), "boss multiplier caps at x1.4")


# ------------------------------------------------------------------ curve
func _test_curve() -> void:
	print("-- XP curve")
	check(Progression.max_level() == 30, "level cap is 30")
	check(Progression.xp_to_next(1) == 300, "level 1 -> 2 needs 300 XP")
	var smooth := true
	for l in range(1, 29):
		if Progression.xp_to_next(l + 1) <= Progression.xp_to_next(l):
			smooth = false
		var jump := float(Progression.xp_to_next(l + 1)) / Progression.xp_to_next(l)
		if l > 2 and jump > 1.5:
			smooth = false
	check(smooth, "curve rises every level without big jumps (L29 needs %d)" % Progression.xp_to_next(29))
	check(Progression.xp_to_next(30) == 0, "no XP needed past the cap")
	var exact := true
	for l in range(1, 31):
		if Progression.level_for_xp(Progression.xp_for_level(l)) != l:
			exact = false
		if l > 1 and Progression.level_for_xp(Progression.xp_for_level(l) - 1) != l - 1:
			exact = false
	check(exact, "level_for_xp matches xp_for_level at every boundary")
	check(Progression.level_for_xp(99999999) == 30, "huge XP stays at level 30")
	print("  info  total XP to level 30: %d" % Progression.xp_for_level(30))


func _test_level_toast() -> void:
	print("-- level-ups")
	Progression.reset()
	var got: Array = []
	var cb := func(lv: int) -> void: got.append(lv)
	Progression.events.leveled_up.connect(cb)
	var gained := Progression.award_xp(Progression.xp_for_level(4) + 10)
	Progression.events.leveled_up.disconnect(cb)
	check(gained == 3 and got == [2, 3, 4], "awarding XP across 3 levels emits 2, 3, 4 (%s)" % str(got))
	check(Progression.level() == 4 and Progression.points_available() == 3, "level 4 pilot has 3 perk points")
	var lp := Progression.level_progress()
	check(int(lp["into"]) == 10 and int(lp["need"]) == Progression.xp_to_next(4), "XP bar shows progress into the level")
	await frames(2)
	check(get_tree().get_nodes_in_group(LevelToast.GROUP).size() >= 1, "level-up toast appears")
	var rows := {}
	for t in get_tree().get_nodes_in_group(LevelToast.GROUP):
		rows[int(t.get_meta("stack", -1))] = true
	check(get_tree().get_nodes_in_group(LevelToast.GROUP).size() == 3 and rows.size() == 3, "3 level-up toasts from one award stack on different rows (%s)" % str(rows.keys()))
	for t in get_tree().get_nodes_in_group(LevelToast.GROUP):
		t.queue_free()
	Progression.reset()


# ------------------------------------------------------------------ perks
func _test_perk_rules() -> void:
	print("-- perk tree rules")
	Progression.reset()
	check(Progression.perk_defs().size() >= 18, "%d perks in the tree" % Progression.perk_defs().size())
	var per_branch := {}
	for p in Progression.perk_defs():
		per_branch[String(p["branch"])] = int(per_branch.get(String(p["branch"]), 0)) + 1
	check(per_branch.size() == 3 and per_branch.values().all(func(n: int) -> bool: return n >= 5), "3 branches with 5+ perks each (%s)" % str(per_branch))
	check(Progression.buy_perk("reinforced_frame") != "", "level 1 pilot has no points to spend")
	Progression.award_xp(Progression.xp_for_level(10))
	check(Progression.points_available() == 9, "level 10 pilot has 9 points")
	check(Progression.buy_perk("quick_thrusters").begins_with("Needs"), "prerequisite blocks Quick Thrusters")
	check(Progression.buy_perk("reinforced_frame") == "" and Progression.rank("reinforced_frame") == 1, "buy Reinforced Frame rank 1")
	check(Progression.buy_perk("quick_thrusters") == "", "prerequisite met: Quick Thrusters unlocks")
	Progression.buy_perk("reinforced_frame")
	Progression.buy_perk("reinforced_frame")
	check(Progression.rank("reinforced_frame") == 3 and Progression.buy_perk("reinforced_frame") == "Max rank.", "multi-rank perk caps at 3")
	check(Progression.buy_perk("extract_protocol") == "", "requires_any: one of two parents is enough")
	check(Progression.buy_perk("last_stand").contains("points in this branch"), "capstone needs 6 points in its branch")
	Progression.buy_perk("extract_protocol")
	Progression.buy_perk("field_patch")
	check(Progression.branch_points("frame") == 7 and Progression.buy_perk("last_stand") == "", "capstone unlocks with 6+ branch points")
	check(Progression.points_available() == 1, "points spent correctly (1 left)")
	# Respec
	var cost := Progression.respec_cost()
	check(cost == 150 + 20 * 8, "respec cost scales with points spent (%d)" % cost)
	HubState.credits = 10
	check(Progression.respec() != "" and Progression.points_spent() == 8, "respec refused without enough Credits")
	HubState.credits = 1000
	check(Progression.respec() == "" and Progression.points_spent() == 0 and HubState.credits == 1000 - cost, "respec refunds every point for Credits")
	check(HubState.ledger_total("credits", "pilot_respec") == -cost, "respec goes through the HubState ledger")
	check(Progression.points_available() == 9, "points back after respec")
	Progression.reset()


# ------------------------------------------------------------- real run XP
func _test_xp_run() -> void:
	print("-- XP from a real Rustfield run (extract)")
	Progression.reset()
	_set_challenges(["elite_melee", "rummager", "scrapper"])
	var cr0 := HubState.credits
	var w := await _new_world()
	var tracker := RunTracker.find(w)
	check(tracker != null and tracker.player == w.player, "DeployWorld attaches a RunTracker to the player")
	var p := w.player
	# Two Outer Yard kills and one Red Yard elite, all by the pilot.
	var e1 := _enemy("outer")
	var e2 := _enemy("outer", [e1])
	var el := _enemy("red")
	for e in [e1, e2, el]:
		e.take_hit("core", 99999.0, "kinetic", p)
	check(int(tracker.kills["normal"]) == 2 and int(tracker.kills["elite"]) == 1, "kills counted by tier (2 normal, 1 elite)")
	e1.take_hit("chassis", 50.0, "kinetic", p)
	check(int(tracker.kills["normal"]) == 2, "hitting a wreck again doesn't count twice")
	# Melee elite kills feed the challenge.
	tracker.note_kill("elite", true)
	tracker.note_kill("elite", true)
	check(bool(_entry("elite_melee")["done"]), "challenge 'Kill 2 elites with melee' tracked live")
	# Real container searches through LootInteract.
	var searched := 0
	for c in get_tree().get_nodes_in_group(LootContainer.GROUP):
		var lc := c as LootContainer
		if lc and not lc.is_searched and lc.kind != "safe":
			p.loot_interact.take_from(lc)
			searched += 1
			if searched >= 3:
				break
	check(tracker.total_searches() == 3, "3 container searches counted")
	check(int(_entry("rummager")["progress"]) == 3 and not bool(_entry("rummager")["done"]), "run challenge progress tracked (3 / 10)")
	# Leftover pickup on a searched container doesn't count again.
	for c in get_tree().get_nodes_in_group(LootContainer.GROUP):
		if (c as LootContainer).is_searched:
			p.loot_interact.take_from(c)
			break
	check(tracker.total_searches() == 3, "re-opening a searched container doesn't count")
	# Salvage in the bag.
	p.cargo_parts.clear()
	p.cargo_instances.clear()
	p.add_cargo("ion_laser")
	p.add_cargo("scrap_rifle")
	tracker.elapsed = 120.0
	var c := tracker.counts(true)
	var expect := RunTracker.compute_breakdown(c, true)
	var xp0 := Progression.xp
	var fame0 := HubState.fame
	w.end_run(true)
	check(w.raid_fame_paid > 0 and HubState.fame == fame0 + w.raid_fame_paid and GameState.last_report.contains("Fame"), "extract pays raid Fame (+%d) and names it on LAST RUN" % w.raid_fame_paid)
	var d := Progression.last_debrief
	check(not d.is_empty() and bool(d["extracted"]) and not bool(d["seen"]), "extract stores an unseen debrief")
	var lines := {}
	for l in d["lines"]:
		lines[String(l["label"])] = int(l["xp"])
	var kx: Dictionary = Progression.xp_cfg()["kill"]
	check(lines.get("Rogue bots", 0) == 2 * int(kx["normal"]), "rogue bot kill XP (%d)" % lines.get("Rogue bots", 0))
	check(lines.get("Red Yard elites", 0) == 3 * int(kx["elite"]), "elite kill XP pays more (%d)" % lines.get("Red Yard elites", 0))
	check(lines.get("Containers searched", 0) > 0, "container XP (%d)" % lines.get("Containers searched", 0))
	check(lines.get("Parts salvaged", 0) == 2 * 20 + 10 * (PartDB.get_part("ion_laser").get("tier", 0) + PartDB.get_part("scrap_rifle").get("tier", 0)), "salvage XP by tier (%d)" % lines.get("Parts salvaged", 0))
	check(lines.get("Extraction bonus", 0) == 150, "extract bonus")
	check(lines.get("Time linked", 0) == 24, "survival XP: 120 s = 24 XP")
	check(int(d["run_xp"]) == int(expect["run_xp"]) and float(d["death_fraction"]) == 1.0, "full run XP banked on extract (%d)" % int(d["run_xp"]))
	var ch: Array = d["challenges"]
	check(ch.size() == 1 and String(ch[0]["id"]) == "elite_melee", "finished challenge paid at run end")
	check(Progression.xp - xp0 == int(d["total"]) and int(d["total"]) == int(d["run_xp"]) + 350, "XP banked = run XP + challenge XP (%d)" % int(d["total"]))
	check(HubState.credits == cr0 + 150 and HubState.ledger_total("credits", "pilot_challenge") >= 150, "challenge Credits paid through the ledger")
	check(bool(_entry("elite_melee")["paid"]), "challenge marked paid (no double payout)")
	check(int(_entry("scrapper")["progress"]) == 5, "day challenge counts kills across the run (5)")
	check(int(Progression.lifetime.get("runs", 0)) == 1 and int(Progression.lifetime.get("kills", 0)) == 5, "lifetime record updated")
	check(Progression.level() >= 2, "a solid run levels a new pilot (level %d)" % Progression.level())
	await _free_world(w)


## The elite-melee tag comes from the killing hit's own weapon slot
## (Robot.hit_weapon_slot, set by WeaponSystem while the hit lands).
func _test_melee_source() -> void:
	print("-- melee kills judged by the killing hit")
	Progression.reset()
	_set_challenges(["elite_melee", "rummager", "scrapper"])
	var w := await _new_world()
	var tracker := RunTracker.find(w)
	var p := w.player
	# The melee tag comes from the killing hit itself, not the last weapon fired.
	var melee0 := tracker.melee_elite_kills
	var saved_l: Dictionary = p.parts["weapon_l"]["data"]
	p.parts["weapon_l"]["data"] = PartDB.get_part("power_fist")
	var saved_r: Dictionary = p.parts["weapon_r"]["data"]
	p.parts["weapon_r"]["data"] = PartDB.get_part("scrap_rifle")
	var gun_slot := "weapon_r"
	var el2 := _enemy("red")
	var el3 := _enemy("red", [el2])
	var el4 := _enemy("red", [el2, el3])
	if el2 and el3 and el4:
		# A swing (weapon_fired for the fist) followed by a projectile/gadget
		# kill: the hit carries no weapon slot, so it's not melee.
		p.weapon_fired.emit("weapon_l", p.global_position, el2.global_position)
		el2.take_hit("core", 99999.0, "kinetic", p)
		check(tracker.melee_elite_kills == melee0, "a projectile/gadget kill after a swing is not a melee kill")
		if gun_slot != "":
			p.hit_weapon_slot = gun_slot
			el3.take_hit("core", 99999.0, "kinetic", p)
			p.hit_weapon_slot = ""
			check(tracker.melee_elite_kills == melee0, "a gun kill after a swing is not a melee kill")
		# The fist's own killing hit counts.
		p.hit_weapon_slot = "weapon_l"
		el4.take_hit("core", 99999.0, "kinetic", p)
		p.hit_weapon_slot = ""
		check(tracker.melee_elite_kills == melee0 + 1, "the melee weapon's own killing hit counts as melee")
	else:
		check(false, "found three more Red Yard elites for the melee-source check")
	p.parts["weapon_l"]["data"] = saved_l
	p.parts["weapon_r"]["data"] = saved_r
	await _free_world(w)


## C41: the free junkyard bot risks nothing, so it earns half XP, never the
## Red Yard multiplier, and half raid Fame; its texts never threaten its parts.
func _test_junk_run() -> void:
	print("-- Junkyard bot: half XP, no Red Yard bonus, half raid Fame")
	var cfg := Progression.xp_cfg()
	var c := {"kills": {"normal": 2, "elite": 1}, "searches": {}, "crates": [], "parts": [2, 3], "seconds": 120.0, "visited_red": true}
	var full := RunTracker.compute_breakdown(c, true)
	var cj := c.duplicate(true)
	cj["junk"] = true
	var junk := RunTracker.compute_breakdown(cj, true)
	check(is_equal_approx(float(full["red_mult"]), float(cfg["red_yard_mult"])) and is_equal_approx(float(junk["red_mult"]), 1.0), "junk run gets no Red Yard multiplier (x%.1f vs x%.1f)" % [float(junk["red_mult"]), float(full["red_mult"])])
	check(is_equal_approx(float(junk["junk_mult"]), 0.5) and int(junk["run_xp"]) == int(round(int(junk["subtotal"]) * 0.5)), "junk run banks half its XP (%d of %d)" % [int(junk["run_xp"]), int(junk["subtotal"])])
	var dj := RunTracker.compute_breakdown(cj, false)
	check(int(dj["run_xp"]) == int(round(int(dj["subtotal"]) * 0.5 * float(cfg["death_fraction"]))), "severed junk run: half XP times the death fraction (%d)" % int(dj["run_xp"]))
	check(is_equal_approx(float(full.get("junk_mult", 1.0)), 1.0) and not bool(full.get("junk", false)), "a normal run is untouched")
	# Raid Fame follows the same half rule, rounded down.
	var fr := FameRank.raid_fame("smelter_row", "red", {"boss": 1, "rival": 1, "bots": 5})
	var fj := FameRank.raid_fame("smelter_row", "red", {"boss": 1, "rival": 1, "bots": 5}, true)
	check(int(fj["total"]) == int(floor(int(fr["total"]) * 0.5)) and FameRank.raid_fame_line(fj).contains("junkyard bot: half"), "junk raid Fame is half: %s" % FameRank.raid_fame_line(fj))
	# Texts: the junk bot is never told it loses equipped parts.
	var mid := GameState.current_deploy_map()
	var jr := RunGuard.risk_line(mid, "red", true)
	check(not jr.contains("lose equipped") and jr.contains("haul lost"), "junk gate risk line: '%s'" % jr)
	# Live junk run: debrief and Fame.
	GameState.deploying_junk = true
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await frames(10)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	check(w.junk_run and bool(RunTracker.find(w).counts(true)["junk"]), "a junkyard deploy is counted as a junk run")
	var gate_ok := true
	for g in w.red_gates:
		if String(g.risk_text).contains("lose equipped"):
			gate_ok = false
	check(gate_ok, "Red Yard gate sign doesn't threaten a junk bot's parts")
	RunTracker.find(w).elapsed = 60.0
	var fame0 := HubState.fame
	var plain := int(FameRank.raid_fame(w.map_id, "outer", {})["total"])
	w.end_run(true)
	var d := Progression.last_debrief
	check(bool(d.get("junk", false)) and is_equal_approx(float(d["junk_mult"]), 0.5) and int(d["run_xp"]) == int(round(int(d["subtotal"]) * 0.5)), "junk debrief: half XP (%d of %d)" % [int(d["run_xp"]), int(d["subtotal"])])
	check(w.raid_fame_paid == int(floor(plain * 0.5)) and HubState.fame == fame0 + w.raid_fame_paid, "junk extract pays half raid Fame (%d of %d)" % [w.raid_fame_paid, plain])
	GameState.deploying_junk = false
	await _free_world(w)


func _test_death_run() -> void:
	print("-- XP on a severed link")
	var w := await _new_world()
	var tracker := RunTracker.find(w)
	var p := w.player
	var e1 := _enemy("outer")
	e1.take_hit("core", 99999.0, "kinetic", p)
	p.add_cargo("ion_laser")
	tracker.elapsed = 60.0
	var full := RunTracker.compute_breakdown(tracker.counts(false), true)
	var xp0 := Progression.xp
	p.take_hit("core", 99999.0, "kinetic", null)
	check(p.dead and w.run_over, "pilot's robot destroyed, run over")
	var d := Progression.last_debrief
	var frac := float(Progression.xp_cfg()["death_fraction"])
	check(not bool(d["extracted"]) and is_equal_approx(float(d["death_fraction"]), frac), "severed debrief uses the death fraction (%.2f)" % frac)
	var no_bonus := int(full["subtotal"]) - 150
	check(int(d["subtotal"]) == no_bonus and int(d["run_xp"]) == int(round(no_bonus * frac)), "only %d%% of the run XP is banked (%d of %d)" % [int(frac * 100), int(d["run_xp"]), no_bonus])
	check(Progression.xp - xp0 == int(d["total"]), "severed XP added to the pilot")
	await _free_world(w)


# ------------------------------------------------------------ perk effects
func _test_perk_effects() -> void:
	print("-- every perk changes the real number")
	Progression.reset()
	_set_challenges(["cold_red_extract", "rummager", "scrapper"])
	var a := await _new_world()
	var base := {
		"hold": a.hold_seconds, "gate": a._gate_scan_seconds, "health_mult": a.player.health_mult,
		"chassis_hp": float(a.player.parts["chassis"]["max_hp"]), "cargo": a.player.cargo_capacity,
	}
	await _free_world(a)
	Progression.perks = _all_perks_maxed()
	var w := await _new_world()
	var p := w.player
	check(w.hold_seconds < float(base["hold"]) * 0.75, "Extract Protocol: extract channel %.1f s -> %.1f s" % [base["hold"], w.hold_seconds])
	check(w._gate_scan_seconds < float(base["gate"]) * 0.5, "Ghost Protocol: gate scan %d s -> %d s" % [int(base["gate"]), int(w._gate_scan_seconds)])
	check(p.health_mult > float(base["health_mult"]) and float(p.parts["chassis"]["max_hp"]) > float(base["chassis_hp"]) * 1.1, "Field Patch: chassis HP %d -> %d" % [int(base["chassis_hp"]), int(p.parts["chassis"]["max_hp"])])
	check(p.cargo_capacity == int(base["cargo"]) + 4, "Cargo Lattice: cargo %d -> %d" % [int(base["cargo"]), p.cargo_capacity])
	check(p.cargo_grid_dims().y > InvItems.cargo_dims(int(base["cargo"])).y, "Cargo Lattice: bigger cargo grid")

	var maxed := Progression.perks.duplicate()
	var measure := func(fn: Callable) -> Array:
		Progression.perks = {}
		var off: Variant = fn.call()
		Progression.perks = maxed.duplicate()
		var on: Variant = fn.call()
		return [off, on]

	# Minimap scanner range (Minimap._scanner_mult, weather included).
	var r: Array = measure.call(func() -> float: return w.minimap._scanner_mult())
	check(float(r[1]) > float(r[0]) * 1.25, "Long Scanner: scanner range x%.2f" % (float(r[1]) / float(r[0])))

	# Heat dissipation (Robot.robot_tick).
	r = measure.call(func() -> float:
		p.heat = 60.0
		p.shutdown_timer = 0.0
		p.robot_tick(0.25)
		return 60.0 - p.heat)
	check(float(r[1]) > float(r[0]) * 1.2, "Heat Sinks: heat shed in 0.25 s %.2f -> %.2f" % [r[0], r[1]])
	# Heat generation (Robot.add_heat).
	r = measure.call(func() -> float:
		p.heat = 0.0
		p.shutdown_timer = 0.0
		p.add_heat(20.0)
		return p.heat)
	check(float(r[1]) < float(r[0]) * 0.9, "Thermal Baffles: 20 heat -> %.1f" % r[1])
	# Overheat shutdown (Robot.add_heat).
	r = measure.call(func() -> float:
		p.heat = 99.0
		p.shutdown_timer = 0.0
		p.add_heat(50.0)
		var t := p.shutdown_timer
		p.shutdown_timer = 0.0
		p.heat = 0.0
		return t)
	check(float(r[1]) < float(r[0]) * 0.7, "Cold Start: shutdown %.1f s -> %.1f s" % [r[0], r[1]])
	# Part damage taken (Robot.take_hit).
	r = measure.call(func() -> float:
		var hp := float(p.parts["legs"]["hp"])
		p.take_hit("legs", 10.0, "kinetic", null)
		var dealt := hp - float(p.parts["legs"]["hp"])
		p.parts["legs"]["hp"] = hp
		return dealt)
	check(float(r[1]) < float(r[0]) * 0.9, "Reinforced Frame: 10 damage -> %.2f" % r[1])
	# Vent exposure.
	r = measure.call(func() -> float:
		p.status.vent_timer = 0.5
		var hp := float(p.parts["legs"]["hp"])
		p.take_hit("legs", 10.0, "kinetic", null)
		var dealt := hp - float(p.parts["legs"]["hp"])
		p.parts["legs"]["hp"] = hp
		p.status.vent_timer = 0.0
		return dealt)
	check(float(r[1]) < float(r[0]) * 0.75, "Vent Discipline: damage while venting %.2f -> %.2f" % [r[0], r[1]])
	# Weapon damage on enemies.
	var foe := _enemy("outer")
	r = measure.call(func() -> float:
		var hp := float(foe.parts["chassis"]["hp"])
		foe.take_hit("chassis", 10.0, "energy", p)
		var dealt := hp - float(foe.parts["chassis"]["hp"])
		foe.parts["chassis"]["hp"] = hp
		return dealt)
	check(float(r[1]) > float(r[0]) * 1.08, "Overclocked Trigger: 10 damage dealt -> %.2f (was %.2f)" % [r[1], r[0]])
	# Perks never buff enemies.
	r = measure.call(func() -> float:
		foe.heat = 60.0
		foe.robot_tick(0.25)
		return 60.0 - foe.heat)
	check(is_equal_approx(float(r[0]), float(r[1])), "perks don't touch rogue bots")
	# Dash cooldown (PlayerRobot.try_dash).
	r = measure.call(func() -> float:
		p.heat = 0.0
		p.shutdown_timer = 0.0
		p.stagger_timer = 0.0
		p.dash_cooldown_left = 0.0
		p.try_dash()
		var cd := p.dash_cooldown_left
		p.dash_cooldown_left = 0.0
		p.dash_timer = 0.0
		p.heat = 0.0
		return cd)
	check(float(r[1]) < float(r[0]) * 0.8, "Quick Thrusters: dash cooldown %.2f s -> %.2f s" % [r[0], r[1]])
	# Wear (GameState.apply_wear).
	r = measure.call(func() -> float:
		var inst: Dictionary = GameState.equipped_instances()["chassis"]
		inst["condition"] = 1.0
		GameState.apply_wear(0.2)
		var lost := 1.0 - float(inst["condition"])
		inst["condition"] = 1.0
		return lost)
	check(float(r[1]) < float(r[0]) * 0.6, "Wear Guard: run wear %.2f -> %.2f" % [r[0], r[1]])
	# Strip speed and wreck scrap (PlayerRobot._handle_interact) with a wreck beside the pilot.
	var wreck := _enemy("outer", [foe])
	wreck.take_hit("core", 99999.0, "kinetic", null)
	wreck.global_position = p.global_position + Vector3(1.5, 0, 0)
	Input.action_press("interact")
	r = measure.call(func() -> float:
		p.strip_progress = 0.0
		wreck.salvage_scrap = 0
		p._handle_interact(0.1)
		var sp := p.strip_progress
		p.strip_progress = 0.0
		return sp)
	check(float(r[1]) > float(r[0]) * 1.25, "Quick Hands: strip progress per 0.1 s %.3f -> %.3f" % [r[0], r[1]])
	Input.action_release("interact")
	r = measure.call(func() -> int:
		wreck.salvage_scrap = 100
		var s0 := p.cargo_scrap
		p._handle_interact(0.01)
		return p.cargo_scrap - s0)
	check(int(r[1]) > int(r[0]), "Scrap Sense: wreck Scrap %d -> %d" % [r[0], r[1]])
	wreck.global_position += Vector3(40, 0, 0)
	# Search speed and loot noise (LootInteract) with a fresh container beside the pilot.
	var box := LootContainer.create("locker", w.map_id, "outer", 777)
	w.add_child(box)
	box.global_position = p.global_position + Vector3(0, 0, 1.6)
	add_to_group("yard")
	Input.action_press("interact")
	r = measure.call(func() -> Array:
		p.loot_interact._reset()
		noise_log.clear()
		p.loot_interact.handle(0.1, null, null)
		var out := [p.loot_interact.progress, noise_log[0] if not noise_log.is_empty() else -1.0]
		p.loot_interact._reset()
		return out)
	Input.action_release("interact")
	remove_from_group("yard")
	check(float(r[1][0]) > float(r[0][0]) * 1.25, "Quick Hands: search progress per 0.1 s %.3f -> %.3f" % [r[0][0], r[1][0]])
	check(float(r[0][1]) > 0.0 and float(r[1][1]) < float(r[0][1]) * 0.6, "Soft Touch: search noise %.3f -> %.3f" % [r[0][1], r[1][1]])
	box.queue_free()
	# Intact salvage chance (Perks.salvage_dmg_type, used by Robot.take_hit).
	r = measure.call(func() -> int:
		var n := 0
		for i in 600:
			if Perks.salvage_dmg_type(foe, p, "legs", "kinetic") == "cutting":
				n += 1
		return n)
	check(int(r[0]) == 0 and int(r[1]) > 90 and int(r[1]) < 210, "Salvage Cutter: intact detaches in 600 breaks %d -> %d" % [r[0], r[1]])
	var def := Progression.perk_def("salvage_cutter")
	def["effects"]["intact_salvage"] = 1.0
	var pickups0 := get_tree().get_nodes_in_group("pickups").size()
	var cut_slot := ""
	for s in ["weapon_l", "weapon_r", "legs"]:
		if foe.parts.has(s) and not bool(foe.parts[s]["destroyed"]) and not bool((foe.parts[s]["data"] as Dictionary).get("junk", false)):
			cut_slot = s
			break
	if cut_slot == "":
		for e in get_tree().get_nodes_in_group("enemies"):
			var en := e as EnemyRobot
			if en and not en.dead and en.parts.has("weapon_l") and not bool((en.parts["weapon_l"]["data"] as Dictionary).get("junk", false)):
				foe = en
				cut_slot = "weapon_l"
				break
	foe.take_hit(cut_slot, 99999.0, "kinetic", p)
	await frames(2)
	def["effects"]["intact_salvage"] = 0.12
	check(get_tree().get_nodes_in_group("pickups").size() == pickups0 + 1, "Salvage Cutter: a bullet-broken part drops as an intact pickup in the real run")
	# Last Stand (Robot.take_hit): survives one killing blow, immune for 3 s.
	p.take_hit("core", 99999.0, "kinetic", null)
	check(not p.dead and float(p.parts["core"]["hp"]) == 1.0, "Last Stand: killing blow leaves the core at 1 HP")
	p.take_hit("chassis", 99999.0, "kinetic", null)
	check(not p.dead and Perks.last_stand_active(p), "Last Stand: frame immune while it lasts")
	check(RunTracker.find(w).last_stand_used, "Last Stand logged by the run tracker")

	# Red Yard extract without venting completes its challenge.
	var red_cfg := MapDB.zone(w.map_id, "red")
	var gate: Array = (red_cfg["gates"] as Array)[1]
	p.global_position = Vector3(float(gate[0]), 0.4, float(gate[1]) - 20.0)
	await frames(4)
	await get_tree().process_frame
	check(w.player_zone == "red", "pilot moved into the Red Yard")
	var cr0 := HubState.credits
	w.end_run(true)
	var d := Progression.last_debrief
	check(bool(_entry("cold_red_extract")["done"]) and HubState.credits == cr0 + 175, "challenge 'Extract from the Red Yard without venting' completes and pays")
	check(float(d["red_mult"]) == float(Progression.xp_cfg()["red_yard_mult"]), "Red Yard XP multiplier applied (x%.1f)" % float(d["red_mult"]))
	await _free_world(w)
	Progression.perks = {}


# -------------------------------------------------------------- challenges
func _test_challenge_roll() -> void:
	print("-- daily challenge roll")
	Progression.challenges = {}
	Progression.today_override = DAY
	var a := Progression.active_challenges().map(func(e: Dictionary) -> String: return String(e["id"]))
	Progression.challenges = {}
	var b := Progression.active_challenges().map(func(e: Dictionary) -> String: return String(e["id"]))
	check(a.size() == 3 and a == b, "3 challenges, same picks for the same day (%s)" % str(a))
	var uniq := {}
	for id in a:
		uniq[id] = true
	check(uniq.size() == 3, "today's challenges are all different")
	var differs := false
	for i in 8:
		Progression.today_override = "2027-01-%02d" % (i + 1)
		Progression.challenges = {}
		if Progression.active_challenges().map(func(e: Dictionary) -> String: return String(e["id"])) != a:
			differs = true
	check(differs, "challenges rotate on other days")
	Progression.today_override = "2026-12-13"
	Progression.challenges = {"day": DAY, "list": [{"id": "scrapper", "progress": 9, "done": false, "paid": false}]}
	check(int(Progression.active_challenges()[0]["progress"]) == 0 and String(Progression.challenges["day"]) == "2026-12-13", "a new day rolls a fresh set")
	Progression.today_override = DAY
	_set_challenges(["scrapper", "rummager", "stripper"])
	Progression.challenge_progress("kills", 10)
	Progression.challenge_progress("kills", 10)
	check(int(_entry("scrapper")["progress"]) == 15 and bool(_entry("scrapper")["done"]), "day challenge adds up and caps at its target")
	Progression.challenge_progress("searches", 4, true)
	Progression.challenge_progress("searches", 2, true)
	check(int(_entry("rummager")["progress"]) == 4, "run challenge keeps the best run (4)")
	# A run that crosses midnight: yesterday's finished challenge still pays.
	var sdef := Progression.challenge_def("scrapper")
	var hs0 := HubState.credits
	Progression.today_override = "2026-12-13"
	Progression.challenge_progress("kills", 1)  # a kill after midnight rolls the day mid-run
	var paid := Progression.collect_challenge_rewards()
	var got_scrapper := paid.any(func(e: Dictionary) -> bool: return String(e["id"]) == "scrapper")
	check(got_scrapper and HubState.credits == hs0 + int(sdef.get("credits", 0)), "a challenge finished before midnight is paid after the day rolls over")
	check(Progression.unpaid_carry().is_empty() and String(Progression.challenges["day"]) == "2026-12-13", "carried challenge paid once, new day active")
	check(Progression.collect_challenge_rewards().filter(func(e: Dictionary) -> bool: return String(e["id"]) == "scrapper").is_empty(), "carried challenge is not paid twice")
	Progression.today_override = DAY


# ------------------------------------------------------------- save / load
func _test_save_load() -> void:
	print("-- save and load")
	Progression.reset()
	Progression.award_xp(Progression.xp_for_level(7) + 55)
	Progression.buy_perk("heat_sinks")
	Progression.buy_perk("heat_sinks")
	Progression.buy_perk("quick_hands")
	_set_challenges(["scrapper", "rummager", "stripper"])
	Progression.challenge_progress("strips", 3)
	Progression.last_debrief = {"total": 123, "seen": true}
	GameState.save_game()
	var xp := Progression.xp
	Progression.reset()
	GameState.load_game()
	check(Progression.xp == xp and Progression.level() == 7, "XP and level survive save/load (level %d)" % Progression.level())
	check(Progression.rank("heat_sinks") == 2 and Progression.rank("quick_hands") == 1, "perk ranks survive save/load")
	check(int(_entry("stripper")["progress"]) == 3, "challenge progress survives save/load")
	check(int(Progression.last_debrief.get("total", 0)) == 123, "last debrief survives save/load")
	# A save from before progression existed.
	var f := FileAccess.open(GameState.save_path, FileAccess.READ)
	var data: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()
	data.erase("progression")
	var scrap := int(data.get("scrap", 0))
	var old := FileAccess.open(GameState.save_path, FileAccess.WRITE)
	old.store_string(JSON.stringify(data))
	old.close()
	GameState.load_game()
	check(Progression.xp == 0 and Progression.level() == 1 and Progression.perks.is_empty(), "old save without progression loads as a level 1 pilot")
	check(GameState.scrap == scrap and GameState.inventory.size() > 0, "old save's stash still loads")
	# Broken / outdated progression data is cleaned up.
	Progression.from_dict({"xp": Progression.xp_for_level(3), "perks": {"heat_sinks": 9, "nope": 2, "quick_hands": 1}, "challenges": {"day": DAY, "list": [{"id": "gone"}]}})
	check(Progression.rank("heat_sinks") + Progression.rank("quick_hands") <= 2 and not Progression.perks.has("nope"), "unknown perks dropped and ranks clamped to points (%s)" % str(Progression.perks))
	Progression.from_dict("garbage")
	check(Progression.xp == 0, "non-dictionary progression resets cleanly")
	GameState.new_game()
	check(Progression.xp == 0 and Progression.perks.is_empty(), "new game resets the pilot")


# ------------------------------------------------------------------ screens
func _test_hub_screen() -> void:
	print("-- Pilot screen from the hub Base")
	Progression.reset()
	Progression.award_xp(Progression.xp_for_level(5))
	HubState.profile["created"] = true
	var hub: Hub = HubScript.new()
	add_child(hub)
	await frames(10)
	check(hub.module("pilot_terminal") != null, "pilot_terminal hub module loaded")
	var term: HubInteractable = null
	for n in get_tree().get_nodes_in_group("hub_interactable"):
		if (n as HubInteractable).prompt.begins_with("Use the Neural Link terminal"):
			term = n
	check(term != null, "Base has a Neural Link terminal interactable")
	check(term != null and hub.zone_at(term.global_position) == "base", "terminal stands inside the Base")
	if term:
		term.trigger()
	await frames(3)
	var screen := hub.current_panel as PilotScreen
	check(screen != null and screen.is_inside_tree(), "terminal opens the Pilot screen as a hub panel")
	if screen:
		check(screen.tree_view.nodes.size() == Progression.perk_defs().size(), "perk tree shows every perk node")
		check(screen.challenge_box.get_child_count() == 3, "screen lists 3 daily challenges")
		check(screen.level_label.text == "5" and screen.points_label.text == "4", "header shows level 5 and 4 points")
		check(screen.buy("soft_touch") == "" and Progression.rank("soft_touch") == 1, "buying a perk from the screen works")
		await frames(2)
		check(screen.points_label.text == "3", "points refresh after buying")
		screen.close()
		await frames(3)
		check(not hub.is_panel_open() and hub.pilot.controls_enabled, "closing the Pilot screen frees the pilot")
	hub.queue_free()
	await frames(3)


func _test_garage_screen() -> void:
	print("-- Pilot button and run debrief in the mech bay")
	Progression.last_debrief = {"extracted": true, "lines": [{"label": "Rogue bots", "count": 3, "xp": 75}, {"label": "Extraction bonus", "count": 0, "xp": 150}],
		"red_mult": 1.0, "death_fraction": 1.0, "run_xp": 225, "challenges": [{"id": "x", "name": "Test", "xp": 100, "credits": 50}],
		"total": 325, "xp_before": Progression.xp - 325, "xp_after": Progression.xp, "level_before": Progression.level_for_xp(Progression.xp - 325), "level_after": Progression.level(), "seen": false}
	var g: Node = GarageScript.new()
	add_child(g)
	await frames(4)
	var deb := _find(g, RunDebrief) as RunDebrief
	check(deb != null, "garage shows the run debrief after a run")
	check(bool(Progression.last_debrief["seen"]), "debrief marked seen (shows once)")
	if deb:
		deb.finish_now()
		check(deb.total_label.text == "+325" and deb.rows.size() == 3, "debrief tallies every line to the total")
		deb.close()
	await frames(2)
	var btn: Button = null
	for b in g.find_children("PilotButton", "Button", true, false):
		btn = b
	check(btn != null and btn.text.begins_with("PILOT  LV"), "mech bay top bar has the PILOT button (%s)" % (btn.text if btn else "-"))
	if btn:
		btn.pressed.emit()
	await frames(3)
	var ps := _find(g, PilotScreen) as PilotScreen
	check(ps != null, "PILOT button opens the Pilot screen over the bay")
	if ps:
		ps.close()
	await frames(3)
	check(_find(g, PilotScreen) == null, "Pilot screen closes back to the bay")
	var g2: Node = GarageScript.new()
	add_child(g2)
	await frames(3)
	check(_find(g2, RunDebrief) == null, "debrief doesn't show twice")
	g.queue_free()
	g2.queue_free()
	await frames(2)


func _find(root: Node, script: Script) -> Node:
	for n in root.find_children("*", "", true, false):
		if is_instance_valid(n) and not n.is_queued_for_deletion() and n.get_script() == script:
			return n
	return null
