class_name ArenaCalibration
extends RefCounted
## Calibrates the Ring's rival ratings from real fight-sim strength.
##
## Every rival build (plus the free starter build as the anchor) fights every
## other one SEEDS_PER_PAIR times in ArenaSim, and a Bradley-Terry fit turns
## the win counts into Elo ratings. The scale is shifted so the starter
## build sits at ANCHOR_ELO (= ArenaRivals.START_ELO): a new pilot at 1000
## is matched with rivals they beat about half the time.
##
## The result also keeps the head-to-head win counts, which the bookie uses
## for exhibition odds (they reflect real matchups, not just ratings).
##
## Results are keyed by a fingerprint of every build's effective stats, the
## weapon behaviour data and VERSION. A fresh copy ships in
## data/hub/arena_ratings.json (regenerate with
##   godot --headless --path . res://tests/arena_calibrate.tscn
## ). When part data changes and the shipped copy goes stale, the game
## recalibrates on a background thread, uses the old ratings meanwhile and
## caches the new ones in user://arena_ratings.json.

const VERSION := 1
const SHIPPED_PATH := "res://data/hub/arena_ratings.json"
const CACHE_PATH := "user://arena_ratings.json"
const SEEDS_PER_PAIR := 6
const ANCHOR_ELO := 1000
const STARTER_ID := "starter"
const PRIOR_GAMES := 2.0
const CombatConfig := preload("res://scripts/combat/combat_config.gd")

static var _current: Dictionary = {}
static var _thread: Thread = null
static var _thread_fp: String = ""


## The builds that get rated: the rival pool plus the starter anchor.
## Each entry: {id, loadout, insts}.
static func builds(pool: Array) -> Array:
	var out: Array = [{"id": STARTER_ID, "loadout": PartDB.starter_loadout.duplicate(), "insts": {}}]
	for r in pool:
		out.append({"id": String(r["id"]), "loadout": r["loadout"], "insts": r.get("insts", {})})
	return out


static func fingerprint(blds: Array) -> String:
	var sig: Array = [VERSION, SEEDS_PER_PAIR, ArenaSim.DAMAGE_SCALE, ArenaSim.SPEED_SCALE, CombatConfig.section("models"), HeatModel.data()]
	for b in blds:
		var st := GameState.compute_stats(b["loadout"], b["insts"])
		sig.append([b["id"], st["part_data"], st["mods"]])
	return JSON.stringify(sig, "", true).sha256_text()


## Ratings for this pool: {fingerprint, elo: {id: int}, pairs: {"a|b": [wins_a, n]}}
## or {} while a background recalibration is still running.
static func ratings_for(pool: Array) -> Dictionary:
	var blds := builds(pool)
	var fp := fingerprint(blds)
	if String(_current.get("fingerprint", "")) == fp:
		return _current
	for path in [SHIPPED_PATH, CACHE_PATH]:
		var d := _load(path)
		if String(d.get("fingerprint", "")) == fp:
			_current = d
			return _current
	_start_thread(blds, fp)
	return {}


## Call every frame while ratings_for() returned {}. True once fresh
## ratings are ready (then ratings_for() returns them).
static func poll() -> bool:
	if _thread == null or _thread.is_alive():
		return false
	var res: Variant = _thread.wait_to_finish()
	_thread = null
	if res is Dictionary and not (res as Dictionary).is_empty():
		_current = res
		_save(CACHE_PATH, _current)
		return true
	return false


static func busy() -> bool:
	return _thread != null


## Blocks until any background run has finished (tests and tools).
static func wait() -> void:
	while busy():
		if not poll():
			OS.delay_msec(20)


static func _start_thread(blds: Array, fp: String) -> void:
	if _thread != null:
		if _thread_fp == fp:
			return
		_thread.wait_to_finish()
		_thread = null
	# Warm the lazy static caches on the main thread before going wide.
	CombatConfig.data()
	BuildStats._loot_script()
	_thread_fp = fp
	_thread = Thread.new()
	_thread.start(compute.bind(blds.duplicate(true), fp))


## Full round robin + Bradley-Terry fit. ~14 ms per fight; 25 builds x 6
## seeds is about 1,800 fights (20-30 s), so call it off the main thread.
static func compute(blds: Array, fp: String = "") -> Dictionary:
	var n := blds.size()
	var wins := []
	var games := []
	for i in n:
		wins.append(PackedInt32Array())
		games.append(PackedInt32Array())
		wins[i].resize(n)
		games[i].resize(n)
	var pairs := {}
	for i in n:
		for j in range(i + 1, n):
			var wi := 0
			for s in SEEDS_PER_PAIR:
				var seed_value := ("cal-%s-%s-%d" % [blds[i]["id"], blds[j]["id"], s]).hash() & 0x7ffffffe
				var swap := s % 2 == 1  # both sides of the ring
				var a: Dictionary = blds[j] if swap else blds[i]
				var b: Dictionary = blds[i] if swap else blds[j]
				var res := ArenaSim.simulate(a["loadout"], b["loadout"], seed_value, {"inst_a": a["insts"], "inst_b": b["insts"]})
				var i_won := (int(res["winner"]) == 1) if swap else (int(res["winner"]) == 0)
				if i_won:
					wi += 1
			wins[i][j] = wi
			wins[j][i] = SEEDS_PER_PAIR - wi
			games[i][j] = SEEDS_PER_PAIR
			games[j][i] = SEEDS_PER_PAIR
			pairs[pair_key(String(blds[i]["id"]), String(blds[j]["id"]))] = [wi, SEEDS_PER_PAIR] if String(blds[i]["id"]) < String(blds[j]["id"]) else [SEEDS_PER_PAIR - wi, SEEDS_PER_PAIR]
	var elo := _fit(wins, games)
	var shift := float(ANCHOR_ELO) - elo[0]   # starter is entry 0
	var out := {}
	for i in n:
		out[String(blds[i]["id"])] = int(round(elo[i] + shift))
	return {"version": VERSION, "fingerprint": fp if fp != "" else fingerprint(blds), "elo": out, "pairs": pairs}


## Bradley-Terry (MM algorithm) with a prior (PRIOR_GAMES virtual wins and
## as many losses against an average opponent) so unbeaten builds stay finite
## and a handful of one-sided fights doesn't stretch the ladder too far.
static func _fit(wins: Array, games: Array) -> PackedFloat64Array:
	var n := wins.size()
	var g := PackedFloat64Array()
	g.resize(n)
	g.fill(1.0)
	for it in 300:
		var ng := PackedFloat64Array()
		ng.resize(n)
		for i in n:
			var w := PRIOR_GAMES
			var den := 2.0 * PRIOR_GAMES / (g[i] + 1.0)
			for j in n:
				if i == j or games[i][j] == 0:
					continue
				w += float(wins[i][j])
				den += float(games[i][j]) / (g[i] + g[j])
			ng[i] = w / den
		# normalise (geometric mean 1) to keep numbers sane
		var lg := 0.0
		for i in n:
			lg += log(ng[i])
		var norm := exp(lg / n)
		for i in n:
			g[i] = ng[i] / norm
	var elo := PackedFloat64Array()
	elo.resize(n)
	for i in n:
		elo[i] = 400.0 * log(g[i]) / log(10.0)
	return elo


static func pair_key(a: String, b: String) -> String:
	return a + "|" + b if a < b else b + "|" + a


## Head-to-head chance that id_a beats id_b: the sim win counts blended
## with the Elo expectation (counts from a handful of fights are noisy).
static func matchup(ratings: Dictionary, id_a: String, id_b: String, elo_a: float, elo_b: float) -> float:
	var p_elo := ArenaRivals.expected(elo_a, elo_b)
	var pr: Variant = (ratings.get("pairs", {}) as Dictionary).get(pair_key(id_a, id_b))
	if not pr is Array:
		return p_elo
	var w := float(pr[0])
	var nn := float(pr[1])
	if id_a > id_b:
		w = nn - w
	const PRIOR := 4.0
	return (w + PRIOR * p_elo) / (nn + PRIOR)


## Win chance of one build against another from a quick batch of sims
## (the bookmaker's line for ranked fights). Laplace-smoothed.
static func estimate(lo_a: Dictionary, insts_a: Dictionary, lo_b: Dictionary, insts_b: Dictionary, fights: int = 12, salt: int = 0) -> float:
	var w := estimate_wins(lo_a, insts_a, lo_b, insts_b, salt, 0, fights)
	return (float(w) + 1.0) / (float(fights) + 2.0)


## Wins of build A in sims `from` .. `to - 1` of estimate() (lets a caller
## spread one estimate over several frames).
static func estimate_wins(lo_a: Dictionary, insts_a: Dictionary, lo_b: Dictionary, insts_b: Dictionary, salt: int, from: int, to: int) -> int:
	var w := 0
	for s in range(from, to):
		var swap := s % 2 == 1
		var seed_value := ("est-%d-%d" % [salt, s]).hash() & 0x7ffffffe
		var res: Dictionary
		if swap:
			res = ArenaSim.simulate(lo_b, lo_a, seed_value, {"inst_a": insts_b, "inst_b": insts_a})
		else:
			res = ArenaSim.simulate(lo_a, lo_b, seed_value, {"inst_a": insts_a, "inst_b": insts_b})
		if int(res["winner"]) == (1 if swap else 0):
			w += 1
	return w


static func save_shipped(d: Dictionary) -> void:
	_save(SHIPPED_PATH, d)


static func _load(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var d: Variant = JSON.parse_string(f.get_as_text())
	if not d is Dictionary or int((d as Dictionary).get("version", 0)) != VERSION:
		return {}
	return d


static func _save(path: String, d: Dictionary) -> void:
	if path.begins_with("user://"):
		SafeSave.write_json(path, d, "\t")  # C35: crash-safe cache write
		return
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(d, "\t", true))
