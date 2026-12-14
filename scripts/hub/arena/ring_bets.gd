class_name RingBets
extends RefCounted
## Ring side bets (C97 / H41), Chips only. Pure rules; the arena module
## (scripts/hub/modules/arena.gd) moves the Chips and the terminal / booth
## show it in the world. Tuning: data/hub/ring_bets.json.
##
##  - BACK YOURSELF: a stake armed on the Ranked Ring terminal before you pay
##    is taken when the bout is sealed, at fixed odds from the bookmakers'
##    line against the rival you drew. Only on yourself (no betting against
##    your own build). Forfeits lose it. Save key flags.arena.self_bet =
##    {stake, odds, p, rival_id, mode ("sim" | "pilot")} while a bout is on.
##  - GRUDGE CARDS: now and then an exhibition card fight is your nemesis
##    (Red Yard) against a Ring rival. The card fight carries a snapshot of
##    the nemesis ("grudge": {id, name, rank, color, loadout, insts, cls,
##    elo}) so the sealed (seed-committed) fight can't change if the
##    nemesis ranks up before the bell. Side 0 is always the nemesis.

const DATA_PATH := "res://data/hub/ring_bets.json"

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
		_data = d if d is Dictionary else {}
		if _data.is_empty():
			push_error("RingBets: cannot read %s" % DATA_PATH)
			_data = {"_missing": true}
	return _data


static func num(key: String, fallback: float) -> float:
	return float(data().get(key, fallback))


# ======================================================== back yourself
static func stake_steps() -> Array[int]:
	var out: Array[int] = []
	for v in data().get("self_stake_steps", [0, 25, 50, 100, 200]):
		out.append(int(v))
	if out.is_empty() or out[0] != 0:
		out.push_front(0)
	return out


static func max_stake() -> int:
	var s := stake_steps()
	return s[s.size() - 1]


## The next stake step after cur that you can afford (wraps to 0).
static func next_stake(cur: int, chips: int) -> int:
	var steps := stake_steps()
	var i := steps.find(cur)
	for k in range(1, steps.size() + 1):
		var v := steps[(i + k) % steps.size()]
		if v <= chips:
			return v
	return 0


## Fixed decimal odds for backing yourself at a line of p (house fee in).
## Piloted bouts pay a cut of the winnings: the sim line doesn't know how
## well you fly.
static func self_odds(p: float, mode: String = "sim") -> float:
	var o := ArenaBetting.opening_odds(p, num("house_fee", ArenaBetting.HOUSE_FEE))
	if mode == "pilot":
		o = 1.0 + (o - 1.0) * num("pilot_profit_mult", 0.75)
	return floorf(maxf(1.01, o) * 100.0) / 100.0


## Chips paid back on a settled self bet (stake included); 0 if you lost.
static func self_payout(stake: int, odds: float, won: bool) -> int:
	if not won or stake <= 0:
		return 0
	return int(floor(float(stake) * odds + 0.000001))


## The slip line for a settled self bet.
static func self_line(bet: Dictionary, payout: int, forfeit: bool = false) -> String:
	var stake := int(bet.get("stake", 0))
	var head := "Side bet: %s on yourself at x%.2f" % [HubUI.money(stake, "chips"), float(bet.get("odds", 1.0))]
	if payout > 0:
		return head + "  ->  paid %s" % HubUI.money(payout, "chips")
	return head + ("  ->  lost (forfeit)" if forfeit else "  ->  lost")


# ========================================================= grudge cards
## Active nemeses that can headline a grudge card.
static func grudge_candidates() -> Array:
	return NemesisRoster.wanted(3)


## True if this card index rolls a grudge card (deterministic per save).
static func rolls_grudge(index: int, base_seed: int) -> bool:
	var rng := RandomNumberGenerator.new()
	rng.seed = ("grudge-%d-%d" % [base_seed, index]).sha256_text().substr(0, 15).hex_to_int()
	return rng.randf() < num("grudge_chance", 0.3)


## Snapshot of a nemesis for a card fight (JSON-safe).
static func nemesis_fighter(p: Dictionary) -> Dictionary:
	var lf := NemesisRoster.loadout_for(p)
	var lo: Dictionary = lf["loadout"]
	var c := NemesisRoster.color_of(p)
	return {"id": String(p.get("id", "")), "name": String(p.get("callsign", "Nemesis")), "rank": int(p.get("rank", 1)),
		"title": NemesisRoster.rank_title(p), "color": [c.r, c.g, c.b], "loadout": lo.duplicate(),
		"insts": fight_insts(lf["instances"]), "cls": ArenaRivals.weight_class(lo), "elo": ArenaRivals.START_ELO}


## Same trim as the arena's fight_insts (kept here so the rules stay pure).
static func fight_insts(insts: Dictionary) -> Dictionary:
	var out := {}
	for slot in insts:
		var i: Dictionary = insts[slot]
		var o := {"id": i.get("id", ""), "condition": i.get("condition", 1.0), "stars": i.get("stars", 0), "refine": i.get("refine", 0), "affixes": i.get("affixes", [])}
		if i.get("mods", {}) is Dictionary and not (i.get("mods", {}) as Dictionary).is_empty():
			o["mods"] = (i["mods"] as Dictionary).duplicate(true)
		out[slot] = o
	return out


## A grudge card fight: nemesis (side 0) against the same-class rival that
## makes the closest contest. pool: the Ring roster; allowed(i) -> bool
## filters rivals (division caps). Returns {} if no rival fits.
static func make_grudge_fight(index: int, pool: Array, base_seed: int, nem: Dictionary, allowed: Callable = Callable()) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = ("grudge-card-%d-%d-%s" % [base_seed, index, String(nem["id"])]).sha256_text().substr(0, 15).hex_to_int()
	var same: Array[int] = []
	var any: Array[int] = []
	for i in pool.size():
		if bool(pool[i].get("champion", false)):
			continue
		if allowed.is_valid() and not bool(allowed.call(i)):
			continue
		any.append(i)
		if String(pool[i]["cls"]) == String(nem["cls"]):
			same.append(i)
	var cands: Array[int] = same if same.size() > 0 else any
	if cands.is_empty():
		return {}
	# a few random same-class rivals; the closest contest gets booked
	var tries := mini(int(num("grudge_candidates", 3)), cands.size())
	var picked: Array[int] = []
	while picked.size() < tries:
		var c := cands[rng.randi_range(0, cands.size() - 1)]
		if not picked.has(c):
			picked.append(c)
	var best := -1
	var best_p := 0.5
	for c in picked:
		var r: Dictionary = pool[c]
		var p := ArenaCalibration.estimate(nem["loadout"], nem["insts"], r["loadout"], r.get("insts", {}), int(num("grudge_sims", 8)), rng.randi() & 0xffffff)
		if best < 0 or absf(p - 0.5) < absf(best_p - 0.5):
			best = c
			best_p = p
	var rb: Dictionary = pool[best]
	var snap := nem.duplicate(true)
	# the nemesis's rating implied by the line against this rival
	var pc := clampf(best_p, 0.05, 0.95)
	snap["elo"] = int(round(float(rb["elo"]) + 400.0 * log(pc / (1.0 - pc)) / log(10.0)))
	var seed_value := rng.randi_range(1, 0x7ffffffe)
	var ss := ArenaBetting.seed_string(index, seed_value)
	return {
		"index": index,
		"a": -1,
		"b": best,
		"a_id": String(nem["id"]),
		"b_id": String(rb["id"]),
		"grudge": snap,
		"seed": seed_value,
		"seed_str": ss,
		"commit": ArenaBetting.commit(ss),
		"p_a": best_p,
		"pools": ArenaBetting.npc_opening_pools(rng, best_p),
		"bet_side": -1,
		"bet": 0,
	}


static func is_grudge(cf: Dictionary) -> bool:
	return cf.get("grudge") is Dictionary and not (cf["grudge"] as Dictionary).is_empty()
