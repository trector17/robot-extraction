extends Node
## C79: 2, 3 and 4-piece family set bonuses (data-driven tiers), the
## 4-piece weapon mechanic, every Refined+ head and chip in a family, and
## the set lines the builder stats panel and part tooltips show.
##
## Run headless:  godot --headless --path . res://tests/c79_set_tiers_test.tscn

const StatsPanel := preload("res://scripts/garage/stats_panel.gd")
const Tooltip := preload("res://scripts/garage/part_tooltip.gd")
const CombatCfg := preload("res://scripts/combat/combat_config.gd")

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


func _build(chassis: String, head: String, legs: String, wl: String, wr: String, core: String, chip: String) -> Dictionary:
	return {"chassis": chassis, "head": head, "legs": legs, "weapon_l": wl, "weapon_r": wr, "core": core, "chip": chip}


func _run() -> void:
	print("== C79 set tiers test ==")
	# Data: every family has 2/3/4-piece tiers.
	for fam in PartDB.families:
		var tiers := BuildStats.family_tiers(String(fam))
		var pieces: Array = tiers.map(func(t: Dictionary) -> int: return int(t.get("pieces", 0)))
		check(pieces == [2, 3, 4], "%s has 2/3/4-piece tiers (%s)" % [fam, str(pieces)])
		for t in tiers:
			check(BuildStats.tier_text(t) != "", "%s %dpc tier has text" % [fam, int(t["pieces"])])
	# Every Refined+ head and chip belongs to a known family.
	for id in PartDB.parts:
		var p: Dictionary = PartDB.parts[id]
		if String(p.get("slot", "")) in ["head", "chip"] and int(p.get("tier", 0)) >= 3:
			check(PartDB.families.has(String(p.get("family", ""))), "Refined+ %s %s has a family (%s)" % [p["slot"], id, p.get("family", "-")])

	# Tiers stack: 1 piece = nothing, 2 = 2pc, 3 = 2pc + 3pc (old 3-piece totals), 4 adds the 4pc.
	var one := GameState.compute_stats(_build("brawler_hull", "", "scout_wheels", "scrap_rifle", "", "battery_core", ""))
	check(not one["sets"].has("hydraulic") and not one["set_tiers"].has("hydraulic"), "1 Hydraulic part: no set")
	var two := GameState.compute_stats(_build("brawler_hull", "bucket_helm", "scout_wheels", "scrap_rifle", "", "battery_core", ""))
	check(int(two["set_tiers"].get("hydraulic", 0)) == 2, "2 Hydraulic parts reach the 2-piece tier")
	check(is_equal_approx(float(two["mods"].get("capacity_pct", 0)), 8.0), "2-piece Hydraulic: +8% capacity")
	check(is_equal_approx(two["hp_mult"], 1.0), "2-piece Hydraulic: no health bonus yet")
	var three := GameState.compute_stats(_build("brawler_hull", "bucket_helm", "heavy_treads", "scrap_rifle", "", "battery_core", ""))
	check(int(three["set_tiers"].get("hydraulic", 0)) == 3, "3 Hydraulic parts reach the 3-piece tier")
	check(is_equal_approx(float(three["mods"].get("capacity_pct", 0)), 15.0) and is_equal_approx(three["hp_mult"], 1.1), "3-piece Hydraulic keeps the old +15% capacity, +10% health")
	check(String(three["part_data"]["weapon_l"].get("special", "")) == "", "3-piece Hydraulic: no weapon mechanic yet")
	var four := GameState.compute_stats(_build("brawler_hull", "bucket_helm", "heavy_treads", "scrap_rifle", "", "battery_core", "bulwark_protocol"))
	check(int(four["set_tiers"].get("hydraulic", 0)) == 4, "4 Hydraulic parts reach the 4-piece tier")
	check(String(four["part_data"]["weapon_l"].get("special", "")) == "stagger", "4-piece Hydraulic: plain weapon gains stagger")
	check(four["set_specials"] == ["stagger"], "set_specials lists the mechanic")
	var five := GameState.compute_stats(_build("brawler_hull", "bucket_helm", "heavy_treads", "scrap_rifle", "power_fist", "battery_core", "bulwark_protocol"))
	check(int(five["set_tiers"].get("hydraulic", 0)) == 4, "5 pieces stays at the 4-piece tier")
	check(float(five["mods"].get("capacity_pct", 0)) == float(four["mods"].get("capacity_pct", 0)), "no bonus past 4 pieces")
	# Thermal 4-piece: burn on weapons without their own special; own specials stay.
	var therm := GameState.compute_stats(_build("kiln_hull", "kiln_crest", "scout_wheels", "scrap_rifle", "sunflare_lobber", "furnace_heart", "red_mist"))
	check(int(therm["set_tiers"].get("thermal", 0)) == 4, "Thermal head + chip + chassis + core + weapon reach 4 pieces")
	check(String(therm["part_data"]["weapon_l"].get("special", "")) == "burn", "4-piece Thermal: plain weapon burns")
	check(String(therm["part_data"]["weapon_r"].get("special", "")) == "splash", "a weapon's own special is kept")
	check(Cfg_profile_special(therm["part_data"]["weapon_l"]) == "burn", "combat profile reads the set's burn")
	check(String(PartDB.get_part("scrap_rifle").get("special", "")) == "", "base part data untouched")

	# UI text: stats panel lines and tooltip tier lines.
	var lines: Array[String] = StatsPanel.set_lines("hydraulic", 3)
	var joined := "\n".join(lines)
	check(lines.size() == 4 and joined.contains("SET 3/4"), "stats panel: header + 3 tier lines for a 3-piece set")
	check(joined.contains("2pc") and joined.contains("4pc") and joined.contains("(1 more)"), "stats panel shows each tier and the next one")
	var lone: Array[String] = StatsPanel.set_lines("ion", 1)
	check(lone.size() == 1 and lone[0].contains("1 more"), "stats panel: one line for a lone piece")
	var ch: Array[String] = Tooltip.set_change_lines({"hydraulic": 2}, {"hydraulic": 3})
	check(ch.size() == 1 and ch[0].contains("3-piece bonus"), "tooltip: reaching a tier is called out")
	ch = Tooltip.set_change_lines({"tesla": 3}, {"tesla": 2})
	check(ch.size() == 1 and ch[0].contains("Drops the Arc set to 2-piece"), "tooltip: dropping a tier is called out")
	ch = Tooltip.set_change_lines({"tesla": 2}, {})
	check(ch.size() == 1 and ch[0].contains("Breaks the Arc set"), "tooltip: breaking a set is called out")

	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func Cfg_profile_special(w: Dictionary) -> String:
	return String(CombatCfg.profile(w).get("special", ""))
