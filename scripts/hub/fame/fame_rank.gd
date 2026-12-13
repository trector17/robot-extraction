class_name FameRank
extends RefCounted
## Fame as a rank you keep (decision D6). Fame only ever goes up (HubState
## refuses to spend it); your rank is the highest threshold you have passed
## in data/hub/fame_ranks.json. Ranks unlock:
##   - Gearhead's top stock tiers (or your home Robot Assembly mark),
##   - extra Quartermaster lines and daily limits (vendors.json "rank" /
##     "rank_daily" on quartermaster_stock entries),
##   - Ranked Ring divisions, and the named champions from "champions" on,
##   - rank-gated tailor cosmetics ({"rank": n} in cosmetic_costs).
## Shown in the world on the locker's rank plate and service card, the price
## tags at Gearhead's, the Quartermaster's shelf and the Ring terminal.

const DATA_PATH := "res://data/hub/fame_ranks.json"

static var _ranks: Array = []


static func ranks() -> Array:
	if _ranks.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
		if typeof(d) == TYPE_DICTIONARY:
			_ranks = (d as Dictionary).get("ranks", [])
		if _ranks.is_empty():
			push_error("FameRank: cannot read %s" % DATA_PATH)
			_ranks = [{"name": "Unknown", "fame": 0, "division": "Scrap League", "gearhead_max_tier": 3}]
	return _ranks


static func count() -> int:
	return ranks().size()


## Rank index for a Fame total (defaults to the pilot's own).
static func rank(fame: int = -1) -> int:
	if fame < 0:
		fame = HubState.fame
	var r := 0
	for i in ranks().size():
		if fame >= int(ranks()[i].get("fame", 0)):
			r = i
	return r


static func info(r: int = -1) -> Dictionary:
	if r < 0:
		r = rank()
	return ranks()[clampi(r, 0, ranks().size() - 1)]


static func rank_name(r: int = -1) -> String:
	return String(info(r).get("name", "Unknown"))


static func division(r: int = -1) -> String:
	return String(info(r).get("division", ""))


static func color(r: int = -1) -> Color:
	var c: Array = info(r).get("color", [0.6, 0.6, 0.6])
	return Color(float(c[0]), float(c[1]), float(c[2]))


static func chevrons(r: int = -1) -> int:
	return int(info(r).get("chevrons", r if r >= 0 else rank()))


static func threshold(r: int) -> int:
	return int(info(r).get("fame", 0))


## Fame still needed for the next rank (0 at the top rank).
static func to_next(fame: int = -1) -> int:
	if fame < 0:
		fame = HubState.fame
	var r := rank(fame)
	if r >= count() - 1:
		return 0
	return maxi(0, threshold(r + 1) - fame)


## "CONTENDER  52 FAME  (23 to Headliner)" style line.
static func progress_text(fame: int = -1) -> String:
	if fame < 0:
		fame = HubState.fame
	var r := rank(fame)
	if r >= count() - 1:
		return "%s  -  %d FAME  (top rank)" % [rank_name(r).to_upper(), fame]
	return "%s  -  %d FAME  (%d to %s)" % [rank_name(r).to_upper(), fame, to_next(fame), rank_name(r + 1)]


## Lowest rank whose condition passes, or -1 if none does.
static func _first_rank(pred: Callable) -> int:
	for i in count():
		if pred.call(info(i)):
			return i
	return -1


# ------------------------------------------------------------ Gearhead's
## Highest part tier Gearhead's sells this pilot: from the Fame rank, or
## from a built home Robot Assembly mark, whichever is higher (C10).
static func gearhead_max_tier() -> int:
	var t := int(info().get("gearhead_max_tier", 3))
	if HomeBase.is_built("assembly"):
		t = maxi(t, int(HomeBase.station_value("assembly", "max_tier", t)))
	return t


## Rank that opens a part tier at Gearhead's (-1 if no rank does).
static func rank_for_tier(tier: int) -> int:
	return _first_rank(func(d: Dictionary) -> bool: return int(d.get("gearhead_max_tier", 3)) >= tier)


## "" if Gearhead's will sell this part tier, else a short reason.
static func gearhead_block(tier: int) -> String:
	if tier <= gearhead_max_tier():
		return ""
	var r := rank_for_tier(tier)
	if r < 0:
		return "Not for sale"
	return "Needs Fame rank %s" % rank_name(r)


# --------------------------------------------------------- Quartermaster
## Rank needed to see a Quartermaster line (0 = always).
static func line_rank(e: Dictionary) -> int:
	return int(e.get("rank", 0))


static func line_open(e: Dictionary) -> bool:
	return rank() >= line_rank(e)


## Daily limit of a Quartermaster line at the pilot's rank.
static func line_daily(e: Dictionary) -> int:
	var n := int(e.get("daily", 1))
	var extra: Dictionary = e.get("rank_daily", {})
	var r := rank()
	for k in extra:
		if r >= int(k):
			n += int(extra[k])
	return n


# ------------------------------------------------------------------ Ring
static func champions_open() -> bool:
	return bool(info().get("champions", false))


static func champions_rank() -> int:
	return _first_rank(func(d: Dictionary) -> bool: return bool(d.get("champions", false)))
