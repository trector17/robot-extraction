class_name RingTitles
extends RefCounted
## Ring title bouts and seasons (C94 / H38). Pure bookkeeping on the arena
## save (HubState.flags["arena"]); the arena module pays out what this
## returns and the terminal / belt case show it. Tuning: data/hub/ring_titles.json.
##
##  - Every division has a champion (a rival id, or "you"). Earn a shot with
##    title_shot_wins ranked wins in your current division, then arm it on
##    the terminal (TITLE SHOT): the next entry fights the champion.
##  - Holding the belt: after defense_every ranked bouts a defense against
##    the top contender of your bracket is due; it is your next entry.
##    Lose it and the challenger takes the belt.
##  - Seasons roll over after a set number of ranked bouts or real days and
##    pay a season-end bonus (wins, belt, standing in your division).
##
## Save keys (all under flags.arena):
##   season    {n, bouts, wins, losses, net, elo0, start, titles, defenses}
##   champions {division: rival id or "you"}
##   contender {div, wins}       ranked wins toward a title shot
##   belt      {div, season, defenses, since}   the belt you hold ({} if none)
##   belts     [{div, season, defenses, lost}]  every belt you have won
##   seasons   [season report, ...]             last history_max reports

const DATA_PATH := "res://data/hub/ring_titles.json"
const YOU := "you"

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
		_data = d if d is Dictionary else {}
		if _data.is_empty():
			push_error("RingTitles: cannot read %s" % DATA_PATH)
			_data = {"_missing": true}
	return _data


static func num(key: String, def: float) -> float:
	return float(data().get(key, def))


static func season_cfg(key: String, def: Variant) -> Variant:
	return (data().get("season", {}) as Dictionary).get(key, def)


static func shot_wins_needed() -> int:
	return int(num("title_shot_wins", 3))


static func defense_every() -> int:
	return int(num("defense_every", 3))


static func season_bouts() -> int:
	return int(season_cfg("bouts", 12))


static func season_days() -> int:
	return int(season_cfg("days", 7))


static func today() -> String:
	return Time.get_date_string_from_system()


## Fills in missing keys (old saves) and returns s.
static func ensure(s: Dictionary, elo: int = 1000, date: String = "") -> Dictionary:
	if not (s.get("season") is Dictionary):
		s["season"] = new_season(1, elo, date if date != "" else today())
	if not (s.get("champions") is Dictionary):
		s["champions"] = {}
	if not (s.get("contender") is Dictionary):
		s["contender"] = {"div": "", "wins": 0}
	if not (s.get("belt") is Dictionary):
		s["belt"] = {}
	if not (s.get("belts") is Array):
		s["belts"] = []
	if not (s.get("seasons") is Array):
		s["seasons"] = []
	return s


static func new_season(n: int, elo: int, date: String) -> Dictionary:
	return {"n": n, "bouts": 0, "wins": 0, "losses": 0, "net": 0, "elo0": elo, "start": date, "titles": 0, "defenses": 0}


# ============================================================ divisions
## Pool indices of the rated rivals in a division: parts within the
## division's tier cap, named champions only from the rank that opens them.
static func division_field(pool: Array, rank: int = -1) -> Array:
	if rank < 0:
		rank = FameRank.rank()
	var cap := FameRank.rival_max_tier(rank)
	var champs_ok := bool(FameRank.info(rank).get("champions", false))
	var out: Array = []
	for i in pool.size():
		var r: Dictionary = pool[i]
		if bool(r.get("champion", false)) and not champs_ok:
			continue
		if cap > 0 and ArenaRivals.rival_tier(r) > cap:
			continue
		out.append(i)
	return out


## Drops state that belongs to another division: contender wins restart and
## a belt from a lower division is vacated (it stays in "belts").
static func sync(s: Dictionary, div: String = "") -> void:
	if div == "":
		div = FameRank.division()
	var c: Dictionary = s["contender"]
	if String(c.get("div", "")) != div:
		c["div"] = div
		c["wins"] = 0
	var b: Dictionary = s["belt"]
	if not b.is_empty() and String(b.get("div", "")) != div:
		var champs: Dictionary = s["champions"]
		if String(champs.get(String(b.get("div", "")), "")) == YOU:
			champs.erase(String(b.get("div", "")))
		s["belt"] = {}


## The division champion's id ("you" when you hold the belt). The first
## time a division is asked for, its champion is the best-rated rival of the
## division's field at or under champion_max_elo (then remembered).
static func champion_id(s: Dictionary, pool: Array, div: String = "", rank: int = -1) -> String:
	if rank < 0:
		rank = FameRank.rank()
	if div == "":
		div = FameRank.division(rank)
	var champs: Dictionary = s["champions"]
	var cur := String(champs.get(div, ""))
	if cur == YOU or (cur != "" and _index(pool, cur) >= 0):
		return cur
	var cap_elo := int((data().get("champion_max_elo", {}) as Dictionary).get(div, 99999))
	var best := -1
	var best_any := -1
	for i in division_field(pool, rank):
		var e := int(pool[i]["elo"])
		if best_any < 0 or e > int(pool[best_any]["elo"]):
			best_any = i
		if e <= cap_elo and (best < 0 or e > int(pool[best]["elo"])):
			best = i
	if best < 0:
		best = best_any
	if best < 0:
		return ""
	champs[div] = String(pool[best]["id"])
	return String(champs[div])


static func _index(pool: Array, id: String) -> int:
	for i in pool.size():
		if String(pool[i]["id"]) == id:
			return i
	return -1


static func holds_belt(s: Dictionary) -> bool:
	return not (s["belt"] as Dictionary).is_empty()


static func contender_wins(s: Dictionary) -> int:
	return int((s["contender"] as Dictionary).get("wins", 0))


## You have earned a shot at your division's belt.
static func shot_ready(s: Dictionary) -> bool:
	return not holds_belt(s) and contender_wins(s) >= shot_wins_needed()


## Ranked bouts left before your next title defense (0 = due now).
static func defense_in(s: Dictionary) -> int:
	if not holds_belt(s):
		return -1
	return maxi(0, defense_every() - int((s["belt"] as Dictionary).get("since", 0)))


static func defense_due(s: Dictionary) -> bool:
	return holds_belt(s) and defense_in(s) == 0


## Purse multiplier and win bonus for a bout kind ("" ranked, "title",
## "defense"): {mult, bonus, fame}.
static func bout_terms(kind: String) -> Dictionary:
	match kind:
		"title":
			return {"mult": num("title_purse_mult", 2.0), "bonus": int(num("title_bonus", 150)), "fame": int(num("title_fame", 15))}
		"defense":
			return {"mult": num("defense_purse_mult", 1.5), "bonus": int(num("defense_bonus", 75)), "fame": int(num("defense_fame", 5))}
	return {"mult": 1.0, "bonus": 0, "fame": 0}


static func bout_title(kind: String, div: String) -> String:
	match kind:
		"title":
			return "TITLE BOUT  -  %s BELT" % div.to_upper()
		"defense":
			return "TITLE DEFENSE  -  %s BELT" % div.to_upper()
	return ""


# ============================================================== results
## Books one ranked bout of `kind` against rival_id. Returns what to pay and
## say: {credits, fame, lines, event ("" / "won" / "defended" / "lost_shot" /
## "lost_belt"), champion (new champion's id)}. The arena pays credits/fame.
static func after_bout(s: Dictionary, kind: String, won: bool, rival_id: String, div: String = "") -> Dictionary:
	if div == "":
		div = FameRank.division()
	sync(s, div)
	var out := {"credits": 0, "fame": 0, "lines": [], "event": "", "champion": ""}
	var lines: Array = out["lines"]
	var terms := bout_terms(kind)
	var season: Dictionary = s["season"]
	var champs: Dictionary = s["champions"]
	var c: Dictionary = s["contender"]
	var b: Dictionary = s["belt"]
	if kind == "title" and not holds_belt(s):
		if won:
			s["belt"] = {"div": div, "season": int(season["n"]), "defenses": 0, "since": 0}
			champs[div] = YOU
			(s["belts"] as Array).append({"div": div, "season": int(season["n"]), "defenses": 0, "lost": false})
			season["titles"] = int(season.get("titles", 0)) + 1
			c["wins"] = 0
			out["credits"] = int(terms["bonus"])
			out["fame"] = int(terms["fame"])
			out["event"] = "won"
			out["champion"] = YOU
			lines.append("NEW %s CHAMPION!  Belt bonus +%s  +%d Fame" % [div.to_upper(), HubUI.money(int(terms["bonus"])), int(terms["fame"])])
		else:
			c["wins"] = 0
			out["event"] = "lost_shot"
			lines.append("Title shot lost: %d ranked wins for another." % shot_wins_needed())
	elif kind == "defense" and holds_belt(s):
		if won:
			b["defenses"] = int(b.get("defenses", 0)) + 1
			b["since"] = 0
			_belt_record(s, b)
			season["defenses"] = int(season.get("defenses", 0)) + 1
			out["credits"] = int(terms["bonus"])
			out["fame"] = int(terms["fame"])
			out["event"] = "defended"
			out["champion"] = YOU
			lines.append("Belt defended (%d)!  Bonus +%s  +%d Fame" % [int(b["defenses"]), HubUI.money(int(terms["bonus"])), int(terms["fame"])])
		else:
			_belt_record(s, b, true)
			champs[div] = rival_id
			s["belt"] = {}
			c["wins"] = 0
			out["event"] = "lost_belt"
			out["champion"] = rival_id
			lines.append("The %s belt is lost to the challenger." % div)
	else:
		if won:
			if not holds_belt(s):
				c["wins"] = int(c.get("wins", 0)) + 1
				var need := shot_wins_needed() - int(c["wins"])
				if need <= 0:
					lines.append("TITLE SHOT EARNED: challenge the %s champion (TITLE SHOT [5])." % div)
				else:
					lines.append("Title shot: %d more ranked win%s." % [need, "" if need == 1 else "s"])
		if holds_belt(s):
			b["since"] = int(b.get("since", 0)) + 1
			if defense_due(s):
				lines.append("Your next bout is a title defense.")
	season["bouts"] = int(season["bouts"]) + 1
	season["wins" if won else "losses"] = int(season["wins" if won else "losses"]) + 1
	return out


static func _belt_record(s: Dictionary, b: Dictionary, lost: bool = false) -> void:
	var belts: Array = s["belts"]
	for i in range(belts.size() - 1, -1, -1):
		var e: Dictionary = belts[i]
		if String(e["div"]) == String(b.get("div", "")) and int(e["season"]) == int(b["season"]) and not bool(e.get("lost", false)):
			e["defenses"] = int(b.get("defenses", 0))
			e["lost"] = lost
			return


static func add_net(s: Dictionary, net: int) -> void:
	var season: Dictionary = s["season"]
	season["net"] = int(season.get("net", 0)) + net


# ============================================================== seasons
static func days_between(a: String, b: String) -> int:
	if a == "" or b == "":
		return 0
	var ta := Time.get_unix_time_from_datetime_string(a)
	var tb := Time.get_unix_time_from_datetime_string(b)
	return int(floor(float(tb - ta) / 86400.0))


## Days left in the season (by the calendar).
static func days_left(s: Dictionary, date: String = "") -> int:
	if date == "":
		date = today()
	return maxi(0, season_days() - days_between(String((s["season"] as Dictionary).get("start", date)), date))


## True when the season is over (enough bouts, or enough days with at least
## one bout fought).
static func season_over(s: Dictionary, date: String = "") -> bool:
	if date == "":
		date = today()
	var season: Dictionary = s["season"]
	if int(season["bouts"]) >= season_bouts():
		return true
	return days_between(String(season.get("start", date)), date) >= season_days()


## Your place (1 = top) among the division's rated rivals plus you.
static func standing(pool: Array, elo: int, rank: int = -1) -> Array:
	var field := division_field(pool, rank)
	var place := 1
	for i in field:
		if int(pool[i]["elo"]) > elo:
			place += 1
	return [place, field.size() + 1]


static func standing_bonus(place: int) -> int:
	for row in (season_cfg("standing", []) as Array):
		if place <= int(row[0]):
			return int(row[1])
	return 0


## Closes the season if it is over. Returns {} or the season report
## {n, wins, losses, net, elo0, elo, place, field, payout, fame, belt,
## titles, defenses, lines} (also kept in "seasons"). An empty season
## that ran out of days just restarts the clock.
static func roll_season(s: Dictionary, pool: Array, elo: int, date: String = "") -> Dictionary:
	if date == "":
		date = today()
	if not season_over(s, date):
		return {}
	var season: Dictionary = s["season"]
	if int(season["bouts"]) == 0:
		season["start"] = date
		season["elo0"] = elo
		return {}
	var st := standing(pool, elo)
	var belt := String((s["belt"] as Dictionary).get("div", ""))
	var per_win := int(season_cfg("per_win", 15)) * int(season["wins"])
	var stipend := int(season_cfg("belt_stipend", 150)) if belt != "" else 0
	var place_bonus := standing_bonus(int(st[0]))
	var rep := {"n": int(season["n"]), "wins": int(season["wins"]), "losses": int(season["losses"]), "net": int(season.get("net", 0)),
		"elo0": int(season.get("elo0", elo)), "elo": elo, "place": int(st[0]), "field": int(st[1]),
		"payout": per_win + stipend + place_bonus, "fame": int(season_cfg("belt_fame", 5)) if belt != "" else 0,
		"belt": belt, "titles": int(season.get("titles", 0)), "defenses": int(season.get("defenses", 0)), "date": date}
	var lines: Array = ["SEASON %d FINAL: %d-%d   place %d of %d" % [rep["n"], rep["wins"], rep["losses"], rep["place"], rep["field"]]]
	var bits: Array = ["wins +%s" % HubUI.money(per_win)]
	if stipend > 0:
		bits.append("%s belt +%s" % [belt, HubUI.money(stipend)])
	if place_bonus > 0:
		bits.append("standing +%s" % HubUI.money(place_bonus))
	lines.append("Season payout %s  (%s)" % [HubUI.money(int(rep["payout"])), ", ".join(bits)])
	rep["lines"] = lines
	var hist: Array = s["seasons"]
	hist.append(rep)
	while hist.size() > int(num("history_max", 5)):
		hist.pop_front()
	s["season"] = new_season(int(season["n"]) + 1, elo, date)
	return rep


# =============================================================== display
## One-line season status: "SEASON 2  -  BOUT 4/12  -  3-1  -  5 DAYS LEFT".
static func season_line(s: Dictionary, date: String = "") -> String:
	var season: Dictionary = s["season"]
	return "SEASON %d  -  BOUT %d/%d  -  %d-%d  -  %d DAY%s LEFT" % [int(season["n"]), int(season["bouts"]), season_bouts(),
		int(season["wins"]), int(season["losses"]), days_left(s, date), "" if days_left(s, date) == 1 else "S"]


## Your road to the belt: "TITLE SHOT 2/3 WINS", "TITLE SHOT READY",
## "CHAMPION - DEFENSE IN 2" (bouts), "CHAMPION - DEFENSE DUE".
static func title_line(s: Dictionary) -> String:
	if holds_belt(s):
		var d := defense_in(s)
		return "CHAMPION - DEFENSE DUE" if d == 0 else "CHAMPION - DEFENSE IN %d" % d
	if shot_ready(s):
		return "TITLE SHOT READY"
	return "TITLE SHOT  %d/%d WINS" % [contender_wins(s), shot_wins_needed()]
