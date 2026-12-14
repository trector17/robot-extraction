extends Node
## Economy report (a tool, not a CI suite: the file name has no _test).
## Monte Carlo over the real loot data and real generated worlds:
##   1. expected Credit value of each crate tier, net of the tool charge
##   2. expected value of every container kind and enemy pocket per map/zone
##   3. a "full clear" estimate per map/zone from the containers and enemies
##      WorldGen and the EnemyDirector actually place
##   4. sinks: tools, Quartermaster stock, vault slots, Job Board payouts
## Writes markdown to --out=<path> (default user://economy_report.md).
##
## Run:  godot --headless --path . res://tests/economy_report.tscn -- --out=/tmp/economy.md

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const N := 1500

var lines: PackedStringArray = []
var crate_ev: Dictionary = {}       # tier -> net Credits
var tool_cost: Dictionary = {}      # tool id -> Credits per charge


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _rng(s: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = s
	return r


func out(s: String = "") -> void:
	lines.append(s)
	print(s)


func _run() -> void:
	GameState.save_path = "user://economy_save.json"
	LootVault.save_path = "user://economy_loot.json"
	HubState.set("save_path", "user://economy_hub.json")
	HubState.new_game()
	GameState.new_game()
	LootVault.new_game()
	out("# Scrapline economy report")
	out("")
	out("Values in Credits. Parts at Salvage Bay sell value (Loot tiers.sell, condition and affixes applied); vendor price shown for reference. Scrap at %d Cr each (scrap exchange). Crates in a haul are valued at their net opening EV. Recall Tags, Null Shards and Cipher Cores are valued at half the Quartermaster price. %d rolls per row." % [VendorLogic.scrap_rate(), N])
	out("")
	_tools()
	_crates()
	_sources()
	await _worlds()
	_sinks()
	var path := "user://economy_report.md"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			path = a.substr(6)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string("\n".join(lines) + "\n")
		f.close()
	print("wrote ", path)
	get_tree().quit(0)


# ------------------------------------------------------------- valuation
func qm_price(id: String) -> int:
	return int(Quartermaster.entry(id).get("price", 0))


func item_value(id: String) -> float:
	var v := Loot.item_sell_value(id)
	if v > 0:
		return v
	return qm_price(id) * 0.5


func drops_value(drops: Array) -> Dictionary:
	var v := {"parts": 0.0, "items": 0.0, "scrap": 0.0, "crates": 0.0, "vendor_parts": 0.0}
	for d in drops:
		match String(d["kind"]):
			"part":
				v["parts"] += Loot.instance_sell_value(d["instance"])
				v["vendor_parts"] += VendorLogic.sell_price(String(d["instance"]["id"]))
			"item":
				v["items"] += item_value(String(d["id"])) * int(d["amount"])
			"scrap":
				v["scrap"] += int(d["amount"]) * VendorLogic.scrap_rate()
			"crate":
				v["crates"] += float(crate_ev.get(int(d["tier"]), 0.0))
	v["total"] = v["parts"] + v["items"] + v["scrap"] + v["crates"]
	return v


func avg_roll(table: String, map_id: String, zone: String, seed_base: int, cap := -1) -> Dictionary:
	var acc := {"parts": 0.0, "items": 0.0, "scrap": 0.0, "crates": 0.0, "vendor_parts": 0.0, "total": 0.0, "top_tier": 0.0}
	var rng := _rng(seed_base)
	for i in N:
		var drops := Loot.roll(table, rng, map_id, zone, cap)
		var v := drops_value(drops)
		for k in v:
			acc[k] += v[k]
		var top := 0
		for d in drops:
			if String(d["kind"]) == "part":
				top = maxi(top, Loot.part_tier(String(d["instance"]["id"])))
		acc["top_tier"] += top
	for k in acc:
		acc[k] /= N
	return acc


# ----------------------------------------------------------------- tools
func _tools() -> void:
	out("## Tools (cost per charge)")
	out("")
	out("| Tool | Opens tier | Charges | Craft | Buy | Cr per charge |")
	out("|---|---|---|---|---|---|")
	for id in Loot.section("tools"):
		var t: Dictionary = Loot.tool_info(id)
		var c: Dictionary = t.get("craft", {})
		var cost := float(c.get("scrap", 0)) * (VendorLogic.scrap_rate() + VendorLogic.scrap_buy_rate()) * 0.5 + float(c.get("credits", 0))
		for it in c.get("items", {}):
			cost += qm_price(String(it)) * int(c["items"][it])
		if int(t.get("buy", 0)) > 0:
			cost = minf(cost, float(t["buy"]))
		var per := cost / maxf(1.0, float(t.get("charges", 1)))
		tool_cost[id] = per
		out("| %s | %d | %d | %s | %d | %d |" % [id, int(t.get("opens", 0)), int(t.get("charges", 1)), JSON.stringify(c), int(t.get("buy", 0)), roundi(per)])
	out("")
	out("Scrap in recipes is costed at %.1f Cr (midpoint of sell %d and buy %d)." % [(VendorLogic.scrap_rate() + VendorLogic.scrap_buy_rate()) * 0.5, VendorLogic.scrap_rate(), VendorLogic.scrap_buy_rate()])
	out("")


func cheapest_tool_for(tier: int) -> String:
	var best := ""
	for id in tool_cost:
		if int(Loot.tool_info(id).get("opens", 0)) >= tier and (best == "" or tool_cost[id] < tool_cost[best]):
			best = id
	return best


# ---------------------------------------------------------------- crates
func _crates() -> void:
	out("## Crates (opened in the Salvage Bay)")
	out("")
	out("| Crate | Gross EV | Credits | Parts | Items | Scrap | Inner crates | Tool | Tool cost | Net EV | QM price |")
	out("|---|---|---|---|---|---|---|---|---|---|---|")
	# Crate tables hold no inner crates of their own tier or higher, so rolling 1..max in order values each inner tier first.
	for tier in range(1, Loot.crate_tier_max() + 1):
		var info := Loot.crate_info(tier)
		var rng := _rng(900 + tier)
		var acc := {"parts": 0.0, "items": 0.0, "scrap": 0.0, "crates": 0.0, "credits": 0.0}
		for i in N:
			var drops := Loot.roll(String(info["table"]), rng, "", "", Loot.tier_count() - 1)
			var floor_tier := int(info.get("floor", 1))
			var has_floor := false
			for d in drops:
				if String(d["kind"]) == "part" and Loot.part_tier(String(d["instance"]["id"])) >= floor_tier:
					has_floor = true
			if not has_floor:
				drops.append({"kind": "part", "instance": Loot.make_instance(Loot.pick_part(floor_tier, rng), rng, "crate")})
			var v := drops_value(drops)
			for k in ["parts", "items", "scrap", "crates"]:
				acc[k] += v[k]
			var cr: Array = info.get("credits", [0, 0])
			acc["credits"] += rng.randi_range(int(cr[0]), int(cr[1]))
		for k in acc:
			acc[k] /= N
		var gross: float = acc["parts"] + acc["items"] + acc["scrap"] + acc["crates"] + acc["credits"]
		var tool := cheapest_tool_for(tier)
		var net := gross - float(tool_cost.get(tool, 0.0))
		crate_ev[tier] = net
		out("| T%d %s | %d | %d | %d | %d | %d | %d | %s | %d | **%d** | %s |" % [tier, String(info.get("name", "")), roundi(gross), roundi(acc["credits"]), roundi(acc["parts"]), roundi(acc["items"]), roundi(acc["scrap"]), roundi(acc["crates"]), tool, roundi(tool_cost.get(tool, 0.0)), roundi(net), str(qm_price("crate_%d" % tier)) if qm_price("crate_%d" % tier) > 0 else "-"])
	out("")


# ------------------------------------------------------- per-source table
func _sources() -> void:
	out("## Container and enemy EV by zone")
	out("")
	for map_id in ["rustfield", "smelter_row"]:
		for zone in ["outer", "red"]:
			out("### %s / %s (cap %s, tier_up %.2f)" % [map_id, zone, Loot.tier_name(Loot.zone_cap(map_id, zone)), Loot.tier_up_chance(map_id, zone)])
			out("")
			out("| Source | Table | EV | Parts | Items | Scrap | Crates | Avg top tier |")
			out("|---|---|---|---|---|---|---|---|")
			var i := 0
			for kind in Loot.section("containers"):
				var t := String(Loot.container_info(kind).get("table", ""))
				var a := avg_roll(t, map_id, zone, 100 + i)
				i += 1
				out("| %s | %s | %d | %d | %d | %d | %d | %.2f |" % [kind, t, roundi(a["total"]), roundi(a["parts"]), roundi(a["items"]), roundi(a["scrap"]), roundi(a["crates"]), a["top_tier"]])
			var et: Dictionary = Loot.section("enemy_tables")
			var key := "%s:%s" % [map_id, zone]
			var types: Dictionary = et.get(key, et.get(zone, {}))
			for typ in types:
				if String(typ).begins_with("_"):
					continue
				var t := Loot.enemy_table(String(typ), zone, map_id)
				var a := avg_roll(t, map_id, zone, 500 + i)
				i += 1
				out("| enemy %s | %s | %d | %d | %d | %d | %d | %.2f |" % [typ, t, roundi(a["total"]), roundi(a["parts"]), roundi(a["items"]), roundi(a["scrap"]), roundi(a["crates"]), a["top_tier"]])
			out("")
	out("### Bosses")
	out("")
	out("| Boss table | Map/zone | EV | Parts | Items | Crates | Avg top tier |")
	out("|---|---|---|---|---|---|---|")
	for row in [["b_scrap_king", "rustfield", "outer"], ["b_vault_warden", "rustfield", "red"], ["b_slag_titan", "smelter_row", "outer"], ["b_crucible_matron", "smelter_row", "red"]]:
		var a := avg_roll(row[0], row[1], row[2], 777)
		out("| %s | %s/%s | %d | %d | %d | %d | %.2f |" % [row[0], row[1], row[2], roundi(a["total"]), roundi(a["parts"]), roundi(a["items"]), roundi(a["crates"]), a["top_tier"]])
	out("")


# -------------------------------------------------------- real worlds
func _worlds() -> void:
	out("## Full-clear estimate from generated worlds")
	out("")
	out("Every container WorldGen placed and every enemy at spawn time (bosses included), rolled once each over 40 seeds' worth of rolls. Alert-wave reinforcements and rival wrecks are extra.")
	out("")
	out("| Map / zone | Containers | Container EV | Per container | Enemies | Enemy EV | Per enemy | Crates placed | Total |")
	out("|---|---|---|---|---|---|---|---|---|")
	for map_id in ["rustfield", "smelter_row"]:
		GameState.deploying_junk = false
		GameState.set_deploy_map(map_id)
		var w: DeployWorld = DeployWorldScript.new()
		add_child(w)
		await _frames(8)
		var per := {}
		for z in ["outer", "red"]:
			per[z] = {"c": 0, "cv": 0.0, "e": 0, "ev": 0.0, "crates": 0, "crate_v": 0.0}
		var rng := _rng(4242)
		for c in get_tree().get_nodes_in_group("loot_containers"):
			var z := String(c.get("zone"))
			if not per.has(z):
				continue
			per[z]["c"] += 1
			var t := String(c.get("table_id"))
			if t == "":
				t = String(Loot.container_info(String(c.get("kind"))).get("table", ""))
			var tot := 0.0
			for k in 40:
				tot += drops_value(Loot.roll(t, rng, map_id, z))["total"]
			per[z]["cv"] += tot / 40.0
		for r in get_tree().get_nodes_in_group("enemies"):
			var e := r as EnemyRobot
			if e == null:
				continue
			var z := w.zone_of(e.global_position)
			if not per.has(z):
				continue
			per[z]["e"] += 1
			var t := Loot.enemy_table(String(e.enemy_type), z, map_id)
			var tot := 0.0
			for k in 40:
				tot += drops_value(Loot.roll(t, rng, map_id, z))["total"]
			per[z]["ev"] += tot / 40.0
		for c in get_tree().get_nodes_in_group("locked_crates"):
			var z := w.zone_of((c as Node3D).global_position)
			if per.has(z):
				per[z]["crates"] += 1
				per[z]["crate_v"] += float(crate_ev.get(int(c.get("tier")), 0.0))
		for z in per:
			var p: Dictionary = per[z]
			out("| %s / %s | %d | %d | %d | %d | %d | %d | %d (%d Cr) | **%d** |" % [map_id, z, p["c"], roundi(p["cv"]), roundi(p["cv"] / maxf(1.0, p["c"])), p["e"], roundi(p["ev"]), roundi(p["ev"] / maxf(1.0, p["e"])), p["crates"], roundi(p["crate_v"]), roundi(p["cv"] + p["ev"] + p["crate_v"])])
		w.queue_free()
		await _frames(3)
	out("")


# ----------------------------------------------------------------- sinks
func _sinks() -> void:
	out("## Sinks and payouts")
	out("")
	out("Quartermaster:")
	out("")
	for e in Quartermaster.stock():
		var note := ""
		if String(e.get("kind", "")) == "crate":
			note = " (crate net EV %d)" % roundi(crate_ev.get(int(e.get("tier", 1)), 0.0))
		out("- %s: %d Cr, %d/day%s" % [String(e["id"]), int(e["price"]), int(e.get("daily", 1)), note])
	out("")
	var slots: Array = Loot.section("vault").get("slot_cost", [])
	var tot := 0
	for s in slots:
		tot += int(s)
	out("Vault slots: %s (all %d Cr)." % [str(slots), tot])
	out("")
	out("Vendor part buy prices (sell x markup): " + ", ".join(Array(["Scrap", "Standard", "Refined", "Legendary", "Mystic"]).map(func(n: String) -> String:
		return "%s %d" % [n, roundi(float(VendorLogic.data()["tier_sell_price"][n]) * float((VendorLogic.data().get("tier_buy_markup", {}) as Dictionary).get(n, VendorLogic.data().get("buy_markup", 2.5))))])))
	out("")
	out("Salvage Bay vs vendor sell by tier: " + ", ".join(range(1, 6).map(func(t: int) -> String:
		return "%s %d / %d" % [Loot.tier_name(t), int(Loot.tier_info(t).get("sell", 0)), int(VendorLogic.data()["tier_sell_price"].get(Loot.tier_name(t), 0))])))
	out("")
	out("| Job | Target | Lv | XP | Credits | Fame |")
	out("|---|---|---|---|---|---|")
	for c in JobBoard.pool():
		if not bool(c.get("retired", false)):
			out("| %s | %d %s | %d | %d | %d | %d |" % [String(c["id"]), int(c.get("target", 0)), String(c.get("stat", c.get("type", ""))), int(c.get("min_level", 1)), int(c.get("xp", 0)), int(c.get("credits", 0)), int(c.get("fame", 0))])
	out("")
