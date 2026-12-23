extends Node
## Loot system test: drop tables, determinism, tier caps, affixes, values.
## Run headless:  godot --headless --path . res://tests/loot_test.tscn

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
	print("== Loot test ==")
	Loot.reload()
	check(Loot.tier_count() == 7, "seven rarity tiers (Elite slotted in at 4)")
	# every table referenced resolves
	var tables := Loot.section("tables")
	var bad: Array = []
	for tid in tables:
		for e in (tables[tid].get("entries", []) + tables[tid].get("guaranteed", [])):
			if e.get("kind") == "table" and not tables.has(e.get("id")):
				bad.append("%s->%s" % [tid, e.get("id")])
			if e.get("kind") == "item" and Loot.item_info(String(e.get("id"))).is_empty():
				bad.append("%s item %s" % [tid, e.get("id")])
	for z in Loot.section("enemy_tables"):
		for k in Loot.section("enemy_tables")[z]:
			if not tables.has(Loot.section("enemy_tables")[z][k]):
				bad.append("enemy %s/%s" % [z, k])
	for k in Loot.section("containers"):
		if not tables.has(Loot.section("containers")[k]["table"]):
			bad.append("container " + k)
	for t in Loot.section("crates"):
		if not tables.has(Loot.section("crates")[t]["table"]):
			bad.append("crate " + t)
	check(bad.is_empty(), "all table/item references resolve %s" % [bad])

	# Deep maps (P3-4): strongboxes only on the Underworks and Selene Breakers, and they pay more than
	# the Crucible's containers, with a small chance of a Mystic part.
	var vr := RandomNumberGenerator.new(); vr.seed = 31
	var kinds_seen := {}
	for mp in ["the_crucible", "the_underworks", "moon_breakers"]:
		for zn in ["outer", "red"]:
			for i in 400:
				kinds_seen["%s:%s:%s" % [mp, zn, Loot.variant_kind("safe", mp, zn, vr)]] = true
	check(kinds_seen.has("the_underworks:outer:payroll_strongbox") and kinds_seen.has("moon_breakers:red:hull_strongbox"), "the deep maps swap safes for their own strongboxes")
	check(not kinds_seen.has("the_crucible:outer:payroll_strongbox") and not kinds_seen.has("the_crucible:red:hull_strongbox") and not kinds_seen.has("moon_breakers:outer:payroll_strongbox"), "no other map gets them")
	var ev := func(tid: String, mp: String, zn: String) -> Dictionary:
		var r2 := RandomNumberGenerator.new(); r2.seed = 7
		var cr := 0.0
		var mystic := 0
		var tier_hi := 0
		for i in 600:
			for d in Loot.roll(tid, r2, mp, zn):
				if String(d.get("kind", "")) == "part":
					var inst: Dictionary = d["instance"]
					cr += Loot.instance_sell_value(inst)
					var pt := Loot.part_tier(String(inst.get("id", "")))
					mystic += 1 if pt == 6 else 0
					tier_hi = maxi(tier_hi, pt)
		return {"cr": cr / 600.0, "mystic": mystic, "max": tier_hi}
	var deep: Dictionary = ev.call("c_deep_strongbox", "the_underworks", "outer")
	var old_sb: Dictionary = ev.call("c_strongbox", "the_crucible", "outer")
	check(float(deep["cr"]) > float(old_sb["cr"]), "a deep strongbox out-pays the Foundry Strongbox on its home map (%.0f vs %.0f Cr of parts)" % [deep["cr"], old_sb["cr"]])
	check(int(deep["mystic"]) > 0 and int(deep["mystic"]) < 40, "a deep strongbox sometimes holds a Mystic part, rarely (%d in 600 boxes)" % int(deep["mystic"]))
	var capped: Dictionary = ev.call("c_deep_strongbox", "the_crucible", "outer")
	check(int(capped["max"]) <= Loot.zone_cap("the_crucible", "outer"), "zone caps still bind the new table (max tier %d on a cap %d zone)" % [capped["max"], Loot.zone_cap("the_crucible", "outer")])

	# determinism
	var a := RandomNumberGenerator.new(); a.seed = 1234
	var b := RandomNumberGenerator.new(); b.seed = 1234
	var ra := []; var rb := []
	for i in 50:
		ra.append(_strip_uid(Loot.roll("c_locker", a)))
		rb.append(_strip_uid(Loot.roll("c_locker", b)))
	check(JSON.stringify(ra) == JSON.stringify(rb), "same seed gives same loot")

	# distribution: e_light 80% none -> part rate ~20%
	var rng := RandomNumberGenerator.new(); rng.seed = 99
	var parts := 0
	var n := 5000
	for i in n:
		for d in Loot.roll("e_light", rng, "rustfield", "outer"):
			if d["kind"] == "part":
				parts += 1
	var rate := float(parts) / n
	check(absf(rate - 0.20) < 0.025, "scav bonus part rate ~20%% (got %.3f)" % rate)

	# tier cap: outer rustfield never above tier 2
	var max_t := 0
	for i in 2000:
		for d in Loot.roll("c_safe", rng, "rustfield", "outer"):
			if d["kind"] == "part":
				max_t = maxi(max_t, Loot.part_tier(d["instance"]["id"]))
	check(max_t <= 2, "Outer Yard cap holds (max tier %d)" % max_t)

	# affixes
	var inst := Loot.make_instance("slug_cannon", rng)
	check((inst["affixes"] as Array).size() == 1, "Refined part rolls 1 affix: %s" % Loot.describe_instance(inst))
	var std := Loot.make_instance("ion_laser", rng)
	check((std["affixes"] as Array).is_empty(), "Standard part rolls no affix")
	var boosted := Loot.apply_affixes(PartDB.get_part("ion_laser"), [{"id": "hard_hitting", "value": 0.10}])
	check(is_equal_approx(float(boosted["damage"]), 16.0 * 1.1), "apply_affixes scales damage")
	check(int(PartDB.get_part("ion_laser")["damage"]) == 16, "apply_affixes leaves base data untouched")
	var three := Loot.roll_affixes("slug_cannon", rng, 3)
	var ids := {}
	for af in three:
		ids[af["id"]] = true
	check(ids.size() == 3, "no duplicate affixes on one part")
	check(Loot.instance_sell_value({"id": "junk_frame", "condition": 1.0}) == 0, "junk sells for 0")

	# uids never repeat, even in bulk
	var seen := {}
	for i in 20000:
		seen[Loot.new_uid()] = true
	check(seen.size() == 20000, "20000 new uids are all unique")

	# a crate whose table is missing is refused without spending anything
	LootVault.save_path = "user://loot_test_loot.json"
	LootVault.new_game()
	LootVault.add_crate(1)
	var crates := Loot.section("crates")
	var real_table := String(crates["1"]["table"])
	crates["1"]["table"] = "no_such_table"
	var charges := LootVault.tool_charges("pry_bar")
	var res := LootVault.open_crate(0)
	check(not bool(res["ok"]) and LootVault.vault.size() == 1 and LootVault.tool_charges("pry_bar") == charges,
		"bad crate table keeps the crate and the tool charge")
	crates["1"]["table"] = real_table

	_crate_ladder()

	print("== %d checks, %d failed ==" % [checks, failures])
	if Loot.warnings.size() > 0:
		print("  warnings: ", Loot.warnings)
	get_tree().quit(1 if failures > 0 else 0)


func _strip_uid(drops: Array) -> Array:
	var out := []
	for d in drops:
		var c: Dictionary = d.duplicate(true)
		if c.has("instance"):
			c["instance"].erase("uid")
		out.append(c)
	return out


## Tyler's five crate rarities (2026-12-12): 1 green Rust, 2 blue Steel,
## 3 purple Cipher, 4 orange Encrypted, 5 red Null, each with its own tool.
func _crate_ladder() -> void:
	var names := ["Rust Crate", "Steel Crate", "Cipher Crate", "Encrypted Crate", "Null Crate"]
	check(Loot.crate_tier_max() == 5, "five crate tiers")
	var got: Array = []
	for t in range(1, 6):
		got.append(Loot.crate_name(t))
	check(got == names, "crate names by tier %s" % [got])
	check(Loot.crate_color(1) == Loot.tier_color(2) and Loot.crate_color(2) == Loot.tier_color(3)
		and Loot.crate_color(4) == Loot.tier_color(5) and Loot.crate_color(5) == Loot.tier_color(6),
		"crates 1/2/4/5 are green/blue/orange/red")
	var p := Loot.crate_color(3)
	check(p.b > 0.8 and p.r > 0.5 and p.g < 0.5, "Cipher crate is purple %s" % p)
	check(Loot.drop_color({"kind": "crate", "tier": 3}) == p, "crate drops use the crate colour")
	var floors_ok := true
	var tools_ok: Array = []
	for t in range(1, 6):
		var info := Loot.crate_info(t)
		if not Loot.section("tables").has(String(info.get("table", ""))):
			floors_ok = false
		if t > 1 and int(info["floor"]) < int(Loot.crate_info(t - 1)["floor"]):
			floors_ok = false
		tools_ok.append(LootVault.tool_needed_for(t))
	check(floors_ok, "every crate tier has a table and floors never drop")
	check(tools_ok == ["pry_bar", "arc_cutter", "cipher_spike", "codebreaker", "null_key"], "one cracking tool per tier %s" % [tools_ok])
	# The Codebreaker opens Encrypted crates, not Null ones.
	LootVault.new_game()
	LootVault.add_tool("codebreaker")
	LootVault.add_crate(5)
	var r := LootVault.open_crate(0)
	check(not bool(r["ok"]) and "Null Key" in String(r["msg"]), "a Null crate needs the Null Key (%s)" % r["msg"])
	LootVault.add_crate(4)
	r = LootVault.open_crate(1)
	check(bool(r["ok"]) and String(r["tool"]) == "codebreaker", "the Codebreaker cracks an Encrypted crate")
	LootVault.add_tool("null_key")
	LootVault.add_tool("codebreaker")
	check(LootVault.best_tool_for(4) == "codebreaker", "Encrypted crates spend the Codebreaker before the Null Key")
	r = LootVault.open_crate(0)
	var best := 0
	for d in r.get("drops", []):
		if String(d["kind"]) == "part":
			best = maxi(best, Loot.part_tier(String(d["instance"]["id"])))
	check(bool(r["ok"]) and String(r["tool"]) == "null_key" and best == PartDB.TIER_MYSTIC, "a Null crate holds a Mystic part (best tier %d)" % best)
	# Inner crate drops reach Encrypted when the cap allows, never past the ladder.
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var tiers := {}
	for i in 200:
		for d in Loot.roll("b_crucible_matron", rng, "smelter_row", "red"):
			if String(d["kind"]) == "crate":
				tiers[int(d["tier"])] = true
	check(tiers.has(4) and not tiers.has(5), "the Crucible Matron drops an Encrypted crate %s" % [tiers.keys()])
	var sanctum := {}
	for i in 200:
		for d in Loot.roll("room_chest_t6", rng, "", "", PartDB.TIER_MYSTIC):
			if String(d["kind"]) == "crate":
				sanctum[int(d["tier"])] = true
	check(sanctum.has(5), "an Ember Sanctum chest can hold a Null crate %s" % [sanctum.keys()])
	var low := {}
	for i in 200:
		for d in Loot.roll("room_chest_t6", rng, "", "", 2):
			if String(d["kind"]) == "crate":
				low[int(d["tier"])] = true
	check(not low.is_empty() and low.keys().max() <= 2, "a cap-2 roll never yields a crate above tier 2 %s" % [low.keys()])
	var red: Dictionary = MapDB.zone("smelter_row", "red").get("crate_tiers", {})
	check(red.has("4") and red.has("5"), "Smelter Row's Red Yard can hold Encrypted and Null crates %s" % [red])
	# The world crate picker lets tier 5 through (it used to clamp to 4).
	var dw: Node = load("res://scripts/deploy/deploy_world.gd").new()
	var picked := {}
	for i in 600:
		picked[int(dw.call("_pick_crate_tier", red))] = true
	dw.free()
	check(picked.has(4) and picked.has(5), "Smelter Row's crate spots spawn Encrypted and Null crates %s" % [picked.keys()])
	# Version-1 saves: tier 4 meant Null, so it moves to 5; other tiers stay.
	var f := FileAccess.open(LootVault.save_path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": 1, "vault": [{"uid": "a", "tier": 4}, {"uid": "b", "tier": 3}], "vault_slots": 4, "tools": {"null_key": [1]}, "items": {}}))
	f.close()
	LootVault.load_game()
	var vt: Array = []
	for c in LootVault.vault:
		vt.append(int(c["tier"]))
	check(vt == [5, 3], "an old save's Null crate stays a Null crate %s" % [vt])
	LootVault.save_game()
	LootVault.load_game()
	vt.clear()
	for c in LootVault.vault:
		vt.append(int(c["tier"]))
	check(vt == [5, 3], "re-saving doesn't migrate twice %s" % [vt])
	LootVault.new_game()
