class_name LinkSync
extends RefCounted
## Post-Lv30 "Link Sync" ranks (C91 / H35). XP keeps counting past the level
## cap; every xp_per_rank XP past Lv30 is one Sync rank. Ranks give a small
## perk point every perk_point_every ranks (capped at max_perk_points) and
## cosmetics: pilot titles (data/progression.json link_sync.rewards), paint
## finishes locked by {"sync": n} (scripts/custom/robot_paint.gd) and the
## Sync badge on the Pilot screen, whose shape changes with its tier.
## No paid track: everything here is earned by playing.
##
## Nothing new is saved: the rank is derived from Progression.xp, so old
## saves past Lv30 get their ranks the moment they load.
##
## Seasons: link_sync.season is a data hook only (see its _readme); nothing
## reads it yet beyond season_id().

const Paint := preload("res://scripts/custom/robot_paint.gd")
const KIND_TAGS := {"title": "TITLE", "finish": "PAINT", "emblem": "DECAL", "perk_point": "PERK"}


static func cfg() -> Dictionary:
	return Progression.data().get("link_sync", {})


## XP where Sync rank 0 starts (the Lv30 threshold).
static func start_xp() -> int:
	return Progression.xp_for_level(Progression.max_level())


static func xp_per_rank() -> int:
	return maxi(1, int(cfg().get("xp_per_rank", 6000)))


static func max_rank() -> int:
	return maxi(0, int(cfg().get("max_rank", 99)))


static func rank_for_xp(total: int) -> int:
	if total < start_xp():
		return 0
	return mini(max_rank(), (total - start_xp()) / xp_per_rank())


static func rank() -> int:
	return rank_for_xp(Progression.xp)


## True once the pilot is at the level cap (the Sync track is live).
static func active(total: int = -1) -> bool:
	return Progression.level_for_xp(Progression.xp if total < 0 else total) >= Progression.max_level()


## {rank, into, need, ratio} for the Sync bar (need 0 at max_rank).
static func progress(total: int = -1) -> Dictionary:
	if total < 0:
		total = Progression.xp
	var r := rank_for_xp(total)
	if r >= max_rank():
		return {"rank": r, "into": 0, "need": 0, "ratio": 1.0}
	var into := maxi(0, total - start_xp() - r * xp_per_rank())
	var need := xp_per_rank()
	return {"rank": r, "into": into, "need": need, "ratio": clampf(float(into) / need, 0.0, 1.0)}


# ------------------------------------------------------------- perk points
static func perk_point_every() -> int:
	return maxi(1, int(cfg().get("perk_point_every", 3)))


static func max_perk_points() -> int:
	return maxi(0, int(cfg().get("max_perk_points", 5)))


## Extra Neural Link points from Sync ranks (capped).
static func bonus_points(r: int = -1) -> int:
	if r < 0:
		r = rank()
	return mini(max_perk_points(), r / perk_point_every())


# ----------------------------------------------------------------- rewards
## Every Sync reward, sorted by rank: {sync, kind, name, desc[, title]}.
static func rewards() -> Array:
	var out: Array = []
	for r in cfg().get("rewards", []):
		var kind := String(r.get("kind", "title"))
		var nm := String(r.get("name", ""))
		out.append({"sync": int(r.get("rank", 0)), "kind": kind,
			"name": ("Title: \"%s\"" % nm) if kind == "title" else nm,
			"title": nm if kind == "title" else "",
			"desc": String(r.get("desc", "Shown with your callsign" if kind == "title" else ""))})
	for id in Paint.FINISH_ORDER:
		var req: Dictionary = (Paint.FINISHES[id] as Dictionary).get("unlock", {})
		if req.has("sync"):
			out.append({"sync": int(req["sync"]), "kind": "finish", "name": "%s paint finish" % String(Paint.FINISHES[id]["name"]),
				"desc": "New finish in the mech bay paint shop"})
	for id in Paint.EMBLEM_ORDER:
		var req: Dictionary = (Paint.EMBLEMS[id] as Dictionary).get("unlock", {})
		if req.has("sync"):
			out.append({"sync": int(req["sync"]), "kind": "emblem", "name": "%s decal" % String(Paint.EMBLEMS[id]["name"]),
				"desc": "New emblem in the mech bay paint shop"})
	for i in range(1, max_perk_points() + 1):
		out.append({"sync": i * perk_point_every(), "kind": "perk_point", "name": "Bonus perk point",
			"desc": "+1 extra point for the Neural Link (%d max from Sync)" % max_perk_points()})
	var order := ["finish", "emblem", "title", "perk_point"]
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["sync"]) != int(b["sync"]):
			return int(a["sync"]) < int(b["sync"])
		return order.find(String(a["kind"])) < order.find(String(b["kind"])))
	return out


static func at(r: int) -> Array:
	return rewards().filter(func(x: Dictionary) -> bool: return int(x["sync"]) == r)


static func upcoming(r: int, n: int = 3) -> Array:
	var out: Array = []
	for x in rewards():
		if int(x["sync"]) > r:
			out.append(x)
			if out.size() >= n:
				break
	return out


## Highest Sync title earned ("" before the first one).
static func title(r: int = -1) -> String:
	if r < 0:
		r = rank()
	var best := ""
	var best_r := 0
	for x in cfg().get("rewards", []):
		if String(x.get("kind", "title")) == "title" and int(x.get("rank", 0)) <= r and int(x.get("rank", 0)) > best_r:
			best_r = int(x.get("rank", 0))
			best = String(x.get("name", ""))
	return best


static func line(x: Dictionary) -> String:
	return "Sync %d  %s" % [int(x["sync"]), String(x["name"])]


static func tag(x: Dictionary) -> String:
	return String(KIND_TAGS.get(String(x.get("kind", "")), "UNLOCK"))


## Perk points a step up to Sync `r` grants (0 or 1).
static func points_at(r: int) -> int:
	return bonus_points(r) - bonus_points(r - 1)


# ------------------------------------------------------------------- badge
## The badge tier for a rank: {from, name, color, pips, index}. index -1 at
## rank 0 (no badge yet).
static func tier(r: int = -1) -> Dictionary:
	if r < 0:
		r = rank()
	var best := {"from": 0, "name": "Unsynced", "color": "#5a6070", "pips": 0, "index": -1}
	var tiers: Array = cfg().get("badge_tiers", [])
	for i in tiers.size():
		var t: Dictionary = tiers[i]
		if r >= int(t.get("from", 1)):
			best = t.duplicate()
			best["index"] = i
	return best


static func tier_color(r: int = -1) -> Color:
	return Color.from_string(String(tier(r).get("color", "#ffffff")), Color.WHITE)


# ----------------------------------------------------------------- seasons
## Data hook for later seasons (link_sync.season.id). "" = no season: the
## Sync track is lifetime. Nothing season-specific is built yet; it waits on
## the monetization decision (H35).
static func season_id() -> String:
	return String((cfg().get("season", {}) as Dictionary).get("id", ""))
