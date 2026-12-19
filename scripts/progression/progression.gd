class_name Progression
extends RefCounted
## Pilot progression state: lifetime XP and level (1-30), perk ranks in the
## Neural Link tree and the last run's XP (daily jobs: JobBoard)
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
	signal sync_ranked(new_rank: int)  # C91: post-Lv30 Link Sync rank
	signal perks_changed


static var events: Events = Events.new()
static var xp: int = 0
static var perks: Dictionary = {}           # perk id -> rank
## Pre-C44 daily challenges from an old save ({"day", "list", "carry"}),
## read once by JobBoard._migrate and then cleared.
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
	data()  # the first load clears the cache, so it can't happen while filling it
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
	var sync_before := LinkSync.rank()
	xp += amount
	lifetime["xp_banked"] = int(lifetime.get("xp_banked", 0)) + amount
	events.xp_changed.emit(xp)
	var after := level()
	for lv in range(before + 1, after + 1):
		events.leveled_up.emit(lv)
		if toasts_enabled and not ToastGate.is_held():  # end of a raid: LevelUpScreen shows it
			LevelToast.show_level(lv)
	# C91: past Lv30 the same XP climbs Link Sync ranks. Several ranks from one
	# award get one toast (the last), so a huge award can't flood the screen.
	var sync_after := LinkSync.rank()
	for r in range(sync_before + 1, sync_after + 1):
		events.sync_ranked.emit(r)
	if sync_after > sync_before and toasts_enabled:
		LevelToast.show_sync(sync_after, sync_after - sync_before)
	return after - before


# ------------------------------------------------------------------ perks
static func rank(id: String) -> int:
	return int(perks.get(id, 0))


## One point per level after the first, plus bonus points from
## level_rewards (C43) and capped Link Sync points past Lv30 (C91).
static func points_total() -> int:
	return level() - 1 + LevelRewards.bonus_points(level()) + LinkSync.bonus_points()


## Pilot title worn: the one picked on the Milestones page (C89), else a
## Link Sync title past Lv30 (C91), else the highest level title ("" before
## Lv8). See Milestones, LinkSync and LevelRewards.
static func title() -> String:
	var worn := Milestones.equipped_title()
	if worn != "":
		return worn
	var st := LinkSync.title()
	return st if st != "" else LevelRewards.title(level())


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
	if is_keystone(id) and rank(id) <= 0 and keystones_linked().size() >= keystone_limit():
		return "Only %d keystone can be linked at a time (%s). Respec to swap." % [keystone_limit(), String(perk_def(keystones_linked()[0]).get("name", ""))]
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


# -------------------------------------------------------------- keystones
## C86: keystone perks sit at the foot of a branch and trade a big bonus for
## a drawback (data: "keystone": true, "drawback": text).
static func is_keystone(id: String) -> bool:
	return bool(perk_def(id).get("keystone", false))


static func keystone_limit() -> int:
	return int(data().get("bay_perks", {}).get("keystone_limit", 1))


## Keystones currently linked (rank > 0), in data order.
static func keystones_linked(pset: Variant = null) -> Array[String]:
	var ps: Dictionary = pset if pset is Dictionary else perks
	var out: Array[String] = []
	for d in perk_defs():
		var id := String(d["id"])
		if bool(d.get("keystone", false)) and int(ps.get(id, 0)) > 0:
			out.append(id)
	return out


## The drawback line of a keystone ("" for normal perks).
static func perk_drawback_text(id: String) -> String:
	return String(perk_def(id).get("drawback", ""))


# --------------------------------------------------------- bay perk sets
## C86: each Robot Storage bay remembers the perk set it was stored with.
## A copy of the current ranks, for saving into a bay.
static func perk_snapshot() -> Dictionary:
	return perks.duplicate()


static func relink_cost() -> int:
	return int(data().get("bay_perks", {}).get("relink_cost", 0))


static func same_perk_set(a: Dictionary, b: Dictionary) -> bool:
	for id in a:
		if int(a[id]) != int(b.get(id, 0)):
			return false
	for id in b:
		if int(b[id]) != int(a.get(id, 0)):
			return false
	return true


## Short summary of a perk set: "12 pts  ·  KEYSTONE Bulwark Core".
static func perk_set_summary(pset: Dictionary) -> String:
	var n := 0
	for id in pset:
		if not perk_def(String(id)).is_empty():
			n += int(pset[id])
	var ks := keystones_linked(pset)
	var txt := "%d perk pt%s" % [n, "" if n == 1 else "s"]
	if not ks.is_empty():
		txt += "  ·  KEYSTONE %s" % String(perk_def(ks[0]).get("name", ks[0]))
	return txt


## Re-links the Neural Link to `target` (perk id -> rank). Ranks are bought
## again in tree order under the normal rules, so a set saved at a higher
## level, or from older data, keeps what still fits and lists the rest.
## Returns {ok, changed, msg, dropped: [names], cost}.
static func apply_perk_set(target: Dictionary) -> Dictionary:
	var out := {"ok": true, "changed": false, "msg": "", "dropped": [], "cost": 0}
	if same_perk_set(target, perks):
		return out
	var cost := relink_cost()
	if cost > 0:
		var hs := _hub_state()
		if hs == null or not bool(hs.call("change", "credits", -cost, "pilot_relink")):
			out["ok"] = false
			out["msg"] = "Re-linking that bay's perks costs %d Credits." % cost
			return out
		out["cost"] = cost
	perks = {}
	var progress := true
	while progress:
		progress = false
		for d in perk_defs():
			var id := String(d["id"])
			if rank(id) < int(target.get(id, 0)) and can_buy(id) == "":
				perks[id] = rank(id) + 1
				progress = true
	var dropped: Array = []
	for id in target:
		var want := int(target[id])
		if want > rank(String(id)) and not perk_def(String(id)).is_empty():
			dropped.append("%s %d/%d" % [String(perk_def(String(id)).get("name", id)), rank(String(id)), want])
	out["dropped"] = dropped
	out["changed"] = true
	out["msg"] = "Neural Link re-linked: %s" % perk_set_summary(perks)
	if not dropped.is_empty():
		out["msg"] += ". Couldn't fit: %s" % ", ".join(dropped)
	events.perks_changed.emit()
	_save()
	return out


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


# ------------------------------------------------------------------- jobs
## Day string for anything that rolls daily (the Job Board has its own).
static func today() -> String:
	return today_override if today_override != "" else Time.get_date_string_from_system()


# ------------------------------------------------------------------ saving
static func reset() -> void:
	xp = 0
	perks = {}
	challenges = {}
	lifetime = {}
	last_debrief = {}
	Milestones.reset()  # C89
	events.perks_changed.emit()
	events.xp_changed.emit(xp)


static func to_dict() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"xp": xp,
		"perks": perks,
		"challenges": challenges,  # pre-C44 saves only; {} once JobBoard migrated it
		"lifetime": lifetime,
		"last_debrief": last_debrief,
		"milestones": Milestones.to_dict(),  # C89: tiers reached + worn title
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
	# Pre-C44 daily challenges: kept as-is until JobBoard migrates them.
	var c: Variant = d.get("challenges", {})
	challenges = c if c is Dictionary else {}
	var lt: Variant = d.get("lifetime", {})
	lifetime = lt if lt is Dictionary else {}
	var ld: Variant = d.get("last_debrief", {})
	last_debrief = ld if ld is Dictionary else {}
	Milestones.from_dict(d.get("milestones", {}))  # C89: older saves catch up on the next check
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
