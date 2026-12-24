class_name MorningFeed
extends RefCounted
## C90 (improvements H34): the morning feed. The first time you come into
## the hub on a new day, the Scrapline Wire (scripts/hub/modules/morning_feed.gd)
## lists what reset overnight: today's Job Board notes, Gearhead's best
## stock, Sarge's restocked lines, your home Fabricator print, nemesis
## sightings and each open map's yard condition + forecast (C61
## YardConditions, for your next drop), the Ring season and the casino cage.
##
## This file is the data side only (no nodes): due(), mark_seen(), sections().
## State: HubState.flags["morning_feed_day"] = the last day the paper was
## shown ("YYYY-MM-DD"), so it comes up on its own once a day and never twice.
## The Wire board in the Plaza (scripts/hub/modules/wire_board.gd) lets the
## pilot read today's edition again any time.

const FLAG := "morning_feed_day"
const MAX_JOBS := 4          # job notes listed by name (the rest are counted)
const MAX_SIGHTINGS := 2     # nemeses named under YARD WATCH
const MAX_QM_LINES := 4      # Quartermaster lines named

## Tests pin the day here ("" = Progression.today()).
static var today_override: String = ""


static func today() -> String:
	return today_override if today_override != "" else Progression.today()


## True once the Wire is printing for this pilot: a pilot who has registered
## and linked out at least once (a brand new pilot has the FIRST SHIFT board
## instead). The hub's Wire board (wire_board.gd) is locked until then.
static func available() -> bool:
	if not bool(HubState.profile.get("created", false)):
		return false
	return GameState.runs > 0


## True if today's edition hasn't been read yet.
static func unread() -> bool:
	return String(HubState.flags.get(FLAG, "")) != today()


## True if the paper should be on the mat this visit: the Wire is printing
## and today's edition hasn't been read yet.
static func due() -> bool:
	return available() and unread()


static func mark_seen() -> void:
	HubState.flags[FLAG] = today()
	HubState.save_game()


## The paper's sections, in print order. Each is
## {"id", "title", "lines": Array[String]} and optionally "part" (a part id
## for the photo) and "tier". `ring` is the arena save (Hub arena module
## state(); empty = no Ring section).
static func sections(ring: Dictionary = {}) -> Array:
	var out: Array = []
	out.append(_jobs())
	var g := _gearhead()
	if not g.is_empty():
		out.append(g)
	var qm := _quartermaster()
	if not qm.is_empty():
		out.append(qm)
	out.append(_yard())
	if not ring.is_empty() and ring.get("season") is Dictionary:
		out.append(_ring(ring))
	out.append(_around())
	return out


static func _jobs() -> Dictionary:
	var lines: Array[String] = []
	var tracked := JobBoard.tracked()
	var fresh: Array = JobBoard.offers().filter(func(id: Variant) -> bool: return not tracked.has(id))
	lines.append("%d fresh note%s pinned on Vendor Row." % [fresh.size(), "" if fresh.size() == 1 else "s"])
	for i in mini(fresh.size(), MAX_JOBS):
		var j := JobBoard.def(String(fresh[i]))
		var pay := JobBoard.reward_text(j)
		lines.append("• %s%s" % [String(j.get("text", fresh[i])), ("  (" + pay + ")") if pay != "" else ""])
	if fresh.size() > MAX_JOBS:
		lines.append("...and %d more." % (fresh.size() - MAX_JOBS))
	if not tracked.is_empty():
		lines.append("Still on your clipboard: %d tracked." % tracked.size())
	return {"id": "jobs", "title": "JOB BOARD", "lines": lines}


## Gearhead's: today's best piece (highest tier, then price) is the photo.
static func _gearhead() -> Dictionary:
	var stock := VendorLogic.daily_stock()
	if stock.is_empty():
		return {}
	var best: Dictionary = stock[0]
	for e in stock:
		var t := int(PartDB.get_part(String(e["id"])).get("tier", 0))
		var bt := int(PartDB.get_part(String(best["id"])).get("tier", 0))
		if t > bt or (t == bt and int(e["price"]) > int(best["price"])):
			best = e
	var id := String(best["id"])
	var tier := int(PartDB.get_part(id).get("tier", 0))
	var lines: Array[String] = []
	lines.append("On the shelf today: %s, %s tier, %s." % [PartDB.part_name(id), PartDB.tier_name(id), HubUI.money(int(best["price"]), "credits")])
	var lock := FameRank.gearhead_block(tier)
	if lock != "":
		lines.append("Counter says: " + lock + ".")
	lines.append("%d pieces in fresh stock." % stock.size())
	return {"id": "gearhead", "title": "GEARHEAD'S", "lines": lines, "part": id, "tier": tier}


static func _quartermaster() -> Dictionary:
	var names: Array[String] = []
	var n := 0
	for e in Quartermaster.stock():
		var id := String(e["id"])
		var left := Quartermaster.left_today(id)
		if left <= 0:
			continue
		n += 1
		if names.size() < MAX_QM_LINES:
			names.append("%s x%d" % [Quartermaster.display_name(e), left])
	if n == 0:
		return {}
	var lines: Array[String] = ["Sarge restocked %d line%s:" % [n, "" if n == 1 else "s"], ", ".join(names) + ("..." if n > names.size() else ".")]
	return {"id": "quartermaster", "title": "QUARTERMASTER", "lines": lines}


static func _yard() -> Dictionary:
	var lines: Array[String] = []
	var hunted: Array = NemesisRoster.active().filter(func(p: Dictionary) -> bool: return NemesisRoster.is_nemesis(p))
	hunted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("rank", 1)) > int(b.get("rank", 1)))
	for i in mini(hunted.size(), MAX_SIGHTINGS):
		var p: Dictionary = hunted[i]
		var line := "SIGHTED: %s (%s)" % [String(p["callsign"]), NemesisRoster.rank_title(p)]
		for st in p.get("stolen", []):
			var sid := String((st as Dictionary).get("id", "")) if st is Dictionary else ""
			if PartDB.parts.has(sid):
				line += ", still riding your " + PartDB.part_name(sid)
				break
		lines.append(line + ". Bounty " + HubUI.money(NemesisRoster.bounty_for(p), "credits") + ".")
	if hunted.size() > MAX_SIGHTINGS:
		lines.append("%d more grudges on the Wanted board." % (hunted.size() - MAX_SIGHTINGS))
	if lines.is_empty():
		lines.append("No nemesis chatter overnight.")
	# C61 yard conditions + forecast for your next drop, on the maps you can reach.
	for row in YardConditions.board():
		if not GameState.map_unlocked(String(row["map"])):
			continue
		var c: Dictionary = row["cond"]
		var cl := String(c.get("name", ""))
		if not YardConditions.is_quiet(c) and String(c.get("short", "")) != "":
			cl += " (" + String(c["short"]) + ")"
		lines.append("%s: %s, %s." % [String(row["name"]), cl, String(row["weather_name"]).to_lower()])
	return {"id": "yard", "title": "YARD WATCH", "lines": lines}


static func _ring(s: Dictionary) -> Dictionary:
	var lines: Array[String] = []
	var season: Dictionary = s["season"]
	var left := RingTitles.days_left(s)
	lines.append("Season %d: bout %d of %d, record %d-%d." % [int(season["n"]), int(season["bouts"]), RingTitles.season_bouts(), int(season["wins"]), int(season["losses"])])
	lines.append("%d day%s left in the season." % [left, "" if left == 1 else "s"])
	lines.append(RingTitles.title_line(s).capitalize())
	if RingTitles.season_over(s):
		lines.append("Season's done: standings pay out at the Ring.")
	return {"id": "ring", "title": "THE RING", "lines": lines}


## Small daily resets: the cage's Chip cap and your Fabricator print.
static func _around() -> Dictionary:
	var lines: Array[String] = []
	lines.append("Lucky Bolt cage: %s for sale today." % HubUI.money(HubState.chips_left_today(), "chips"))
	if HomeBase.is_built("fabricator"):
		var left := HomeFabricator.prints_per_day() - HomeFabricator.prints_today(HomeKit.today())
		if left > 0:
			lines.append("Home Fabricator: %d free print%s ready." % [left, "" if left == 1 else "s"])
		else:
			lines.append("Home Fabricator: today's print is done.")
	var posters := FameRank.arcade_fame_left()
	if posters > 0:
		lines.append("Arcade: %d signed poster%s at the prize counter." % [posters, "" if posters == 1 else "s"])
	return {"id": "around", "title": "AROUND THE PLAZA", "lines": lines}
