extends Node
## Overnight content expansion: new parts, valuables, containers, enemy
## types, bosses and their signature drops, Red Yard Recall Tags and crate
## pings, Smelter Row and the mech bay map picker. Data integrity first,
## then statistical loot checks, then a live Smelter Row deployment.
##
## Run headless:  godot --headless --path . res://tests/content_test.tscn
## Uses separate save files, so your real save is untouched.

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const BASE_KINDS := ["bag", "duffel", "box", "crate", "toolbox", "locker", "server_rack", "safe", "scrap_heap"]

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


func _rng(seed_value: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed_value
	return r


func _run() -> void:
	print("== Content expansion test ==")
	GameState.save_path = "user://content_test_save.json"
	LootVault.save_path = "user://content_test_loot.json"
	HubState.set("save_path", "user://content_test_hub.json")
	HubState.new_game()
	GameState.new_game()
	LootVault.new_game()
	_parts()
	_loot_data()
	_loot_rolls()
	_maps()
	_map_picker()
	_hub()
	_economy()
	_nemesis_pools()
	await _smelter_run()
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


# ------------------------------------------------------------------ parts
func _parts() -> void:
	var expansion := ["staple_driver", "boilermaker", "slag_mortar", "molten_lance", "kiln_mother", "titan_stride", "wardens_aegis", "crucible_heart", "signal_ghost", "warden_protocol"]
	check(expansion.all(func(id: String) -> bool: return PartDB.parts.has(id)), "expansion parts load into PartDB (%d parts total)" % PartDB.parts.size())
	check(PartDB.families.has("slagborn") and PartDB.families.has("signal"), "Slagborn and Signal Corps families exist")
	var bad_research: Array = []
	var bad_family: Array = []
	for id in PartDB.parts:
		var p: Dictionary = PartDB.parts[id]
		if p.has("fab_research") and not PartDB.research.has(String(p["fab_research"])):
			bad_research.append(id)
		if p.has("family") and not PartDB.families.has(String(p["family"])):
			bad_family.append(id)
	var need_fields := {"chassis": ["capacity", "cargo", "health"], "legs": ["speed", "health"], "weapon": ["kind", "dmg_type", "damage", "fire_rate", "range", "heat", "health", "model"], "core": ["output", "cooling", "health"], "chip": ["mods"], "head": ["weight", "power", "health", "style", "mods"]}
	var missing: Array = []
	for id in PartDB.parts:
		var p: Dictionary = PartDB.parts[id]
		for k in need_fields.get(String(p.get("slot", "")), []):
			if not p.has(k):
				missing.append("%s.%s" % [id, k])
	check(missing.is_empty(), "every part has the fields its slot needs %s" % [missing])
	check(bad_research.is_empty(), "every fab_research names a research project %s" % [bad_research])
	check(bad_family.is_empty(), "every family exists %s" % [bad_family])
	for proj in ["slag_casting", "furnace_ordnance", "signal_relays"]:
		var req: Array = PartDB.research.get(proj, {}).get("requires", [])
		check(PartDB.research.has(proj) and req.all(func(r: String) -> bool: return PartDB.research.has(r)), "research %s exists with valid prerequisites" % proj)
	var leaked: Array = []
	for id in PartDB.parts:
		var p: Dictionary = PartDB.parts[id]
		if not p.has("boss_drop"):
			continue
		for e in Loot.parts_of_tier(int(p["tier"])):
			if String(e[0]) == id:
				leaked.append(id)
	check(leaked.is_empty(), "boss signature parts stay out of random tier pools %s" % [leaked])
	var sold: Array = []
	for day in ["2031-01-01", "2031-02-02", "2031-03-03", "2031-04-04", "2031-05-05", "2031-06-06", "2031-07-07"]:
		for e in VendorLogic.daily_stock(day):
			if PartDB.is_boss_only(String(e["id"])):
				sold.append(e["id"])
	var arena_boss: Array = []
	for slot in ["chassis", "legs", "weapon", "core"]:
		for id in ArenaRivals.ids_for(slot):
			if PartDB.is_boss_only(id):
				arena_boss.append(id)
	check(sold.is_empty() and arena_boss.is_empty(), "boss parts never show up in vendor stock or generated arena builds %s %s" % [sold, arena_boss])
	var empty_tiers: Array = []
	for t in range(1, PartDB.TIER_NAMES.size()):
		for slot in PartDB.PART_TYPES:
			if Loot.parts_of_tier(t, slot).is_empty() and not (slot == "chip" and t == 0):
				empty_tiers.append("%s@%d" % [slot, t])
	check(empty_tiers.is_empty(), "every slot has droppable parts at tiers 1-6 (Elite included) %s" % [empty_tiers])


# -------------------------------------------------------------- loot data
func _loot_data() -> void:
	var tables := Loot.section("tables")
	var bad: Array = []
	for tid in tables:
		var t: Dictionary = tables[tid]
		for e in (t.get("entries", []) as Array) + (t.get("guaranteed", []) as Array):
			match String(e.get("kind", "none")):
				"item":
					if Loot.item_info(String(e["id"])).is_empty(): bad.append("%s:item %s" % [tid, e["id"]])
				"table":
					if not tables.has(String(e["id"])): bad.append("%s:table %s" % [tid, e["id"]])
				"part":
					if e.has("id") and not PartDB.parts.has(String(e["id"])): bad.append("%s:part %s" % [tid, e["id"]])
	check(bad.is_empty(), "every loot table entry resolves (%d tables) %s" % [tables.size(), bad])
	var bad_c: Array = []
	for kind in Loot.section("containers"):
		if not tables.has(String(Loot.container_info(String(kind)).get("table", ""))):
			bad_c.append(kind)
	check(bad_c.is_empty() and Loot.section("containers").size() >= 16, "%d container types, all with tables %s" % [Loot.section("containers").size(), bad_c])
	var bad_v: Array = []
	var cv := Loot.section("container_variants")
	for key in cv:
		for base in cv[key]:
			for k in cv[key][base]:
				if Loot.container_info(String(k)).is_empty(): bad_v.append("%s/%s" % [key, k])
	check(bad_v.is_empty(), "container variants name real containers %s" % [bad_v])
	var et := Loot.section("enemy_tables")
	var bad_e: Array = []
	for zk in et:
		for typ in et[zk]:
			if not tables.has(String(et[zk][typ])): bad_e.append("%s/%s" % [zk, typ])
	for typ in PartDB.enemy_types:
		for z in ["outer", "red"]:
			if not (et[z] as Dictionary).has(typ): bad_e.append("missing %s/%s" % [z, typ])
	check(bad_e.is_empty(), "every enemy type has a pocket table in both zones %s" % [bad_e])
	check(Loot.enemy_table("slagger", "red", "smelter_row") == "e_slag_elite", "map:zone pocket tables win (Smelter Row red slagger)")
	check(Loot.enemy_table("scav", "outer", "rustfield") == "e_light", "plain zone pocket tables still used on Rustfield")
	check(Loot.enemy_table("b_vault_warden", "red") == "b_vault_warden", "a boss loot key rolls its own table")
	var valuables := 0
	for id in Loot.section("items"):
		if String(Loot.item_info(String(id)).get("type", "")) == "valuable":
			valuables += 1
	check(valuables >= 22, "%d valuables to fence" % valuables)
	check(not LootVault.can_craft("null_key")["ok"] and String(LootVault.can_craft("null_key")["msg"]).contains("Scrap") or String(LootVault.can_craft("null_key")["msg"]).contains("Null Shard"), "Null Key now has a craft recipe (%s)" % LootVault.can_craft("null_key")["msg"])


# ------------------------------------------------------------- loot rolls
func _avg_part_tier(table: String, map_id: String, zone: String, n: int, seed_value: int) -> Array:
	var r := _rng(seed_value)
	var total := 0
	var count := 0
	var top := 0
	for i in n:
		for d in Loot.roll(table, r, map_id, zone):
			if String(d["kind"]) == "part":
				var t := Loot.part_tier(String(d["instance"]["id"]))
				total += t
				count += 1
				top = maxi(top, t)
	return [float(total) / maxf(1.0, count), top, count]


func _loot_rolls() -> void:
	var rf := _avg_part_tier("c_crate", "rustfield", "outer", 1500, 11)
	var sm := _avg_part_tier("c_crate", "smelter_row", "outer", 1500, 11)
	check(sm[0] > rf[0] + 0.1, "Smelter Row rolls richer parts (avg tier %.2f vs Rustfield %.2f)" % [sm[0], rf[0]])
	check(int(rf[1]) <= 2 and int(sm[1]) <= 3, "zone tier caps hold (Rustfield outer max %d, Smelter outer max %d)" % [rf[1], sm[1]])

	var r := _rng(5)
	var badge := 0
	var tags := 0
	var crates := 0
	var signature := 0
	for i in 300:
		var drops := Loot.roll("b_vault_warden", r, "rustfield", "red")
		for d in drops:
			match String(d["kind"]):
				"item":
					if d["id"] == "warden_badge": badge += 1
					if d["id"] == "recall_tag": tags += 1
				"crate":
					crates += 1
				"part":
					if String(PartDB.get_part(String(d["instance"]["id"])).get("boss_drop", "")) == "vault_warden":
						signature += 1
	check(badge == 300 and tags == 300 and crates >= 300, "Vault Warden always drops a badge, a Recall Tag and a crate (%d/%d/%d)" % [badge, tags, crates])
	check(signature > 30 and signature < 300, "Vault Warden signature Relics drop sometimes (%d in 300 kills)" % signature)
	var king_top := 0
	var scepters := 0
	for i in 400:
		for d in Loot.roll("b_scrap_king", r, "rustfield", "outer"):
			if String(d["kind"]) == "part":
				king_top = maxi(king_top, Loot.part_tier(String(d["instance"]["id"])))
				if String(d["instance"]["id"]) == "scrap_kings_scepter":
					scepters += 1
	check(king_top <= Loot.zone_cap("rustfield", "outer") + 1 and scepters > 20, "Scrap King stays within the Outer Yard cap +1 (max tier %d, %d scepters in 400)" % [king_top, scepters])
	var matron := 0
	for i in 200:
		for d in Loot.roll("b_crucible_matron", r, "smelter_row", "red"):
			if String(d["kind"]) == "part" and ["kiln_mother", "crucible_heart"].has(String(d["instance"]["id"])):
				matron += 1
	check(matron > 20, "Crucible Matron drops Kiln Mother / Crucible Heart (%d in 200 kills)" % matron)

	var counts := {}
	var vr := _rng(9)
	for i in 2000:
		var k := Loot.variant_kind("locker", "rustfield", "red", vr)
		counts[k] = int(counts.get(k, 0)) + 1
	check(int(counts.get("weapon_locker", 0)) > 400 and int(counts.get("red_cache", 0)) > 100 and int(counts.get("locker", 0)) > 800, "Red Yard lockers vary: %s" % [counts])
	counts = {}
	for i in 2000:
		var k := Loot.variant_kind("crate", "smelter_row", "outer", vr)
		counts[k] = int(counts.get(k, 0)) + 1
	check(int(counts.get("slag_cart", 0)) > 500, "Smelter Row supply crates become slag carts: %s" % [counts])
	check(Loot.variant_kind("server_rack", "rustfield", "outer", vr) == "server_rack", "kinds with no variants stay as they are")
	var cache_tags := 0
	for i in 400:
		for d in Loot.roll("c_red_cache", r, "rustfield", "red"):
			if String(d["kind"]) == "item" and d["id"] == "recall_tag":
				cache_tags += int(d["amount"])
	check(cache_tags > 80, "Military Caches hand out Recall Tags (%d in 400)" % cache_tags)


# ------------------------------------------------------------------- maps
func _maps() -> void:
	check(MapDB.map_ids() == ["rustfield", "smelter_row", "static_docks", "the_crucible", "the_underworks", "moon_breakers"], "maps in order: %s" % [MapDB.map_ids()])
	var bad: Array = []
	var over: Array = []
	for mid in MapDB.map_ids():
		var m := MapDB.get_map(String(mid))
		var half := float(m.get("half_size", 240))
		for zid in m.get("zones", {}):
			var z: Dictionary = m["zones"][zid]
			var los: Array = []
			for e in z.get("roster", []):
				if not PartDB.enemy_types.has(String(e["type"])):
					bad.append("%s type %s" % [mid, e["type"]])
					continue
				los.append([String(e.get("name", e["type"])), e.get("loadout", PartDB.enemy_types[e["type"]]["loadout"])])
			for pr in z.get("rivals", {}).get("profiles", []):
				if pr["loadout"] is Dictionary:
					los.append([String(pr["name"]), pr["loadout"]])
			for l in los:
				for slot in l[1]:
					if String(l[1][slot]) != "" and not PartDB.parts.has(String(l[1][slot])):
						bad.append("%s part %s" % [l[0], l[1][slot]])
				var s := GameState.compute_stats(l[1])
				if not (s["errors"] as Array).is_empty() or float(s["weight"]) > float(s["capacity"]):
					over.append("%s %s" % [l[0], s["errors"]])
		for ex in MapDB.extracts(String(mid)):
			var pos := MapDB.v3(ex["pos"])
			if absf(pos.x) > half or absf(pos.z) > half or MapDB.zone_at(String(mid), pos) != String(ex["zone"]):
				bad.append("%s extract %s" % [mid, ex["id"]])
		if MapDB.zone_at(String(mid), MapDB.v3(m["spawn"])) != "outer":
			bad.append("%s spawn" % mid)
	check(bad.is_empty(), "rosters, rival loadouts, extracts and spawns are valid %s" % [bad])
	check(over.is_empty(), "every enemy, boss and rival build passes budgets and capacity %s" % [over])
	var bosses := 0
	for zid in ["outer", "red"]:
		for e in MapDB.zone("smelter_row", zid).get("roster", []):
			if bool(e.get("boss", false)) and Loot.section("tables").has(String(e.get("loot", ""))):
				bosses += 1
	check(bosses == 2, "Smelter Row has 2 bosses with their own loot tables")
	check(int(MapDB.zone("rustfield", "red").get("crate_ping_seconds", 0)) > 0 and int(MapDB.zone("smelter_row", "red").get("crate_ping_seconds", 0)) > 0, "Red Yards set crate ping intervals")


func _map_picker() -> void:
	GameState.extracts = 0
	check(GameState.map_unlocked("rustfield") and not GameState.map_unlocked("smelter_row"), "new pilot: Rustfield open, Smelter Row locked")
	check(not GameState.set_deploy_map("smelter_row") and GameState.current_deploy_map() == "rustfield", "a locked map can't be picked")
	GameState.extracts = int(MapDB.get_map("smelter_row").get("unlock_extracts", 2))
	check(GameState.map_unlocked("smelter_row") and GameState.set_deploy_map("smelter_row"), "Smelter Row unlocks after %d extractions" % GameState.extracts)
	GameState.save_game()
	GameState.deploy_map = ""
	GameState.load_game()
	check(GameState.current_deploy_map() == "smelter_row", "picked map survives save/load")
	check(not GameState.map_unlocked("nowhere"), "unknown maps are never unlocked")


# -------------------------------------------------------------------- hub
func _hub() -> void:
	var date := "2031-01-01"
	HubState.credits = 5000
	var tags0 := LootVault.item_count("recall_tag")
	var r := Quartermaster.buy("recall_tag", date)
	check(r["ok"] and LootVault.item_count("recall_tag") == tags0 + 1 and HubState.credits == 5000 - int(Quartermaster.entry("recall_tag")["price"]), "Quartermaster sells a Recall Tag (%s)" % r["msg"])
	var daily := int(Quartermaster.entry("recall_tag")["daily"])
	for i in daily:
		Quartermaster.buy("recall_tag", date)
	check(Quartermaster.left_today("recall_tag", date) == 0 and not Quartermaster.buy("recall_tag", date)["ok"], "daily limit holds (%d per day)" % daily)
	check(Quartermaster.left_today("recall_tag", "2031-01-02") == daily, "stock refreshes the next day")
	check(Quartermaster.left_today("recall_tag", date) == 0, "peeking at another day doesn't reset today's limit")
	var crates0 := LootVault.vault.size()
	check(Quartermaster.buy("crate_1", date)["ok"] and LootVault.vault.size() == crates0 + 1, "a sealed crate goes straight to the vault")
	HubState.credits = 10
	check(not Quartermaster.buy("arc_cutter", date)["ok"], "can't buy without the Credits")
	var ids: Array = []
	for c in JobBoard.pool():
		if not bool(c.get("retired", false)):
			ids.append(String(c["id"]))
	check(ids.has("outer_boss") and ids.has("red_extract") and ids.has("smelter_extract") and ids.size() >= 20, "%d jobs on the Job Board pool, raid jobs included" % ids.size())
	var v0 := int(HubState.stats.get("valuables_sold", 0))
	LootVault.add_item("copper_coil", 3)
	LootVault.sell_item("copper_coil", 3)
	check(int(HubState.stats.get("valuables_sold", 0)) == v0 + 3, "fencing valuables counts for contracts")
	var champs := ArenaRivals.champions()
	check(champs.size() == 5 and champs.all(func(c: Dictionary) -> bool: return bool(c["champion"]) and int(c["elo"]) >= 1300), "5 named arena champions with high Elo")
	var pool := ArenaRivals.generate_pool(77)
	check(pool.size() == ArenaRivals.POOL_SIZE + champs.size() + ArenaRivals.leagues().size(), "champions join the ranked pool (%d pilots)" % pool.size())


# -------------------------------------------------------- live deployment

# ---------------------------------------------------------------- economy
## Guards from the economy report (tests/economy_report.tscn): opening any
## crate with its cheapest tool must pay, sealed Quartermaster crates must
## not cost more than twice what they hold, and Red Yard elites must beat
## their outer-zone cousins.
func _crate_gross(tier: int, rng: RandomNumberGenerator, n: int) -> float:
	var info := Loot.crate_info(tier)
	var tot := 0.0
	for i in n:
		var cr: Array = info.get("credits", [0, 0])
		tot += rng.randi_range(int(cr[0]), int(cr[1]))
		for d in Loot.roll(String(info["table"]), rng, "", "", Loot.tier_count() - 1):
			match String(d["kind"]):
				"part":
					tot += Loot.instance_sell_value(d["instance"])
				"item":
					tot += Loot.item_sell_value(String(d["id"])) * int(d["amount"])
	return tot / n


func _tool_charge_cost(id: String) -> float:
	var t := Loot.tool_info(id)
	var c: Dictionary = t.get("craft", {})
	var cost := float(c.get("scrap", 0)) * VendorLogic.scrap_buy_rate() + float(c.get("credits", 0))
	for it in c.get("items", {}):
		var p := int(Quartermaster.entry(String(it)).get("price", 0))
		cost += (p if p > 0 else 300) * int(c["items"][it])
	if int(t.get("buy", 0)) > 0:
		cost = minf(cost, float(t["buy"]))
	return cost / maxf(1.0, float(t.get("charges", 1)))


## Nemesis rank pools (data/nemesis.json builds) name real parts in the
## right slot, melee pools hold melee weapons, and high ranks reach the
## expansion tiers.
func _nemesis_pools() -> void:
	var b: Dictionary = NemesisRoster.data().get("builds", {})
	var want := {"chassis": "chassis", "legs": "legs", "weapons": "weapon", "melee_weapons": "weapon", "core": "core"}
	var bad: Array = []
	var top := 0
	for k in want:
		for pool in b.get(k, []):
			for id in pool:
				var p := PartDB.get_part(String(id))
				if p.is_empty() or String(p.get("slot", "")) != String(want[k]) or (k == "melee_weapons" and String(p.get("kind", "")) != "melee"):
					bad.append("%s:%s" % [k, id])
		for id in (b.get(k, []) as Array).back():
			top = maxi(top, int(PartDB.get_part(String(id)).get("tier", 0)))
	check(bad.is_empty(), "nemesis build pools name real parts in the right slot %s" % [bad])
	check(top == PartDB.TIER_MYSTIC, "Yard Tyrant pools reach Mystic parts")


func _economy() -> void:
	var rng := _rng(8080)
	var losing: Array = []
	for tier in range(1, Loot.crate_tier_max() + 1):
		var best := INF
		for id in Loot.section("tools"):
			if int(Loot.tool_info(id).get("opens", 0)) >= tier:
				best = minf(best, _tool_charge_cost(id))
		var gross := _crate_gross(tier, rng, 300)
		if gross <= best:
			losing.append("T%d gross %d vs tool %d" % [tier, roundi(gross), roundi(best)])
		var qm := int(Quartermaster.entry("crate_%d" % tier).get("price", 0))
		if qm > 0:
			check(qm <= gross * 2.0, "sealed T%d crate price %d is under 2x its contents (%d)" % [tier, qm, roundi(gross)])
	check(losing.is_empty(), "every crate tier is worth more than a charge of its cheapest tool %s" % [losing])
	var outer := 0.0
	var red := 0.0
	for i in 400:
		for d in Loot.roll(Loot.enemy_table("sentinel", "outer", "rustfield"), rng, "rustfield", "outer"):
			if String(d["kind"]) == "part":
				outer += Loot.instance_sell_value(d["instance"])
		for d in Loot.roll(Loot.enemy_table("sentinel", "red", "rustfield"), rng, "rustfield", "red"):
			if String(d["kind"]) == "part":
				red += Loot.instance_sell_value(d["instance"])
	check(red > outer * 1.3, "Red Yard elites drop clearly better parts than outer elites (%d vs %d per 400)" % [roundi(red), roundi(outer)])

func _smelter_run() -> void:
	GameState.deploying_junk = false
	GameState.set_deploy_map("smelter_row")
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(10)
	check(w.map_id == "smelter_row", "deployment loads the picked map (%s)" % w.map_id)
	var bosses: Array = []
	var types := {}
	for r in get_tree().get_nodes_in_group("enemies"):
		var e := r as EnemyRobot
		if e == null:
			continue
		types[String(e.get_meta("type", ""))] = true
		if e.has_meta("boss"):
			bosses.append(e)
	check(bosses.size() == 2 and bosses.all(func(b: EnemyRobot) -> bool: return String(b.enemy_type).begins_with("b_")), "both Smelter Row bosses spawn with their loot tables (%s)" % [bosses.map(func(b: EnemyRobot) -> String: return b.display_name)])
	check(types.has("slagger") and types.has("furnace_guard") and types.has("swarmer"), "Smelter Row fields its own enemy types: %s" % [types.keys()])
	var roles_ok := true
	for b in bosses:
		if (b as EnemyRobot).role == "":
			roles_ok = false
	check(roles_ok, "boss roster roles reach the robots")
	var kinds := {}
	for c in get_tree().get_nodes_in_group("loot_containers"):
		kinds[String(c.get("kind"))] = int(kinds.get(String(c.get("kind")), 0)) + 1
	var new_kinds := kinds.keys().filter(func(k: String) -> bool: return not BASE_KINDS.has(k))
	check(new_kinds.size() >= 4, "new container types appear in the world: %s" % [new_kinds])
	var crates := get_tree().get_nodes_in_group("locked_crates")
	check(crates.size() >= 5, "%d locked crates placed" % crates.size())

	# Freeze AI, carry a crate into the Red Yard, wait for a ping.
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	var gate: Array = (MapDB.zone("smelter_row", "red")["gates"] as Array)[1]
	w.player.global_position = Vector3(float(gate[0]), 0.4, float(gate[1]) - 10.0)
	w.player.velocity = Vector3.ZERO
	await _frames(3)
	for i in 3:
		await get_tree().process_frame
	check(w.player_zone == "red", "player in The Crucible")
	var crate: LockedCrate = crates[0]
	crate.carried = true
	w.player.carried_crate = crate
	var t0 := Time.get_ticks_msec()
	while w.crate_pings == 0 and Time.get_ticks_msec() - t0 < 14000:
		await get_tree().process_frame
	check(w.crate_pings >= 1 and w.revealed_timer > 0.0, "a carried crate pings the Red Yard (%d ping, revealed %.0fs)" % [w.crate_pings, w.revealed_timer])
	w.player.carried_crate = null
	crate.carried = false

	# Spare Recall Tags on a Red Yard death.
	var at_risk := MapDB.equipped_losses({"lose_equipped": true, "recall_tags": 0}, w.player.loadout).size()
	LootVault.add_item("recall_tag", 3 - LootVault.item_count("recall_tag"))
	var lost := w._death_losses("red")
	check(lost.size() == maxi(0, at_risk - 3), "1 free + 2 spare Recall Tags keep 3 parts (%d of %d lost)" % [lost.size(), at_risk])
	check(LootVault.item_count("recall_tag") == 1, "only the 2 spare tags that saved parts were used (%d left)" % LootVault.item_count("recall_tag"))
	var lost_outer := w._death_losses("outer")
	check(lost_outer.is_empty() and LootVault.item_count("recall_tag") == 1, "Outer Yard deaths never spend tags")
	var rx := int(HubState.stats.get("red_extracts", 0))
	var sx := int(HubState.stats.get("extracts_smelter_row", 0))
	w._record_extract_stats("red")
	check(int(HubState.stats.get("red_extracts", 0)) == rx + 1 and int(HubState.stats.get("extracts_smelter_row", 0)) == sx + 1, "extractions feed the Red Yard and Smelter Row contracts")
	var ch := int(HubState.stats.get("crates_hauled", 0))
	var slots0 := LootVault.vault_slots
	LootVault.vault_slots = LootVault.vault.size()  # vault full
	LootVault.run_reset()
	var ov0 := LootVault.overflow.size()
	LootVault.run_add_crate(1)
	var rep := LootVault.bank_run(true)
	check(LootVault.overflow.size() == ov0 + 1 and "overflow" in rep, "a crate hauled to a full vault waits in overflow (C36): %s" % rep)
	check(int(HubState.stats.get("crates_hauled", 0)) == ch + 1, "a crate parked in overflow still counts as hauled")
	LootVault.overflow.resize(ov0)
	LootVault.vault_slots = LootVault.vault.size() + 1
	LootVault.run_add_crate(1)
	LootVault.bank_run(true)
	check(int(HubState.stats.get("crates_hauled", 0)) == ch + 2, "a crate that reaches the vault counts as hauled")
	LootVault.vault_slots = maxi(slots0, LootVault.vault.size())
	w.queue_free()
	await _frames(3)
