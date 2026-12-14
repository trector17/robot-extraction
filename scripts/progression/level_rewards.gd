class_name LevelRewards
extends RefCounted
## One unlock track for pilot levels (C43). Merges three sources so every
## level from 5 to 30 has something to aim at:
##   - home station levels (data/home/home_base.json: each levels[] entry's
##     "level"; the home lot itself at unlock_level),
##   - paint finishes and emblems locked by {"level": n}
##     (scripts/custom/robot_paint.gd FINISHES / EMBLEMS),
##   - pilot titles and bonus perk points (data/progression.json
##     "level_rewards").
## Each reward is {level, kind, name, desc}; kind is one of home, station,
## finish, emblem, title, perk_point. Shown on the Neural Link screen, the
## level-up card, the run debrief and the NEXT UNLOCK line.

const Paint := preload("res://scripts/custom/robot_paint.gd")
const KIND_TAGS := {"home": "HOME", "station": "STATION", "finish": "PAINT", "emblem": "DECAL",
	"title": "TITLE", "perk_point": "PERK"}


## Every reward, sorted by level (stable within a level: stations, paint,
## titles, perk points).
static func all() -> Array:
	var out: Array = []
	if not HomeBase.is_unlocked():
		out.append({"level": HomeBase.unlock_level(), "kind": "home", "name": "Home lot",
			"desc": "Buy a base at the Plaza pipe station"})
	var lot := HomeBase.unlock_level()
	for id in HomeBase.station_ids():
		var def := HomeBase.station_def(id)
		var levels: Array = def.get("levels", [])
		for i in levels.size():
			var ld: Dictionary = levels[i]
			var need := int(ld.get("level", 0))
			if need <= lot and i == 0:
				continue  # built with the lot or buildable the moment it's bought
			var nm := String(def.get("name", id))
			var mark := String(ld.get("name", ""))
			if mark != "":
				nm += (" " if mark.begins_with("Mk") else ": ") + mark
			out.append({"level": need, "kind": "station", "name": nm,
				"desc": String(ld.get("desc", def.get("desc", "")))})
	for id in Paint.FINISH_ORDER:
		var f: Dictionary = Paint.FINISHES[id]
		var req: Dictionary = f.get("unlock", {})
		if req.has("level"):
			out.append({"level": int(req["level"]), "kind": "finish", "name": "%s paint finish" % String(f["name"]),
				"desc": "New finish in the mech bay paint shop"})
	for id in Paint.EMBLEM_ORDER:
		var e: Dictionary = Paint.EMBLEMS[id]
		var req: Dictionary = e.get("unlock", {})
		if req.has("level"):
			out.append({"level": int(req["level"]), "kind": "emblem", "name": "%s decal" % String(e["name"]),
				"desc": "New emblem in the mech bay paint shop"})
	for r in Progression.data().get("level_rewards", []):
		var kind := String(r.get("kind", ""))
		var desc := String(r.get("desc", ""))
		if desc == "":
			desc = "Shown with your callsign" if kind == "title" else ("+1 extra point for the Neural Link" if kind == "perk_point" else "")
		out.append({"level": int(r.get("level", 0)), "kind": kind,
			"name": ("Title: \"%s\"" % String(r.get("name", ""))) if kind == "title" else String(r.get("name", "")), "desc": desc,
			"title": String(r.get("name", "")) if kind == "title" else ""})
	var order := ["home", "station", "finish", "emblem", "title", "perk_point"]
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["level"]) != int(b["level"]):
			return int(a["level"]) < int(b["level"])
		return order.find(String(a["kind"])) < order.find(String(b["kind"])))
	return out


## Rewards that open exactly at `level`.
static func at(level: int) -> Array:
	return all().filter(func(r: Dictionary) -> bool: return int(r["level"]) == level)


## The next `n` rewards above `level` (several can share a level).
static func upcoming(level: int, n: int = 3) -> Array:
	var out: Array = []
	for r in all():
		if int(r["level"]) > level:
			out.append(r)
			if out.size() >= n:
				break
	return out


## Bonus perk points earned up to `level` (on top of one per level).
static func bonus_points(level: int) -> int:
	var n := 0
	for r in Progression.data().get("level_rewards", []):
		if String(r.get("kind", "")) == "perk_point" and int(r.get("level", 0)) <= level:
			n += int(r.get("points", 1))
	return n


## Highest pilot title earned by `level` ("" before the first one).
static func title(level: int = -1) -> String:
	if level < 0:
		level = Progression.level()
	var best := ""
	var best_lv := -1
	for r in Progression.data().get("level_rewards", []):
		if String(r.get("kind", "")) == "title" and int(r.get("level", 0)) <= level and int(r.get("level", 0)) > best_lv:
			best_lv = int(r.get("level", 0))
			best = String(r.get("name", ""))
	return best


## "Lv 18  Repair Dock Mk II" style one-liner.
static func line(r: Dictionary) -> String:
	return "Lv %d  %s" % [int(r["level"]), String(r["name"])]


static func tag(r: Dictionary) -> String:
	return String(KIND_TAGS.get(String(r.get("kind", "")), "UNLOCK"))


## Perk points a level-up to `level` grants (1 + any bonus point at it).
static func points_at(level: int) -> int:
	return 1 + bonus_points(level) - bonus_points(level - 1)
