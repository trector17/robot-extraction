class_name NewsWire
extends RefCounted
## C96 (improvements H40): the Scrapline Wire's headlines, built from what
## really happened. The Base facade LED ticker (PlazaDecor) scrolls them and
## Wire the news vendor (PlazaAmbient) shouts them. Data side only.
##
## Sources, newest first:
##   - your recent runs: extracts (haul value, best find), link-severs,
##     boss and rival kills. Logged by RunTracker.finish -> note_run() into
##     HubState.flags["news_log"] (the only new save key).
##   - nemeses: who killed you last run, who is still out there (NemesisRoster)
##   - the Ring: your last ranked bout, belt held / lost, season record
##     (HubState.flags["arena"], RingTitles)
##   - the Lucky Bolt: a big chip payout in the last day (HubState.ledger)
##   - Gearhead's best piece today (VendorLogic.daily_stock)
##   - yard conditions + weather on the maps you can reach (YardConditions)
##   - then a few of the old flavour lines (PlazaDecor.NEWS) as filler.
## Tuning: data/hub/news_ticker.json.
## (The C90 morning paper reads similar sources for a once-a-day page; this
## one is the always-on scroll.)

const DATA_PATH := "res://data/hub/news_ticker.json"
const LOG_FLAG := "news_log"
const SEP := "   +++   "
const CASINO_WINS: Array[String] = ["casino_slots_win", "roulette_win", "blackjack_payout", "bet_payout"]

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
		_data = d if d is Dictionary else {"_missing": true}
	return _data


static func num(key: String, def: float) -> float:
	return float(data().get(key, def))


static func color(kind: String) -> Color:
	var c: Variant = (data().get("colors", {}) as Dictionary).get(kind)
	if c is Array and (c as Array).size() >= 3:
		return Color(float(c[0]), float(c[1]), float(c[2]))
	return Color(1.0, 0.85, 0.35)


static func pilot() -> String:
	var n := String(HubState.profile.get("callsign", ""))
	return n.to_upper() if n != "" else "A ROOKIE PILOT"


# ------------------------------------------------------------------ log
## The run log, newest last: [{run, ok, value, map, boss, rivals, junk, best,
## nemesis (id of the roster pilot who severed the link)}].
static func log_entries() -> Array:
	var l: Variant = HubState.flags.get(LOG_FLAG, [])
	return l if l is Array else []


## Books one finished run. `info` keys: ok (extracted), value (haul in Cr),
## map (map id), boss / rivals (kill counts), junk, best (best found part id),
## lost (equipped parts lost, names).
static func note_run(info: Dictionary) -> void:
	var e := info.duplicate()
	e["run"] = GameState.runs + 1
	var l := log_entries().duplicate()
	l.append(e)
	var cap := maxi(1, int(num("log_max", 6)))
	while l.size() > cap:
		l.pop_front()
	HubState.flags[LOG_FLAG] = l
	HubState.save_game()


## Builds note_run's info from a RunTracker at run end (before the haul is
## banked and before FieldSwap.settle): the best find is the best part found
## this run, in the bag or worn after a field swap; your own field-swapped
## parts and junkyard parts are not finds.
static func note_tracker(t: RunTracker, extracted: bool, c: Dictionary) -> void:
	var best := ""
	var value := 0
	if t.player:
		value = HaulValue.haul(t.player)
		best = best_find(t.player)
	var k: Dictionary = c.get("kills", {})
	note_run({"ok": extracted, "value": value, "map": String(c.get("map", "")), "boss": int(k.get("boss", 0)),
		"rivals": int(k.get("rival", 0)), "junk": bool(c.get("junk", false)), "best": best})


## The id of the best part found this run (highest tier + refine), "" if none.
static func best_find(p: PlayerRobot) -> String:
	var found: Array = []
	for i in p.cargo_parts.size():
		found.append([String(p.cargo_parts[i]), p.cargo_instances[i] if i < p.cargo_instances.size() else {}])
	for slot in p.part_instances:
		var inst: Dictionary = p.part_instances[slot]
		if GameState.get_instance(String(inst.get("uid", ""))).is_empty():  # worn loot, not your stash part
			found.append([String(p.loadout.get(slot, inst.get("id", ""))), inst])
	var best := ""
	var best_t := -1
	for f in found:
		var id := String(f[0])
		var inst: Dictionary = f[1]
		if id == "" or HaulValue._own(p, inst) or PartDB.is_junk(id):
			continue
		var tier := int(PartDB.get_part(id).get("tier", 0)) + int(inst.get("refine", 0))
		if tier > best_t:
			best_t = tier
			best = id
	return best


## NemesisRun.after_finish: `p` severed your link on the run just logged.
## Stamped on that log entry so the ticker leads with it.
static func note_nemesis_kill(p: Dictionary) -> void:
	var l := log_entries()
	if p.is_empty() or l.is_empty():
		return
	var e: Dictionary = l.back()
	if int(e.get("run", -1)) != GameState.runs:  # finish_run has already counted this run
		return
	e["nemesis"] = String(p.get("id", ""))
	HubState.save_game()


# ------------------------------------------------------------ headlines
## Every headline in scroll order: [{text, kind}] (kind picks the LED colour).
## `ring` = the arena save; empty reads HubState.flags["arena"].
static func headlines(ring: Dictionary = {}) -> Array:
	var out: Array = []
	_runs(out)
	_nemesis(out)
	_ring(out, ring if not ring.is_empty() else (HubState.flags.get("arena", {}) as Dictionary))
	_casino(out)
	_gearhead(out)
	_yard(out)
	_filler(out)
	return out


static func _add(out: Array, kind: String, text: String) -> void:
	out.append({"kind": kind, "text": text})


static func _map_name(id: String) -> String:
	return String(MapDB.get_map(id).get("name", id)) if id != "" else "the Yard"


static func _runs(out: Array) -> void:
	var l := log_entries()
	if l.is_empty():
		if GameState.runs <= 0 and bool(HubState.profile.get("created", false)):
			_add(out, "extract", "New pilot %s signs on with the Salvage Authority - first drop pending" % pilot())
		return
	var n := mini(l.size(), int(num("max_runs", 3)))
	for i in n:
		var e: Dictionary = l[l.size() - 1 - i]
		var where := _map_name(String(e.get("map", "")))
		var tag := "LATEST: " if i == 0 else ""
		if int(e.get("boss", 0)) > 0:
			_add(out, "boss", "%sBOSS DOWN in %s! %s scraps the yard boss" % [tag, where, pilot()])
			tag = ""
		if bool(e.get("ok", false)):
			var line := "%s%s extracts from %s" % [tag, pilot(), where]
			var v := int(e.get("value", 0))
			if v > 0:
				line += " with ~%s of salvage" % HubUI.money(v)
			var best := String(e.get("best", ""))
			if PartDB.parts.has(best):
				line += ", best find: %s (%s)" % [PartDB.part_name(best), PartDB.tier_name(best)]
			_add(out, "extract", line)
		elif bool(e.get("junk", false)):
			_add(out, "lost", "%sJunkyard bot scrapped in %s - %s walks away owing nothing" % [tag, where, pilot()])
		else:
			var line := "%sLINK SEVERED in %s: %s loses the haul" % [tag, where, pilot()]
			var v := int(e.get("value", 0))
			if v > 0:
				line += " (~%s)" % HubUI.money(v)
			_add(out, "lost", line)
		if int(e.get("rivals", 0)) > 0:
			var r := int(e["rivals"])
			_add(out, "boss", "%s downs %d rival pilot%s in %s" % [pilot(), r, "" if r == 1 else "s", where])


static func _nemesis(out: Array) -> void:
	var hunted: Array = NemesisRoster.active().filter(func(p: Dictionary) -> bool: return NemesisRoster.is_nemesis(p))
	hunted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("rank", 1)) > int(b.get("rank", 1)))
	# Whoever severed your link on the last run leads.
	var l := log_entries()
	var killer := String((l.back() as Dictionary).get("nemesis", "")) if not l.is_empty() else ""
	for p in hunted:
		if killer != "" and String(p.get("id", "")) == killer:
			var line := "NEMESIS: %s claims %s's bot and climbs to %s" % [String(p["callsign"]), pilot(), NemesisRoster.rank_title(p)]
			var stolen := NemesisRoster.stolen_names(p)
			if not stolen.is_empty():
				line += ", still riding your " + stolen[stolen.size() - 1]
			_add(out, "nemesis", line)
			hunted.erase(p)
			break
	for i in mini(hunted.size(), int(num("max_sightings", 2))):
		var p: Dictionary = hunted[i]
		_add(out, "nemesis", "SIGHTED: %s (%s) prowling the yard - bounty %s" % [String(p["callsign"]), NemesisRoster.rank_title(p), HubUI.money(NemesisRoster.bounty_for(p))])


static func _ring(out: Array, s: Dictionary) -> void:
	if s.is_empty():
		return
	var h: Array = s.get("history", [])
	for i in range(h.size() - 1, -1, -1):
		var e: Dictionary = h[i]
		if String(e.get("kind", "")) != "ranked":
			continue
		var names: Array = e.get("names", [])
		var rival := String(names[1]) if names.size() > 1 else "the field"
		var how := String(e.get("method", ""))
		if int(e.get("winner", 1)) == 0:
			_add(out, "ring", "RING: %s beats %s%s" % [pilot(), rival, (" by " + how) if how != "" else ""])
		else:
			_add(out, "ring", "RING: %s falls to %s%s" % [pilot(), rival, (" by " + how) if how != "" else ""])
		break
	if s.get("belt") is Dictionary and not (s["belt"] as Dictionary).is_empty():
		var b: Dictionary = s["belt"]
		var d := int(b.get("defenses", 0))
		_add(out, "ring", "TITLE: %s holds the %s belt (%d defense%s)" % [pilot(), String(b.get("div", "")), d, "" if d == 1 else "s"])
	elif s.get("belts") is Array and not (s["belts"] as Array).is_empty():
		var last: Dictionary = (s["belts"] as Array).back()
		if bool(last.get("lost", false)):
			_add(out, "ring", "TITLE CHANGE: %s drops the %s belt - a new champion walks out" % [pilot(), String(last.get("div", ""))])
	if s.get("season") is Dictionary and int((s["season"] as Dictionary).get("bouts", 0)) > 0:
		var se: Dictionary = s["season"]
		_add(out, "ring", "Ring season %d: %s is %d-%d after %d bouts" % [int(se.get("n", 1)), pilot(), int(se.get("wins", 0)), int(se.get("losses", 0)), int(se.get("bouts", 0))])


static func _casino(out: Array) -> void:
	var since := int(Time.get_unix_time_from_system()) - int(num("casino_hours", 24) * 3600.0)
	var best: Dictionary = {}
	for e in HubState.ledger:
		if String(e.get("cur", "")) != "chips" or int(e.get("t", 0)) < since:
			continue
		if CASINO_WINS.has(String(e.get("reason", ""))) and int(e.get("delta", 0)) > int(best.get("delta", 0)):
			best = e
	if not best.is_empty() and int(best["delta"]) >= int(num("casino_min_chips", 150)):
		var where := {"casino_slots_win": "the slots", "roulette_win": "the wheel", "blackjack_payout": "the blackjack table", "bet_payout": "the Ring bookie"}
		_add(out, "casino", "LUCKY BOLT: %s cashes %s at %s" % [pilot(), HubUI.money(int(best["delta"]), "chips"), String(where.get(String(best["reason"]), "the tables"))])


## Gearhead's best piece today: highest tier, then price.
static func _gearhead(out: Array) -> void:
	var stock := VendorLogic.daily_stock()
	if stock.is_empty():
		return
	var best: Dictionary = stock[0]
	for e in stock:
		var t := int(PartDB.get_part(String(e["id"])).get("tier", 0))
		var bt := int(PartDB.get_part(String(best["id"])).get("tier", 0))
		if t > bt or (t == bt and int(e["price"]) > int(best["price"])):
			best = e
	var id := String(best["id"])
	_add(out, "shop", "GEARHEAD'S: %s (%s) on the shelf today for %s" % [PartDB.part_name(id), PartDB.tier_name(id), HubUI.money(int(best["price"]))])


static func _yard(out: Array) -> void:
	for row in YardConditions.board():
		if not GameState.map_unlocked(String(row["map"])):
			continue
		var c: Dictionary = row["cond"]
		var line := "YARD WATCH %s: %s" % [String(row["name"]), String(c.get("name", ""))]
		if not YardConditions.is_quiet(c) and String(c.get("short", "")) != "":
			line += " (" + String(c["short"]) + ")"
		_add(out, "yard", line + ", " + String(row["weather_name"]).to_lower())


## A few of the old flavour lines, a different few each day.
static func _filler(out: Array) -> void:
	var n := mini(int(num("filler", 3)), PlazaDecor.NEWS.size())
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Progression.today())
	var pool: Array = PlazaDecor.NEWS.duplicate()
	for i in n:
		_add(out, "filler", String(pool.pop_at(rng.randi_range(0, pool.size() - 1))))


# --------------------------------------------------------------- ticker
## The scroll text and where each headline starts in it:
## {"text": String, "spans": [{start, end, kind}]}.
static func ticker(ring: Dictionary = {}) -> Dictionary:
	var text := ""
	var spans: Array = []
	for h in headlines(ring):
		var start := text.length()
		text += String(h["text"]) + SEP
		spans.append({"start": start, "end": text.length(), "kind": String(h["kind"])})
	return {"text": text, "spans": spans}


## The headline kind under character `i` of the scroll text.
static func kind_at(spans: Array, i: int) -> String:
	for s in spans:
		if i >= int(s["start"]) and i < int(s["end"]):
			return String(s["kind"])
	return "filler"


## A headline for Wire to shout: real news first, flavour as a fallback.
static func shout_line(rng: RandomNumberGenerator) -> String:
	var real: Array = headlines().filter(func(h: Dictionary) -> bool: return String(h["kind"]) != "filler")
	if real.is_empty():
		return PlazaDecor.NEWS[rng.randi_range(0, PlazaDecor.NEWS.size() - 1)]
	return String((real[rng.randi_range(0, real.size() - 1)] as Dictionary)["text"])
