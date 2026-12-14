class_name Trophies
extends RefCounted
## Trophies and the Hall of Fame (C88 / H32): pure rules over stats the game
## already keeps. The home trophy wall (HomeTrophyWall) and the Plaza Hall
## of Fame (modules/hall_of_fame.gd) only draw what this returns.
## Tuning: data/hub/trophies.json.
##
##   Trophies.list()          -> every trophy slot, earned or not
##   Trophies.belts()         -> Ring belts you have won (C94 save, read only)
##   Trophies.posters()       -> retired nemeses (NemesisRoster)
##   Trophies.note_extract()  -> GameState.finish_run: first part per rare tier
##   Trophies.fame_rows() / ring_rows() / top() -> Hall of Fame boards
##
## The only thing saved here is HubState.flags.trophies.rare {tier: part id}
## (the first part of each rare tier you brought home), because no other
## save remembers what you extracted.

const DATA_PATH := "res://data/hub/trophies.json"
const MAPS_PATH := "res://data/maps.json"

static var _data: Dictionary = {}
static var _maps: Array = []


static func data() -> Dictionary:
	if _data.is_empty():
		_data = _read(DATA_PATH)
		if _data.is_empty():
			push_error("Trophies: cannot read %s" % DATA_PATH)
			_data = {"_missing": true}
	return _data


static func _read(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
	return d if d is Dictionary else {}


## Map ids in play order (data/maps.json "order").
static func map_ids() -> Array:
	if _maps.is_empty():
		var maps: Dictionary = _read(MAPS_PATH).get("maps", {})
		var ids: Array = maps.keys()
		ids.sort_custom(func(a: String, b: String) -> bool:
			return int((maps[a] as Dictionary).get("order", 0)) < int((maps[b] as Dictionary).get("order", 0)))
		for id in ids:
			_maps.append({"id": String(id), "name": String((maps[id] as Dictionary).get("name", id))})
	return _maps


static func metals() -> Array:
	return data().get("metals", [])


static func metal_color(metal: int) -> Color:
	var m: Array = metals()
	if metal < 0 or metal >= m.size():
		return Color(0.3, 0.3, 0.32)
	var c: Array = (m[metal] as Dictionary).get("color", [0.6, 0.6, 0.6])
	return Color(float(c[0]), float(c[1]), float(c[2]))


static func metal_family(metal: int) -> String:
	var m: Array = metals()
	return String((m[metal] as Dictionary).get("family", "steel")) if metal >= 0 and metal < m.size() else "steel"


static func metal_name(metal: int) -> String:
	var m: Array = metals()
	return String((m[metal] as Dictionary).get("name", "")) if metal >= 0 and metal < m.size() else "Locked"


## -1 = not earned, else the index of the highest tier reached (0 bronze,
## 1 silver, 2 gold).
static func metal_for(value: int, tiers: Array) -> int:
	var best := -1
	for i in tiers.size():
		if value >= int(tiers[i]):
			best = i
	return best


# ================================================================ sources
static func _hs() -> Node:
	var ml := Engine.get_main_loop() as SceneTree
	return ml.root.get_node_or_null("HubState") if ml else null


static func stat(key: String) -> int:
	var hs := _hs()
	return int((hs.get("stats") as Dictionary).get(key, 0)) if hs else 0


static func _flags() -> Dictionary:
	var hs := _hs()
	return hs.get("flags") if hs else {}


static func nemesis_kills() -> int:
	var n := 0
	for p in NemesisRoster.pilots:
		n += int((p as Dictionary).get("defeats", 0))
	return n


static func _rare_save() -> Dictionary:
	var f := _flags()
	if not (f.get("trophies") is Dictionary):
		f["trophies"] = {}
	var t: Dictionary = f["trophies"]
	if not (t.get("rare") is Dictionary):
		t["rare"] = {}
	var rare: Dictionary = t["rare"]
	if not bool(t.get("rare_backfilled", false)):
		# One-time migration: saves from before C88 back-fill each rare tier
		# from the best such part you own. After this only real extracts
		# (note_extract) fill a pedestal, so buying a part never awards it.
		t["rare_backfilled"] = true
		for tier in _rare_tiers():
			if rare.has(str(tier)):
				continue
			for inst in GameState.inventory:
				var id := String((inst as Dictionary).get("id", ""))
				if part_tier(id) == tier and not PartDB.get_part(id).is_empty():
					rare[str(tier)] = id
					break
	return rare


static func part_tier(id: String) -> int:
	return int(PartDB.get_part(id).get("tier", 1))


## Called on a successful extract with the run's cargo (ids or instances):
## remembers the first part of each rare tier you brought home.
static func note_extract(cargo_parts: Array) -> void:
	var rare := _rare_save()
	var tiers := _rare_tiers()
	for part in cargo_parts:
		var id := String(part.get("id", "")) if part is Dictionary else String(part)
		var t := part_tier(id)
		if id != "" and tiers.has(t) and not rare.has(str(t)):
			rare[str(t)] = id


static func _rare_tiers() -> Array:
	var out: Array = []
	for d in data().get("trophies", []):
		if String(d.get("source", "")) == "rare_extract":
			out.append(int(d.get("tier", 3)))
	return out


## The first part of a rare tier you brought home ("" = none yet). Saves
## from before C88 back-fill once, in _rare_save().
static func rare_part(tier: int) -> String:
	return String(_rare_save().get(str(tier), ""))


# ================================================================== list
## Every trophy slot in wall order: {id, name, kind, metal, value, next,
## goal, label, color, part}. metal -1 = locked (the wall shows its shadow).
static func list() -> Array:
	var out: Array = []
	for d in data().get("trophies", []):
		var def: Dictionary = d
		var tiers: Array = def.get("tiers", [1])
		var base := {"id": String(def["id"]), "name": String(def.get("name", "")), "kind": String(def.get("kind", "cup")),
			"goal": String(def.get("goal", "")), "label": String(def.get("name", "")).to_upper(), "part": "",
			"color": _col(def.get("color", null))}
		match String(def.get("source", "stat")):
			"stat":
				out.append(_tiered(base, stat(String(def.get("stat", ""))), tiers))
			"nemesis_kills":
				out.append(_tiered(base, nemesis_kills(), tiers))
			"map_extract":
				for m in map_ids():
					var e := base.duplicate()
					e["id"] = "%s_%s" % [base["id"], m["id"]]
					e["name"] = "%s: %s" % [base["name"], m["name"]]
					e["label"] = String(m["name"]).to_upper()
					e["goal"] = String(base["goal"]) % m["name"] if String(base["goal"]).contains("%s") else String(base["goal"])
					out.append(_tiered(e, stat("extracts_" + String(m["id"])), tiers))
			"rare_extract":
				var t := int(def.get("tier", 3))
				var pid := rare_part(t)
				base["part"] = pid
				base["tier"] = t
				base["value"] = 1 if pid != "" else 0
				base["next"] = -1
				base["metal"] = 2 if pid != "" else -1
				if pid != "":
					base["label"] = "%s\n%s" % [String(base["name"]).to_upper(), PartDB.part_name(pid).to_upper()]
				out.append(base)
	return out


static func _col(v: Variant) -> Color:
	if v is Array and (v as Array).size() >= 3:
		return Color(float(v[0]), float(v[1]), float(v[2]))
	return Color(0.9, 0.7, 0.3)


static func _tiered(e: Dictionary, value: int, tiers: Array) -> Dictionary:
	e["value"] = value
	e["metal"] = metal_for(value, tiers)
	var nxt := -1
	for t in tiers:
		if value < int(t):
			nxt = int(t)
			break
	e["next"] = nxt
	return e


static func earned_count(rows: Array = []) -> int:
	if rows.is_empty():
		rows = list()
	return rows.filter(func(e: Dictionary) -> bool: return int(e["metal"]) >= 0).size()


## One line for the wall's focus hint: progress toward the closest goal.
static func next_goal(rows: Array = []) -> String:
	if rows.is_empty():
		rows = list()
	for e in rows:
		if int(e["metal"]) < 0:
			return "Next: %s" % String(e["goal"])
	for e in rows:
		if int(e["next"]) > 0:
			return "Next: %s %s (%d / %d)" % [String(e["name"]), metal_name(int(e["metal"]) + 1), int(e["value"]), int(e["next"])]
	return "Every trophy in gold"


## Ring belts you have won (newest last): straight from the Ring save (C94).
static func belts() -> Array:
	var a: Variant = _flags().get("arena", {})
	var b: Variant = (a as Dictionary).get("belts", []) if a is Dictionary else []
	var all: Array = b if b is Array else []
	return all.slice(maxi(0, all.size() - int(data().get("belt_max", 4))))


## Retired nemeses (newest retirements last): {callsign, color, title, kills, defeats}.
static func posters() -> Array:
	var out: Array = []
	for p in NemesisRoster.pilots:
		if bool(p.get("retired", false)):
			out.append({"callsign": String(p.get("callsign", "?")), "color": NemesisRoster.color_of(p),
				"title": NemesisRoster.rank_title(p), "kills": int(p.get("kills", 0)), "defeats": int(p.get("defeats", 0))})
	return out.slice(maxi(0, out.size() - int(data().get("poster_max", 4))))


## Changes whenever anything on the wall would change (cheap to poll).
static func signature() -> String:
	var bits: Array[String] = []
	for e in list():
		bits.append("%s:%d:%s" % [e["id"], int(e["metal"]), e["part"]])
	bits.append("b%d" % belts().size())
	for b in belts():
		bits.append("%s%s" % [b.get("div", ""), b.get("lost", false)])
	bits.append("p%d" % posters().size())
	return "|".join(bits)


# =========================================================== Hall of Fame
static func hall_cfg(key: String) -> Dictionary:
	return (data().get("hall", {}) as Dictionary).get(key, {})


static func hall_rows_max() -> int:
	return int((data().get("hall", {}) as Dictionary).get("rows", 8))


## Fame a Ring rival would have (rivals keep no Fame ledger).
static func rival_fame(elo: int, wins: int) -> int:
	var c := hall_cfg("rival_fame")
	return maxi(0, int(round((elo - float(c.get("base_elo", 800))) * float(c.get("per_elo", 0.2))))) + wins * int(c.get("per_win", 2))


static func nemesis_fame(p: Dictionary) -> int:
	var c := hall_cfg("nemesis_fame")
	var f := int(p.get("rank", 1)) * int(c.get("per_rank", 40)) + int(p.get("kills", 0)) * int(c.get("per_kill", 8))
	if bool(p.get("retired", false)):
		f += int(c.get("retired_bonus", 0))
	return f


## Fame board rows, best first: you, every Ring rival and every nemesis
## pilot. {name, fame, you, tag}.
static func fame_rows(pool: Array, you_name: String, you_fame: int, nemeses: Array) -> Array:
	var rows: Array = [{"name": you_name, "fame": you_fame, "you": true, "tag": "YOU"}]
	for r in pool:
		rows.append({"name": String(r.get("name", "?")), "fame": rival_fame(int(r.get("elo", 1000)), int(r.get("wins", 0))), "you": false, "tag": "RING"})
	for p in nemeses:
		rows.append({"name": String(p.get("callsign", "?")), "fame": nemesis_fame(p), "you": false,
			"tag": "RETIRED" if bool(p.get("retired", false)) else "YARD"})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["fame"]) != int(b["fame"]):
			return int(a["fame"]) > int(b["fame"])
		if bool(a["you"]) != bool(b["you"]):
			return bool(a["you"])   # ties go to you
		return String(a["name"]) < String(b["name"]))
	return rows


## Ring board rows from the arena leaderboard ({name, elo, record, you}).
static func ring_rows(leaderboard: Array) -> Array:
	return leaderboard.duplicate()


## The top n rows with their places; if you are below the cut, your row
## takes the last line so you always see where you stand.
static func top(rows: Array, n: int) -> Array:
	var out: Array = []
	var you_i := -1
	for i in rows.size():
		if bool(rows[i].get("you", false)):
			you_i = i
	for i in mini(n, rows.size()):
		var r: Dictionary = (rows[i] as Dictionary).duplicate()
		r["place"] = i + 1
		out.append(r)
	if you_i >= n and n > 0:
		var me: Dictionary = (rows[you_i] as Dictionary).duplicate()
		me["place"] = you_i + 1
		out[n - 1] = me
	return out
