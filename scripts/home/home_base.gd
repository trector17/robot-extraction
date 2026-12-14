class_name HomeBase
extends RefCounted
## Home base progression: whether the pilot owns a home lot, which stations
## are built (and at what level), decor choices and a few per-station timers.
## Everything is static so the hub, the garage and GameState can all read it.
## Tuning lives in data/home/home_base.json.
##
## Persistence rides in HubState.flags["home"] (saved with the hub profile):
##   {unlocked, stations: {id: level}, decor: {socket: item}, theme: {..},
##    rested, repair_t, fab_day}
##
## Flow: new pilots use the public Pilot Bay (assembly frame fits parts up to
## bay_max_tier). At unlock_level they buy a lot at the Plaza pipe station;
## that builds the stations in built_with_lot at level 1. The rest are built
## from blueprints inside the base. Robot Assembly levels set max_part_tier().

const DATA_PATH := "res://data/home/home_base.json"


class Events extends RefCounted:
	## Any change: unlock, build/upgrade, decor, rest... (refresh visuals).
	signal changed
	signal station_built(id: String, level: int)


static var events: Events = Events.new()
static var _data: Dictionary = {}
## Tests and the playtest flag can lift the pilot-level requirement.
static var ignore_level: bool = false


# ------------------------------------------------------------------ data
static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
		_data = d if d is Dictionary else {}
	return _data


static func unlock_level() -> int:
	return int(data().get("unlock_level", 5))


static func lot_cost() -> Dictionary:
	return data().get("lot_cost", {})


static func bay_max_tier() -> int:
	return int(data().get("bay_max_tier", 2))


static func station_defs() -> Array:
	return data().get("stations", [])


static func station_def(id: String) -> Dictionary:
	for s in station_defs():
		if String(s.get("id", "")) == id:
			return s
	return {}


static func station_ids(room: String = "") -> Array[String]:
	var out: Array[String] = []
	for s in station_defs():
		if room == "" or String(s.get("room", "")) == room:
			out.append(String(s["id"]))
	return out


static func max_station_level(id: String) -> int:
	return (station_def(id).get("levels", []) as Array).size()


## The level entry for station `id` at `lv` (1-based), or {}.
static func level_def(id: String, lv: int) -> Dictionary:
	var levels: Array = station_def(id).get("levels", [])
	if lv < 1 or lv > levels.size():
		return {}
	return levels[lv - 1]


## A number from the station's current level entry (e.g. "xp_bonus"), or dflt
## if the station isn't built.
static func station_value(id: String, key: String, dflt: float = 0.0) -> float:
	var d := level_def(id, station_level(id))
	return float(d.get(key, dflt))


# ----------------------------------------------------------------- state
static func state() -> Dictionary:
	var hs := _hub_state()
	if hs == null:
		return {}
	var flags: Dictionary = hs.get("flags")
	if not flags.has("home") or not (flags["home"] is Dictionary):
		flags["home"] = _fresh()
	var st: Dictionary = flags["home"]
	for k in _fresh():
		if not st.has(k):
			st[k] = _fresh()[k]
	return st


static func _fresh() -> Dictionary:
	return {"unlocked": false, "stations": {}, "decor": {}, "theme": {}, "rested": false, "repair_t": 0, "fab_day": ""}


static func save() -> void:
	var hs := _hub_state()
	if hs:
		hs.call("save_game")
	events.changed.emit()


static func is_unlocked() -> bool:
	return bool(state().get("unlocked", false))


static func station_level(id: String) -> int:
	if not is_unlocked():
		return 0
	return int((state().get("stations", {}) as Dictionary).get(id, 0))


static func is_built(id: String) -> bool:
	return station_level(id) > 0


static func pilot_level() -> int:
	return Progression.level()


## Highest part tier the pilot can fit right now: the Pilot Bay frame, or
## the home Robot Assembly's mark. Tier 0 (junk) always fits.
static func max_part_tier() -> int:
	var t := bay_max_tier()
	if is_built("assembly"):
		t = maxi(t, int(station_value("assembly", "max_tier", t)))
	return t


## "" if the part tier fits, else why not (shown in the mech bay, field
## swaps and the inventory). Starts with the short lock label.
static func tier_block_reason(tier: int) -> String:
	var lk := tier_lock(tier)
	if lk.is_empty():
		return ""
	if not bool(lk.get("known", true)):
		return "No assembly can fit tier %d parts." % tier
	var lbl := tier_lock_label(tier)
	if bool(lk.get("needs_lot", false)):
		return "%s." % lbl  # the label already says how (home lot at the Plaza)
	return "%s. Build it in your hangar." % lbl


# ------------------------------------------------------------ tier locks
## Parts this far above your assembly can be fitted "jury-rigged": affixes
## off and condition capped (JURY_CONDITION_CAP). Further above: no.
const JURY_TIERS_ABOVE := 1
const JURY_CONDITION_CAP := 0.6


## {} if a part of `tier` fits now. Otherwise what unlocks it:
## {mark: "Mk II", station_level: 2, level: 12 (pilot level), needs_lot,
## known (false if no assembly mark can ever fit it)}.
static func tier_lock(tier: int) -> Dictionary:
	if tier <= max_part_tier():
		return {}
	for lv in range(1, max_station_level("assembly") + 1):
		var d := level_def("assembly", lv)
		if int(d.get("max_tier", 0)) >= tier:
			return {"mark": String(d.get("name", "Mk %d" % lv)), "station_level": lv,
				"level": int(d.get("level", 1)), "needs_lot": not is_unlocked(), "known": true}
	return {"mark": "?", "station_level": 0, "level": 0, "needs_lot": false, "known": false}


static func is_tier_locked(tier: int) -> bool:
	return not tier_lock(tier).is_empty()


## "Needs Assembly Mk II (pilot Lv12)", or "" if the tier fits. Without a home
## lot: "Needs Assembly Mk I: buy a home lot at the Plaza pipe station
## (pilot Lv5)", so new pilots learn where an assembly comes from.
static func tier_lock_label(tier: int) -> String:
	var lk := tier_lock(tier)
	if lk.is_empty():
		return ""
	if not bool(lk.get("known", true)):
		return "No assembly fits tier %d" % tier
	if bool(lk.get("needs_lot", false)):
		return "Needs Assembly %s: buy a home lot at the Plaza pipe station (pilot Lv%d)" % [lk["mark"], int(lk["level"])]
	return "Needs Assembly %s (pilot Lv%d)" % [lk["mark"], int(lk["level"])]


## Short badge text for cards and loot cells ("Mk II"), or "".
static func tier_lock_badge(tier: int) -> String:
	var lk := tier_lock(tier)
	return "" if lk.is_empty() else String(lk.get("mark", "?"))


## True if an over-tier part can be fitted jury-rigged right now.
static func can_jury_rig(tier: int) -> bool:
	return is_tier_locked(tier) and tier <= max_part_tier() + JURY_TIERS_ABOVE


## C123: what one jury-rig fit costs ({scrap: N}, data jury_rig.scrap_by_tier;
## {} = free). Paid each time a part is newly fitted jury-rigged.
static func jury_cost(tier: int) -> Dictionary:
	var by: Dictionary = (data().get("jury_rig", {}) as Dictionary).get("scrap_by_tier", {})
	var n := int(by.get(str(tier), 0))
	return {"scrap": n} if n > 0 else {}


## C123: end-of-run wear on a jury-rigged part is this many times the normal.
static func jury_wear_mult() -> float:
	return float((data().get("jury_rig", {}) as Dictionary).get("wear_mult", 1.0))


## "" if you can pay for jury-rigging a part of `tier`, else why not.
static func jury_pay_block(tier: int) -> String:
	var cost := jury_cost(tier)
	if cost.is_empty() or can_afford(cost):
		return ""
	var hs := _hub_state()
	var have := int(hs.call("balance", "scrap")) if hs != null else 0
	return "Jury-rigging it takes %s (you have %s Scrap)." % [cost_text(cost), _num(have)]


## Pays the jury-rig cost for a part of `tier`. False (nothing paid) if short.
static func pay_jury(tier: int, part_name: String = "") -> bool:
	var cost := jury_cost(tier)
	return cost.is_empty() or _pay(cost, "Jury-rig %s" % part_name if part_name != "" else "Jury-rig")


## One line for previews: "Jury-rig: 40 Scrap per fit, wears 2x faster".
static func jury_cost_text(tier: int) -> String:
	var bits: Array[String] = []
	var cost := jury_cost(tier)
	bits.append("%s per fit" % cost_text(cost) if not cost.is_empty() else "free to fit")
	var wm := jury_wear_mult()
	if wm > 1.0:
		bits.append("wears %sx faster" % (str(snappedf(wm, 0.1)).trim_suffix(".0")))
	return ", ".join(bits)


## Locked parts in a list of instances, grouped by the mark that unlocks
## them: [{mark, level, count}], lowest mark first.
static func waiting_counts(instances: Array) -> Array:
	var by := {}
	for inst in instances:
		if not (inst is Dictionary):
			continue
		var t := int(PartDB.get_part(String(inst.get("id", ""))).get("tier", 0))
		var lk := tier_lock(t)
		if lk.is_empty():
			continue
		var key := int(lk.get("station_level", 0))
		if not by.has(key):
			by[key] = {"mark": String(lk["mark"]), "level": int(lk["level"]), "count": 0}
		by[key]["count"] = int(by[key]["count"]) + 1
	var keys := by.keys()
	keys.sort()
	var out: Array = []
	for k in keys:
		out.append(by[k])
	return out


# ---------------------------------------------------------------- unlock
static func cost_text(cost: Dictionary) -> String:
	var bits: Array[String] = []
	if int(cost.get("credits", 0)) > 0:
		bits.append("%s Cr" % _num(int(cost["credits"])))
	if int(cost.get("scrap", 0)) > 0:
		bits.append("%s Scrap" % _num(int(cost["scrap"])))
	return " + ".join(bits) if not bits.is_empty() else "free"


static func can_afford(cost: Dictionary) -> bool:
	var hs := _hub_state()
	if hs == null:
		return false
	for cur in cost:
		if int(hs.call("balance", String(cur))) < int(cost[cur]):
			return false
	return true


static func _pay(cost: Dictionary, reason: String) -> bool:
	if not can_afford(cost):
		return false
	var hs := _hub_state()
	for cur in cost:
		if int(cost[cur]) > 0:
			hs.call("change", String(cur), -int(cost[cur]), reason)
	return true


## "" if the pilot can buy the home lot now, else the reason.
static func unlock_block_reason() -> String:
	if is_unlocked():
		return "You already own a home base."
	if not ignore_level and pilot_level() < unlock_level():
		return "Reach pilot level %d to buy a home lot (you're level %d)." % [unlock_level(), pilot_level()]
	if not can_afford(lot_cost()):
		return "A home lot costs %s. %s." % [cost_text(lot_cost()), have_text(lot_cost())]
	return ""


## "You have 1,110 / 2,500 Cr, 389 / 200 Scrap": what you hold against each
## part of a cost (playtest 2 ECON-10: say how short you are).
static func have_text(cost: Dictionary) -> String:
	var hs := _hub_state()
	var bits: Array[String] = []
	for cur in ["credits", "scrap"]:
		var need := int(cost.get(cur, 0))
		if need <= 0:
			continue
		var have := int(hs.call("balance", cur)) if hs else 0
		bits.append("%s / %s %s" % [_num(have), _num(need), "Cr" if cur == "credits" else "Scrap"])
	return "You have " + ", ".join(bits) if not bits.is_empty() else ""


## Buys the lot and builds the starter stations. Returns "" or an error.
static func unlock() -> String:
	var why := unlock_block_reason()
	if why != "":
		return why
	_pay(lot_cost(), "home_lot")
	var st := state()
	st["unlocked"] = true
	var stations: Dictionary = st["stations"]
	for id in data().get("built_with_lot", []):
		stations[String(id)] = maxi(1, int(stations.get(String(id), 0)))
	save()
	for id in data().get("built_with_lot", []):
		events.station_built.emit(String(id), 1)
	return ""


# ----------------------------------------------------------------- build
## "" if station `id` can go to its next level now, else the reason.
static func build_block_reason(id: String) -> String:
	if station_def(id).is_empty():
		return "Unknown station."
	if not is_unlocked():
		return "Buy a home lot first."
	var lv := station_level(id)
	if lv >= max_station_level(id):
		return "%s is fully upgraded." % station_def(id).get("name", id)
	var nd := level_def(id, lv + 1)
	if not ignore_level and pilot_level() < int(nd.get("level", 1)):
		return "Needs pilot level %d." % int(nd.get("level", 1))
	if not can_afford(nd.get("cost", {})):
		return "Costs %s." % cost_text(nd.get("cost", {}))
	return ""


static func next_cost(id: String) -> Dictionary:
	return level_def(id, station_level(id) + 1).get("cost", {})


## Builds or upgrades a station one level. Returns "" or an error.
static func build(id: String) -> String:
	var why := build_block_reason(id)
	if why != "":
		return why
	var lv := station_level(id) + 1
	_pay(next_cost(id), "home_build_" + id)
	(state()["stations"] as Dictionary)[id] = lv
	if id == "repair_dock" and lv == 1:
		state()["repair_t"] = int(Time.get_unix_time_from_system())
	save()
	events.station_built.emit(id, lv)
	return ""


# ----------------------------------------------------------------- decor
static func decor(socket: String, dflt: String = "") -> String:
	return String((state().get("decor", {}) as Dictionary).get(socket, dflt))


static func set_decor(socket: String, item: String) -> void:
	(state()["decor"] as Dictionary)[socket] = item
	save()


static func theme(key: String, dflt: String = "") -> String:
	return String((state().get("theme", {}) as Dictionary).get(key, dflt))


static func set_theme(key: String, value: String) -> void:
	(state()["theme"] as Dictionary)[key] = value
	save()


# ------------------------------------------------------------ the bunk
## Sleeping arms a one-run XP bonus (consumed by take_rested_bonus()).
static func rest() -> String:
	if not is_built("bed"):
		return "Build the bunk first."
	state()["rested"] = true
	save()
	return ""


static func is_rested() -> bool:
	return is_built("bed") and bool(state().get("rested", false))


## Returns the XP multiplier for the run that just ended and clears the rest.
static func take_rested_bonus() -> float:
	if not is_rested():
		return 1.0
	var m := 1.0 + station_value("bed", "xp_bonus", 0.1)
	state()["rested"] = false
	save()
	return m


# ----------------------------------------------------------- intel table
## The Intel Table's forecast weather for the next run on map_id, or "" when
## the pilot has no table. C61: the forecast is rolled per map + run number
## (YardConditions.weather_for), so every map has one and it never drifts.
static func forecast_weather(map_id: String) -> String:
	if not is_built("intel_table"):
		return ""
	return YardConditions.weather_for(map_id)


# ---------------------------------------------------------------- spawn
## Where the pilot appears when the hub loads: home if unlocked, else the
## Pilot Bay. (Positions belong to the hub layout.)
static func spawn_zone() -> String:
	return "base" if is_unlocked() else "pilot_bay"


# ---------------------------------------------------------------- tests
## Unlocks the base and builds every station at max level (tests, playtest).
static func debug_unlock_all() -> void:
	var st := state()
	st["unlocked"] = true
	for id in station_ids():
		(st["stations"] as Dictionary)[id] = max_station_level(id)
	save()


static func debug_reset() -> void:
	var hs := _hub_state()
	if hs:
		(hs.get("flags") as Dictionary)["home"] = _fresh()
	save()


# --------------------------------------------------------------- helpers
static func _hub_state() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("/root/HubState") if tree else null


static func _num(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out
