class_name Missions
extends RefCounted
## Mission chains: the reason to go to every map. Distinct from the daily
## Job Board (JobBoard, small chores): hand-written story chains per map
## (data/missions.json), 3-5 missions each, played in order. A mission is a
## list of steps done in order in raids on its map (reach / scan a named
## place, recover an item and extract with it, destroy a named elite, plant
## a beacon, survive in the Red Yard or a hot spot). Rewards are Credits,
## Fame and XP plus things only missions give: blueprints, unique tags
## (saved on the profile for future cosmetics and keys) and ACCESS CODES
## that open the next map early (MapAccess.requirements_met hook).
##
## Tracked missions (max_tracked, 3) are the ones the raid plays:
## MissionRun (scripts/missions/mission_run.gd) spawns their current step
## in DeployWorld, MissionTracker shows them on the HUD, the Missions screen
## (scripts/missions/missions_screen.gd) picks them.
##
## State: HubState.flags["missions"] (old saves simply have none):
##   {"v": 2, "progress": {mission_id: {"step": i, "t": seconds}},
##    "tracked": [ids], "done": [ids], "paid": [ids],
##    "tags": [unique tag ids], "codes": [map ids]}
## "t" is the banked time of a survive step. Rewards are paid by pay_pending
## (end of a run, or opening the screen), never mid-raid.

const DATA_PATH := "res://data/missions.json"
const KINDS: Array[String] = ["reach", "scan", "recover", "extract", "destroy", "plant", "survive"]
const REWARD_KINDS: Array[String] = ["credits", "fame", "xp", "blueprint", "part", "unique_tag", "access_code"]
const STYLES: Array[String] = ["town", "containers", "scrapheap", "factory"]
const STATE_VERSION := 2

static var _data: Dictionary = {}
static var _index: Dictionary = {}     # mission id -> {"chain": chain dict, "i": index}
static var _mem: Dictionary = {}       # state when there is no HubState (bare tests)


# ------------------------------------------------------------------ data
static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(f.get_as_text()) if f else null
		_data = parsed if parsed is Dictionary else {}
		_index.clear()
		for ch in chains():
			var ms: Array = (ch as Dictionary).get("missions", [])
			for i in ms.size():
				_index[String(ms[i]["id"])] = {"chain": ch, "i": i}
	return _data


static func chains() -> Array:
	return data().get("chains", [])


static func max_tracked() -> int:
	return int(data().get("max_tracked", 3))


static func chain(id: String) -> Dictionary:
	for ch in chains():
		if String(ch["id"]) == id:
			return ch
	return {}


static func chains_for_map(map_id: String) -> Array:
	return chains().filter(func(ch: Dictionary) -> bool: return String(ch.get("map", "")) == map_id)


static func mission(id: String) -> Dictionary:
	data()
	var e: Variant = _index.get(id)
	if not (e is Dictionary):
		return {}
	return ((e["chain"] as Dictionary)["missions"] as Array)[int(e["i"])]


static func chain_of(id: String) -> Dictionary:
	data()
	var e: Variant = _index.get(id)
	return (e["chain"] as Dictionary) if e is Dictionary else {}


static func map_of(id: String) -> String:
	return String(chain_of(id).get("map", ""))


static func all_ids() -> Array:
	data()
	var out: Array = []
	for ch in chains():
		for m in (ch as Dictionary).get("missions", []):
			out.append(String(m["id"]))
	return out


static func steps(id: String) -> Array:
	return mission(id).get("steps", [])


# ------------------------------------------------------------------ maps
## Every map with missions or in maps.json, in ladder order. Maps that only
## missions.json knows (new maps still being built) sort by their "order".
static func map_ids() -> Array:
	var ids: Array = MapDB.map_ids().duplicate()
	var extra: Array = []
	for ch in chains():
		var m := String(ch.get("map", ""))
		if m != "" and not ids.has(m) and not extra.has(m):
			extra.append(m)
	extra.sort_custom(func(a: String, b: String) -> bool: return _map_order(a) < _map_order(b))
	return ids + extra


static func _map_order(map_id: String) -> int:
	var m := MapDB.get_map(map_id)
	if not m.is_empty():
		return int(m.get("order", 0))
	return int((data().get("maps", {}) as Dictionary).get(map_id, {}).get("order", 99))


static func map_known(map_id: String) -> bool:
	return not MapDB.get_map(map_id).is_empty()


static func map_name(map_id: String) -> String:
	var m := MapDB.get_map(map_id)
	if not m.is_empty():
		return String(m.get("name", map_id.capitalize()))
	return String((data().get("maps", {}) as Dictionary).get(map_id, {}).get("name", map_id.capitalize()))


static func map_open(map_id: String) -> bool:
	if not map_known(map_id):
		return false
	var gs := _node("GameState")
	return bool(gs.call("map_unlocked", map_id)) if gs else MapAccess.requirements_met(map_id)


## Why a map can't be raided yet ("" = it can).
static func map_lock_text(map_id: String) -> String:
	if not map_known(map_id):
		var how := code_source(map_id)
		return "Not charted yet." + ("" if how == "" else " Access codes: %s." % how)
	if map_open(map_id):
		return ""
	var t := MapAccess.lock_text(map_id)
	var how2 := code_source(map_id)
	if how2 != "":
		t += "  Or: access codes from \"%s\"." % how2
	return t


## Title of the mission whose reward is this map's access codes ("" if none).
static func code_source(map_id: String) -> String:
	for id in all_ids():
		for r in mission(String(id)).get("rewards", []):
			if String(r.get("kind", "")) == "access_code" and String(r.get("map", "")) == map_id:
				return "%s · %s" % [map_name(map_of(String(id))), String(mission(String(id)).get("title", id))]
	return ""


# ----------------------------------------------------------------- state
static func state() -> Dictionary:
	var hs := _node("HubState")
	var st: Variant
	if hs:
		var flags: Dictionary = hs.get("flags")
		if not (flags.get("missions") is Dictionary):
			flags["missions"] = {}
		st = flags["missions"]
	else:
		st = _mem
	var d: Dictionary = st
	var old_v := int(d.get("v", STATE_VERSION))
	d["v"] = STATE_VERSION
	if not (d.get("progress") is Dictionary):
		d["progress"] = {}
	if old_v < 2:
		_migrate_v2(d)
	for k: String in ["tracked", "done", "paid", "tags", "codes"]:
		if not (d.get(k) is Array):
			d[k] = []
	return d


## v2 (PR 264): "The Deep Foreman" (uw_hn_3) swapped its steps so one raid can finish it (plant in the
## Outer Yard, then the Red Yard kill). A save that had already killed the Foreman sat at step 1 of the
## old order (beacon still to plant); that index now means the beacon is down and the kill is left, so
## it would skip the beacon. Send those saves back to the start of the new order instead.
static func _migrate_v2(d: Dictionary) -> void:
	var prog: Dictionary = d["progress"]
	var p: Variant = prog.get("uw_hn_3")
	if p is Dictionary and int(p.get("step", 0)) == 1 and not (d.get("done") is Array and (d["done"] as Array).has("uw_hn_3")):
		p["step"] = 0
		p["t"] = 0.0
		p["banked"] = 0


static func reset_state() -> void:
	var st := state()
	for k in st.keys():
		st.erase(k)
	state()


static func is_done(id: String) -> bool:
	return (state()["done"] as Array).has(id)


static func tracked() -> Array:
	# Drop ids that no longer exist (data edits) or are done.
	var t: Array = state()["tracked"]
	for id in t.duplicate():
		if mission(String(id)).is_empty() or is_done(String(id)):
			t.erase(id)
	return t


static func is_tracked(id: String) -> bool:
	return tracked().has(id)


static func tracked_on(map_id: String) -> Array:
	return tracked().filter(func(id: Variant) -> bool: return map_of(String(id)) == map_id)


static func step_index(id: String) -> int:
	var p: Variant = (state()["progress"] as Dictionary).get(id)
	return clampi(int(p.get("step", 0)), 0, steps(id).size()) if p is Dictionary else 0


static func set_step(id: String, i: int) -> void:
	var prog: Dictionary = state()["progress"]
	if not (prog.get(id) is Dictionary):
		prog[id] = {}
	prog[id]["step"] = clampi(i, 0, steps(id).size())
	prog[id]["t"] = 0.0


## Steps before this index were carried out of a raid (extracted with the
## recovered item), so a later raid never sends the mission back to them.
static func banked_step(id: String) -> int:
	var p: Variant = (state()["progress"] as Dictionary).get(id)
	return int(p.get("banked", 0)) if p is Dictionary else 0


static func bank_steps(id: String) -> void:
	var prog: Dictionary = state()["progress"]
	if not (prog.get(id) is Dictionary):
		prog[id] = {"step": 0, "t": 0.0}
	prog[id]["banked"] = step_index(id)


static func current_step(id: String) -> Dictionary:
	var s := steps(id)
	var i := step_index(id)
	return s[i] if i < s.size() else {}


## Banked seconds of the current survive step.
static func step_time(id: String) -> float:
	var p: Variant = (state()["progress"] as Dictionary).get(id)
	return float(p.get("t", 0.0)) if p is Dictionary else 0.0


static func add_step_time(id: String, secs: float) -> void:
	var prog: Dictionary = state()["progress"]
	if not (prog.get(id) is Dictionary):
		prog[id] = {"step": 0, "t": 0.0}
	prog[id]["t"] = float(prog[id].get("t", 0.0)) + secs


## Why a mission can't be played yet ("" = it can, or it's done).
static func lock_reason(id: String) -> String:
	var m := mission(id)
	if m.is_empty():
		return "Unknown mission."
	if is_done(id):
		return ""
	var ch := chain_of(id)
	var map_id := String(ch.get("map", ""))
	if not map_known(map_id):
		return "%s isn't charted yet." % map_name(map_id)
	if not map_open(map_id):
		return "Unlock %s first." % map_name(map_id)
	var lv := int(ch.get("min_level", 0))
	if lv > 1 and Progression.level() < lv:
		return "Needs pilot Lv %d." % lv
	var req := String(ch.get("requires", ""))
	if req != "" and not is_done(req):
		return "Finish \"%s\" first." % String(mission(req).get("title", req))
	var e: Dictionary = _index[id]
	if int(e["i"]) > 0:
		var prev := String(((e["chain"] as Dictionary)["missions"] as Array)[int(e["i"]) - 1]["id"])
		if not is_done(prev):
			return "Finish \"%s\" first." % String(mission(prev).get("title", prev))
	return ""


## "locked" | "available" | "active" (tracked) | "done".
static func status(id: String) -> String:
	if is_done(id):
		return "done"
	if lock_reason(id) != "":
		return "locked"
	return "active" if is_tracked(id) else "available"


static func chain_done(chain_id: String) -> bool:
	for m in chain(chain_id).get("missions", []):
		if not is_done(String(m["id"])):
			return false
	return true


## Missions done / total for a map (for the maps list).
static func map_progress(map_id: String) -> Vector2i:
	var done := 0
	var total := 0
	for ch in chains_for_map(map_id):
		for m in (ch as Dictionary).get("missions", []):
			total += 1
			if is_done(String(m["id"])):
				done += 1
	return Vector2i(done, total)


# -------------------------------------------------------------- tracking
## Why this mission can't be tracked ("" = it can).
static func track_block(id: String) -> String:
	match status(id):
		"done": return "Already done."
		"active": return "Already tracked."
		"locked": return lock_reason(id)
	if tracked().size() >= max_tracked():
		return "You track %d missions already. Untrack one first." % max_tracked()
	return ""


static func track(id: String) -> bool:
	if track_block(id) != "":
		return false
	tracked().append(id)
	if not (state()["progress"] as Dictionary).has(id):
		set_step(id, 0)
	_save()
	return true


## Stops tracking; progress so far is kept.
static func untrack(id: String) -> bool:
	if not is_tracked(id):
		return false
	tracked().erase(id)
	_save()
	return true


## Finishes the current step. Returns true when that finished the mission
## (it is then done, untracked and waits for pay_pending).
static func advance(id: String) -> bool:
	if is_done(id) or mission(id).is_empty():
		return false
	var i := step_index(id) + 1
	set_step(id, i)
	if i >= steps(id).size():
		(state()["done"] as Array).append(id)
		tracked().erase(id)
		_save()
		return true
	_save()
	return false


# --------------------------------------------------------------- rewards
static func has_access_code(map_id: String) -> bool:
	return (state()["codes"] as Array).has(map_id)


static func tags() -> Array:
	return state()["tags"]


static func has_tag(tag: String) -> bool:
	return tags().has(tag)


## Done missions whose rewards haven't been paid.
static func unpaid() -> Array:
	var paid: Array = state()["paid"]
	return (state()["done"] as Array).filter(func(id: Variant) -> bool: return not paid.has(id))


## Pays every finished, unpaid mission. Returns one line per mission
## ("Black Box: 400 Cr + 400 XP ..."). Call outside a raid.
static func pay_pending() -> Array[String]:
	var out: Array[String] = []
	var ids := unpaid()
	if ids.is_empty():
		return out
	for id in ids:
		out.append("%s: %s" % [String(mission(String(id)).get("title", id)), pay(String(id))])
	_save()
	var gs := _node("GameState")
	if gs:
		gs.call("save_game")  # XP, blueprints and parts live in the GameState save
	return out


## Pays one mission's rewards (once). Returns the reward text.
static func pay(id: String) -> String:
	var st := state()
	if (st["paid"] as Array).has(id):
		return ""
	(st["paid"] as Array).append(id)
	var hs := _node("HubState")
	var gs := _node("GameState")
	for r in mission(id).get("rewards", []):
		var amt := int(r.get("amount", 0))
		match String(r.get("kind", "")):
			"credits":
				if hs and amt > 0:
					hs.call("change", "credits", amt, "mission")
			"fame":
				if hs and amt > 0:
					hs.call("change", "fame", amt, "mission")
			"xp":
				if amt > 0:
					Progression.award_xp(amt)
			"blueprint":
				if gs and not PartDB.get_part(String(r.get("id", ""))).is_empty():
					Blueprints.learn(String(r["id"]))
			"part":
				if gs and not PartDB.get_part(String(r.get("id", ""))).is_empty():
					gs.call("add_part", String(r["id"]))
			"unique_tag":
				if not (st["tags"] as Array).has(String(r.get("id", ""))):
					(st["tags"] as Array).append(String(r.get("id", "")))
			"access_code":
				if not (st["codes"] as Array).has(String(r.get("map", ""))):
					(st["codes"] as Array).append(String(r.get("map", "")))
	if hs:
		hs.call("bump_stat", "missions_done")
	return reward_text(mission(id))


static func reward_parts(m: Dictionary) -> Array[String]:
	var parts: Array[String] = []
	for r in m.get("rewards", []):
		parts.append(reward_line(r))
	return parts


static func reward_text(m: Dictionary) -> String:
	return " + ".join(reward_parts(m))


static func reward_line(r: Dictionary) -> String:
	var amt := int(r.get("amount", 0))
	match String(r.get("kind", "")):
		"credits": return "%d Cr" % amt
		"fame": return "%d Fame" % amt
		"xp": return "%d XP" % amt
		"blueprint": return "Blueprint: %s" % PartDB.part_name(String(r.get("id", "")))
		"part": return "Part: %s" % PartDB.part_name(String(r.get("id", "")))
		"unique_tag": return "Unique: %s" % String(r.get("name", r.get("id", "")))
		"access_code": return "Access codes: %s" % map_name(String(r.get("map", "")))
	return String(r.get("kind", "?"))


# ------------------------------------------------------------------ text
## Player-facing text for a step, with the resolved place name if known.
static func step_text(s: Dictionary, place: String = "") -> String:
	if s.has("text"):
		return String(s["text"])
	var where := place if place != "" else place_hint(s)
	match String(s.get("kind", "")):
		"reach": return "Reach %s" % where
		"scan": return "Scan %s (%ds)" % [where, int(s.get("seconds", 6))]
		"recover": return "Recover the %s in %s" % [String(s.get("item", "cargo")), where]
		"extract":
			return "Extract from a Red Yard lift" if String(s.get("zone", "")) == "red" else "Extract with it"
		"destroy": return "Destroy %s near %s" % [String(s.get("target", "the target")), where]
		"plant": return "Plant a beacon at %s" % where
		"survive":
			var secs := int(s.get("seconds", 60))
			var area := "the Red Yard" if String(s.get("where", "")) == "red" else where
			return "Hold out %d:%02d in %s" % [secs / 60, secs % 60, area]
	return "?"


## Best-guess place name from a step's specs, before a raid resolves it.
static func place_hint(s: Dictionary) -> String:
	if s.has("name"):
		return String(s["name"])
	for spec in s.get("at", []):
		var sp := String(spec)
		if sp.begins_with("district:") or sp.begins_with("landmark:"):
			return sp.get_slice(":", 1)
		if sp == "red":
			return "the Red Yard"
		if sp.begins_with("style:"):
			return "a %s district" % MissionPlaces.STYLE_WORDS.get(sp.get_slice(":", 1).get_slice("@", 0), "far")
	return "the far side of the map"


# ------------------------------------------------------------ validation
## Data errors (empty = fine). The test runs this.
static func validate() -> Array[String]:
	var errs: Array[String] = []
	var ids := {}
	var chain_ids := {}
	for ch in chains():
		var cid := String(ch.get("id", ""))
		if chain_ids.has(cid):
			errs.append("duplicate chain id %s" % cid)
		chain_ids[cid] = true
		var ms: Array = ch.get("missions", [])
		if ms.size() < 3 or ms.size() > 5:
			errs.append("%s has %d missions (3-5)" % [cid, ms.size()])
		if String(ch.get("requires", "")) != "" and mission(String(ch["requires"])).is_empty():
			errs.append("%s requires unknown mission %s" % [cid, ch["requires"]])
		for ci in ms.size():
			var m: Dictionary = ms[ci]
			var mid := String(m.get("id", ""))
			if ids.has(mid):
				errs.append("duplicate mission id %s" % mid)
			ids[mid] = true
			for k in ["title", "story"]:
				if String(m.get(k, "")) == "":
					errs.append("%s has no %s" % [mid, k])
			var st: Array = m.get("steps", [])
			if st.size() < 2:
				errs.append("%s has fewer than 2 steps" % mid)
			var holding := false
			for s in st:
				var k := String(s.get("kind", ""))
				if not KINDS.has(k):
					errs.append("%s: unknown step kind %s" % [mid, k])
				if k in ["reach", "scan", "recover", "destroy", "plant"] and (s.get("at", []) as Array).is_empty():
					errs.append("%s: %s step has no place" % [mid, k])
				if k == "survive" and String(s.get("where", "")) != "red" and (s.get("at", []) as Array).is_empty():
					errs.append("%s: survive step has no where/at" % mid)
				if k == "destroy" and not PartDB.enemy_types.has(String(s.get("type", "brute"))):
					errs.append("%s: unknown enemy type %s" % [mid, s.get("type")])
				for spec in s.get("at", []):
					if not MissionPlaces.spec_ok(String(spec)):
						errs.append("%s: bad place spec %s" % [mid, spec])
				if k == "recover":
					holding = true
				elif k == "extract":
					holding = false
			if holding:
				errs.append("%s: a recover step is not followed by an extract" % mid)
			errs.append_array(_zone_order_errors(mid, st, ci == 0 and String(ch.get("requires", "")) == ""))
			if (m.get("rewards", []) as Array).is_empty():
				errs.append("%s has no rewards" % mid)
			for r in m.get("rewards", []):
				var rk := String(r.get("kind", ""))
				if not REWARD_KINDS.has(rk):
					errs.append("%s: unknown reward kind %s" % [mid, rk])
				if rk in ["blueprint", "part"] and PartDB.get_part(String(r.get("id", ""))).is_empty():
					errs.append("%s: reward part %s does not exist" % [mid, r.get("id")])
				if rk == "access_code" and String(r.get("map", "")) == "":
					errs.append("%s: access_code without a map" % mid)
	return errs


## Where a step is placed, read from its place specs without building a world:
## "red", "outer", or "" when the specs don't say (a bare style: / landmark~).
static func step_zone_hint(s: Dictionary) -> String:
	var k := String(s.get("kind", ""))
	if k == "extract":
		return ""
	if k == "survive" and String(s.get("where", "")) == "red":
		return "red"
	var ats: Array = s.get("at", [])
	if ats.is_empty():
		return ""
	var first := String(ats[0])
	if first == "red" or first.ends_with("@red"):
		return "red"
	if first == "far" or first.ends_with("@outer"):
		return "outer"
	return ""


## Red Yard entry is one way (AGENTS.md section 9), so a mission must not
## ask for an Outer Yard step after a Red Yard step in the same raid, and a
## chain's opening mission (nothing required first) must stay in the Outer
## Yard, with every spec zone-qualified so it can never land in the Red Yard.
static func _zone_order_errors(mid: String, st: Array, entry: bool) -> Array[String]:
	var errs: Array[String] = []
	var in_red := false
	for i in st.size():
		var s: Dictionary = st[i]
		var z := step_zone_hint(s)
		if z == "outer" and in_red:
			errs.append("%s: step %d is in the Outer Yard after a Red Yard step (the Red Yard is one way)" % [mid, i + 1])
		if z == "red":
			in_red = true
		if entry:
			if z == "red" or String(s.get("zone", "")) == "red":
				errs.append("%s: an opening mission must not go into the Red Yard (step %d)" % [mid, i + 1])
			for spec in s.get("at", []):
				var sp := String(spec)
				if (sp.begins_with("style:") or sp.begins_with("landmark~")) and not sp.ends_with("@outer"):
					errs.append("%s: step %d spec %s must end in @outer in an opening mission" % [mid, i + 1, sp])
	return errs


# --------------------------------------------------------------- helpers
static func _save() -> void:
	var hs := _node("HubState")
	if hs:
		hs.call("save_game")


static func _node(n: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(n) if tree else null
