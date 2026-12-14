class_name JobBoard
extends RefCounted
## The Job Board (C44): one system for what used to be the Neural Link daily
## challenges and the Vendor Row daily contracts. Each day the board in the
## hub (scripts/hub/vendors/contract_wall.gd) pins a few notes, rolled only
## from jobs the pilot can actually do (min_level, maps unlocked). The pilot
## takes up to max_tracked of them; tracked jobs show on the in-run HUD and
## the Pilot screen, keep their progress across days until done, and pay out
## (XP, Credits, Fame) when the finished note is torn off the board.
##
## Tuning: data/jobs.json. State: HubState.flags["jobs"]:
##   {"date": d, "offers": [ids], "taken": {id: {"base", "progress", "told"}}, "claimed": [ids]}
## "base" is the stat counter when a stat job was taken; "progress" counts
## RunTracker events for type jobs. Older saves (Progression.challenges and
## HubState.flags["contracts"]) are migrated the first time the board is read.
##
## C122 (playtest 2 ECON ideas): every daily roll holds at least fame_per_day
## notes that pay Fame, and a Real economy pilot gets one-off "starter" jobs
## (kind "starter", jobs.json "starters") pinned one at a time, already
## tracked, outside the max_tracked cap, each paid once
## (state "starters_done": [ids]).

const DATA_PATH := "res://data/jobs.json"

## Tests pin the day here.
static var today_override: String = ""
## Tests force starter jobs on (1) or off (0); -1 = by economy profile.
static var starters_override: int = -1
static var _data: Dictionary = {}


# ------------------------------------------------------------------ data
static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(f.get_as_text()) if f else null
		_data = parsed if parsed is Dictionary else {}
	return _data


static func pool() -> Array:
	return data().get("jobs", [])


static func def(id: String) -> Dictionary:
	for j in pool():
		if String(j["id"]) == id:
			return j
	return {}


static func max_tracked() -> int:
	return int(data().get("max_tracked", 2))


static func today() -> String:
	return today_override if today_override != "" else Progression.today()


static func target(id: String) -> int:
	return maxi(1, int(def(id).get("target", 1)))


## Can a pilot of `level` with these maps unlocked take this job?
static func eligible(j: Dictionary, level: int, unlocked: Callable) -> bool:
	if bool(j.get("retired", false)) or level < int(j.get("min_level", 1)):
		return false
	var maps: Array = j.get("maps", [])
	if maps.is_empty():
		return true
	for m in maps:
		if unlocked.call(String(m)):
			return true
	return false


## Today's fresh notes for this pilot: per_day[kind] of each kind, never an
## id in `skip`, deterministic for (day, level, maps).
static func roll(day: String, level: int, unlocked: Callable, skip: Array = [], slots: int = -1) -> Array:
	var per: Dictionary = data().get("per_day", {"run": 3, "hub": 1})
	var total := 0
	for k in per:
		total += int(per[k])
	if slots < 0:
		slots = total
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("job_board_" + day)
	var out: Array = []
	var kinds: Array = per.keys()
	kinds.sort()
	kinds.reverse()  # "run" before "hub"
	for kind in kinds:
		var have := 0
		for id in skip:
			if String(def(String(id)).get("kind", "run")) == String(kind):
				have += 1
		var cand: Array = []
		for j in pool():
			if String(j.get("kind", "run")) == String(kind) and not skip.has(String(j["id"])) and eligible(j, level, unlocked):
				cand.append(String(j["id"]))
		var want := maxi(0, int(per[kind]) - have)
		while want > 0 and not cand.is_empty() and out.size() < slots:
			var i := rng.randi_range(0, cand.size() - 1)
			out.append(cand[i])
			cand.remove_at(i)
			want -= 1
	_guarantee_fame(out, skip, level, unlocked, per, rng)
	return out


static func _pays_fame(id: String) -> bool:
	return int(def(id).get("fame", 0)) > 0 and String(def(id).get("kind", "run")) != "starter"


## C122: if fewer than fame_per_day notes (pinned carry-overs included) pay
## Fame, swaps a rolled no-Fame note for an eligible Fame job of the same
## kind, so the daily board always feeds your rank. Deterministic (same rng).
static func _guarantee_fame(out: Array, skip: Array, level: int, unlocked: Callable, per: Dictionary, rng: RandomNumberGenerator) -> void:
	var have := 0
	for id in skip + out:
		if _pays_fame(String(id)):
			have += 1
	while have < int(data().get("fame_per_day", 0)):
		var cand: Array = []
		for j in pool():
			var id := String(j["id"])
			var kind := String(j.get("kind", "run"))
			if not per.has(kind) or out.has(id) or skip.has(id) or not _pays_fame(id) or not eligible(j, level, unlocked):
				continue
			if _swap_slot(out, kind) >= 0:
				cand.append(id)
		if cand.is_empty():
			return
		var pick := String(cand[rng.randi_range(0, cand.size() - 1)])
		out[_swap_slot(out, String(def(pick).get("kind", "run")))] = pick
		have += 1


## Last rolled note of `kind` that pays no Fame (-1 if none).
static func _swap_slot(out: Array, kind: String) -> int:
	for i in range(out.size() - 1, -1, -1):
		if String(def(String(out[i])).get("kind", "run")) == kind and not _pays_fame(String(out[i])):
			return i
	return -1


## Notes on today's board that pay Fame (C122; starters don't count).
static func fame_offers() -> Array:
	return offers().filter(func(id: Variant) -> bool: return _pays_fame(String(id)))


# --------------------------------------------------------------- starters
## C122: one-off starter jobs for a new pilot on a Real economy save.
static func starters_on() -> bool:
	if starters_override >= 0:
		return starters_override == 1
	var cfg: Dictionary = data().get("starters", {})
	return (cfg.get("profiles", []) as Array).has(SaveProfile.active())


static func is_starter(id: String) -> bool:
	return String(def(id).get("kind", "")) == "starter"


static func starter_order() -> Array:
	return (data().get("starters", {}) as Dictionary).get("order", [])


## The starter job on the board now ("" if none).
static func current_starter() -> String:
	for id in (state()["taken"] as Dictionary):
		if is_starter(String(id)):
			return String(id)
	return ""


## Pins the next unpaid starter (already tracked, first on the board) when
## none is up. Returns true if one was pinned.
static func _pin_starter(st: Dictionary) -> bool:
	if not starters_on():
		return false
	var taken: Dictionary = st["taken"]
	for id in taken:
		if is_starter(String(id)):
			return false
	var cfg: Dictionary = data().get("starters", {})
	if _level() >= int(cfg.get("max_level", 999)):
		return false
	var done: Array = st["starters_done"]
	for id in starter_order():
		var sid := String(id)
		if done.has(sid) or def(sid).is_empty():
			continue
		var e := {"progress": 0, "told": false}
		if def(sid).has("stat"):
			e["base"] = counter(String(def(sid)["stat"]))
		taken[sid] = e
		if not (st["offers"] as Array).has(sid):
			(st["offers"] as Array).push_front(sid)
		return true
	return false


# ----------------------------------------------------------------- state
## The board for today. Rolls a new set of notes when the day changes;
## tracked (taken, unpaid) jobs stay pinned across days.
static func state() -> Dictionary:
	var hs := _hs()
	if hs == null:
		return {"date": today(), "offers": [], "taken": {}, "claimed": []}
	var flags: Dictionary = hs.get("flags")
	if not (flags.get("jobs") is Dictionary):
		flags["jobs"] = _migrate(flags)
	var st: Dictionary = flags["jobs"]
	for k: String in ["offers", "claimed", "starters_done"]:
		if not (st.get(k) is Array):
			st[k] = []
	if not (st.get("taken") is Dictionary):
		st["taken"] = {}
	var d := today()
	if String(st.get("date", "")) != d:
		var carried: Array = []
		for id in (st["taken"] as Dictionary).keys():
			if def(String(id)).is_empty():
				(st["taken"] as Dictionary).erase(id)
			else:
				carried.append(String(id))
		var lv := _level()
		st["offers"] = carried + roll(d, lv, _unlocked_fn(), carried)
		st["claimed"] = []
		st["date"] = d
		_pin_starter(st)
		_save()
	elif _pin_starter(st):
		_save()
	return st


static func offers() -> Array:
	return state()["offers"]


## Taken, unpaid job ids (active or ready), oldest first.
static func tracked() -> Array:
	return (state()["taken"] as Dictionary).keys()


## Tracked jobs that use a tracking slot (starters ride free, C122).
static func tracked_count() -> int:
	return tracked().filter(func(id: Variant) -> bool: return not is_starter(String(id))).size()


## "offered" | "active" | "ready" | "claimed" | "" (not on the board).
static func status(id: String) -> String:
	var st := state()
	if (st["taken"] as Dictionary).has(id):
		return "ready" if progress(id) >= target(id) else "active"
	if (st["claimed"] as Array).has(id):
		return "claimed"
	if (st["offers"] as Array).has(id):
		return "offered"
	return ""


static func progress(id: String) -> int:
	var e: Variant = (state()["taken"] as Dictionary).get(id)
	if not (e is Dictionary):
		return 0
	var j := def(id)
	var p := int(e.get("progress", 0))
	if j.has("stat"):
		p = counter(String(j["stat"])) - int(e.get("base", 0))
	return clampi(p, 0, target(id))


## Current value of the counter a stat job watches.
static func counter(stat: String) -> int:
	var gs := _node("GameState")
	match stat:
		"extracts": return int(gs.get("extracts")) if gs else 0
		"runs": return int(gs.get("runs")) if gs else 0
		"scrap": return int(gs.get("scrap_banked")) if gs else 0  # banked from runs, not the balance
	var hs := _hs()
	return int((hs.get("stats") as Dictionary).get(stat, 0)) if hs else 0


## Why a note can't be taken right now ("" = it can).
static func take_block(id: String) -> String:
	if status(id) != "offered":
		return "not on offer"
	if tracked_count() >= max_tracked():
		return "You already track %d jobs. Finish or drop one first." % max_tracked()
	return ""


static func take(id: String) -> bool:
	if take_block(id) != "":
		return false
	var j := def(id)
	var e := {"progress": 0, "told": false}
	if j.has("stat"):
		e["base"] = counter(String(j["stat"]))
	(state()["taken"] as Dictionary)[id] = e
	_save()
	return true


## Stops tracking an unfinished job: progress is lost, the note goes back on
## offer if it's still on today's board.
static func drop(id: String) -> bool:
	if status(id) != "active" or is_starter(id):
		return false
	(state()["taken"] as Dictionary).erase(id)
	_save()
	return true


## Pays a finished job: XP (Progression), Credits and Fame (HubState ledger,
## reason "job"). Returns true if paid.
static func claim(id: String) -> bool:
	if status(id) != "ready":
		return false
	var st := state()
	(st["taken"] as Dictionary).erase(id)
	if not (st["offers"] as Array).has(id):
		(st["offers"] as Array).append(id)
	(st["claimed"] as Array).append(id)
	if is_starter(id) and not (st["starters_done"] as Array).has(id):
		(st["starters_done"] as Array).append(id)
	var j := def(id)
	var hs := _hs()
	if hs:
		if int(j.get("credits", 0)) > 0:
			hs.call("change", "credits", int(j["credits"]), "job")
		if int(j.get("fame", 0)) > 0:
			hs.call("change", "fame", int(j["fame"]), "job")
		hs.call("bump_stat", "contracts_done")
	if int(j.get("xp", 0)) > 0:
		Progression.award_xp(int(j["xp"]))
	Progression.lifetime["challenges_done"] = int(Progression.lifetime.get("challenges_done", 0)) + 1
	_save()
	# XP and lifetime counters live in the GameState save (Progression.to_dict):
	# write it too, or a crash after a claim keeps the torn note but loses the XP.
	var gs := _node("GameState")
	if gs:
		gs.call("save_game")
	return true


## RunTracker events: adds `amount` to tracked jobs of `type` (or raises
## one-run jobs to `amount` when run_value / scope "run").
static func bump(type: String, amount: int, run_value: bool = false) -> void:
	var taken: Dictionary = state()["taken"]
	for id in taken:
		var j := def(String(id))
		if String(j.get("type", "")) != type or progress(String(id)) >= target(String(id)):
			continue
		var e: Dictionary = taken[id]
		if run_value or String(j.get("scope", "")) == "run":
			e["progress"] = maxi(int(e.get("progress", 0)), mini(amount, target(String(id))))
		else:
			e["progress"] = mini(int(e.get("progress", 0)) + amount, target(String(id)))


## Tracked jobs that finished since the last call (each reported once), as
## defs: the run announces them.
static func newly_done() -> Array:
	var out: Array = []
	var taken: Dictionary = state()["taken"]
	for id in taken:
		var e: Dictionary = taken[id]
		if not bool(e.get("told", false)) and progress(String(id)) >= target(String(id)):
			e["told"] = true
			out.append(def(String(id)))
	return out


static func ready_jobs() -> Array:
	return tracked().filter(func(id: Variant) -> bool: return status(String(id)) == "ready")


static func reward_text(j: Dictionary) -> String:
	var parts: Array[String] = []
	if int(j.get("xp", 0)) > 0:
		parts.append("%d XP" % int(j["xp"]))
	if int(j.get("credits", 0)) > 0:
		parts.append(HubUI.money(int(j["credits"]), "credits"))
	if int(j.get("fame", 0)) > 0:
		parts.append(HubUI.money(int(j["fame"]), "fame"))
	return " + ".join(parts)


## Lines for the in-run HUD objective block (one per tracked job).
static func hud_lines() -> Array[String]:
	var out: Array[String] = []
	for id in tracked():
		var j := def(String(id))
		if status(String(id)) == "ready":
			out.append("JOB DONE · %s · tear it off at the Job Board" % j.get("text", id))
		else:
			var where := "  (hub job)" if String(j.get("kind", "run")) == "hub" else ""
			var one := "  this run" if String(j.get("scope", "")) == "run" else ""
			out.append("JOB · %s  %d/%d%s%s" % [j.get("text", id), progress(String(id)), target(String(id)), one, where])
	return out


# ------------------------------------------------------------- migration
## Builds the first board state from an older save: accepted contracts keep
## their baseline, unpaid finished challenges become ready jobs, challenges
## already underway are tracked while slots last. Done notes always carry
## over (never lose pay), even past the tracking cap.
static func _migrate(flags: Dictionary) -> Dictionary:
	var taken := {}
	var c: Variant = flags.get("contracts")
	if c is Dictionary and c.get("active") is Dictionary:
		var claimed: Array = c.get("claimed", []) if c.get("claimed") is Array else []
		for id in c["active"]:
			if not def(String(id)).is_empty() and not claimed.has(id) and def(String(id)).has("stat"):
				taken[String(id)] = {"base": int(c["active"][id]), "progress": 0, "told": false}
	var ch: Dictionary = Progression.challenges
	var entries: Array = []
	for k: String in ["carry", "list"]:
		if ch.get(k) is Array:
			entries.append_array(ch[k])
	for e in entries:
		if not (e is Dictionary) or bool(e.get("paid", false)):
			continue
		var id := String(e.get("id", ""))
		if def(id).is_empty() or taken.has(id) or def(id).has("stat"):
			continue
		if bool(e.get("done", false)):
			taken[id] = {"progress": target(id), "told": true}
		elif int(e.get("progress", 0)) > 0 and taken.size() < max_tracked():
			taken[id] = {"progress": mini(int(e["progress"]), target(id)), "told": false}
	flags.erase("contracts")
	Progression.challenges = {}
	return {"date": "", "offers": [], "taken": taken, "claimed": []}


# ---------------------------------------------------------------- helpers
static func _level() -> int:
	return Progression.level()


static func _unlocked_fn() -> Callable:
	var gs := _node("GameState")
	if gs == null:
		return func(_m: String) -> bool: return false
	return func(m: String) -> bool: return bool(gs.call("map_unlocked", m))


static func _save() -> void:
	var hs := _hs()
	if hs:
		hs.call("save_game")


static func _hs() -> Node:
	return _node("HubState")


static func _node(n: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(n) if tree else null
