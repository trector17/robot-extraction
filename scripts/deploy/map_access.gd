class_name MapAccess
extends RefCounted
## Map difficulty and access (C42): what a map asks of the pilot before
## link-in, read from data/maps.json.
##   recommended_rating  build rating the map is tuned for. Compared with
##                       the fitted build's rating (BuildStats "rating":
##                       part tier + fusion stars per slot).
##   entry_fee           Credits paid at link-in (a junk-bot run is free).
##   unlock_rank         Fame rank index (data/hub/fame_ranks.json) needed
##                       on top of unlock_extracts.
## Shown on the mech bay map card, the MAP button and the home Intel Table.
## Playtest profile: maps are all open (GameState.map_unlocked) and the fee
## is charged but the bankroll tops Credits back up; Real economy charges it.

## Rating at or above this share of the recommendation reads "close" (amber).
const CLOSE_SHARE := 0.75

const Style := preload("res://scripts/garage/garage_style.gd")


static func recommended_rating(map_id: String) -> int:
	return int(MapDB.get_map(map_id).get("recommended_rating", 0))


static func entry_fee(map_id: String) -> int:
	return maxi(0, int(MapDB.get_map(map_id).get("entry_fee", 0)))


static func unlock_rank(map_id: String) -> int:
	return maxi(0, int(MapDB.get_map(map_id).get("unlock_rank", 0)))


## Rating of the build fitted in the mech bay.
static func build_rating() -> int:
	return int(GameState.compute_stats(GameState.loadout, GameState.equipped_instances()).get("rating", 0))


## "ok" (at or above), "close" (>= 75%) or "low".
static func rating_band(rating: int, recommended: int) -> String:
	if recommended <= 0 or rating >= recommended:
		return "ok"
	if float(rating) >= float(recommended) * CLOSE_SHARE:
		return "close"
	return "low"


static func band_color(band: String) -> Color:
	match band:
		"ok": return Style.GOOD
		"close": return Style.WARN
	return Style.BAD


## Plain text, e.g. "Rating: your build 6 vs recommended 10 (under-built)".
static func rating_text(map_id: String, rating: int = -1) -> String:
	if rating < 0:
		rating = build_rating()
	var rec := recommended_rating(map_id)
	var tail := ""
	match rating_band(rating, rec):
		"close": tail = " (a little under)"
		"low": tail = " (under-built: expect to die fast)"
	return "Rating: your build %d vs recommended %d%s" % [rating, rec, tail]


## Map ladder (C65): every unlock rule a map sets, in a fixed order, as
## [{key, text, met}]. Rules (data/maps.json, all optional):
##   unlock_extracts      lifetime successful extractions
##   unlock_rank          Fame rank index (data/hub/fame_ranks.json)
##   unlock_level         pilot level (Progression)
##   unlock_map_extracts  {map, count}: extractions on that map
##                        (HubState stat "extracts_<map>")
##   unlock_boss_kills    {map, count, what}: the boss key, bosses you
##                        downed on that map (HubState stat "boss_kills_<map>")
## "text" names the rule and the progress, e.g. "1/3 extractions on Smelter Row".
static func requirements(map_id: String) -> Array:
	var m := MapDB.get_map(map_id)
	var out: Array = []
	var need := int(m.get("unlock_extracts", 0))
	if need > 0:
		out.append({"key": "extracts", "met": GameState.extracts >= need,
			"text": "%d/%d extractions" % [mini(GameState.extracts, need), need]})
	var r := unlock_rank(map_id)
	if r > 0:
		out.append({"key": "rank", "met": FameRank.rank() >= r,
			"text": "Fame rank %s (you're %s)" % [FameRank.rank_name(r), FameRank.rank_name()]})
	var lv := int(m.get("unlock_level", 0))
	if lv > 1:
		out.append({"key": "level", "met": Progression.level() >= lv,
			"text": "pilot Lv %d (Lv %d now)" % [lv, Progression.level()]})
	var me: Variant = m.get("unlock_map_extracts", null)
	if me is Dictionary and int(me.get("count", 0)) > 0:
		var mid := String(me.get("map", ""))
		var have := map_stat("extracts_" + mid)
		var cnt := int(me["count"])
		out.append({"key": "map_extracts", "met": have >= cnt,
			"text": "%d/%d extractions on %s" % [mini(have, cnt), cnt, map_name(mid)]})
	var bk: Variant = m.get("unlock_boss_kills", null)
	if bk is Dictionary and int(bk.get("count", 0)) > 0:
		var bmid := String(bk.get("map", ""))
		var bhave := map_stat("boss_kills_" + bmid)
		var bcnt := int(bk["count"])
		out.append({"key": "boss_key", "met": bhave >= bcnt, "what": String(bk.get("what", "")),
			"text": "boss key: %d/%d boss kills on %s" % [mini(bhave, bcnt), bcnt, map_name(bmid)]})
	return out


## True when every unlock rule of the map is met (GameState.map_unlocked
## adds the playtest bankroll override and the unknown-map check).
static func requirements_met(map_id: String) -> bool:
	if Missions.has_access_code(map_id):  # missions: access codes from a mission chain open the map early
		return true
	for r in requirements(map_id):
		if not bool(r["met"]):
			return false
	return true


## Lifetime raid counter from HubState.stats (0 without the autoload).
static func map_stat(key: String) -> int:
	var tree := Engine.get_main_loop() as SceneTree
	var hs: Node = tree.root.get_node_or_null("HubState") if tree else null
	if hs == null:
		return 0
	return int((hs.get("stats") as Dictionary).get(key, 0))


static func map_name(map_id: String) -> String:
	return String(MapDB.get_map(map_id).get("name", map_id.capitalize()))


## The ladder in order: [{id, name, order, unlocked, requirements}].
static func ladder() -> Array:
	var out: Array = []
	for id in MapDB.map_ids():
		var mid := String(id)
		out.append({"id": mid, "name": map_name(mid), "order": int(MapDB.get_map(mid).get("order", 0)),
			"unlocked": GameState.map_unlocked(mid), "requirements": requirements(mid)})
	return out


## Why the map can't be picked yet, or "" when it can. Names every missing
## condition: "Locked: 1/2 extractions, Fame rank Regular (you're Newcomer)".
static func lock_text(map_id: String) -> String:
	if GameState.map_unlocked(map_id):
		return ""
	if MapDB.get_map(map_id).is_empty():
		return "Unknown map."
	var parts: Array[String] = []
	for r in requirements(map_id):
		if not bool(r["met"]):
			parts.append(String(r["text"]))
	return "Locked: " + ", ".join(parts)


## Why the fee can't be paid, or "" (free map or enough Credits).
static func fee_block(map_id: String) -> String:
	var fee := entry_fee(map_id)
	if fee <= 0 or HubState.credits >= fee:
		return ""
	return "Entry fee for %s is %d Cr and you have %d Cr. Earn Credits, or pick a cheaper map (a junk-bot run is free)." % [
		String(MapDB.get_map(map_id).get("name", map_id)), fee, HubState.credits]


## Charges the entry fee at link-in. Returns "" when paid (or free),
## otherwise the reason it couldn't be.
static func charge_entry_fee(map_id: String) -> String:
	var why := fee_block(map_id)
	if why != "":
		return why
	var fee := entry_fee(map_id)
	if fee > 0 and not HubState.change("credits", -fee, "entry_fee:%s" % map_id):
		return "Couldn't pay the %d Cr entry fee." % fee
	return ""
