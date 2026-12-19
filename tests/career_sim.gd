extends Node
## Mid-curve career sim on the Real economy profile (a tool, not a CI suite:
## the file name has no _test).
##
## Plays a fresh pilot from level 1 to level 12 through the real game code:
## real generated worlds (DeployWorld), real loot rolls (Loot.roll), real XP
## math (RunTracker.compute_breakdown), GameState.finish_run (death rules,
## wear), LootVault (valuables, crates, tools), VendorLogic (Gearhead's
## counter, scrap exchange), Workshop repairs and HomeBase (lot, Assembly
## marks, bunk). Only the player's in-raid behaviour is modelled (how many
## containers searched, kills, survival odds); those knobs are in PLAYER.
##
## Uses SaveProfile's "real" profile pointed at throwaway files, so the
## playtest bankroll is off exactly as for a player on Real economy.
##
## Run:  godot --headless --path . res://tests/career_sim.tscn -- --out=/tmp/career.md [--seeds=3] [--keep-save] [--target=30] [--max-runs=400]
## --target sets the level each career plays to (default 12); C43 uses 30 to
## report runs-to-Lv30. The XP per run includes the per-map multiplier.
## --refine (C76) lets the pilot refine fitted parts with Credits and Scrap
## left over the next home goal, to show how much the refine sink can take.
## --keep-save leaves the seed-1 pilot (at Lv12) in user://profiles/real/
## so the real game opens on it with --profile=real.

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

## Player model (a steady mid-skill player). Odds scale with the average tier
## of the fitted parts (0 junk .. 6 Mystic).
const PLAYER := {
	"run_seconds": 600.0,          # ~10 minute raids
	"outer_searches": [8, 13],     # containers searched in an Outer Yard run
	"outer_kills": [2, 5],
	"red_outer_searches": [4, 7],  # Red Yard runs: some Outer looting on the way in
	"red_searches": [4, 7],
	"red_kills": [3, 6],            # every Red Yard enemy counts as an elite (RunTracker.kill_tier)
	"red_every": 3,                # once home is bought, every 3rd run is a Red Yard run
	"extract_outer": [0.80, 0.03], # base + per average fitted tier
	"extract_red": [0.50, 0.07],
	"cargo_parts": 8,              # most parts carried home per run (best by value; also capped by the chassis cargo stat)
	"runs_per_day": 6,             # vendor stock / contracts roll by day
	"max_runs": 160,
}
var TARGET_LEVEL := 12
const SAVE_FILES := ["scrapline_save.json", "scrapline_hub.json", "scrapline_loot.json"]

var lines: PackedStringArray = []
var run_i: int = 0
var worlds: Dictionary = {}   # map_id -> {zone -> {"containers": [[kind, table]], "enemies": [[type, table, elite]]}}


func _ready() -> void:
	_run.call_deferred()


func out(s: String = "") -> void:
	lines.append(s)
	print(s)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _arg(key: String, dflt: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % key):
			return a.get_slice("=", 1)
		if a == "--" + key:
			return "1"
	return dflt


# ------------------------------------------------------------------ setup
func _use_real_profile(keep: bool) -> void:
	SaveProfile.choice_path = "user://career_sim_choice.json"
	SaveProfile.playtest_dir = "user://career_sim_play_"
	SaveProfile.real_dir = "user://profiles/real/" if keep else "user://career_sim_real/"
	for f in SAVE_FILES:
		SafeSave.remove_all(SaveProfile.real_dir + f)
	SaveProfile.reset_cache()
	SaveProfile._active = SaveProfile.PLAYTEST
	SaveProfile.switch_to(SaveProfile.REAL)
	HomeBase.ignore_level = false


func _scan_worlds() -> void:
	# Isolated state with every map unlocked, so DeployWorld builds the map
	# asked for (current_deploy_map() falls back to Rustfield while locked).
	_use_real_profile(false)
	GameState.extracts = 999
	for map_id in MapDB.map_ids():
		GameState.deploying_junk = false
		GameState.deploy_map = String(map_id)
		if GameState.current_deploy_map() != String(map_id):
			push_error("career_sim: could not select map %s" % map_id)
		var w: DeployWorld = DeployWorldScript.new()
		add_child(w)
		await _frames(8)
		var per := {"outer": {"containers": [], "enemies": []}, "red": {"containers": [], "enemies": []}}
		for c in get_tree().get_nodes_in_group("loot_containers"):
			var z := String(c.get("zone"))
			if not per.has(z):
				continue
			var t := String(c.get("table_id"))
			var kind := String(c.get("kind"))
			if t == "":
				t = String(Loot.container_info(kind).get("table", ""))
			if t != "":
				(per[z]["containers"] as Array).append([kind, t])
		for r in get_tree().get_nodes_in_group("enemies"):
			var e := r as EnemyRobot
			if e == null:
				continue
			var z := w.zone_of(e.global_position)
			if not per.has(z):
				continue
			if not e.has_meta("zone"):
				e.set_meta("zone", z)
			var tier := RunTracker.kill_tier(e)  # same XP tier the real run uses
			if tier == "boss" or tier == "rival":
				continue  # a mid-curve player isn't modelled killing bosses/rivals
			var et := String(e.enemy_type)
			(per[z]["enemies"] as Array).append([et, Loot.enemy_table(et, z, String(map_id)), tier])
		worlds[String(map_id)] = per
		w.queue_free()
		await _frames(3)
	GameState.deploy_map = ""
	GameState.extracts = 0
	for map_id in worlds:
		for z in worlds[map_id]:
			print("scanned %s/%s: %d containers, %d enemies" % [map_id, z, worlds[map_id][z]["containers"].size(), worlds[map_id][z]["enemies"].size()])


# ----------------------------------------------------------- the pilot
func avg_fitted_tier() -> float:
	var n := 0
	var t := 0
	for slot in GameState.loadout:
		var id := String(GameState.loadout[slot])
		if id == "":
			continue
		n += 1
		t += Loot.part_tier(id)
	return float(t) / maxf(1.0, n)


func _score(inst: Dictionary) -> float:
	return Loot.part_tier(String(inst["id"])) * 10.0 + float(inst.get("condition", 1.0)) * 4.0


## Fits the best part the Assembly allows into every slot.
func equip_best() -> int:
	var changes := 0
	for slot in PartDB.SLOT_TYPES:
		var want := String(PartDB.SLOT_TYPES[slot])
		var cur_uid := String(GameState.equipped.get(slot, ""))
		var cur_score := _score(GameState.get_instance(cur_uid)) if cur_uid != "" else -1.0
		var best_uid := ""
		var best := cur_score
		for inst in GameState.inventory:
			if String(PartDB.get_part(String(inst["id"])).get("slot", "")) != want:
				continue
			if GameState.equipped_slot(String(inst["uid"])) != "":
				continue
			if HomeBase.tier_block_reason(Loot.part_tier(String(inst["id"]))) != "":
				continue
			var s := _score(inst)
			if s > best + 0.5:
				best = s
				best_uid = String(inst["uid"])
		if best_uid != "" and GameState.equip(String(slot), best_uid) == "":
			changes += 1
	GameState.save_game()
	return changes


## Keeps fitted parts plus the best spare per part type; sells the rest at
## Gearhead's (better than the Salvage Bay). Over-tier parts are kept for later.
func sell_spares() -> int:
	var earned := 0
	var keep := {}
	for inst in GameState.inventory:
		if GameState.equipped_slot(String(inst["uid"])) != "":
			continue
		var p := PartDB.get_part(String(inst["id"]))
		var t := Loot.part_tier(String(inst["id"]))
		if HomeBase.tier_block_reason(t) != "" and t <= PartDB.TIER_LEGENDARY:
			continue  # can't fit yet: a reason to buy the next Assembly mark
		var key := String(p.get("slot", ""))
		if not keep.has(key) or _score(inst) > _score(keep[key]):
			keep[key] = inst
	var sell: Array = []
	for inst in GameState.inventory:
		var uid := String(inst["uid"])
		if GameState.equipped_slot(uid) != "":
			continue
		var t := Loot.part_tier(String(inst["id"]))
		if HomeBase.tier_block_reason(t) != "" and t <= PartDB.TIER_LEGENDARY:
			continue
		var key := String(PartDB.get_part(String(inst["id"])).get("slot", ""))
		if keep.get(key) == inst:
			continue
		sell.append(String(inst["id"]))
	for id in sell:
		var before := HubState.balance("credits")
		if VendorLogic.sell_block_reason(id) == "" and VendorLogic.sell_part(id):
			earned += HubState.balance("credits") - before
		elif PartDB.is_junk(id):
			var uid := ""
			for i in GameState.instances_of(id):
				if GameState.equipped_slot(String(i["uid"])) == "":
					uid = String(i["uid"])
			if uid != "":
				Workshop.breakdown(uid)
	return earned


func crack_crates(stats: Dictionary) -> void:
	var guard := 0
	while LootVault.vault.size() > 0 and guard < 20:
		guard += 1
		var opened := false
		for i in LootVault.vault.size():
			var tier := int(LootVault.vault[i].get("tier", 1))
			var tool := LootVault.best_tool_for(tier)
			if tool == "":
				var need := LootVault.tool_needed_for(tier)
				if need != "" and bool(LootVault.can_craft(need).get("ok", false)) and HubState.balance("credits") > 1500:
					LootVault.craft_tool(need)
					stats["tools_crafted"] += 1
				tool = LootVault.best_tool_for(tier)
			if tool != "":
				var cr0 := HubState.balance("credits")
				var r := LootVault.open_crate(i)
				if bool(r.get("ok", false)):
					stats["crates_opened"] += 1
					stats["crate_credits"] += HubState.balance("credits") - cr0
					opened = true
					break
		if not opened:
			break


func goal_reserve() -> Dictionary:
	if not HomeBase.is_unlocked():
		return HomeBase.lot_cost()
	if HomeBase.station_level("assembly") < 2:
		return HomeBase.next_cost("assembly")
	return {}


func hub_phase(day: String, stats: Dictionary, log_ev: Callable) -> void:
	var v := LootVault.sell_all_valuables()
	stats["valuables_cr"] += int(v.get("credits", 0)) if v is Dictionary else 0
	crack_crates(stats)
	equip_best()
	stats["parts_sold_cr"] += sell_spares()
	# Repairs (Scrap, plus Credits above Scrap tier since C76): keep the fitted robot healthy.
	stats["repairs_scrap"] += Workshop.repair_all_equipped()
	stats["repairs_cr"] += Workshop.last_repair_all_credits
	# Home goals.
	if not HomeBase.is_unlocked() and HomeBase.unlock_block_reason() == "":
		HomeBase.unlock()
		log_ev.call("Bought the home lot (Assembly Mk I, tier 3)")
		equip_best()
	if HomeBase.is_unlocked() and not HomeBase.is_built("bed") and HomeBase.build_block_reason("bed") == "" and HubState.balance("credits") > 2000:
		HomeBase.build("bed")
		log_ev.call("Built the bunk (+10% XP when rested)")
	if HomeBase.is_unlocked() and HomeBase.station_level("assembly") == 1 and HomeBase.build_block_reason("assembly") == "":
		HomeBase.build("assembly")
		log_ev.call("Built Assembly Mk II (tier 5)")
		equip_best()
	if _arg("refine", "") != "":
		refine_spare(stats)
	# Scrap: keep what the next goal needs (+300 for repairs/tools), sell the rest.
	var keep_scrap := int(goal_reserve().get("scrap", 0)) + 300
	if GameState.scrap > keep_scrap + 200:
		stats["scrap_sold_cr"] += VendorLogic.sell_scrap(GameState.scrap - keep_scrap)
	# Gearhead's: buy a fittable upgrade only with money left over the next goal.
	var reserve := int(goal_reserve().get("credits", 0)) + 300
	for e in VendorLogic.daily_stock(day):
		var id := String(e["id"])
		var t := Loot.part_tier(id)
		if HomeBase.tier_block_reason(t) != "":
			if VendorLogic.buy_price(id) <= HubState.balance("credits"):
				stats["overtier_offers"] += 1
			continue
		var slot_type := String(PartDB.get_part(id).get("slot", ""))
		var worst := 99
		for slot in PartDB.SLOT_TYPES:
			if String(PartDB.SLOT_TYPES[slot]) == slot_type:
				worst = mini(worst, Loot.part_tier(String(GameState.loadout.get(slot, ""))) if String(GameState.loadout.get(slot, "")) != "" else 0)
		if t > worst and HubState.balance("credits") - VendorLogic.buy_price(id) >= reserve:
			if VendorLogic.buy_part(id, day):
				stats["bought_cr"] += VendorLogic.buy_price(id)
				log_ev.call("Bought %s (%s) at Gearhead's for %d Cr" % [PartDB.part_name(id), PartDB.tier_name(id), VendorLogic.buy_price(id)])
				equip_best()
	if HomeBase.is_built("bed"):
		HomeBase.rest()
	GameState.save_game()
	HubState.save_game()


## C76 --refine: one refine per hub visit on the best fitted part that can
## take it, only with money left over the next goal and a repair buffer, and
## never past what the Assembly can fit.
func refine_spare(stats: Dictionary) -> void:
	var goal := goal_reserve()
	var best := ""
	for inst in GameState.equipped_instances().values():
		var uid := String(inst["uid"])
		if not Workshop.can_refine(uid) or float(inst["condition"]) < 0.5:
			continue
		if HomeBase.tier_block_reason(Loot.effective_tier(inst) + 1) != "":
			continue
		if best == "" or Loot.effective_tier(inst) > Loot.effective_tier(GameState.get_instance(best)):
			best = uid
	if best == "":
		return
	var c := Workshop.refine_cost(best)
	var cr := Workshop.refine_credits(best)
	if HubState.balance("credits") - cr < int(goal.get("credits", 0)) + 300 or GameState.scrap - c < int(goal.get("scrap", 0)) + 100:
		return
	if Workshop.refine(best) == "":
		stats["refines"] += 1
		stats["refine_cr"] += cr
		stats["refine_scrap"] += c


# -------------------------------------------------------------- one raid
func raid(rng: RandomNumberGenerator, red: bool, stats: Dictionary) -> Dictionary:
	var map_id := "rustfield"
	if GameState.map_unlocked("smelter_row") and rng.randf() < 0.5:
		map_id = "smelter_row"
	var w: Dictionary = worlds[map_id]
	var drops: Array = []
	var searches := {}
	var kills := {"normal": 0, "elite": 0}
	var zones := [["outer", PLAYER["red_outer_searches"] if red else PLAYER["outer_searches"]]]
	if red:
		zones.append(["red", PLAYER["red_searches"]])
	for zs in zones:
		var z := String(zs[0])
		var pool: Array = w[z]["containers"]
		var n := rng.randi_range(int(zs[1][0]), int(zs[1][1]))
		for i in mini(n, pool.size()):
			var c: Array = pool[rng.randi() % pool.size()]
			drops.append_array(Loot.roll(String(c[1]), rng, map_id, z))
			var xpk := String(c[0]) if ["locker", "server_rack", "safe"].has(String(c[0])) else "default"
			searches[xpk] = int(searches.get(xpk, 0)) + 1
		# Kills: XP tier comes from RunTracker.kill_tier (every Red Yard enemy
		# is an elite, Outer Yard enemies are normal; bosses/rivals skipped).
		var pool_e: Array = w[z]["enemies"]
		var nk := rng.randi_range(int(PLAYER["red_kills" if z == "red" else "outer_kills"][0]), int(PLAYER["red_kills" if z == "red" else "outer_kills"][1]))
		if red and z == "outer":
			nk = rng.randi_range(1, 3)
		for i in nk:
			if pool_e.is_empty():
				break
			var e: Array = pool_e[rng.randi() % pool_e.size()]
			drops.append_array(Loot.roll(String(e[1]), rng, map_id, z))
			kills[String(e[2])] = int(kills.get(String(e[2]), 0)) + 1
	# What the player carries out.
	var parts: Array = []
	var scrap := 0
	var crate_taken := false
	LootVault.run_reset()
	for d in drops:
		match String(d["kind"]):
			"part":
				parts.append(d["instance"])
			"scrap":
				scrap += int(d["amount"])
			"item":
				LootVault.run_add_item(String(d["id"]), int(d["amount"]))
			"crate":
				if not crate_taken:  # one carried crate per run
					LootVault.run_add_crate(int(d["tier"]))
					crate_taken = true
	parts.sort_custom(func(a, b) -> bool: return Loot.instance_sell_value(a) > Loot.instance_sell_value(b))
	var cap := int(GameState.compute_stats(GameState.loadout).get("cargo", 6)) + Perks.cargo_bonus()
	parts = parts.slice(0, mini(cap, int(PLAYER["cargo_parts"])))
	var tier_avg := avg_fitted_tier()
	var odds: Array = PLAYER["extract_red" if red else "extract_outer"]
	var p_ok := minf(0.95, float(odds[0]) + float(odds[1]) * tier_avg)
	var extracted := rng.randf() < p_ok
	var lost: Array = []
	var zone_name := "Outer Yard"
	if not extracted and red:
		var rules := MapDB.death_rules(map_id, "red")
		lost = MapDB.equipped_losses(rules, GameState.loadout)
		zone_name = "Red Yard"
	var part_tiers: Array = []
	for p in parts:
		part_tiers.append(Loot.part_tier(String(p["id"])))
	var c := {"kills": kills, "searches": searches, "crates": [1] if crate_taken and extracted else [],
		"parts": part_tiers if extracted else [], "seconds": float(PLAYER["run_seconds"]), "visited_red": red, "map": map_id}
	var b := RunTracker.compute_breakdown(c, extracted)
	var xp := int(b["run_xp"])
	if xp > 0 and HomeBase.is_rested():
		xp = int(round(xp * HomeBase.take_rested_bonus()))
	var cr_value := 0
	for p in parts:
		cr_value += Loot.instance_sell_value(p)
	var lost_value := 0
	for e in lost:
		lost_value += VendorLogic.sell_price(String(e["id"]))
	GameState.finish_run(extracted, parts if extracted else [], scrap, false, lost, zone_name)
	Progression.award_xp(xp)
	stats["runs"] += 1
	stats["extracts"] += 1 if extracted else 0
	stats["red_runs"] += 1 if red else 0
	stats["red_deaths"] += 1 if (red and not extracted) else 0
	stats["parts_lost"] += lost.size()
	stats["lost_value"] += lost_value
	return {"map": map_id, "red": red, "extracted": extracted, "xp": xp, "haul_cr": cr_value if extracted else 0,
		"scrap": scrap if extracted else 0, "lost": lost.size(), "p_ok": p_ok}


# ------------------------------------------------------------ one career
func career(seed_i: int, keep: bool) -> Dictionary:
	_use_real_profile(keep and seed_i == 1)
	HomeBase.ignore_level = false
	check_real()
	var rng := RandomNumberGenerator.new()
	rng.seed = 9000 + seed_i
	seed(9000 + seed_i)
	var stats := {"runs": 0, "extracts": 0, "red_runs": 0, "red_deaths": 0, "parts_lost": 0, "lost_value": 0,
		"valuables_cr": 0, "parts_sold_cr": 0, "scrap_sold_cr": 0, "crate_credits": 0, "crates_opened": 0,
		"tools_crafted": 0, "repairs_scrap": 0, "repairs_cr": 0, "refines": 0, "refine_cr": 0, "refine_scrap": 0, "bought_cr": 0, "overtier_offers": 0}
	var events: Array = []
	var rows: Array = []
	var milestones := {}
	var last_level := Progression.level()
	run_i = 0
	var log_ev := func(t: String) -> void: events.append("run %d (Lv%d): %s" % [run_i, Progression.level(), t])
	while Progression.level() < TARGET_LEVEL and run_i < int(_arg("max-runs", str(PLAYER["max_runs"]))):
		run_i += 1
		var day := "2027-01-%02d" % (1 + (run_i - 1) / int(PLAYER["runs_per_day"]))
		var red := HomeBase.is_unlocked() and run_i % int(PLAYER["red_every"]) == 0
		var r := raid(rng, red, stats)
		hub_phase(day, stats, log_ev)
		var lv := Progression.level()
		if lv != last_level:
			for L in range(last_level + 1, lv + 1):
				milestones[L] = {"run": run_i, "credits": HubState.balance("credits"), "scrap": GameState.scrap, "tier": avg_fitted_tier()}
			last_level = lv
		rows.append([run_i, lv, "Red" if r["red"] else "Outer", r["map"], "yes" if r["extracted"] else "**died**", r["xp"], r["haul_cr"], r["lost"], HubState.balance("credits"), GameState.scrap, snappedf(avg_fitted_tier(), 0.01), snappedf(r["p_ok"], 0.01)])
		if not milestones.has("lot") and HomeBase.is_unlocked():
			milestones["lot"] = run_i
		if not milestones.has("mk2") and HomeBase.station_level("assembly") >= 2:
			milestones["mk2"] = run_i
	return {"stats": stats, "events": events, "rows": rows, "milestones": milestones, "final_level": Progression.level(),
		"credits": HubState.balance("credits"), "scrap": GameState.scrap, "tier": avg_fitted_tier(),
		"ledger_size": HubState.get("ledger").size() if HubState.get("ledger") is Array else 0}


func check_real() -> void:
	assert(SaveProfile.is_real())
	if PlaytestMode.enabled():
		push_error("career_sim: playtest bankroll is on, results would be wrong")


# ------------------------------------------------------------------ report
func _run() -> void:
	var seeds := int(_arg("seeds", "3"))
	TARGET_LEVEL = int(_arg("target", "12"))
	var keep := _arg("keep-save", "") != ""
	await _scan_worlds()
	var results: Array = []
	for s in range(1, seeds + 1):
		results.append(career(s, keep))
	out("# Mid-curve career sim (Real economy profile)")
	out("")
	out("Generated by `godot --headless --path . res://tests/career_sim.tscn -- --out=<file>`. A fresh Real-economy pilot plays until level %d through the real game code (generated worlds, loot rolls, XP, death rules, vendors, crates, home base). Only in-raid behaviour is modelled: %s." % [TARGET_LEVEL, JSON.stringify(PLAYER)])
	out("")
	out("## Milestones per career")
	out("")
	var head := "| Seed | Runs to Lv5 | Home lot bought | Runs to Lv12 | Mk II built | Runs to Lv20 | Runs to Lv%d | Extract rate | Red runs (deaths) | Parts lost in Red | Final Cr | Final Scrap | Avg fitted tier |" % TARGET_LEVEL
	out(head)
	out("|---|---|---|---|---|---|---|---|---|---|---|---|---|")
	for i in results.size():
		var r: Dictionary = results[i]
		var st: Dictionary = r["stats"]
		var m: Dictionary = r["milestones"]
		out("| %d | %s | %s | %s | %s | %s | %s | %d%% | %d (%d) | %d (%d Cr) | %d | %d | %.2f |" % [i + 1,
			str(m[5]["run"]) if m.has(5) else "-", ("run %d" % m["lot"]) if m.has("lot") else "never",
			str(m[12]["run"]) if m.has(12) else "not reached (%d runs)" % st["runs"], ("run %d" % m["mk2"]) if m.has("mk2") else "never",
			str(m[20]["run"]) if m.has(20) else "-", str(m[TARGET_LEVEL]["run"]) if m.has(TARGET_LEVEL) else "not reached (%d runs)" % st["runs"],
			roundi(100.0 * st["extracts"] / maxf(1, st["runs"])), st["red_runs"], st["red_deaths"], st["parts_lost"], st["lost_value"],
			r["credits"], r["scrap"], r["tier"]])
	out("")
	out("## Runs per level (seed 1)")
	out("")
	out("| Level | Reached at run | Credits then | Scrap then | Avg fitted tier |")
	out("|---|---|---|---|---|")
	var m1: Dictionary = results[0]["milestones"]
	for L in range(2, TARGET_LEVEL + 1):
		if m1.has(L):
			out("| %d | %d | %d | %d | %.2f |" % [L, m1[L]["run"], m1[L]["credits"], m1[L]["scrap"], m1[L]["tier"]])
	out("")
	out("## Where the Credits came from and went (all seeds, total)")
	out("")
	var tot := {}
	for r in results:
		for k in r["stats"]:
			tot[k] = int(tot.get(k, 0)) + int(r["stats"][k])
	out("| Source / sink | Credits |")
	out("|---|---|")
	for k in [["parts_sold_cr", "Parts sold at Gearhead's"], ["valuables_cr", "Valuables sold"], ["crate_credits", "Credits found in opened crates"], ["scrap_sold_cr", "Scrap sold at the exchange"], ["bought_cr", "Spent on parts at Gearhead's"]]:
		out("| %s | %d Cr |" % [k[1], tot.get(k[0], 0)])
	out("| Repairs | %d Scrap + %d Cr |" % [tot.get("repairs_scrap", 0), tot.get("repairs_cr", 0)])
	if _arg("refine", "") != "":
		out("| Refines (--refine) | %d refines: %d Scrap + %d Cr |" % [tot.get("refines", 0), tot.get("refine_scrap", 0), tot.get("refine_cr", 0)])
	out("| crates opened / tools crafted | %d / %d |" % [tot.get("crates_opened", 0), tot.get("tools_crafted", 0)])
	out("| over-tier Gearhead offers the pilot could afford (can't fit) | %d |" % tot.get("overtier_offers", 0))
	out("")
	out("## Events (seed 1)")
	out("")
	for e in results[0]["events"]:
		out("- " + String(e))
	out("")
	out("## Run log (seed 1)")
	out("")
	out("| Run | Lv | Zone | Map | Extracted | XP | Haul (sell Cr) | Parts lost | Credits | Scrap | Avg tier | Extract odds |")
	out("|---|---|---|---|---|---|---|---|---|---|---|---|")
	for row in results[0]["rows"]:
		out("| " + " | ".join(row.map(func(x) -> String: return str(x))) + " |")
	var path := _arg("out", "user://career_sim.md")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string("\n".join(lines) + "\n")
		print("Wrote ", path)
	if not keep:
		for fl in SAVE_FILES:
			SafeSave.remove_all(SaveProfile.real_dir + fl)
	SafeSave.remove_all(SaveProfile.choice_path)
	get_tree().quit(0)
