class_name Progression
extends RefCounted
## Pilot progression state: lifetime XP and level (1-30), perk ranks in the
## Neural Link tree, the three daily run challenges, and the last run's XP
## debrief. Everything is static so any system can read it without an
## autoload. Tuning lives in data/progression.json.
##
## Persistence rides inside GameState's save (key "progression"):
##   GameState.save_game() -> Progression.to_dict()
##   GameState.load_game() -> Progression.from_dict(data.get("progression", {}))
##   GameState.new_game()  -> Progression.reset()
## Saves without the key load as a fresh level 1 pilot.
##
## Perk numbers are read through Perks (scripts/progression/perks.gd).
## Run XP is counted by RunTracker (scripts/progression/run_tracker.gd).

const DATA_PATH := "res://data/progression.json"
const SAVE_VERSION := 1


## Signals for UI (level-up toast, pilot screen refresh).
class Events extends RefCounted:
	signal xp_changed(total_xp: int)
	signal leveled_up(new_level: int)
	signal perks_changed
	signal challenge_completed(def: Dictionary)


static var events: Events = Events.new()
static var xp: int = 0
static var perks: Dictionary = {}           # perk id -> rank
## {"day": "YYYY-MM-DD", "list": [{"id", "progress", "done", "paid"}]}
static var challenges: Dictionary = {}
## Lifetime counters (runs, kills, xp_banked, best_run, challenges_done...).
static var lifetime: Dictionary = {}
## Breakdown of the last finished run (see RunTracker.compute_breakdown) plus
## "seen": the garage shows it once as a debrief popup.
static var last_debrief: Dictionary = {}
## Tests set this to pin the challenge day.
static var today_override: String = ""
## Shows a level-up toast on the scene tree when XP crosses a level.
static var toasts_enabled: bool = true

static var _data: Dictionary = {}
static var _perk_index: Dictionary = {}
static var _curve_cache: Array = []


# ------------------------------------------------------------------ data
static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(f.get_as_text()) if f else null
		_data = parsed if parsed is Dictionary else {}
		_perk_index = {}
		for p in _data.get("perks", []):
			_perk_index[String(p["id"])] = p
		_curve_cache = []
	return _data


static func xp_cfg() -> Dictionary:
	return data().get("xp", {})


static func perk_defs() -> Array:
	return data().get("perks", [])


static func perk_def(id: String) -> Dictionary:
	data()
	return _perk_index.get(id, {})


static func branches() -> Array:
	return data().get("branches", [])


static func challenge_pool() -> Array:
	return data().get("challenges", [])


static func challenge_def(id: String) -> Dictionary:
	for c in challenge_pool():
		if String(c["id"]) == id:
			return c
	return {}


# ------------------------------------------------------------- XP curve
static func max_level() -> int:
	return int(data().get("xp_curve", {}).get("max_level", 30))


## XP needed to go from `level` to level + 1 (0 at the cap).
static func xp_to_next(level: int) -> int:
	if level >= max_level() or level < 1:
		return 0
	var c: Dictionary = data().get("xp_curve", {})
	var raw := float(c.get("base", 300)) + float(c.get("per_level", 90)) * pow(float(level - 1), float(c.get("exponent", 1.45)))
	var step := maxi(1, int(c.get("round_to", 10)))
	return int(round(raw / step)) * step


## Total XP needed to reach `level` from zero.
static func xp_for_level(level: int) -> int:
	if _curve_cache.is_empty():
		var total := 0
		_curve_cache.append(0)  # level 1
		for l in range(1, max_level()):
			total += xp_to_next(l)
			_curve_cache.append(total)
	return int(_curve_cache[clampi(level, 1, max_level()) - 1])


static func level_for_xp(total: int) -> int:
	var lv := 1
	while lv < max_level() and total >= xp_for_level(lv + 1):
		lv += 1
	return lv


static func level() -> int:
	return level_for_xp(xp)


## {level, into, need, ratio} for XP bars. need 0 at the cap.
static func level_progress(total: int = -1) -> Dictionary:
	if total < 0:
		total = xp
	var lv := level_for_xp(total)
	var need := xp_to_next(lv)
	var into := total - xp_for_level(lv)
	return {"level": lv, "into": into, "need": need, "ratio": 1.0 if need <= 0 else clampf(float(into) / need, 0.0, 1.0)}


## Adds XP. Returns how many levels were gained (emits leveled_up for each).
static func award_xp(amount: int) -> int:
	if amount <= 0:
		return 0
	var before := level()
	xp += amount
	lifetime["xp_banked"] = int(lifetime.get("xp_banked", 0)) + amount
	events.xp_changed.emit(xp)
	var after := level()
	for lv in range(before + 1, after + 1):
		events.leveled_up.emit(lv)
		if toasts_enabled:
			LevelToast.show_level(lv)
	return after - before


# ------------------------------------------------------------------ perks
static func rank(id: String) -> int:
	return int(perks.get(id, 0))


## One point per level after the first, plus bonus points from
## level_rewards (C43).
static func points_total() -> int:
	return level() - 1 + LevelRewards.bonus_points(level())


## Pilot title earned so far ("" before Lv8). See LevelRewards.
static func title() -> String:
	return LevelRewards.title(level())


static func points_spent() -> int:
	var n := 0
	for id in perks:
		n += int(perks[id])
	return n


static func points_available() -> int:
	return maxi(0, points_total() - points_spent())


static func branch_points(branch: String) -> int:
	var n := 0
	for id in perks:
		if String(perk_def(String(id)).get("branch", "")) == branch:
			n += int(perks[id])
	return n


## "" if the next rank of `id` can be bought, else the reason.
static func can_buy(id: String) -> String:
	var d := perk_def(id)
	if d.is_empty():
		return "Unknown perk."
	if rank(id) >= int(d.get("ranks", 1)):
		return "Max rank."
	var missing := missing_requirements(id)
	if missing != "":
		return missing
	if points_available() <= 0:
		return "No perk points. Level up to earn more."
	return ""


## Prerequisite text that is not met yet, or "".
static func missing_requirements(id: String) -> String:
	var d := perk_def(id)
	var req: Dictionary = d.get("requires", {})
	for rid in req:
		if rank(String(rid)) < int(req[rid]):
			return "Needs %s rank %d." % [String(perk_def(String(rid)).get("name", rid)), int(req[rid])]
	var any: Array = d.get("requires_any", [])
	if not any.is_empty():
		var ok := false
		var names: Array[String] = []
		for rid in any:
			names.append(String(perk_def(String(rid)).get("name", rid)))
			if rank(String(rid)) > 0:
				ok = true
		if not ok:
			return "Needs %s." % " or ".join(names)
	var bp := int(d.get("branch_points", 0))
	if bp > 0 and branch_points(String(d.get("branch", ""))) < bp:
		return "Needs %d points in this branch." % bp
	return ""


static func is_unlocked(id: String) -> bool:
	return missing_requirements(id) == ""


static func buy_perk(id: String) -> String:
	var err := can_buy(id)
	if err != "":
		return err
	perks[id] = rank(id) + 1
	events.perks_changed.emit()
	_save()
	return ""


static func respec_cost() -> int:
	var r: Dictionary = data().get("respec", {})
	return int(r.get("base", 150)) + int(r.get("per_point", 20)) * points_spent()


## Refunds every perk point for Credits (HubState ledger, reason pilot_respec).
static func respec() -> String:
	if points_spent() <= 0:
		return "No perks to reset."
	var cost := respec_cost()
	var hs := _hub_state()
	if hs == null:
		return "Wallet unavailable."
	if not bool(hs.call("change", "credits", -cost, "pilot_respec")):
		return "Respec costs %d Credits." % cost
	perks = {}
	lifetime["respecs"] = int(lifetime.get("respecs", 0)) + 1
	events.perks_changed.emit()
	_save()
	return ""


## Short text for a perk's effect at a rank (current rank if -1).
static func perk_effect_text(id: String, at_rank: int = -1) -> String:
	var d := perk_def(id)
	var r := rank(id) if at_rank < 0 else at_rank
	var desc := String(d.get("desc", ""))
	if not desc.contains("%d"):
		return desc
	var effects: Dictionary = d.get("effects", {})
	var v := 0.0
	var key := ""
	for k in effects:
		key = String(k)
		v = float(effects[k])
		break
	var shown := absf(v) * maxi(r, 1) * (1.0 if Perks.FLAT_KEYS.has(key) else 100.0)
	return desc % int(round(shown))


# ------------------------------------------------------------- challenges
static func today() -> String:
	return today_override if today_override != "" else Time.get_date_string_from_system()


## Picks today's challenges from the pool (same day -> same picks).
static func roll_challenges(day: String) -> Array:
	var pool := challenge_pool().duplicate()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("neural_link_" + day)
	var out: Array = []
	var n := mini(int(data().get("challenges_per_day", 3)), pool.size())
	for i in n:
		var j := rng.randi_range(0, pool.size() - 1)
		out.append({"id": String(pool[j]["id"]), "progress": 0, "done": false, "paid": false})
		pool.remove_at(j)
	return out


## Today's challenge entries (rolls over at midnight). Entries finished but
## not yet paid (a run that crosses midnight) move to challenges["carry"] on
## rollover, and collect_challenge_rewards() still pays them.
static func active_challenges() -> Array:
	var d := today()
	if String(challenges.get("day", "")) != d or not (challenges.get("list") is Array):
		var carry: Array = unpaid_carry().duplicate()
		var old: Variant = challenges.get("list")
		if old is Array:
			for e in old:
				if e is Dictionary and bool(e.get("done", false)) and not bool(e.get("paid", false)):
					carry.append(e)
		challenges = {"day": d, "list": roll_challenges(d)}
		if not carry.is_empty():
			challenges["carry"] = carry
	return challenges["list"]


## Completed, unpaid entries from an earlier day (see active_challenges()).
static func unpaid_carry() -> Array:
	var c: Variant = challenges.get("carry")
	return c if c is Array else []


## Adds `amount` to day-scope challenges of `type`, or raises run-scope ones
## to `amount` when `run_value` is true. Returns newly completed defs.
static func challenge_progress(type: String, amount: int, run_value: bool = false) -> Array:
	var done: Array = []
	for e in active_challenges():
		var def := challenge_def(String(e["id"]))
		if def.is_empty() or bool(e["done"]) or String(def.get("type", "")) != type:
			continue
		var target := int(def.get("target", 1))
		if run_value or String(def.get("scope", "day")) == "run":
			e["progress"] = maxi(int(e["progress"]), mini(amount, target))
		else:
			e["progress"] = mini(int(e["progress"]) + amount, target)
		if int(e["progress"]) >= target:
			e["done"] = true
			lifetime["challenges_done"] = int(lifetime.get("challenges_done", 0)) + 1
			done.append(def)
			events.challenge_completed.emit(def)
	return done


## Pays every completed but unpaid challenge: Credits now (HubState ledger,
## reason pilot_challenge), XP is returned for the run breakdown.
## Returns [{id, name, xp, credits}].
static func collect_challenge_rewards() -> Array:
	var out: Array = []
	var hs := _hub_state()
	var todo: Array = active_challenges().duplicate()  # rolls the day first: yesterday's finished entries land in carry
	todo = unpaid_carry() + todo
	challenges.erase("carry")
	for e in todo:
		if not bool(e["done"]) or bool(e["paid"]):
			continue
		var def := challenge_def(String(e["id"]))
		e["paid"] = true
		var cr := int(def.get("credits", 0))
		if hs and cr > 0:
			hs.call("change", "credits", cr, "pilot_challenge")
		out.append({"id": String(e["id"]), "name": String(def.get("name", "")), "xp": int(def.get("xp", 0)), "credits": cr})
	return out


# ------------------------------------------------------------------ saving
static func reset() -> void:
	xp = 0
	perks = {}
	challenges = {}
	lifetime = {}
	last_debrief = {}
	events.perks_changed.emit()
	events.xp_changed.emit(xp)


static func to_dict() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"xp": xp,
		"perks": perks,
		"challenges": challenges,
		"lifetime": lifetime,
		"last_debrief": last_debrief,
	}


## Loads from a save dictionary. Missing or broken keys fall back to a fresh
## pilot; unknown perks are dropped and ranks clamped to the data.
static func from_dict(d: Variant) -> void:
	reset()
	if not (d is Dictionary):
		return
	xp = maxi(0, int(d.get("xp", 0)))
	var p: Variant = d.get("perks", {})
	if p is Dictionary:
		for id in p:
			var def := perk_def(String(id))
			if not def.is_empty():
				perks[String(id)] = clampi(int(p[id]), 0, int(def.get("ranks", 1)))
	# Never more ranks than points (data may have changed).
	while points_spent() > points_total() and not perks.is_empty():
		var last: String = perks.keys().back()
		perks[last] = int(perks[last]) - 1
		if int(perks[last]) <= 0:
			perks.erase(last)
	var c: Variant = d.get("challenges", {})
	if c is Dictionary and c.get("list") is Array:
		var list: Array = []
		for e in c["list"]:
			if e is Dictionary and not challenge_def(String(e.get("id", ""))).is_empty():
				list.append({"id": String(e["id"]), "progress": int(e.get("progress", 0)), "done": bool(e.get("done", false)), "paid": bool(e.get("paid", false))})
		challenges = {"day": String(c.get("day", "")), "list": list}
		var carry: Array = []
		var cv: Variant = c.get("carry")
		if cv is Array:
			for e in cv:
				if e is Dictionary and not challenge_def(String(e.get("id", ""))).is_empty() and bool(e.get("done", false)) and not bool(e.get("paid", false)):
					carry.append({"id": String(e["id"]), "progress": int(e.get("progress", 0)), "done": true, "paid": false})
		if not carry.is_empty():
			challenges["carry"] = carry
	var lt: Variant = d.get("lifetime", {})
	lifetime = lt if lt is Dictionary else {}
	var ld: Variant = d.get("last_debrief", {})
	last_debrief = ld if ld is Dictionary else {}
	events.perks_changed.emit()


static func _save() -> void:
	var gs := _node("GameState")
	if gs:
		gs.call("save_game")


static func _hub_state() -> Node:
	return _node("HubState")


static func _node(n: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(n) if tree else null
