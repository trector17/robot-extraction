extends Node
## More Parts (2026-12-19): the 60_more_parts.json drop. Every new part
## loads with a valid slot and tier, has its own drawn look, can be owned,
## equipped and computed, and sits in some map's drop pool; later-map
## exclusives stay off the early maps and out of vendor stock. Also checks
## the new weapon behaviours (pellets, burst, focus ramp, grapple pull, flak
## proximity fuse), the build-around traits and the legs handling overrides.
##
## Run headless:  godot --headless --path . res://tests/more_parts_test.tscn

const FILE := "res://data/builder/60_more_parts.json"
const Cfg := preload("res://scripts/combat/combat_config.gd")
const DummyScript := preload("res://tests/combat_dummy.gd")
const ProjectileScript := preload("res://scripts/combat/projectile.gd")

const MAPS := ["rustfield", "smelter_row", "static_docks", "the_crucible"]
const BASE := {"chassis": "siege_body", "legs": "heavy_treads", "core": "reactor_core"}
const TARGET := {"chassis": "light_frame", "legs": "scout_wheels", "weapon_l": "scrap_rifle", "core": "battery_core"}

var failures: int = 0
var checks: int = 0
var ids: Array[String] = []
var arena: Node3D


class Arena extends Node3D:
	func log_msg(_t: String) -> void:
		pass

	func spawn_part_pickup(_id: String, _pos: Vector3, _inst: Dictionary = {}) -> void:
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


func _run() -> void:
	print("== More parts test ==")
	GameState.save_path = "user://more_parts_test_save.json"
	GameState.new_game()
	HomeBase.debug_unlock_all()   # assembly high enough to fit Mystics
	var f := FileAccess.open(FILE, FileAccess.READ)
	var data: Dictionary = JSON.parse_string(f.get_as_text())
	for p in data["parts"]:
		ids.append(String(p["id"]))
	check(ids.size() >= 40, "the drop adds 40+ parts (%d)" % ids.size())
	_test_catalog()
	_test_drop_pools()
	_test_equip()
	_test_behaviour_data()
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
	await _test_pellets_and_pull()
	await _test_flak_fuse()
	await _test_traits()
	_test_locomotion()
	Loot.current_map = "rustfield"
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


# ---------------------------------------------------------------- catalog
func _test_catalog() -> void:
	var tiers := {}
	var bad: Array = []
	for id in ids:
		var p := PartDB.get_part(id)
		var slot := String(p.get("slot", ""))
		var t := int(p.get("tier", -1))
		tiers[t] = int(tiers.get(t, 0)) + 1
		if p.is_empty() or not PartDB.PART_TYPES.has(slot) or t < 1 or t > PartDB.TIER_MYSTIC:
			bad.append(id)
			continue
		var drawn := RobotStyles.HEAD_STYLES.has(String(p.get("style", ""))) if slot == "head" else PartLooks.has(slot, String(p.get("look", "")))
		check(drawn, "%s (%s %s) loads with its own drawn look" % [id, PartDB.TIER_NAMES[t], slot])
		if String(p.get("fab_research", "")) != "":
			check(PartDB.research.has(String(p["fab_research"])), "%s fab research '%s' exists" % [id, p["fab_research"]])
		if t >= PartDB.TIER_ELITE:
			check(p.has("traits") or p.has("loco") or p.has("pellets") or p.has("burst") or p.has("pull") or p.has("ramp_max") or p.has("fuse_radius"),
				"%s (%s) has a build-around hook, not just numbers" % [id, PartDB.TIER_NAMES[t]])
		for k in (p.get("traits", {}) as Dictionary):
			check(PartTraits.INFO.has(String(k)), "%s trait '%s' is a known trait" % [id, k])
		if slot == "core":
			check(String(AbilityDB.data()["cores"].get(id, "")) != "" and AbilityDB.exists(AbilityDB.for_core(id)), "%s grants an Overdrive ability (%s)" % [id, AbilityDB.for_core(id)])
	check(bad.is_empty(), "every new part has a valid slot and tier 1-6 %s" % [bad])
	var late := int(tiers.get(4, 0)) + int(tiers.get(5, 0)) + int(tiers.get(6, 0))
	check(late * 2 >= ids.size(), "most of the drop is Elite, Legendary or Mystic (%d of %d)" % [late, ids.size()])
	for t in range(1, 7):
		check(int(tiers.get(t, 0)) > 0, "the drop has %s parts (%d)" % [PartDB.TIER_NAMES[t], int(tiers.get(t, 0))])
	for slot in ["weapon", "legs", "core", "chip", "chassis", "head"]:
		var n := 0
		for id in ids:
			if String(PartDB.get_part(id)["slot"]) == slot:
				n += 1
		check(n >= 5, "the drop adds 5+ %s parts (%d)" % [slot, n])


# ------------------------------------------------------------- drop pools
func _in_pool(id: String, map_id: String) -> bool:
	var p := PartDB.get_part(id)
	Loot.current_map = map_id
	for e in Loot.parts_of_tier(int(p["tier"]), String(p["slot"])):
		if String(e[0]) == id:
			return true
	return false


func _test_drop_pools() -> void:
	for id in ids:
		var p := PartDB.get_part(id)
		var where: Array = []
		for m in MAPS:
			if Loot.zone_cap(m, "red") >= int(p["tier"]) and _in_pool(id, m):
				where.append(m)
		check(not where.is_empty(), "%s drops somewhere %s" % [id, where])
		var maps: Array = p.get("maps", [])
		if not maps.is_empty():
			check(not _in_pool(id, "rustfield") and not _in_pool(id, "smelter_row"), "%s is a later-map exclusive (%s)" % [id, maps])
	var excl := 0
	var mystic_crucible := 0
	for id in ids:
		var p := PartDB.get_part(id)
		if (p.get("maps", []) as Array).size() > 0:
			excl += 1
		if int(p["tier"]) == PartDB.TIER_MYSTIC and (p.get("maps", []) as Array).has("the_crucible"):
			mystic_crucible += 1
	check(excl >= 15, "plenty of new parts are only found on Static Docks / The Crucible (%d)" % excl)
	check(mystic_crucible >= 5, "The Crucible has its own Mystics (%d)" % mystic_crucible)
	# Map exclusives never show up in vendor stock.
	var sold: Array = []
	for d in 120:
		for e in VendorLogic.daily_stock("2027-%02d-%02d" % [d / 28 + 1, d % 28 + 1]):
			if PartDB.get_part(String(e["id"])).has("maps"):
				sold.append(e["id"])
	check(sold.is_empty(), "vendors never stock map exclusives %s" % [sold])
	# A Crucible red-zone roll at Mystic can hand out a new Mystic.
	Loot.current_map = "the_crucible"
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var got := false
	for k in 400:
		if ids.has(Loot.pick_part(PartDB.TIER_MYSTIC, rng)):
			got = true
			break
	check(got, "Crucible Mystic rolls include the new Mystics")
	Loot.current_map = "rustfield"


# ------------------------------------------------------------------ equip
func _test_equip() -> void:
	var unequippable: Array = []
	var no_stats: Array = []
	for id in ids:
		var p := PartDB.get_part(id)
		var slot := String(p["slot"])
		if slot == "weapon":
			slot = "weapon_r"
		var uid := GameState.add_part(id, 1.0)
		var err := GameState.equip(slot, uid, true, false)
		if err != "":
			unequippable.append("%s: %s" % [id, err])
			continue
		var st := GameState.compute_stats(GameState.loadout, GameState.active_instances())
		var pd: Dictionary = (st.get("part_data", {}) as Dictionary).get(slot, {})
		if String(pd.get("id", "")) != id or float(st.get("weight", 0)) <= 0.0:
			no_stats.append(id)
		elif slot == "weapon_r" and float(st.get("dps", 0)) <= 0.0:
			no_stats.append(id)
	check(unequippable.is_empty(), "every new part can be owned and equipped %s" % [unequippable])
	check(no_stats.is_empty(), "build stats compute with every new part fitted %s" % [no_stats])
	var lo := BASE.duplicate()
	lo["weapon_r"] = "maw_scattercannon"
	var st := BuildStats.compute(lo)
	var maw := PartDB.get_part("maw_scattercannon")
	check(is_equal_approx(float(st["dps"]), float(maw["damage"]) * float(maw["fire_rate"]) * float(maw["pellets"])), "scatter dps counts every pellet (%.0f)" % float(st["dps"]))
	check(PartTraits.of_part_data(st["part_data"]).has("executioner"), "a fitted part's traits reach the build")


# ------------------------------------------------------ weapon behaviours
func _test_behaviour_data() -> void:
	var b := Cfg.profile(PartDB.get_part("bolt_burster"))
	check(String(b["behaviour"]) == "hitscan" and int(b["burst"]) == 3, "burst model fires 3-round bursts")
	check(int(Cfg.profile(PartDB.get_part("harrier_burst"))["burst"]) == 4, "a part's own burst count overrides the model")
	check(float(Cfg.profile(PartDB.get_part("kingfisher_grapple"))["pull"]) == 15.0, "a part's own grapple pull overrides the model")
	check(String(Cfg.profile(PartDB.get_part("focus_lance"))["behaviour"]) == "beam", "focus beams are beams")
	check(float(Cfg.profile(PartDB.get_part("vespa_flak_hive"))["fuse_radius"]) > float(Cfg.profile(PartDB.get_part("flak_tosser"))["fuse_radius"]), "the Vespa Hive has a wider fuse")
	# Burst timing: short gaps inside a burst, a long pause after, same average rate.
	var ws := preload("res://scripts/combat/weapon_system.gd").new(null)
	var w := PartDB.get_part("bolt_burster")
	var st := {"since_shot": 0.0, "burst_n": 0}
	var gaps: Array = []
	for k in 6:
		gaps.append(ws._shot_interval(st, w, b))
	var total := 0.0
	for g in gaps:
		total += float(g)
	check(float(gaps[0]) < 0.1 and float(gaps[1]) < 0.1 and float(gaps[2]) > 0.3, "burst: two quick gaps then a pause %s" % [gaps])
	check(absf(total / 6.0 - 1.0 / float(w["fire_rate"])) < 0.001, "burst keeps the part's average fire rate (%.3f s)" % (total / 6.0))
	# Focus ramp: low at first, climbs to ramp_max on one target, resets on a new one.
	var prof := Cfg.profile(PartDB.get_part("focus_lance"))
	var fst := {"grind_time": 0.0, "grind_target": null}
	var dummy := Node3D.new()
	var t1 := DummyScript.new()
	var t2 := DummyScript.new()
	var first := float(ws._beam_ramp(fst, prof, t1, 0.1))
	var last := first
	for k in 40:
		last = float(ws._beam_ramp(fst, prof, t1, 0.1))
	var swapped := float(ws._beam_ramp(fst, prof, t2, 0.1))
	check(first < 0.7 and absf(last - float(prof["ramp_max"])) < 0.01, "focus beam ramps %.2f -> %.2f on one target" % [first, last])
	check(swapped < 0.7, "switching targets resets the focus ramp (%.2f)" % swapped)
	t1.free()
	t2.free()
	dummy.free()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _bot(lo: Dictionary, team: String, pos: Vector3, hp_mult: float = 10.0) -> Robot:
	var r: Robot = DummyScript.new()
	r.display_name = "%s bot" % team
	r.health_mult = hp_mult
	r.setup(lo, team, false, {})
	r.position = pos
	arena.add_child(r)
	return r


func _shooter(weapon_id: String) -> Robot:
	var lo := BASE.duplicate()
	lo["weapon_r"] = weapon_id
	var a := _bot(lo, "player", Vector3(0, 0.3, 0), 100.0)
	a.stats["spread_mult"] = 0.0
	return a


func _clear() -> void:
	for c in arena.get_children():
		if c is Robot or (c is Node3D and c.get_script() == ProjectileScript):
			c.queue_free()
	await _frames(3)


func _aim(r: Robot) -> Vector3:
	return (r.pivots["chassis"] as Node3D).global_position


func _test_pellets_and_pull() -> void:
	var a := _shooter("maw_scattercannon")
	var t := _bot(TARGET, "enemy", Vector3(0.0, 0.3, -5))
	await _frames(20)
	var hits := [0]
	a.hit_landed.connect(func(_v: Robot, _s: String, _d: float, _b: bool) -> void: hits[0] += 1)
	a.fire_weapon("weapon_r", _aim(t))
	check(int(hits[0]) >= 3, "one scatter shot lands several pellets (%d of 10)" % int(hits[0]))
	await _clear()
	var g := _shooter("kingfisher_grapple")
	var t2 := _bot(TARGET, "enemy", Vector3(0.0, 0.3, -12))
	await _frames(20)
	t2.knock_velocity = Vector3.ZERO
	g.fire_weapon("weapon_r", _aim(t2))
	check(t2.knock_velocity.z > 0.5, "the grapple yanks its target toward the shooter (%.1f m/s)" % t2.knock_velocity.z)
	await _clear()


func _test_flak_fuse() -> void:
	var a := _shooter("flak_tosser")
	var t := _bot(TARGET, "enemy", Vector3(0.0, 0.3, -14))
	await _frames(20)
	var hp0 := _hp(t)
	# Aim beside the target: the shell flies past and bursts on its fuse.
	a.fire_weapon("weapon_r", _aim(t) + Vector3(1.8, 0.0, 0.0))
	var hit := false
	for k in 120:
		await get_tree().physics_frame
		if _hp(t) < hp0:
			hit = true
			break
	check(hit, "a near-miss flak shell bursts on its proximity fuse and hurts (%.0f -> %.0f)" % [hp0, _hp(t)])
	await _clear()


func _hp(r: Robot) -> float:
	var s := 0.0
	for k in r.parts:
		s += float(r.parts[k]["hp"])
	return s


# ----------------------------------------------------------------- traits
func _test_traits() -> void:
	# Heat Fury (Sunspear) and Cold Focus (Harrier).
	var hot := _shooter("sunspear")
	hot.heat = 100.0
	check(absf(PartTraits.out_mult(hot) - 1.3) < 0.01, "Heat Fury: +30%% damage at full heat (%.2f)" % PartTraits.out_mult(hot))
	hot.heat = 0.0
	check(absf(PartTraits.out_mult(hot) - 1.0) < 0.01, "Heat Fury: nothing when cold")
	var cold := _shooter("harrier_burst")
	check(absf(PartTraits.out_mult(cold) - 1.12) < 0.01, "Cold Focus: +12%% while cool (%.2f)" % PartTraits.out_mult(cold))
	cold.heat = 80.0
	check(absf(PartTraits.out_mult(cold) - 1.0) < 0.01, "Cold Focus: gone once hot")
	await _clear()
	# Executioner (The Undertow) on a weak part.
	var ex := _shooter("the_undertow")
	var v := _bot(TARGET, "enemy", Vector3(0, 0.3, -4))
	await _frames(5)
	check(is_equal_approx(PartTraits.hit_mult(v, "chassis", ex), 1.0), "Executioner: no bonus on a healthy part")
	v.parts["chassis"]["hp"] = float(v.parts["chassis"]["max_hp"]) * 0.2
	check(is_equal_approx(PartTraits.hit_mult(v, "chassis", ex), 1.5), "Executioner: +50% on a part under 35% health")
	await _clear()
	# Leech (Bloodletter) repairs the attacker's worst part.
	var lee := _shooter("bloodletter")
	var v2 := _bot(TARGET, "enemy", Vector3(0, 0.3, -3))
	await _frames(5)
	lee.parts["legs"]["hp"] = float(lee.parts["legs"]["max_hp"]) * 0.5
	var before := float(lee.parts["legs"]["hp"])
	v2.take_hit("chassis", 100.0, "cutting", lee)
	check(float(lee.parts["legs"]["hp"]) > before, "Leech: damage dealt repairs the attacker's most damaged part (%.0f -> %.0f)" % [before, float(lee.parts["legs"]["hp"])])
	# Destroying the trait part takes the trait away.
	lee.parts["weapon_r"]["destroyed"] = true
	check(PartTraits.of(lee, "leech") == 0.0, "a destroyed part's trait stops working")
	await _clear()
	# Thorns (Colossus Walker) bounce close hits back.
	var lo := TARGET.duplicate()
	lo["legs"] = "colossus_walker"
	var thorny := _bot(lo, "enemy", Vector3(0, 0.3, -3))
	var hitter := _shooter("scrap_rifle")
	await _frames(5)
	var hp0 := float(hitter.parts["chassis"]["hp"])
	thorny.take_hit("chassis", 50.0, "kinetic", hitter)
	check(float(hitter.parts["chassis"]["hp"]) < hp0, "Thorns: a close attacker's chassis takes damage back")
	# Kill Vent (Requiem): breaking a part cools the attacker.
	var vent := _shooter("requiem")
	var v3 := _bot(TARGET, "enemy", Vector3(2, 0.3, -3), 1.0)
	await _frames(5)
	vent.heat = 60.0
	v3.take_hit("weapon_l", 9999.0, "kinetic", vent)
	check(vent.heat <= 60.0 - 25.0 + 0.01, "Kill Vent: breaking a part vents 25 heat (%.0f)" % vent.heat)
	check(PartTraits.of(vent, "overdrive_charge") > 0.0, "Requiem carries Overcharger")
	await _clear()
	var lines := PartTraits.describe({"leech": 0.15, "kill_vent": 25})
	check(lines.size() == 2 and lines[0].contains("15%") and lines[1].contains("25"), "trait tooltips read well %s" % [lines])


# ------------------------------------------------------------- locomotion
func _test_locomotion() -> void:
	var pr := PlayerRobot.new()
	var lo := BASE.duplicate()
	lo["legs"] = "grasshopper_jacks"
	lo["weapon_r"] = "scrap_rifle"
	pr.setup(lo, "player", false, {})
	pr.loco_type = "jets"
	var loco: Dictionary = pr._locomotion()
	check(is_equal_approx(float(loco.get("dash_cooldown_mult", 1.0)), 0.45) and is_equal_approx(float(loco["dash_mult"]), 1.8),
		"legs 'loco' overrides reach the pilot's handling (dash x%.2f, cooldown x%.2f)" % [float(loco["dash_mult"]), float(loco.get("dash_cooldown_mult", 1.0))])
	check(loco.has("accel") and loco.has("turn_rate"), "the type's own profile still fills the rest")
	pr.free()
