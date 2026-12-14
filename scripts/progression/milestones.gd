class_name Milestones
extends RefCounted
## Lifetime milestones and titles (C89). Tracks and tier goals live in
## data/milestones.json: each track reads one lifetime count (see "source"
## there) and has four tiers (I bronze .. IV platinum). Reaching a tier
## grants its pilot title and shows a MilestoneToast. Titles extend the C43
## level titles (LevelRewards): any earned title can be equipped on the
## Milestones page (Pilot screen); Progression.title() shows it.
##
## Checked whenever GameState or HubState saves (both call check()), so
## counters bumped anywhere (raid kills, Ring wins, Fame, sales) are picked up
## without extra hooks. Earned tiers never go down.
##
## Persistence rides in GameState's save inside Progression.to_dict()
## ("milestones"). A save without the key (older saves) earns whatever its
## counters already reached on the next check.

const DATA_PATH := "res://data/milestones.json"
const MAX_SINGLE_TOASTS := 2

## Signal for UI refresh (Pilot screen button, Milestones page).
class Events extends RefCounted:
	signal changed


static var events: Events = Events.new()
## Track id -> highest tier reached (1..4; missing = none).
static var earned: Dictionary = {}
## Equipped title text ("" = the highest level title).
static var equipped: String = ""
## "id:tier" keys earned since the Milestones page was last opened.
static var unseen: Array = []
## Tests flip this to false: checks then wait for a save to be loaded.
static var _loaded: bool = false
static var _busy: bool = false
static var _data: Dictionary = {}
static var _index: Dictionary = {}


# ------------------------------------------------------------------ data
static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(f.get_as_text()) if f else null
		_data = parsed if parsed is Dictionary else {}
		_index = {}
		for m in _data.get("milestones", []):
			_index[String(m["id"])] = m
	return _data


static func defs() -> Array:
	return data().get("milestones", [])


static func def(id: String) -> Dictionary:
	data()
	return _index.get(id, {})


static func categories() -> Array:
	return data().get("categories", [])


static func tier_defs() -> Array:
	return data().get("tiers", [])


static func tier_count() -> int:
	return tier_defs().size()


## Tier colour (1-based tier; 0 = locked grey).
static func tier_color(t: int) -> Color:
	if t <= 0 or t > tier_count():
		return Color(0.32, 0.34, 0.38)
	var c: Array = (tier_defs()[t - 1] as Dictionary).get("color", [1, 1, 1])
	return Color(float(c[0]), float(c[1]), float(c[2]))


static func tier_name(t: int) -> String:
	if t <= 0 or t > tier_count():
		return "-"
	return String((tier_defs()[t - 1] as Dictionary).get("name", str(t)))


static func tier_metal(t: int) -> String:
	if t <= 0 or t > tier_count():
		return "Locked"
	return String((tier_defs()[t - 1] as Dictionary).get("metal", ""))


# ---------------------------------------------------------------- values
## The lifetime count a track reads (see data/milestones.json "source").
static func value(id: String) -> int:
	var src := String(def(id).get("source", ""))
	var key := src.get_slice(":", 1)
	match src.get_slice(":", 0):
		"lifetime":
			return int(Progression.lifetime.get(key, 0))
		"stat":
			var hs := _node("HubState")
			return int((hs.get("stats") as Dictionary).get(key, 0)) if hs else 0
		"hub":
			var hs := _node("HubState")
			return int(hs.get(key)) if hs else 0
		"game":
			var gs := _node("GameState")
			return int(gs.get(key)) if gs else 0
		"level":
			return Progression.level()
	return 0


static func goals(id: String) -> Array:
	return def(id).get("goals", [])


static func tier(id: String) -> int:
	return int(earned.get(id, 0))


## Tier a count reaches on a track (0 = none).
static func tier_for(id: String, v: int) -> int:
	var t := 0
	for g in goals(id):
		if v >= int(g):
			t += 1
	return t


## {tier, value, goal (next tier's, 0 when maxed), prev, ratio, maxed}.
static func progress(id: String) -> Dictionary:
	var t := tier(id)
	var v := value(id)
	var gl := goals(id)
	var maxed := t >= gl.size()
	var goal := 0 if maxed else int(gl[t])
	var prev := 0 if t == 0 else int(gl[t - 1])
	var ratio := 1.0 if maxed else clampf(float(v - prev) / maxf(1.0, goal - prev), 0.0, 1.0)
	return {"tier": t, "value": v, "goal": goal, "prev": prev, "ratio": ratio, "maxed": maxed}


## "Extract 100 times" for a tier (1-based).
static func goal_text(id: String, t: int) -> String:
	var d := def(id)
	var gl := goals(id)
	if gl.is_empty():
		return ""
	var g := int(gl[clampi(t, 1, gl.size()) - 1])
	return String(d.get("desc", "%s")) % PilotScreen._num(g)


static func title_of(id: String, t: int) -> String:
	var titles: Array = def(id).get("titles", [])
	return String(titles[t - 1]) if t >= 1 and t <= titles.size() else ""


static func earned_count() -> int:
	var n := 0
	for id in earned:
		n += int(earned[id])
	return n


static func total_count() -> int:
	var n := 0
	for d in defs():
		n += (d.get("goals", []) as Array).size()
	return n


# ---------------------------------------------------------------- checks
## Awards every tier the counters reached. Returns the new awards
## [{id, tier, title, name}]. Shows a toast (one per award, or one combined
## card for a burst) when Progression.toasts_enabled, and saves the GameState
## when `save` (GameState.save_game passes false: it is saving already).
static func check(save: bool = true) -> Array:
	var got: Array = []
	if not _loaded or _busy:
		return got
	_busy = true
	for d in defs():
		var id := String(d["id"])
		var t := tier_for(id, value(id))
		var had := tier(id)
		if t > had:
			earned[id] = t
			for nt in range(had + 1, t + 1):
				got.append({"id": id, "tier": nt, "title": title_of(id, nt), "name": String(d.get("name", id))})
				unseen.append("%s:%d" % [id, nt])
	if not got.is_empty():
		# A first title: wear it straight away (later ones wait for the page).
		if equipped == "" and LevelRewards.title(Progression.level()) == "":
			equipped = String(got[0]["title"])
		if Progression.toasts_enabled:
			if got.size() <= MAX_SINGLE_TOASTS:
				for a in got:
					MilestoneToast.show_awards([a])
			else:
				MilestoneToast.show_awards(got)
		if save:
			var gs := _node("GameState")
			if gs:
				gs.call("save_game")
		events.changed.emit()
	_busy = false
	return got


# ---------------------------------------------------------------- titles
## Every title earned so far, level titles first:
## [{title, kind ("level"/"milestone"), level or id+tier}].
static func titles() -> Array:
	var out: Array = []
	var lv := Progression.level()
	for r in Progression.data().get("level_rewards", []):
		if String(r.get("kind", "")) == "title" and int(r.get("level", 0)) <= lv:
			out.append({"title": String(r.get("name", "")), "kind": "level", "level": int(r.get("level", 0)), "tier": 0})
	for d in defs():
		var id := String(d["id"])
		for t in range(1, tier(id) + 1):
			out.append({"title": title_of(id, t), "kind": "milestone", "id": id, "tier": t})
	return out


static func has_title(t: String) -> bool:
	for e in titles():
		if String(e["title"]) == t:
			return true
	return false


## Wears an earned title ("" = back to the level title). Returns false if
## the title isn't earned.
static func equip(t: String) -> bool:
	if t != "" and not has_title(t):
		return false
	equipped = t
	events.changed.emit()
	Progression.events.perks_changed.emit()  # pilot screens redraw the callsign line
	var gs := _node("GameState")
	if gs:
		gs.call("save_game")
	return true


## The worn title if it is still earned, else "".
static func equipped_title() -> String:
	if equipped != "" and has_title(equipped):
		return equipped
	return ""


static func mark_seen() -> void:
	unseen = []


# ---------------------------------------------------------------- saving
static func reset() -> void:
	earned = {}
	equipped = ""
	unseen = []
	_loaded = true
	events.changed.emit()


static func to_dict() -> Dictionary:
	return {"earned": earned, "title": equipped, "unseen": unseen}


static func from_dict(d: Variant) -> void:
	reset()
	if not (d is Dictionary):
		return
	var e: Variant = d.get("earned", {})
	if e is Dictionary:
		for id in e:
			if not def(String(id)).is_empty():
				earned[String(id)] = clampi(int(e[id]), 0, goals(String(id)).size())
	equipped = String(d.get("title", ""))
	var u: Variant = d.get("unseen", [])
	if u is Array:
		unseen = u.duplicate()
	events.changed.emit()


static func _node(n: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(n) if tree else null
