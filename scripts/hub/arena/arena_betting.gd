class_name ArenaBetting
extends RefCounted
## Pool betting for exhibition fights, in Chips only.
## One pool per robot. Winners get their stake back plus a pro rata share
## of the losing pool after a 7% house fee. If either pool is empty nobody
## can be paid from the other side, so every stake is refunded.
## The fight seed is committed before betting (sha256 of the seed string)
## and revealed after the fight so anyone can check it.

const HOUSE_FEE := 0.07
const MIN_BET := 5


## The house cut right now: HOUSE_FEE, or the Fight Night cut (C101).
static func live_fee() -> float:
	return HubEvents.house_fee(HOUSE_FEE)


## The cut for one card fight: the rate stored when its bets locked (so a
## fight locked in Fight Night still pays no fee after it ends, also when it
## settles on the next launch), else the live cut while bets are open.
static func card_fee(cf: Dictionary) -> float:
	return float(cf["fee"]) if cf.has("fee") else live_fee()


## Chips returned to one bettor (stake included). pools = [pool_a, pool_b]
## including every stake (player and NPC). side/winner: 0 or 1.
static func payout(stake: int, side: int, pools: Array, winner: int, fee: float = HOUSE_FEE) -> int:
	var pa := int(pools[0])
	var pb := int(pools[1])
	if pa <= 0 or pb <= 0:
		return stake  # refund: one side had no bets
	if side != winner:
		return 0
	var win_pool := float(pools[winner])
	var lose_pool := float(pools[1 - winner])
	return stake + int(floor(float(stake) * lose_pool * (1.0 - fee) / win_pool + 0.000001))


## Whole-pool settlement summary: {refund, fee, paid_out}.
static func settle(pools: Array, winner: int, fee: float = HOUSE_FEE) -> Dictionary:
	var pa := int(pools[0])
	var pb := int(pools[1])
	if pa <= 0 or pb <= 0:
		return {"refund": true, "fee": 0, "paid_out": pa + pb}
	var lose_pool := int(pools[1 - winner])
	var house := int(ceil(float(lose_pool) * fee))
	return {"refund": false, "fee": house, "paid_out": pa + pb - house}


## Current decimal odds for one side from the pools (what 1 Chip returns).
static func pool_odds(pools: Array, side: int, fee: float = HOUSE_FEE) -> float:
	var mine := float(pools[side])
	var other := float(pools[1 - side])
	if mine <= 0.0 or other <= 0.0:
		return 1.0
	return 1.0 + other * (1.0 - fee) / mine


## Opening decimal odds from a win probability, house fee included.
static func opening_odds(p_win: float, fee: float = HOUSE_FEE) -> float:
	p_win = clampf(p_win, 0.03, 0.97)
	return maxf(1.01, 1.0 + (1.0 - p_win) / p_win * (1.0 - fee))


static func seed_string(index: int, seed_value: int) -> String:
	return "ring-exhibition-%d-%d" % [index, seed_value]


static func commit(seed_str: String) -> String:
	return seed_str.sha256_text()


static func verify(seed_str: String, commit_hash: String) -> bool:
	return seed_str.sha256_text() == commit_hash


## A new card fight between two rivals (deterministic for index + base seed;
## the arena salts base_seed per save). p_func(a, b) -> chance a beats b
## (calibrated from the sim); defaults to the Elo expectation.
## Exhibition pairings: a rating gap of CLOSE_ELO makes a same-class pairing
## e (2.7x) times less likely.
const CLOSE_ELO := 180.0


static func make_card_fight(index: int, pool: Array, base_seed: int, p_func: Callable = Callable()) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	# sha256 mixing: nearby seeds would give correlated first draws
	rng.seed = ("card-%d-%d" % [base_seed, index]).sha256_text().substr(0, 15).hex_to_int()
	var a := rng.randi_range(0, pool.size() - 1)
	var b := a
	# prefer same weight class
	var same: Array[int] = []
	for i in pool.size():
		if i != a and String(pool[i]["cls"]) == String(pool[a]["cls"]):
			same.append(i)
	if same.size() > 0 and rng.randf() < 0.8:
		# Prefer a close rating so the card isn't mostly foregone conclusions
		# (playtest 2 RING-7: 60% of fights had a 95%+ favourite).
		var wsum := 0.0
		var ws: Array[float] = []
		for i in same:
			var w := exp(-absf(float(pool[i]["elo"]) - float(pool[a]["elo"])) / CLOSE_ELO)
			ws.append(w)
			wsum += w
		var roll := rng.randf() * wsum
		b = same[same.size() - 1]
		for k in same.size():
			roll -= ws[k]
			if roll <= 0.0:
				b = same[k]
				break
	while b == a:
		b = rng.randi_range(0, pool.size() - 1)
	var seed_value := rng.randi_range(1, 0x7ffffffe)
	var ss := seed_string(index, seed_value)
	var p_a := float(p_func.call(a, b)) if p_func.is_valid() else ArenaRivals.expected(float(pool[a]["elo"]), float(pool[b]["elo"]))
	return {
		"index": index,
		"a": a,
		"b": b,
		"a_id": String(pool[a]["id"]),   # stable ids: indices move when the roster grows
		"b_id": String(pool[b]["id"]),
		"seed": seed_value,
		"seed_str": ss,
		"commit": commit(ss),
		"p_a": p_a,
		"pools": npc_opening_pools(rng, p_a),
		"bet_side": -1,
		"bet": 0,
	}


## Opening NPC money on each side, roughly following the favourite.
static func npc_opening_pools(rng: RandomNumberGenerator, p_a: float) -> Array:
	var total := rng.randi_range(400, 2400)
	var share := clampf(p_a + rng.randf_range(-0.12, 0.12), 0.08, 0.92)
	var pa := int(total * share)
	return [pa, total - pa]


## Simulated NPC bettors adding to the pools (called every few seconds).
## Returns the bets added as [[side, amount], ...] (for the booth queue).
static func npc_add(rng: RandomNumberGenerator, fight: Dictionary) -> Array:
	var added: Array = []
	var p_a := float(fight.get("p_a", 0.5))
	var pools: Array = fight["pools"]
	var n := rng.randi_range(0, 3)
	for i in n:
		var amt := rng.randi_range(5, 120)
		if rng.randf() < 0.04:
			amt *= 10  # a whale
		var side := 0 if rng.randf() < clampf(p_a + rng.randf_range(-0.2, 0.2), 0.05, 0.95) else 1
		pools[side] = int(pools[side]) + amt
		added.append([side, amt])
	return added


## True if the player's build is one of the fighters (then they cannot bet).
static func build_in_fight(fight_loadouts: Array, player_lo: Dictionary) -> bool:
	for lo in fight_loadouts:
		if ArenaRivals.same_build(lo, player_lo):
			return true
	return false
