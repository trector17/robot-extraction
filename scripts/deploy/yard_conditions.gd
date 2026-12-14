class_name YardConditions
extends RefCounted
## C61 (improvements H5): per-run yard conditions.
## Every map rolls ONE condition per run (Scrap Rush, Heavy Patrols,
## Blackout, Lift Strike, Bounty Season or a Quiet Yard) and one weather
## forecast. Both are seeded by map + GameState.runs, like the C47 exit roll,
## so the Intel Table (all maps), the mech bay map card and the yard itself
## always agree. Data: data/yard_conditions.json (weights, names, effects).
##
## The yard applies the condition through apply(world) before it spawns
## loot and bots, and pays Bounty Season on extract (pay_bounty).

const PATH := "res://data/yard_conditions.json"

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(PATH, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(f.get_as_text()) if f else null
		if typeof(parsed) != TYPE_DICTIONARY:
			push_error("YardConditions: cannot read %s" % PATH)
			return {"conditions": {"quiet": {"name": "Quiet Yard"}}}
		_data = parsed
	return _data


static func conditions() -> Dictionary:
	return data().get("conditions", {})


## The condition id rolled for `map_id` on run number `runs` (default: next run).
static func condition_id(map_id: String, runs: int = -1) -> String:
	if runs < 0:
		runs = GameState.runs
	var conds := conditions()
	if conds.is_empty():
		return "quiet"
	if runs < int(data().get("calm_runs", 0)) and conds.has("quiet"):
		return "quiet"
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("cond|%s|%d" % [map_id, runs])
	var total := 0.0
	for id in conds:
		total += maxf(0.0, float((conds[id] as Dictionary).get("weight", 1.0)))
	var r := rng.randf() * total
	for id in conds:
		r -= maxf(0.0, float((conds[id] as Dictionary).get("weight", 1.0)))
		if r <= 0.0:
			return String(id)
	return String(conds.keys()[-1])


## Full condition config for a map's run, with "id" added.
static func condition(map_id: String, runs: int = -1) -> Dictionary:
	var id := condition_id(map_id, runs)
	var c: Dictionary = (conditions().get(id, {}) as Dictionary).duplicate()
	c["id"] = id
	return c


static func is_quiet(c: Dictionary) -> bool:
	return String(c.get("id", "quiet")) == "quiet"


## The weather forecast pattern id for a map's run (Intel Table + yard).
static func weather_for(map_id: String, runs: int = -1) -> String:
	if runs < 0:
		runs = GameState.runs
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("weather|%s|%d" % [map_id, runs])
	return HomeIntelTable._weighted(HomeIntelTable.patterns_for(map_id), rng)


static func weather_name(map_id: String, wid: String) -> String:
	var p: Dictionary = HomeIntelTable.patterns_for(map_id).get(wid, {})
	return String(p.get("name", wid.capitalize()))


## One row per map for the Intel Table board:
## [{map, name, weather, weather_name, cond (Dictionary)}], in map order.
static func board(runs: int = -1) -> Array:
	var out: Array = []
	for mid in MapDB.map_ids():
		var id := String(mid)
		var wid := weather_for(id, runs)
		out.append({"map": id, "name": String(MapDB.get_map(id).get("name", id)), "weather": wid,
			"weather_name": weather_name(id, wid), "cond": condition(id, runs)})
	return out


## "Yard condition: Scrap Rush - +50% Scrap in every haul".
static func briefing_line(map_id: String, runs: int = -1) -> String:
	var c := condition(map_id, runs)
	return "Yard condition: %s - %s" % [String(c.get("name", "")), String(c.get("short", ""))]


# ------------------------------------------------------------- in the yard
## Applies the run's condition to a DeployWorld. Called in DeployWorld._ready
## after the weather is set up and BEFORE loot, extracts and bots spawn.
## A "condition" meta on the world overrides the roll (tests, screenshots).
static func apply(world: Node, map_id: String) -> Dictionary:
	var c: Dictionary
	if world.has_meta("condition"):
		var id := String(world.get_meta("condition"))
		c = (conditions().get(id, {}) as Dictionary).duplicate()
		c["id"] = id
	else:
		c = condition(map_id)
	Loot.scrap_mult = float(c.get("scrap_mult", 1.0))
	var weather: Variant = world.get("weather")
	if c.has("start_hour") and weather is Weather:
		(weather as Weather).hour = fposmod(float(c["start_hour"]), 24.0)
		(weather as Weather).call("_apply")
	return c


## Red Yard lift call-in time under the condition.
static func call_seconds(c: Dictionary, base: float) -> float:
	return base * maxf(0.1, float(c.get("call_mult", 1.0)))


## Roster count under the condition (at least the base count when > 1x).
static func roster_count(c: Dictionary, base: int) -> int:
	var m := float(c.get("roster_mult", 1.0))
	if is_equal_approx(m, 1.0) or base <= 0:
		return base
	return maxi(1, roundi(base * m))


## Bounty Season payout for a run's kills (0 for other conditions).
static func bounty(c: Dictionary, bots: int, rivals: int) -> int:
	return maxi(0, bots) * int(c.get("bounty_bot", 0)) + maxi(0, rivals) * int(c.get("bounty_rival", 0))
