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
	check(Loot.tier_count() == 6, "six rarity tiers")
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
