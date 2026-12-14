extends Node
## C79: 2, 3 and 4-piece family set bonuses (data-driven tiers), the
## 4-piece weapon mechanic, every Refined+ head and chip in a family, and
## the set lines the builder stats panel and part tooltips show.
##
## Run headless:  godot --headless --path . res://tests/c79_set_tiers_test.tscn

const StatsPanel := preload("res://scripts/garage/stats_panel.gd")
const Tooltip := preload("res://scripts/garage/part_tooltip.gd")
const CombatCfg := preload("res://scripts/combat/combat_config.gd")
const DummyScript := preload("res://tests/combat_dummy.gd")

# 4-piece Thermal (chassis, head, core, chip) and 4-piece Hydraulic (chassis,
# head, legs, chip) builds whose weapons have no special of their own.
const THERMAL_MELEE := {"chassis": "kiln_hull", "head": "kiln_crest", "legs": "scout_wheels", "weapon_l": "pipe_club", "weapon_r": "power_fist", "core": "furnace_heart", "chip": "red_mist"}
const HYDRAULIC_CONT := {"chassis": "brawler_hull", "head": "bucket_helm", "legs": "heavy_treads", "weapon_l": "buzz_saw", "weapon_r": "ion_laser", "core": "battery_core", "chip": "bulwark_protocol"}
const PLAIN_CONT := {"chassis": "light_frame", "legs": "scout_wheels", "weapon_l": "buzz_saw", "weapon_r": "ion_laser", "core": "battery_core"}
const TARGET := {"chassis": "siege_body", "legs": "heavy_treads", "weapon_l": "slug_cannon", "weapon_r": "ion_laser", "core": "overclock_core"}

var failures: int = 0
var checks: int = 0
var arena: Node3D


class Arena extends Node3D:
	func log_msg(_t: String) -> void:
		pass

	func spawn_part_pickup(_id: String, _pos: Vector3) -> void:
		pass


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

	await _test_set_specials_in_combat()

	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func Cfg_profile_special(w: Dictionary) -> String:
	return String(CombatCfg.profile(w).get("special", ""))


# ------------------------------------------------- 4-piece specials in combat
# Charge (fist, club), beam (laser) and grind (saw) weapons all land the set's
# on-hit special; beam / grind stagger is rate limited per target.
func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _bot(lo: Dictionary, team: String, pos: Vector3, rot_y: float = 0.0) -> Robot:
	var r: Robot = DummyScript.new()
	r.setup(lo, team, false, {})
	r.position = pos
	r.rotation.y = rot_y
	arena.add_child(r)
	return r


func _clear() -> void:
	for c in arena.get_children():
		if c is Robot:
			c.queue_free()
	await _frames(3)


func _aim(r: Robot) -> Vector3:
	return (r.pivots["chassis"] as Node3D).global_position


## Taps (1 frame) or holds `slot` against a facing target 3 m away.
func _melee(lo: Dictionary, slot: String, hold: int) -> Robot:
	var a := _bot(lo, "player", Vector3(0, 0.3, 0))
	var t := _bot(TARGET, "enemy", Vector3(0.9, 0.3, -3.0), PI)
	await _frames(3)
	for i in hold:
		a.fire_weapon(slot, _aim(t))
		await _frames(1)
	a.release_weapon(slot, _aim(t))
	return t


func _test_set_specials_in_combat() -> void:
	GameState.save_path = "user://c79_set_tiers_test_save.json"
	GameState.new_game()
	arena = Arena.new()
	arena.add_to_group("yard")
	add_child(arena)
	var ground := StaticBody3D.new()
	ground.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(120, 1, 120)
	cs.shape = bs
	cs.position = Vector3(0, -0.5, 0)
	ground.add_child(cs)
	arena.add_child(ground)

	# Thermal 4-piece: charge weapons burn.
	var t := await _melee(THERMAL_MELEE, "weapon_r", 1)
	check(t.is_burning(), "4-piece Thermal: a Power Fist tap sets the target burning")
	await _clear()
	t = await _melee(THERMAL_MELEE, "weapon_l", 65)
	check(t.is_burning(), "4-piece Thermal: a charged Pipe Club swing sets the target burning")
	await _clear()

	# Hydraulic 4-piece: the saw (grind) and laser (beam) stagger.
	t = await _melee(HYDRAULIC_CONT, "weapon_l", 3)
	check(t.stagger_timer > 0.0, "4-piece Hydraulic: the Buzz Saw staggers")
	await _clear()
	t = await _melee(PLAIN_CONT, "weapon_l", 3)
	check(t.stagger_timer <= 0.0, "a plain Buzz Saw (no set) does not stagger")
	await _clear()

	var a := _bot(HYDRAULIC_CONT, "player", Vector3(0, 0.3, 0))
	t = _bot(TARGET, "enemy", Vector3(0.9, 0.3, -12), PI)
	await _frames(3)
	var first_at := -1.0
	var staggers := 0
	var last_seen := -1.0
	var gaps_ok := true
	for i in 150:  # ~2.5 s at 60 Hz
		a.fire_weapon("weapon_r", _aim(t))
		await _frames(1)
		var log: Dictionary = a.weapons.state["weapon_r"]["set_stagger_at"]
		if log.has(t.get_instance_id()):
			var at := float(log[t.get_instance_id()])
			if at != last_seen:
				if last_seen >= 0.0 and at - last_seen < 0.99:
					gaps_ok = false
				if first_at < 0.0:
					first_at = at
					check(t.stagger_timer > 0.0, "4-piece Hydraulic: the Ion Laser beam staggers")
				last_seen = at
				staggers += 1
	a.release_weapon("weapon_r", _aim(t))
	check(staggers >= 2 and staggers <= 3, "beam set stagger is rate limited (%d in ~2.5 s)" % staggers)
	check(gaps_ok, "beam set staggers are at least a second apart")
	await _clear()

	a = _bot(PLAIN_CONT, "player", Vector3(0, 0.3, 0))
	t = _bot(TARGET, "enemy", Vector3(0.9, 0.3, -12), PI)
	await _frames(3)
	var hp0 := t.parts["chassis"]["hp"] as float
	for i in 30:
		a.fire_weapon("weapon_r", _aim(t))
		await _frames(1)
	check(float(t.parts["chassis"]["hp"]) < hp0 and t.stagger_timer <= 0.0, "a plain Ion Laser hits but does not stagger")
	a.release_weapon("weapon_r", _aim(t))
	await _clear()
