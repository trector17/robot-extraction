extends Node
## Enemy gear + difficulty scaling (Tyler 12/18: "Enemies need to have better
## gear ... I should not be able to play for 3 hours and kill everything on
## the map without breaking a sweat"). EnemyScaling +
## data/mechanics/enemy_scaling.json. Prints a before/after table per map
## zone: average part tier, total HP and weapon DPS of the roster, plus the
## seconds a top-geared pilot needs to kill one and to be killed by one.
##
## Run headless:  godot --headless --path . res://tests/enemy_scaling_test.tscn

const SAMPLES := 40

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


## {hp, dps, tier} of a bot with this loadout / instances / mults.
static func profile(lo: Dictionary, insts: Dictionary, hm: float, dm: float) -> Dictionary:
	var hp := 0.0
	var dps := 0.0
	var tiers := 0.0
	var n := 0
	for slot in lo:
		var id := String(lo[slot])
		if id == "":
			continue
		var p := BuildStats.effective_part(id, insts.get(slot, {}))
		hp += float(p.get("health", 0.0)) * hm
		if String(slot).begins_with("weapon"):
			dps += float(p.get("damage", 0.0)) * float(p.get("fire_rate", 1.0)) * dm
		tiers += Loot.part_tier(id)
		n += 1
	return {"hp": hp, "dps": dps, "tier": tiers / maxf(1.0, float(n))}


## A pilot in the best kit the zone cap allows (3-star parts at the cap).
static func pilot(cap: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var best := {}
	for slot in ["chassis", "legs", "core", "head", "weapon_l", "weapon_r"]:
		var key: String = "weapon" if String(slot).begins_with("weapon") else String(slot)
		var top := ""
		var top_v := -1.0
		for e in Loot.parts_of_tier(cap, key):
			var p := PartDB.get_part(String(e[0]))
			var v := float(p.get("health", 0)) if key != "weapon" else float(p.get("damage", 0)) * float(p.get("fire_rate", 1.0))
			if key == "weapon" and String(p.get("kind", "")) != "ranged":
				continue
			if v > top_v:
				top_v = v
				top = String(e[0])
		best[slot] = top
	var insts := {}
	for slot in best:
		insts[slot] = {"id": best[slot], "stars": 3, "condition": 1.0}
	return profile(best, insts, 1.0, 1.0)


func _run() -> void:
	print("== Enemy scaling test ==")
	EnemyScaling.reload()
	check(not EnemyScaling.data().is_empty(), "enemy_scaling.json loads")
	check(EnemyScaling.classify("sentinel", {}, "outer") == "elite", "sentinels are elites")
	check(EnemyScaling.classify("patrol", {"name": "Elite Patrol"}, "red") == "elite", "named Red Yard squads are elites")
	check(EnemyScaling.classify("patrol", {}, "outer") == "grunt", "plain patrols are grunts")
	check(EnemyScaling.classify("brute", {"boss": true}, "outer") == "boss", "roster bosses are bosses")
	check(EnemyScaling.classify("patrol", {"name": "x", "class": "grunt"}, "red") == "grunt", "explicit class wins (alert waves, boss adds)")
	var o := EnemyScaling.stat_mults("rustfield", "outer", "grunt")
	var r := EnemyScaling.stat_mults("rustfield", "red", "grunt")
	var late := EnemyScaling.stat_mults("the_crucible", "red", "grunt")
	check(float(r["health"]) > float(o["health"]) and float(r["damage"]) > float(o["damage"]), "Red Yard bots are tankier and hit harder than Outer Yard")
	check(float(late["damage"]) > float(r["damage"]), "later maps scale up again")
	# Playtest 3 (P3-1/P3-6): the biome maps cap gear at Mystic but recommend rating 22 / 25, so they carry
	# a map_class trim (tests/enemy_balance_sim.tscn tunes it): every class hits softer than the plain
	# zone x class product, and bosses stay the hardest class in each zone.
	for mid in ["the_underworks", "moon_breakers"]:
		for zid in ["outer", "red"]:
			var zc: Dictionary = EnemyScaling.section("stats")["zone"][zid]
			for cls in ["grunt", "elite", "boss"]:
				var m := EnemyScaling.stat_mults(mid, zid, cls)
				var cm: Dictionary = EnemyScaling.section("stats")["class"][cls]
				check(float(m["damage"]) <= float(zc["damage"]) * float(cm["damage"]) + 0.0001 and float(m["health"]) <= float(zc["health"]) * float(cm["health"]) + 0.0001, "%s %s %s: trimmed against the recommended rating" % [mid, zid, cls])
			var mg := EnemyScaling.stat_mults(mid, zid, "grunt")
			var mb := EnemyScaling.stat_mults(mid, zid, "boss")
			check(float(mb["health"]) * float(mb["damage"]) >= float(mg["health"]) * float(mg["damage"]) * 0.5, "%s %s: a boss is still tougher than a grunt after the trim" % [mid, zid])

	# Gear rolls: tiers near the cap, never above it, weapons keep their kind.
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var base: Dictionary = PartDB.enemy_types["patrol"]["loadout"]
	var over := 0
	var kind_ok := true
	var at_cap := {"grunt": 0, "elite": 0, "boss": 0}
	var starred := {"grunt": 0, "elite": 0, "boss": 0}
	var affixed := 0
	var total := {"grunt": 0, "elite": 0, "boss": 0}
	for cls in ["grunt", "elite", "boss"]:
		for i in 200:
			var g := EnemyScaling.gear(base, 4, cls, rng)
			for slot in g["loadout"]:
				var id := String(g["loadout"][slot])
				if id == "":
					continue
				total[cls] += 1
				var t := Loot.part_tier(id)
				if t > 4:
					over += 1
				if t == 4:
					at_cap[cls] += 1
				var inst: Dictionary = g["instances"][slot]
				if int(inst.get("stars", 0)) > 0:
					starred[cls] += 1
				if not (inst.get("affixes", []) as Array).is_empty():
					affixed += 1
				if slot.begins_with("weapon") and String(PartDB.get_part(id).get("kind", "")) != String(PartDB.get_part(String(base[slot])).get("kind", "")):
					kind_ok = false
	check(over == 0, "no enemy part above the zone cap")
	check(kind_ok, "upgraded weapons keep melee/ranged")
	var share := func(d: Dictionary, c: String) -> float: return float(d[c]) / maxf(1.0, float(total[c]))
	check(share.call(at_cap, "grunt") > 0.1 and share.call(at_cap, "grunt") < 0.5, "grunts wear cap-tier parts sometimes (%.0f%%)" % (100.0 * share.call(at_cap, "grunt")))
	check(share.call(at_cap, "elite") > 0.6, "elites mostly wear cap-tier parts (%.0f%%)" % (100.0 * share.call(at_cap, "elite")))
	check(share.call(at_cap, "boss") > 0.95, "bosses wear the zone cap (%.0f%%)" % (100.0 * share.call(at_cap, "boss")))
	check(share.call(starred, "elite") > share.call(starred, "grunt") and share.call(starred, "boss") > 0.95, "stars: bosses always, elites more than grunts")
	check(affixed > 0, "cap-tier gear rolls affixes")
	var low := EnemyScaling.gear({"chassis": "hollow_monolith"}, 2, "grunt", rng)
	check(String(low["loadout"]["chassis"]) == "hollow_monolith", "a part above the target tier is never downgraded")

	# Before / after table.
	print("")
	print("  Roster averages per map zone (%d rolls per entry). Pilot = 3-star parts at the zone cap." % SAMPLES)
	print("  map:zone (cap)        | part tier old->new | HP old->new  | DPS old->new | TTK pilot->bot s old->new | pilot dies in s old->new")
	var maps: Dictionary = MapDB.data().get("maps", {})
	for mid in maps:
		for zid in ["outer", "red"]:
			var z := MapDB.zone(String(mid), zid)
			var roster: Array = z.get("roster", [])
			if roster.is_empty():
				continue
			var cap := Loot.zone_cap(String(mid), zid)
			var pl := pilot(cap)
			var sum := {"t0": 0.0, "t1": 0.0, "h0": 0.0, "h1": 0.0, "d0": 0.0, "d1": 0.0}
			var n := 0
			for entry in roster:
				var tid := String(entry.get("type", ""))
				if not PartDB.enemy_types.has(tid) or bool(entry.get("boss", false)):
					continue
				var t: Dictionary = PartDB.enemy_types[tid]
				var lo: Variant = entry.get("loadout", t["loadout"])
				if not (lo is Dictionary):
					continue
				var hm := float(entry.get("health_mult", t.get("health_mult", 1.0)))
				var dm := float(entry.get("damage_mult", t.get("damage_mult", 1.0)))
				var p0 := profile(lo, {}, hm, dm)
				for s in SAMPLES:
					var e := EnemyRobot.new()
					e.health_mult = hm
					e.damage_mult = dm
					var g := EnemyScaling.apply(e, tid, entry, lo, String(mid), zid, rng)
					var p1 := profile(g["loadout"], g["instances"], e.health_mult, e.damage_mult)
					sum["t0"] += p0["tier"]; sum["h0"] += p0["hp"]; sum["d0"] += p0["dps"]
					sum["t1"] += p1["tier"]; sum["h1"] += p1["hp"]; sum["d1"] += p1["dps"]
					n += 1
					e.free()
			for k in sum:
				sum[k] /= maxf(1.0, float(n))
			print("  %-14s (%d)    | %4.2f -> %4.2f        | %4d -> %4d  | %5.1f -> %5.1f | %5.1f -> %5.1f            | %5.1f -> %5.1f" % [
				"%s:%s" % [mid, zid], cap, sum["t0"], sum["t1"], int(sum["h0"]), int(sum["h1"]), sum["d0"], sum["d1"],
				sum["h0"] / maxf(1.0, pl["dps"]), sum["h1"] / maxf(1.0, pl["dps"]),
				pl["hp"] / maxf(1.0, sum["d0"]), pl["hp"] / maxf(1.0, sum["d1"])])
			check(sum["h1"] > sum["h0"] and sum["d1"] > sum["d0"], "%s %s: bots tankier and harder hitting than before" % [mid, zid])
			check(sum["t1"] >= cap - 1.6, "%s %s: average enemy part tier near the cap (%.2f, cap %d)" % [mid, zid, sum["t1"], cap])
	print("")
	print("  Bosses (%d rolls each). New HP counts the opening shield and the phase re-shields as effective HP." % SAMPLES)
	print("  boss (map:zone)                 | HP old -> new (eff.)   | DPS old -> new | TTK by pilot s old -> new")
	var bcfg := EnemyScaling.section("boss")
	var shield_k := float(bcfg.get("shield_frac", 0.0)) + float(bcfg.get("reshield_frac", 0.0)) * (bcfg.get("armor_phases", []) as Array).size()
	for mid in maps:
		for zid in ["outer", "red"]:
			var cap := Loot.zone_cap(String(mid), zid)
			var pl := pilot(cap)
			for entry in MapDB.zone(String(mid), zid).get("roster", []):
				if not bool(entry.get("boss", false)):
					continue
				var tid := String(entry.get("type", ""))
				var t: Dictionary = PartDB.enemy_types[tid]
				var lo: Dictionary = entry.get("loadout", t["loadout"])
				var hm := float(entry.get("health_mult", t.get("health_mult", 1.0)))
				var dm := float(entry.get("damage_mult", t.get("damage_mult", 1.0)))
				var p0 := profile(lo, {}, hm, dm)
				var h1 := 0.0
				var d1 := 0.0
				for k in SAMPLES:
					var e := EnemyRobot.new()
					e.health_mult = hm
					e.damage_mult = dm
					var g := EnemyScaling.apply(e, tid, entry, lo, String(mid), zid, rng)
					var p1 := profile(g["loadout"], g["instances"], e.health_mult, e.damage_mult)
					h1 += p1["hp"] * (1.0 + shield_k)
					d1 += p1["dps"]
					e.free()
				h1 /= SAMPLES
				d1 /= SAMPLES
				print("  %-31s | %5d -> %5d          | %5.1f -> %5.1f | %5.1f -> %5.1f" % ["%s (%s:%s)" % [entry.get("name", tid), mid, zid],
					int(p0["hp"]), int(h1), p0["dps"], d1, p0["hp"] / maxf(1.0, pl["dps"]), h1 / maxf(1.0, pl["dps"])])
				check(h1 > p0["hp"] * 1.5, "%s: noticeably tankier (%d -> %d eff. HP)" % [entry.get("name", tid), int(p0["hp"]), int(h1)])
	print("")
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
