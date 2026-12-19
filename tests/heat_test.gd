extends Node
## Heat balance (playtest feedback item 9: "rarely do I ever run into a heating
## issue ... the parts don't even seem to matter"). Checks data/mechanics/heat.json
## through HeatModel: weapon heat grows with tier, stacked cooling has
## diminishing returns, the forecast the mech bay shows matches a real robot
## holding the triggers, and the bay / tooltips print those numbers.
##
## Run headless:  godot --headless --path . res://tests/heat_test.tscn

const Builds := preload("res://tests/heat_builds.gd")
const StatsPanel := preload("res://scripts/garage/stats_panel.gd")
const Tip := preload("res://scripts/garage/part_tooltip.gd")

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
	print("== Scrapline heat test ==")
	GameState.save_path = "user://heat_test_save.json"
	GameState.new_game()
	_test_tier_scaling()
	_test_part_rows()
	_test_cooling()
	_test_chassis_capacity()
	await _test_forecast_matches_robot()
	_test_build_bands()
	_test_ui_text()
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _stats(name: String) -> Dictionary:
	var b := Builds.by_name(name)
	return BuildStats.compute(b["ids"], b["insts"])


func _secs(name: String) -> float:
	return float(_stats(name)["overheat_secs"])


func _test_tier_scaling() -> void:
	var per := float(HeatModel.data()["weapon"]["per_tier"])
	check(per > 0.0, "weapon heat has a per-tier growth (%.2f)" % per)
	var t1 := HeatModel.weapon_mult({"model": "rifle", "tier": 1})
	var t5 := HeatModel.weapon_mult({"model": "rifle", "tier": 5})
	check(is_equal_approx(t5 / t1, 1.0 + 4.0 * per), "tier 5 rifle heat = tier 1 x (1 + 4 x per_tier) (%.3f vs %.3f)" % [t5, t1])
	check(HeatModel.weapon_mult({"model": "rifle", "tier": 0}) == HeatModel.weapon_mult({"model": "rifle", "tier": 1}), "tier 0 is never below tier 1")
	check(HeatModel.weapon_mult({"model": "hammer"}) > HeatModel.weapon_mult({"model": "rifle"}), "heavy melee runs hotter per point than rifles")
	check(is_equal_approx(HeatModel.weapon_mult({"kind": "ranged", "dmg_type": "energy", "model": "nope"}), float(HeatModel.data()["weapon"]["fallback"]["ranged_energy"])),
		"unknown model falls back by kind_dmgtype")
	check(is_equal_approx(HeatModel.star_mult(1.0), 1.0) and HeatModel.star_mult(1.5) > 1.0 and HeatModel.star_mult(1.5) < 1.5,
		"fusion stars add some heat, less than their damage (x%.3f for +50%%)" % HeatModel.star_mult(1.5))
	# Average weapon heat/s by tier: higher tiers must not run cooler.
	var by_tier := {}
	for id in PartDB.parts:
		var p: Dictionary = PartDB.parts[id]
		if String(p.get("slot", "")) != "weapon" or bool(p.get("junk", false)):
			continue
		var t := int(p.get("tier", 0))
		if not by_tier.has(t):
			by_tier[t] = []
		(by_tier[t] as Array).append(HeatModel.weapon_rate(p))
	var means := {}
	for t in by_tier:
		var sum := 0.0
		for r in by_tier[t]:
			sum += float(r)
		means[t] = sum / maxf(1.0, (by_tier[t] as Array).size())
	print("    mean weapon heat/s by tier: ", means)
	if means.has(1) and means.has(5):
		check(float(means[5]) > float(means[1]), "tier 5 weapons run hotter on average than tier 1 (%.1f vs %.1f/s)" % [means[5], means[1]])


func _test_part_rows() -> void:
	var bad: Array[String] = []
	var cold: Array[String] = []
	for id in PartDB.parts:
		var p: Dictionary = PartDB.parts[id]
		match String(p.get("slot", "")):
			"weapon":
				var r := HeatModel.weapon_rate(p)
				if r <= 0.0:
					cold.append(id)
				elif r > 40.0:
					bad.append("%s %.1f/s" % [id, r])
			"core":
				var c := float(p.get("cooling", 0.0))
				if c < 5.0 or c > 45.0:
					bad.append("%s cooling %.1f" % [id, c])
	check(cold.is_empty(), "every weapon makes heat %s" % str(cold))
	check(bad.is_empty(), "weapon heat/s <= 40 and core cooling 5..45 after normalising %s" % str(bad))
	var c12 := {"slot": "core", "cooling": 12.0}
	var c60 := {"slot": "core", "cooling": 60.0}
	HeatModel.normalize_part(c12)
	HeatModel.normalize_part(c60)
	check(float(c60["cooling"]) / float(c12["cooling"]) < 60.0 / 12.0 and float(c60["cooling"]) > float(c12["cooling"]),
		"core cooling is squeezed (raw 12 -> %.1f, raw 60 -> %.1f)" % [c12["cooling"], c60["cooling"]])


func _test_cooling() -> void:
	var knee := float(HeatModel.data()["cooling_knee"])
	var over := float(HeatModel.data()["cooling_over_knee"])
	check(is_equal_approx(HeatModel.build_cooling(knee - 4.0), knee - 4.0), "cooling under the knee counts in full")
	check(is_equal_approx(HeatModel.build_cooling(knee + 20.0), knee + 20.0 * over), "cooling past the knee counts x%.2f" % over)
	# Stacking every cooler buys time but never switches heat off.
	for n in ["T4 cooling", "T5 cooling energy", "T3 cooling energy"]:
		var s := _secs(n)
		check(s > 0.0, "%s still overheats with both arms held (%.1f s)" % [n, s])
	var f_idle := HeatModel.forecast([], 30.0, 100.0)
	check(is_equal_approx(float(f_idle["cooling_firing"]), 30.0 * HeatModel.firing_cooling()), "cooling while firing = cooling x firing_cooling")


func _test_chassis_capacity() -> void:
	var ch: Dictionary = HeatModel.data()["chassis"]
	var lightest := 1e9
	var heaviest := -1e9
	var cap_light := 0.0
	var cap_heavy := 0.0
	var out_of_range: Array[String] = []
	for id in PartDB.parts:
		var p: Dictionary = PartDB.parts[id]
		if String(p.get("slot", "")) != "chassis":
			continue
		var c := float(p.get("heat_capacity", -1.0))
		if c < float(ch["capacity_min"]) or c > float(ch["capacity_max"]):
			out_of_range.append("%s %.0f" % [id, c])
		var w := float(p.get("weight", 0.0))
		if w < lightest:
			lightest = w
			cap_light = c
		if w > heaviest:
			heaviest = w
			cap_heavy = c
	check(out_of_range.is_empty(), "every chassis has a heat capacity in range %s" % str(out_of_range))
	check(cap_heavy > cap_light, "the heaviest chassis holds more heat than the lightest (%.0f vs %.0f)" % [cap_heavy, cap_light])


## The mech bay's number must be the raid's number.
func _test_forecast_matches_robot() -> void:
	for n in ["T1 starter", "T2 energy", "T3 balanced", "T4 balanced", "T5 balanced", "T4 cooling"]:
		var b := Builds.by_name(n)
		var stats := BuildStats.compute(b["ids"], b["insts"])
		var want := float(stats["overheat_secs"])
		var got := await Builds.drive(self, b["ids"], b["insts"], HeatModel.ARMS)
		var real := float(got["overheat"])
		var ok := (want < 0.0 and real < 0.0) or (want >= 0.0 and real >= 0.0 and absf(want - real) <= maxf(0.5, want * 0.1))
		check(ok, "%s: bay forecast %s matches a robot holding both triggers (%s)" % [n, HeatModel.secs_text(want), HeatModel.secs_text(real)])
	var s := _stats("T3 balanced")
	check(is_equal_approx(float(HeatModel.build_forecast(s)["overheat_secs"]), float(s["overheat_secs"])), "BuildStats.compute uses HeatModel.build_forecast")


## The tuning targets behind feedback item 9.
func _test_build_bands() -> void:
	var starter := _secs("T1 starter")
	check(starter > 8.0 and starter < 20.0, "starter overheats with both arms held, after a while (%.1f s)" % starter)
	for n in ["T3 balanced", "T4 balanced", "T5 balanced"]:
		var s := _secs(n)
		check(s > 4.0 and s < 12.0, "%s overheats within 4-12 s of full fire (%.1f s)" % [n, s])
	for pair in [["T3 cooling energy", "T3 damage energy"], ["T4 cooling", "T4 damage"], ["T5 cooling energy", "T5 damage energy"]]:
		var cool := _secs(pair[0])
		var hot := _secs(pair[1])
		check(cool < 0.0 or (hot > 0.0 and cool > 2.5 * hot), "parts matter: %s lasts much longer than %s (%.1f vs %.1f s)" % [pair[0], pair[1], cool, hot])


func _test_ui_text() -> void:
	var s := _stats("T4 balanced")
	var hf := StatsPanel.heat_forecast(s)
	var note := StatsPanel.heat_note_text(hf)
	check(note.begins_with("Overheats after %.1f s" % float(hf["overheat_secs"])), "bay heat note gives the overheat time: \"%s\"" % note)
	check(note.contains("cooling") or note.contains("cools"), "bay heat note gives cooling per second")
	var cold := StatsPanel.heat_note_text(HeatModel.forecast([], 20.0, 100.0))
	check(cold.begins_with("Runs cool"), "a build with no heat says it runs cool")
	var weapon_uid := String(GameState.equipped.get("weapon_l", ""))
	var core_uid := String(GameState.equipped.get("core", ""))
	check(weapon_uid != "" and core_uid != "", "new game has a left weapon and a core fitted")
	if weapon_uid != "":
		var t := Tip.build_text(weapon_uid, "")
		check(t.contains("Heat / s held"), "weapon tooltip shows heat per second held")
		check(t.contains("Held alone on your build"), "weapon tooltip shows how long it can be held alone")
	if core_uid != "":
		check(Tip.build_text(core_uid, "").contains("Cooling while firing"), "core tooltip shows cooling while firing")
	var rate := HeatModel.weapon_rate(PartDB.get_part("scrap_rifle"))
	check(rate > 0.0, "HeatModel.weapon_rate(scrap_rifle) = %.1f/s" % rate)
