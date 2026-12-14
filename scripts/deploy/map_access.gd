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


## Why the map can't be picked yet, or "" when it can. Names every missing
## condition: "Locked: 1/2 extractions, Fame rank Regular (you're Newcomer)".
static func lock_text(map_id: String) -> String:
	if GameState.map_unlocked(map_id):
		return ""
	var m := MapDB.get_map(map_id)
	if m.is_empty():
		return "Unknown map."
	var parts: Array[String] = []
	var need := int(m.get("unlock_extracts", 0))
	if GameState.extracts < need:
		parts.append("%d/%d extractions" % [GameState.extracts, need])
	var r := unlock_rank(map_id)
	if FameRank.rank() < r:
		parts.append("Fame rank %s (you're %s)" % [FameRank.rank_name(r), FameRank.rank_name()])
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
