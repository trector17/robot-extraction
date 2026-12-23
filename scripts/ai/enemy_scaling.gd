class_name EnemyScaling
extends RefCounted
## Enemy gear and difficulty scaling (Tyler 12/18: "I should not be able to
## play for 3 hours and kill everything on the map without breaking a
## sweat"). Data: data/mechanics/enemy_scaling.json.
##
##   classify(type_id, entry, zone)      -> "grunt" / "elite" / "boss"
##   gear(loadout, cap, cls, rng)        -> {loadout, instances}: every
##       fitted part swapped for one near the zone cap, with fusion stars,
##       refine and affixes, so the bot's stats come from real gear
##       (Robot.setup -> BuildStats with these instances) and its wreck
##       strips the same parts
##   stat_mults(map, zone, cls)          -> {health, damage}
##   apply(e, type_id, entry, map, zone, rng)  one call from EnemyDirector
##       before Robot.setup: sets class meta, mults, aim, gear
##
## Tiers are relative to the zone cap (Loot.zone_cap), never hard-coded.

const PATH := "res://data/mechanics/enemy_scaling.json"
const META_CLASS := "enemy_class"
const WEAPON_SLOTS: Array[String] = ["weapon_l", "weapon_r"]

static var _data: Dictionary = {}
static var _loaded: bool = false


static func data() -> Dictionary:
	if not _loaded:
		_loaded = true
		if FileAccess.file_exists(PATH):
			var f := FileAccess.open(PATH, FileAccess.READ)
			var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
			_data = d if typeof(d) == TYPE_DICTIONARY else {}
		if _data.is_empty():
			push_warning("EnemyScaling: %s missing or invalid; enemies stay unscaled" % PATH)
	return _data


static func section(key: String) -> Dictionary:
	var v: Variant = data().get(key, {})
	return v if typeof(v) == TYPE_DICTIONARY else {}


static func reload() -> void:
	_loaded = false
	_data = {}


# ------------------------------------------------------------- classes
static func classify(type_id: String, entry: Dictionary, zone: String) -> String:
	if entry.has("class"):  # explicit (alert waves, boss adds)
		return String(entry["class"])
	if bool(entry.get("boss", false)):
		return "boss"
	if bool(entry.get("elite", false)) or (data().get("elite_types", []) as Array).has(type_id):
		return "elite"
	if zone == "red" and bool(data().get("red_named_are_elite", true)) and entry.has("name"):
		return "elite"
	return "grunt"


static func class_of(r: Object) -> String:
	if r == null or not (r as Object).has_meta(META_CLASS):
		return ""
	return String(r.get_meta(META_CLASS))


static func aggression(r: Object) -> Dictionary:
	var c := class_of(r)
	if c == "":
		return {}
	var v: Variant = section("aggression").get(c, {})
	return v if typeof(v) == TYPE_DICTIONARY else {}


# ----------------------------------------------------------------- stats
static func stat_mults(map_id: String, zone: String, cls: String) -> Dictionary:
	var st := section("stats")
	var z: Dictionary = (st.get("zone", {}) as Dictionary).get(zone, {})
	var c: Dictionary = (st.get("class", {}) as Dictionary).get(cls, {})
	var m := float((st.get("map", {}) as Dictionary).get(map_id, 1.0))
	# map_class: {map: {zone: {class: {health, damage}}}}, a per-map trim for
	# maps whose gear cap is higher than their recommended rating (the biome
	# maps), tuned with tests/enemy_balance_sim.tscn.
	var mc: Dictionary = (((st.get("map_class", {}) as Dictionary).get(map_id, {}) as Dictionary).get(zone, {}) as Dictionary).get(cls, {})
	return {
		"health": float(z.get("health", 1.0)) * float(c.get("health", 1.0)) * m * float(mc.get("health", 1.0)),
		"damage": float(z.get("damage", 1.0)) * float(c.get("damage", 1.0)) * m * float(mc.get("damage", 1.0)),
	}


# ------------------------------------------------------------------ gear
static func _weighted(d: Dictionary, rng: RandomNumberGenerator) -> String:
	var total := 0.0
	for k in d:
		total += float(d[k])
	if total <= 0.0:
		return ""
	var r := rng.randf() * total
	for k in d:
		r -= float(d[k])
		if r <= 0.0:
			return String(k)
	return String(d.keys()[d.size() - 1])


## Target part tier for one slot of a bot of this class.
static func roll_tier(cap: int, cls: String, rng: RandomNumberGenerator) -> int:
	var g := section("gear")
	var c: Dictionary = g.get(cls, {})
	var off := int(_weighted(c.get("tier_offset", {"0": 1}), rng))
	return clampi(cap + off, int(g.get("min_tier", 1)), maxi(cap, 1))


## A part for `slot_kind` ("weapon", "chassis", ...) at `tier` (stepping down
## when the tier has none) shaped like `base` (weapons keep melee/ranged and
## prefer the same model, then the closest range).
static func pick_like(base: Dictionary, tier: int, rng: RandomNumberGenerator) -> String:
	var slot := String(base.get("slot", ""))
	var t := tier
	while t >= 1:
		var pool: Array = []
		for e in Loot.parts_of_tier(t, slot):
			var p := PartDB.get_part(String(e[0]))
			if slot == "weapon" and String(p.get("kind", "")) != String(base.get("kind", "")):
				continue
			pool.append(p)
		if not pool.is_empty():
			if slot != "weapon":
				return String(pool[rng.randi() % pool.size()]["id"])
			var same: Array = pool.filter(func(p: Dictionary) -> bool: return String(p.get("model", "")) == String(base.get("model", "")))
			if not same.is_empty():
				return String(same[rng.randi() % same.size()]["id"])
			var br := float(base.get("range", 30.0))
			pool.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return absf(float(a.get("range", 30.0)) - br) < absf(float(b.get("range", 30.0)) - br))
			var top := mini(2, pool.size())
			return String(pool[rng.randi() % top]["id"])
		t -= 1
	return ""


## Upgrades a loadout to the zone cap for `cls`. Returns
## {"loadout": slot -> id, "instances": slot -> part instance}.
static func gear(lo: Dictionary, cap: int, cls: String, rng: RandomNumberGenerator) -> Dictionary:
	var out_lo := lo.duplicate()
	var insts: Dictionary = {}
	var c: Dictionary = section("gear").get(cls, {})
	if c.is_empty():
		return {"loadout": out_lo, "instances": insts}
	var star_r: Array = c.get("stars", [1, 1])
	for slot in lo:
		var id := String(lo[slot])
		if id == "":
			continue
		var base := PartDB.get_part(id)
		if base.is_empty() or bool(base.get("junk", false)):
			continue
		var want := roll_tier(cap, cls, rng)
		var pid := id
		if want > int(base.get("tier", 0)):
			var up := pick_like(base, want, rng)
			if up != "" and Loot.part_tier(up) > int(base.get("tier", 0)):
				pid = up
		out_lo[slot] = pid
		var inst := Loot.make_instance(pid, rng, 1.0)  # affixes roll as for loot of the tier
		if rng.randf() < float(c.get("stars_chance", 0.0)):
			inst["stars"] = rng.randi_range(int(star_r[0]), int(star_r[1]))
		if rng.randf() < float(c.get("refine_chance", 0.0)) and Loot.part_tier(pid) + 1 <= cap:
			inst["refine"] = 1
		insts[slot] = inst
	return {"loadout": out_lo, "instances": insts}


## Rough gear score: sum over parts of tier + stars + refine (BuildStats
## rating). Tests and the balance sim use it.
static func gear_score(lo: Dictionary, insts: Dictionary) -> int:
	var s := 0
	for slot in lo:
		var id := String(lo[slot])
		if id == "":
			continue
		var inst: Dictionary = insts.get(slot, {})
		s += Loot.part_tier(id) + int(inst.get("stars", 0)) + int(inst.get("refine", 0))
	return s


# ----------------------------------------------------------------- apply
## Called by EnemyDirector._make_enemy before Robot.setup. Returns the
## gear dict ({loadout, instances}) to hand to setup.
static func apply(e: Robot, type_id: String, entry: Dictionary, lo: Dictionary, map_id: String, zone: String, rng: RandomNumberGenerator) -> Dictionary:
	if data().is_empty():
		return {"loadout": lo, "instances": {}}
	var cls := classify(type_id, entry, zone)
	e.set_meta(META_CLASS, cls)
	var m := stat_mults(map_id, zone, cls)
	e.health_mult *= float(m["health"])
	e.damage_mult *= float(m["damage"])
	var st := section("stats")
	if e is EnemyRobot:
		var en := e as EnemyRobot
		en.aim_error_deg *= float((st.get("aim_error_mult", {}) as Dictionary).get(cls, 1.0))
		en.detect_range *= float((st.get("detect_mult", {}) as Dictionary).get(cls, 1.0))
	var cap := Loot.zone_cap(map_id, zone) if map_id != "" else 2
	return gear(lo, cap, cls, rng)
