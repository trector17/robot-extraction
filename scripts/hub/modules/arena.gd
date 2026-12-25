extends Node3D
## THE RING: the hub's robot combat venue (zone "arena", north of the plaza).
##
##  - octagonal ring with barrier, floor saws and flame vents, tiered stands
##    with a cheering crowd, floodlights, a big screen (current/next fight and
##    the leaderboard) and the neon "THE RING" entrance arch
##  - everything is in-world (no popup windows):
##  - Bookie's booth (ArenaBooth): chips stacked on trays, live odds board,
##    printed tickets, payouts slid across the counter. Pool betting in Chips
##    on a rolling card of NPC exhibition fights (7% house fee, seed hash
##    committed before betting and revealed after)
##  - Ranked Ring terminal (ArenaTerminal): 3D screen with your build vs the
##    matched rival, push buttons ENTER / WATCH LIVE / QUICK RESULT, result
##    slips. Parts are never lost in the Ring.
##  - Replay shelf (ArenaReplayShelf): the last 5 fights as clickable tapes
##  - Stands: take a seat (the camera pans there); drone and robot POV cams,
##    live part-health bars on the big screen, announcer, crowd reactions
##
## Fights are simulated by ArenaSim (deterministic) and played back by
## ArenaPlayback. Persistent state lives in HubState.flags["arena"].

const Architecture := preload("res://scripts/hub/arena/arena_architecture.gd")

const ENTRY_FEE := 25
const WIN_CREDITS := 140
const WIN_FAME := 10
const REPAIR_PER_HP := 0.2   # legacy: exhibitions and old saves; ranked bouts use REPAIR_FULL
## Ranked purse scales with the bookmaker's line against the drawn rival:
## WIN_CREDITS * PURSE_SCALE * (1 - p): an even bout pays 175, a sure thing
## PURSE_MIN, a long shot up to PURSE_MAX (playtest 2 RING-8/9). Tuned with
## tests/arena_calibrate.tscn: the starter nets about +1 Cr a fight over 200
## (+141 in its first 20, was +1,106) and a 61%-win heavy build +5 (was -6).
const PURSE_SCALE := 2.5
const PURSE_MIN := 40
const PURSE_MAX := 400
## A rival the line gives you less than this against leaves your bracket
## while there are enough others.
const LONG_SHOT := 0.08
## Repair bill for losing every HP point, whatever the frame weighs: the bill
## is the share of HP lost x this (RING-9: heavy builds paid per HP).
const REPAIR_FULL := 35
const HISTORY_MAX := 5
const RESULTS_MAX := 5
const CARD_SIZE := 3
const POOL_SEED := 4242      # the rival roster (same characters on every save)
const ODDS_FIGHTS := 24      # sims behind the bookmaker's line for a sealed ranked fight
const BRACKET_FIGHTS := 12   # sims per rival behind the pre-entry bracket line
const INTERMISSION := 75.0
const FLOOR_Y := 0.3
const RING_R := 7.2          # octagon circumradius
const CROWD_SIZE := 44
const MAGENTA := Color(1.0, 0.2, 0.75)
const GATE_HALF := 3.0
const GATE_X := 10.2           # ring gates (robot tunnels) on the west / east axis
const INTRO_TIME := 3.2        # robots rolling in from the gates
const BAR_W := 5.0             # big-screen health bar length
const STANDS_EYE := Vector3(-10.6, 3.7, 10.0)   # seat, relative to the ring centre

var hub: Hub
var center: Vector3
var pool: Array = []
var playback: ArenaPlayback
var pending: Dictionary = {}          # sealed ranked fight waiting to be revealed
var auto_card: bool = true            # exhibition fights start by themselves
var card_countdown: float = INTERMISSION
var excitement: float = 0.2
var crowd: Array = []
var fight_night_fans: Array = []      # C101: hidden until Fight Night (set_packed)
var saws: Array = []
var vent_flames: Array = []
var neon_mats: Array = []
var flame_light: OmniLight3D
var ring_light: OmniLight3D
var screen_now: Label3D
var screen_board: Label3D
var odds_board: Label3D
var kiosk_it: HubInteractable       # terminal walk-up
var betting_it: HubInteractable     # bookie booth walk-up
var replay_it: HubInteractable      # replay shelf walk-up
var stands_it: HubInteractable      # seat in the stands
var booth: ArenaBooth
var terminal: ArenaTerminal
var shelf: ArenaReplayShelf
var watching: bool = false          # camera is in the stands (focus owned by this module)
var watch_cam: int = 0              # 0 stands, 1 drone, 2/3 robot POV
var announcer: Node3D
var announcer_parts: Dictionary = {}
var rival_waiting: Node3D
var gates: Array = []
var live_panel: Node3D
var live_ui: Dictionary = {}
var screen_result: Label3D
var _watch_settle: float = 0.0
var _watch_look: Vector3 = Vector3.ZERO
var _announcer_out: bool = false
var _announcer_timer: float = 3.0
var _ko_fx_done: bool = false
var _screen_result_t: float = 0.0
var last_summary: Dictionary = {}
var _live_card_index: int = -1
var _t: float = 0.0
var _npc_timer: float = 0.0
var _screen_timer: float = 0.0
var _npc_rng := RandomNumberGenerator.new()
var ratings: Dictionary = {}          # ArenaCalibration result ({} while recalibrating)
## {key, p} for the ranked terminal line. Static: the key hashes every input
## (builds, rival, sim count), so a rebuilt hub reuses the lines the last one
## simulated instead of re-running the sims on every hub load.
static var _odds_cache: Dictionary = {}
## While true, ranked_odds() answers 0.5 for a line it hasn't simulated (and
## doesn't cache it) instead of running the sims; the terminal sets it for its
## first draw during the hub build and fills the lines in over the next frames
## (warm_odds), so the sims don't run inside the load.
var odds_defer := false
var odds_missed := false   # a deferred ranked_odds() answered with the placeholder
var _odds_part: Dictionary = {}       # key -> {w, s}: a line's sims, part way done
var _piloted_summary: Dictionary = {}  # a piloted bout settled on load
var title_armed: bool = false          # TITLE SHOT pressed: the next entry fights the champion (C94)
var title_case: RingTitleCase
var _season_report: Dictionary = {}    # a season that ran out of days while you were away
var self_stake: int = 0                # BACK YOURSELF stake armed on the terminal, taken when the next bout is sealed (C97)
var force_grudge: int = -1             # tests: 1 = next new card fight is a grudge card, 0 = never, -1 = roll
var _lost_self_bet: Dictionary = {}    # a side bet whose bout never settled (game killed mid sim bout)


func setup(p_hub: Hub) -> void:
	hub = p_hub
	center = Hub.zone_center("arena") + Vector3(0, 0, -1)
	_npc_rng.seed = int(Time.get_ticks_usec())
	var t := Time.get_ticks_usec()
	_load_state()
	hub._tick("arena:state", t); t = Time.get_ticks_usec()
	_build_shell()
	hub._tick("arena:shell", t); t = Time.get_ticks_usec()
	_build_ring()
	hub._tick("arena:ring", t); t = Time.get_ticks_usec()
	_build_stands()
	hub._tick("arena:stands", t); t = Time.get_ticks_usec()
	_build_crowd()
	hub._tick("arena:crowd", t); t = Time.get_ticks_usec()
	_build_screen()
	hub._tick("arena:screen", t); t = Time.get_ticks_usec()
	_build_gate()
	hub._tick("arena:gate", t); t = Time.get_ticks_usec()
	_build_kiosks()
	hub._tick("arena:kiosks", t); t = Time.get_ticks_usec()
	_build_title_case()
	hub._tick("arena:title_case", t); t = Time.get_ticks_usec()
	_build_ring_gates()
	hub._tick("arena:ring_gates", t); t = Time.get_ticks_usec()
	_build_announcer()
	hub._tick("arena:announcer", t); t = Time.get_ticks_usec()
	_build_lights()
	hub._tick("arena:lights", t); t = Time.get_ticks_usec()
	_refresh_screens()
	hub._tick("arena:refresh_screens", t)
	if not _piloted_summary.is_empty():
		if not _season_report.is_empty():
			_piloted_summary["season_end"] = _season_report
			(_piloted_summary["lines"] as Array).append_array(_season_report["lines"])
		_welcome_back.call_deferred(_piloted_summary)
		_piloted_summary = {}
	elif not _season_report.is_empty():
		_season_result.call_deferred(_season_report)
	_season_report = {}
	if not _lost_self_bet.is_empty():
		hub.toast.call_deferred("THE RING: your sealed sim bout never finished (the game closed). " + RingBets.self_line(_lost_self_bet, 0, true), 7.0)
		_lost_self_bet = {}


func _exit_tree() -> void:
	# Leaving the hub mid-fight: the entry fee is paid, so settle the result.
	if not pending.is_empty():
		settle_ranked()
	watching = false


# ================================================================== state
func state() -> Dictionary:
	if typeof(HubState.flags.get("arena")) != TYPE_DICTIONARY:
		HubState.flags["arena"] = {}
	var s: Dictionary = HubState.flags["arena"]
	var defaults := {"elo": ArenaRivals.START_ELO, "wins": 0, "losses": 0, "fights": 0,
		"rivals": {}, "history": [], "card": [], "card_next": 0, "results": [],
		"card_salt": 0, "calib": ""}
	for k in defaults:
		if not s.has(k):
			s[k] = defaults[k]
	RingTitles.ensure(s, int(s["elo"]))
	return s


func _load_state() -> void:
	var s := state()
	pool = ArenaRivals.generate_pool(POOL_SEED)
	# Exhibition seeds are salted per save, so fight results can't be known
	# from another save (or looked up) before betting.
	if int(s["card_salt"]) == 0:
		s["card_salt"] = randi_range(1, 0x7ffffffe)
	_apply_ratings()
	var saved: Dictionary = s["rivals"]
	for r in pool:
		if saved.has(r["id"]):
			var d: Dictionary = saved[r["id"]]
			r["elo"] = int(d.get("elo", r["elo"]))
			r["wins"] = int(d.get("w", r["wins"]))
			r["losses"] = int(d.get("l", r["losses"]))
	# Normalise JSON numbers. A fight that was live when we left is settled
	# now (bets were locked and its seeded result is fixed); unlocking it
	# would let a player bet on a fight they already watched.
	var card: Array = s["card"]
	var was_live: Array = []
	for cf in card:
		_normalise_card_fight(cf)
		if bool(cf.get("live", false)):
			was_live.append(cf)
	for cf in was_live:
		var payload := _card_payload(cf)
		_settle_card(cf, payload["result"], payload["names"])
	_ensure_card()
	_piloted_summary = settle_piloted()
	# A side bet still open now belongs to a sim bout that never settled (the
	# game was killed mid-fight; sealed sim bouts aren't saved): it is lost,
	# like a forfeit, so killing the game can't take a losing bet back.
	if s.has("self_bet"):
		_lost_self_bet = s["self_bet"]
		s.erase("self_bet")
		HubState.save_game()
	# A season can run out of days while you are away: close it on the way in.
	_season_report = _roll_season()


## Rival Elo comes from real sim strength (ArenaCalibration, 1000 = the free
## starter build). Ladder drift saved in this save only applies on top of
## the same calibration; a new one (part data changed) resets it.
func _apply_ratings() -> void:
	ratings = ArenaCalibration.ratings_for(pool)
	if ratings.is_empty():
		return  # recalibrating in the background; keep the fallback Elo for now
	var s := state()
	var elo: Dictionary = ratings["elo"]
	for r in pool:
		if elo.has(r["id"]):
			r["elo"] = int(elo[r["id"]])
	if String(s["calib"]) != String(ratings["fingerprint"]):
		s["calib"] = String(ratings["fingerprint"])
		for id in (s["rivals"] as Dictionary):
			(s["rivals"][id] as Dictionary).erase("elo")
	_odds_cache = {}


## Chance that pool rival a beats pool rival b (head-to-head sim record
## blended with Elo). Used for the exhibition opening odds.
func matchup_p(a: int, b: int) -> float:
	var ra: Dictionary = pool[a]
	var rb: Dictionary = pool[b]
	return ArenaCalibration.matchup(ratings, String(ra["id"]), String(rb["id"]), float(ra["elo"]), float(rb["elo"]))


## Owned instances a fight reads, trimmed to what the sim needs (no cargo
## holds or uids) so they can be kept in the replay history.
static func fight_insts(insts: Dictionary) -> Dictionary:
	var out := {}
	for slot in insts:
		var i: Dictionary = insts[slot]
		var o := {"id": i.get("id", ""), "condition": i.get("condition", 1.0), "stars": i.get("stars", 0), "refine": i.get("refine", 0), "affixes": i.get("affixes", [])}
		if i.get("mods", {}) is Dictionary and not (i.get("mods", {}) as Dictionary).is_empty():
			o["mods"] = (i["mods"] as Dictionary).duplicate(true)
		out[slot] = o
	return out


## The bookmaker's (sim) line for a ranked fight: your real build (with its
## instances) against one rival, from a batch of sims. opp -1 = the sealed
## fight's rival (-1.0 if none is sealed). The sims are seeded from the
## build and rival, so the line only moves when one of them changes.
func ranked_odds(opp: int = -1, fights: int = ODDS_FIGHTS) -> float:
	if opp < 0:
		if pending.is_empty():
			return -1.0
		opp = int(pending["opp"])
	var r: Dictionary = pool[opp]
	var mine := fight_insts(GameState.equipped_instances())
	var key := _odds_key(r, mine, fights)
	if not _odds_cache.has(key):
		if odds_defer:
			odds_missed = true
			return 0.5   # placeholder; warm_odds() fills the real line in later
		if _odds_cache.size() > 16:
			_odds_cache.clear()
		_odds_cache[key] = ArenaCalibration.estimate(GameState.loadout, mine, r["loadout"], r.get("insts", {}), fights, key.substr(0, 7).hex_to_int())
	return float(_odds_cache[key])


func _odds_key(r: Dictionary, mine: Dictionary, fights: int) -> String:
	return JSON.stringify([GameState.loadout, mine, r["id"], r["loadout"], fights], "", true).sha256_text()


## The (rival, sim count) lines the ranked terminal's screen shows right now.
func odds_needed() -> Array:
	var out: Array = []
	var sealed := not pending.is_empty()
	var kind: String = String(pending.get("bout", "")) if sealed else title_kind()
	var opp: int = int(pending["opp"]) if sealed else title_opponent(kind)
	if sealed or opp >= 0:
		out.append([opp, ODDS_FIGHTS])
	else:
		var cands := ArenaRivals.bracket(pool, ArenaRivals.weight_class(GameState.loadout), player_elo(), GameState.loadout, FameRank.champions_open(), FameRank.rival_max_tier())
		for i in cands.slice(0, ArenaRivals.BRACKET_SIZE + 3):
			out.append([int(i), BRACKET_FIGHTS])
			out.append([int(i), ODDS_FIGHTS])   # bracket_purses() reads the full-count line of each rival
	return out


## Runs the sims behind the terminal's lines a few at a time, for at most
## `budget_usec` per call, and returns true once every line is cached. The
## numbers are the ones ranked_odds() would have produced (same key, same
## seeds, same sims in the same order).
func warm_odds(budget_usec: int) -> bool:
	var t0 := Time.get_ticks_usec()
	var mine := fight_insts(GameState.equipped_instances())
	for pair in odds_needed():
		var r: Dictionary = pool[int(pair[0])]
		var fights := int(pair[1])
		var key := _odds_key(r, mine, fights)
		if _odds_cache.has(key):
			continue
		var st: Dictionary = _odds_part.get(key, {"w": 0, "s": 0})
		var salt := key.substr(0, 7).hex_to_int()
		while int(st["s"]) < fights:
			st["w"] = int(st["w"]) + ArenaCalibration.estimate_wins(GameState.loadout, mine, r["loadout"], r.get("insts", {}), salt, int(st["s"]), int(st["s"]) + 1)
			st["s"] = int(st["s"]) + 1
			if Time.get_ticks_usec() - t0 > budget_usec:
				_odds_part[key] = st
				return false
		_odds_part.erase(key)
		if _odds_cache.size() > 16:
			_odds_cache.clear()
		_odds_cache[key] = (float(st["w"]) + 1.0) / (float(fights) + 2.0)
	return true


## The rivals your next ranked entry can draw (the closest-rated in your
## weight class). Which one you get is rolled when you pay.
##
## Named champions only take on pilots of a high enough Fame rank (D6), and
## your division caps the rivals' part tiers (ECON-3). A
## rival the bookmakers give you under LONG_SHOT against is skipped while
## enough closer contests remain, so a near-0% champion doesn't come round
## every third fight (playtest 2 RING-6).
func ranked_bracket() -> Array:
	var cands := ArenaRivals.bracket(pool, ArenaRivals.weight_class(GameState.loadout), player_elo(), GameState.loadout, FameRank.champions_open(), FameRank.rival_max_tier())
	cands = cands.slice(0, ArenaRivals.BRACKET_SIZE + 3)
	var fair := cands.filter(func(i: int) -> bool: return ranked_odds(i, BRACKET_FIGHTS) >= LONG_SHOT)
	if fair.size() >= ArenaRivals.BRACKET_SIZE:
		cands = fair
	return cands.slice(0, ArenaRivals.BRACKET_SIZE)


## Sim line before you enter: the average over the bracket you can draw.
func bracket_odds() -> float:
	var b := ranked_bracket()
	var tot := 0.0
	for i in b:
		tot += ranked_odds(int(i), BRACKET_FIGHTS)
	return tot / maxf(1.0, float(b.size()))


## Legacy saves stored only pool indices; the roster was 15 generated
## rivals followed by the champions back then.
const LEGACY_POOL_SIZE := 15


func _normalise_card_fight(cf: Dictionary) -> void:
	for k in ["index", "a", "b", "seed", "bet_side", "bet"]:
		cf[k] = int(cf.get(k, 0))
	# Resolve fighters by stable rival id so a roster change can't swap the
	# robots on a ticket that's already been bought.
	for side in ["a", "b"]:
		var key: String = side + "_id"
		if not cf.has(key):
			var old := int(cf[side])
			cf[key] = "r%d" % old if old < LEGACY_POOL_SIZE else "c%d" % (old - LEGACY_POOL_SIZE)
		var idx := rival_index(String(cf[key]))
		if idx >= 0:
			cf[side] = idx
	var pools: Array = cf.get("pools", [0, 0])
	cf["pools"] = [int(pools[0]), int(pools[1])]


func _save_rival(r: Dictionary) -> void:
	(state()["rivals"] as Dictionary)[r["id"]] = {"elo": int(r["elo"]), "w": int(r["wins"]), "l": int(r["losses"])}


## Pool index of a rival id ("r3", "c0"), or -1.
func rival_index(id: String) -> int:
	for i in pool.size():
		if String(pool[i]["id"]) == id:
			return i
	return -1


func player_elo() -> int:
	return int(state()["elo"])


func player_name() -> String:
	return String(HubState.profile.get("callsign", "You"))


func player_record() -> String:
	var s := state()
	return "%d-%d" % [int(s["wins"]), int(s["losses"])]


func card() -> Array:
	return state()["card"]


func _ensure_card() -> void:
	var s := state()
	var c: Array = s["card"]
	while c.size() < CARD_SIZE:
		var nf := _grudge_card(int(s["card_next"]))
		if nf.is_empty():
			nf = ArenaBetting.make_card_fight(int(s["card_next"]), pool, int(s["card_salt"]), matchup_p)
		s["card_next"] = int(s["card_next"]) + 1
		if c.size() > 0:
			var prev: Dictionary = c[c.size() - 1]
			var same := (int(prev["a"]) == int(nf["a"]) and int(prev["b"]) == int(nf["b"])) or (int(prev["a"]) == int(nf["b"]) and int(prev["b"]) == int(nf["a"]))
			if same:
				continue  # no rematch back to back on the card
		c.append(nf)


## A grudge card for this card index (C97): your nemesis vs a Ring rival,
## now and then while you have one and none is on the card. {} if not.
func _grudge_card(index: int) -> Dictionary:
	if force_grudge == 0:
		return {}
	for cf in card():
		if RingBets.is_grudge(cf):
			return {}
	var nems := RingBets.grudge_candidates()
	if nems.is_empty():
		return {}
	if force_grudge < 0 and not RingBets.rolls_grudge(index, int(state()["card_salt"])):
		return {}
	force_grudge = -1
	var nem := RingBets.nemesis_fighter(nems[posmod(index, nems.size())])
	var cap := FameRank.rival_max_tier()
	return RingBets.make_grudge_fight(index, pool, int(state()["card_salt"]), nem,
		func(i: int) -> bool: return ArenaRivals.rival_tier(pool[i]) <= cap)


## One side of a card fight as a rival-like {id, name, loadout, insts, cls,
## elo}: a Ring rival, or the nemesis snapshot on a grudge card (side 0).
func card_fighter(cf: Dictionary, side: int) -> Dictionary:
	if side == 0 and RingBets.is_grudge(cf):
		return cf["grudge"]
	return pool[int(cf["b" if side == 1 else "a"])]


func history() -> Array:
	return state()["history"]


func _push_history(entry: Dictionary) -> void:
	var h := history()
	h.append(entry)
	while h.size() > HISTORY_MAX:
		h.pop_front()


static func repair_cost(damage_taken: float) -> int:
	return int(round(damage_taken * REPAIR_PER_HP))


## Ranked repair bill from the share of HP lost (0..1).
static func repair_bill(share_lost: float) -> int:
	return int(round(clampf(share_lost, 0.0, 1.0) * REPAIR_FULL))


## Ranked win purse for a bout the bookmakers give you p of winning.
static func purse_for(p: float) -> int:
	return clampi(int(round(WIN_CREDITS * PURSE_SCALE * (1.0 - clampf(p, 0.0, 1.0)) / 5.0)) * 5, PURSE_MIN, PURSE_MAX)


## [low, high] win purse over the rivals your next entry can draw.
func bracket_purses() -> Array:
	var lo := PURSE_MAX
	var hi := PURSE_MIN
	for i in ranked_bracket():
		var pp := _fight_night(purse_for(ranked_odds(int(i))))
		lo = mini(lo, pp)
		hi = maxi(hi, pp)
	return [lo, hi]


static func _share(taken: float, hp: Variant) -> float:
	var tot := 0.0
	if hp is Dictionary:
		for k in hp:
			tot += float(hp[k])
	else:
		tot = float(hp)
	return taken / tot if tot > 0.0 else 0.0


## Leaderboard rows sorted by rating: {name, elo, cls, record, build, you}.
func leaderboard() -> Array:
	var rows: Array = []
	for r in pool:
		rows.append({"name": r["name"], "elo": int(r["elo"]), "cls": r["cls"], "record": "%d-%d" % [int(r["wins"]), int(r["losses"])], "build": r["loadout"], "you": false})
	rows.append({"name": player_name(), "elo": player_elo(), "cls": ArenaRivals.weight_class(GameState.loadout), "record": player_record(), "build": GameState.loadout, "you": true})
	rows.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		return int(x["elo"]) > int(y["elo"]) if int(x["elo"]) != int(y["elo"]) else String(x["name"]) < String(y["name"]))
	return rows


func is_live() -> bool:
	return playback != null and is_instance_valid(playback) and not playback.done


# ============================================================ ranked ring
## "" if the current build can enter, otherwise the reason.
func ranked_check() -> String:
	var st := GameState.compute_stats(GameState.loadout)
	var errs: Array = st["errors"]
	if errs.size() > 0:
		return "Build is not legal: " + String(errs[0])
	if not HubState.can_afford("credits", ENTRY_FEE):
		return "The entry fee is %s." % HubUI.money(ENTRY_FEE)
	return ""


## One of the 3 closest-rated rivals in your class, by salt. Entries roll
## the salt when you pay, so you choose SIM or PILOT before you know which
## rival you get (closes the pick-the-mode-per-matchup exploit, RING-3).
func match_opponent(salt: int = -1) -> int:
	if salt < 0:
		salt = randi()
	var b := ranked_bracket()
	return int(b[posmod(salt, b.size())])


## SIM BOUT: pays the entry fee and seals a sim fight against a rival drawn
## from your bracket. Returns {ok, error, opp}. opp_salt fixes the draw (tests).
func submit_ranked(seed_value: int = -1, opp_salt: int = -1) -> Dictionary:
	if not pending.is_empty():
		settle_ranked()
	var err := ranked_check()
	if err != "":
		return {"ok": false, "error": err}
	var kind := title_kind()
	var opp := title_opponent(kind) if kind != "" else -1
	if kind != "" and opp < 0:
		kind = ""
	if not HubState.can_afford("chips", self_stake):
		return {"ok": false, "error": "Your side bet is %s: not enough Chips." % HubUI.money(self_stake, "chips")}
	if not HubState.change("credits", -ENTRY_FEE, "arena_entry"):
		return {"ok": false, "error": "Not enough Credits."}
	if opp < 0:
		opp = match_opponent(opp_salt)
	title_armed = false
	_seal_self_bet(opp, "sim")
	if seed_value < 0:
		seed_value = randi_range(1, 0x7ffffffe)
	var rival: Dictionary = pool[opp]
	var lo := GameState.loadout.duplicate()
	var res := ArenaSim.simulate(lo, rival["loadout"], seed_value, {"inst_a": fight_insts(GameState.equipped_instances()), "inst_b": rival.get("insts", {})})
	pending = {
		"kind": "ranked", "opp": opp, "seed": seed_value, "result": res,
		"purse": bout_purse(opp, kind), "bout": kind, "div": FameRank.division(),
		"names": [player_name(), String(rival["name"])],
		"title": _bout_title(kind, rival),
	}
	return {"ok": true, "error": "", "opp": opp, "bout": kind}


## Applies the sealed fight's outcome. Returns a summary {won, lines, ...}.
func settle_ranked() -> Dictionary:
	if pending.is_empty():
		return {}
	var p := pending
	pending = {}
	var res: Dictionary = p["result"]
	var rival: Dictionary = pool[int(p["opp"])]
	var taken: Array = res["taken"]
	var mhp: Array = res.get("max_hp", [{}, {}])
	var summary := _apply_ranked(int(res["winner"]) == 0, rival, _share(float(taken[0]), mhp[0]), _share(float(taken[1]), mhp[1]),
		ArenaSim.describe(res, p["names"]), int(p.get("purse", WIN_CREDITS)), String(p.get("bout", "")), String(p.get("div", "")))
	_push_history({"kind": "ranked", "title": p["title"], "seed": int(p["seed"]), "loadouts": res["loadouts"], "insts": res["insts"],
		"names": p["names"], "winner": int(res["winner"]), "method": res["method"], "duration": res["duration"]})
	if shelf:
		shelf.refresh()
	summary["result"] = res
	summary["names"] = p["names"]
	last_summary = summary
	HubState.save_game()
	_refresh_screens()
	return summary


## Purse, Fame, record, repair bill and ratings for one ranked bout (sim or
## piloted). Returns {won, lines, net, repair}.
## share_you / share_rival: share of HP each side lost (0..1).
## div: the division the bout was sealed in ("" = the current one).
func _apply_ranked(won: bool, rival: Dictionary, share_you: float, share_rival: float, headline: String, purse: int = WIN_CREDITS, kind: String = "", div: String = "", forfeit: bool = false) -> Dictionary:
	var s := state()
	var lines: Array[String] = [headline]
	var credits_before := HubState.credits
	# The division the bout was sealed in: Fame earned before the reveal (or
	# this bout's own) may have promoted you since.
	if div == "":
		div = FameRank.division()
	if won:
		HubState.change("credits", purse, "arena_win")
		HubState.change("fame", WIN_FAME, "fame_arena")
		HubState.bump_stat("arena_wins")
		s["wins"] = int(s["wins"]) + 1
		rival["losses"] = int(rival["losses"]) + 1
		lines.append("Purse: +%s   +%d Fame" % [HubUI.money(purse), WIN_FAME])
	else:
		s["losses"] = int(s["losses"]) + 1
		rival["wins"] = int(rival["wins"]) + 1
	HubState.bump_stat("arena_fights")
	s["fights"] = int(s["fights"]) + 1
	var bill := repair_bill(share_you)
	var paid := mini(bill, HubState.credits)
	if paid > 0:
		HubState.change("credits", -paid, "arena_repair")
	var rival_bill := repair_bill(share_rival)
	lines.append("Repair bill: %s (you)   %s (%s)" % [HubUI.money(paid), HubUI.money(rival_bill), rival["name"]])
	var elos := ArenaRivals.elo_update(player_elo(), int(rival["elo"]), 1.0 if won else 0.0)
	var delta := elos[0] - player_elo()
	s["elo"] = elos[0]
	rival["elo"] = elos[1]
	lines.append("Rating: %d (%s%d)   Record %s" % [elos[0], "+" if delta >= 0 else "", delta, player_record()])
	_save_rival(rival)
	PlazaRivals.note_ring_bout(s, rival, won)  # C98: they walk the Plaza now
	# Title shots, defenses and the season (C94).
	var n_lines := lines.size()
	var t := RingTitles.after_bout(s, kind, won, String(rival["id"]), div)
	if int(t["credits"]) > 0:
		HubState.change("credits", int(t["credits"]), "arena_title")
	if int(t["fame"]) > 0:
		HubState.change("fame", int(t["fame"]), "fame_arena")
	for l in (t["lines"] as Array):
		lines.append(String(l))
	# This bout's Fame moved you up a division: the old belt is vacated.
	var held := String((s["belt"] as Dictionary).get("div", ""))
	RingTitles.sync(s)
	if held != "" and not RingTitles.holds_belt(s):
		lines.append("Moving up to the %s: the %s belt is vacated (it stays on your trophy rail)." % [FameRank.division(), held])
	if lines.size() == n_lines:
		lines.append("Your parts are never lost in the Ring.")
	var sb := _settle_self_bet(won, forfeit)
	if not sb.is_empty():
		lines.append(String(sb["line"]))
	# net counts the entry fee too (it was paid when the fight was entered)
	var net := HubState.credits - credits_before - ENTRY_FEE
	RingTitles.add_net(s, net)
	var out := {"won": won, "lines": lines, "net": net, "repair": paid, "bout": kind, "title_event": String(t["event"]), "div": div, "self_bet": sb}
	var rep := _roll_season()
	if not rep.is_empty():
		out["season_end"] = rep
		for l in (rep["lines"] as Array):
			lines.append(String(l))
	if title_case:
		title_case.refresh()
	# C98: the Plaza's walking rivals pick up the new records / opponent.
	var plaza: Node = hub.module("plaza_life") if hub else null
	if plaza and plaza.has_method("refresh_rivals"):
		plaza.refresh_rivals()
	return out


# ===================================================== side bets (C97)
## BACK YOURSELF on the terminal: steps the armed stake to the next one you
## can afford (wraps to none). Returns "" or why it can't change.
func cycle_self_stake() -> String:
	if not pending.is_empty() or state().has("piloting"):
		return "Your side bet is sealed with the bout."
	if is_live() and _live_card_index < 0:
		return "Wait for the current fight to finish."
	var nxt := RingBets.next_stake(self_stake, HubState.chips)
	if nxt == 0 and self_stake == 0 and RingBets.stake_steps().size() > 1:
		return "You need %s to back yourself. Buy Chips at the casino cashier." % HubUI.money(RingBets.stake_steps()[1], "chips")
	self_stake = nxt
	return ""


## Odds you'd get backing yourself against pool rival opp.
func self_bet_odds(opp: int, mode: String = "sim") -> float:
	return RingBets.self_odds(ranked_odds(opp), mode)


## Takes the armed stake as the bout is sealed (entry paid, rival drawn):
## odds are fixed from the bookmakers' line against that rival, and the bet
## is saved so quitting can't take it back.
func _seal_self_bet(opp: int, mode: String) -> void:
	var stake := self_stake
	self_stake = 0
	if stake <= 0 or not HubState.change("chips", -stake, "bet_stake"):
		return
	var p := ranked_odds(opp)
	state()["self_bet"] = {"stake": stake, "odds": RingBets.self_odds(p, mode), "p": p,
		"rival_id": String(pool[opp]["id"]), "mode": mode}
	HubState.save_game()


## Pays (or loses) the open side bet as a ranked bout settles. Returns
## {stake, odds, payout, line} or {} if there was none.
func _settle_self_bet(won: bool, forfeit: bool = false) -> Dictionary:
	var s := state()
	if not s.has("self_bet"):
		return {}
	var bet: Dictionary = s["self_bet"]
	s.erase("self_bet")
	var payout := RingBets.self_payout(int(bet["stake"]), float(bet["odds"]), won)
	if payout > 0:
		HubState.change("chips", payout, "bet_payout")
		HubState.bump_stat("arena_bets_won")
	return {"stake": int(bet["stake"]), "odds": float(bet["odds"]), "payout": payout, "line": RingBets.self_line(bet, payout, forfeit)}


# ========================================================== titles (C94)
## What your next ranked entry is: "" (a ranked bout from your bracket),
## "title" (TITLE SHOT armed and earned) or "defense" (you hold the belt and
## a defense is due: it can't be put off).
func title_kind() -> String:
	var s := state()
	RingTitles.sync(s)
	if RingTitles.defense_due(s):
		return "defense"
	if not RingTitles.shot_ready(s):
		title_armed = false
	return "title" if title_armed else ""


## Pool index of your division's champion (-1 if you hold the belt).
func champion_index() -> int:
	var id := RingTitles.champion_id(state(), pool)
	return rival_index(id) if id != RingTitles.YOU else -1


## The top contender who challenges for your belt: the best-rated rival in
## your bracket.
func challenger_index() -> int:
	var best := -1
	for i in ranked_bracket():
		if best < 0 or int(pool[int(i)]["elo"]) > int(pool[best]["elo"]):
			best = int(i)
	return best


func title_opponent(kind: String) -> int:
	match kind:
		"title":
			return champion_index()
		"defense":
			return challenger_index()
	return -1


## Win purse for a bout against pool rival opp: the bookmaker-line purse,
## times the title multiplier for title bouts and defenses.
func bout_purse(opp: int, kind: String = "") -> int:
	var base := purse_for(ranked_odds(opp))
	return _fight_night(int(round(base * float(RingTitles.bout_terms(kind)["mult"]) / 5.0)) * 5)


## C101: Fight Night (HubEvents) boosts a purse fixed while it runs.
static func _fight_night(purse: int) -> int:
	var m := HubEvents.purse_mult()
	return purse if m == 1.0 else int(round(purse * m / 5.0)) * 5


func _bout_title(kind: String, rival: Dictionary) -> String:
	var t := RingTitles.bout_title(kind, FameRank.division())
	return t if t != "" else "RANKED  -  %s CLASS" % String(rival["cls"]).to_upper()


## TITLE SHOT on the terminal: arms (or disarms) a title shot for the next
## entry. Returns "" or why it can't.
func toggle_title_shot() -> String:
	var s := state()
	RingTitles.sync(s)
	if RingTitles.holds_belt(s):
		return "You hold the %s belt." % FameRank.division()
	if not RingTitles.shot_ready(s):
		var need := RingTitles.shot_wins_needed() - RingTitles.contender_wins(s)
		return "Win %d more ranked bout%s in the %s to earn a title shot." % [need, "" if need == 1 else "s", FameRank.division()]
	if not pending.is_empty() or state().has("piloting"):
		return "Finish the sealed fight first."
	if champion_index() < 0:
		return "The %s has no champion to challenge." % FameRank.division()
	title_armed = not title_armed
	return ""


## Closes the season if it is over (bouts or days) and pays the season-end
## bonus. Returns the report ({} if the season goes on).
func _roll_season() -> Dictionary:
	var s := state()
	RingTitles.sync(s)  # a belt you were promoted out of earns no stipend
	var rep := RingTitles.roll_season(s, pool, player_elo())
	if rep.is_empty():
		return rep
	if int(rep["payout"]) > 0:
		HubState.change("credits", int(rep["payout"]), "arena_season")
	if int(rep["fame"]) > 0:
		HubState.change("fame", int(rep["fame"]), "fame_arena")
	HubState.save_game()
	return rep


## A season closed while you were away: the slip, the PA and the big screen.
func _season_result(rep: Dictionary) -> void:
	var lines: Array = rep["lines"]
	if terminal:
		terminal.print_slip({"won": true, "lines": lines, "season_end": rep})
	_show_screen_result(String(lines[0]), HubUI.ACCENT)
	hub.announce(String(lines[0]), 5.0, HubUI.ACCENT)
	hub.toast(String(lines[1]), 6.0)


# ========================================================= piloted bouts
## PILOT IT: pays the entry fee, draws a rival from your bracket and sends
## you to fly the bout yourself in real combat (RingFight scene). The mode is
## chosen before the rival is known, and a sealed sim fight can't be switched
## to a piloted one. The bout is saved so it settles even if the game closes
## mid-fight (as a forfeit). Returns {ok, error, opp}.
func pilot_ranked(opp_salt: int = -1, go: bool = true) -> Dictionary:
	if not pending.is_empty():
		return {"ok": false, "error": "Finish the sealed sim fight first."}
	if is_live():
		return {"ok": false, "error": "Wait for the current fight to finish."}
	if state().has("piloting"):
		return {"ok": false, "error": "A piloted bout is already under way."}
	var err := ranked_check()
	if err != "":
		return {"ok": false, "error": err}
	var kind := title_kind()
	var opp := title_opponent(kind) if kind != "" else -1
	if kind != "" and opp < 0:
		kind = ""
	if not HubState.can_afford("chips", self_stake):
		return {"ok": false, "error": "Your side bet is %s: not enough Chips." % HubUI.money(self_stake, "chips")}
	if not HubState.change("credits", -ENTRY_FEE, "arena_entry"):
		return {"ok": false, "error": "Not enough Credits."}
	if opp < 0:
		opp = match_opponent(opp_salt)
	title_armed = false
	_seal_self_bet(opp, "pilot")
	var rival: Dictionary = pool[opp]
	var s := state()
	s["piloting"] = {"rival_id": String(rival["id"]), "pool_seed": POOL_SEED, "rival_elo": int(rival["elo"]),
		"purse": bout_purse(opp, kind), "bout": kind, "div": FameRank.division(),
		"names": [player_name(), String(rival["name"])],
		"title": _bout_title(kind, rival)}
	s.erase("pilot_result")
	HubState.save_game()
	if go:
		GameState.request_scene("ring")
	return {"ok": true, "error": "", "opp": opp, "bout": kind}


## Settles a piloted bout on the way back from the RingFight scene. With no
## result saved (the game closed mid-bout) it is a forfeit: a loss.
func settle_piloted() -> Dictionary:
	var s := state()
	if not s.has("piloting"):
		return {}
	var bout: Dictionary = s["piloting"]
	var res: Dictionary = s.get("pilot_result", {})
	var rival: Dictionary = {}
	var idx := rival_index(String(bout.get("rival_id", "")))
	if idx >= 0:
		rival = pool[idx]
	else:
		# The rival left the roster (data change): settle against a stand-in
		# built from the saved bout so the fee and the result still count.
		var nm: Array = bout.get("names", ["", "Rival"])
		rival = {"id": String(bout.get("rival_id", "gone")), "name": String(nm[1]) if nm.size() > 1 else "Rival",
			"elo": int(bout.get("rival_elo", ArenaRivals.START_ELO)), "wins": 0, "losses": 0}
	s.erase("piloting")
	s.erase("pilot_result")
	var summary: Dictionary
	if res.is_empty():
		summary = _apply_ranked(false, rival, 0.0, 0.0, "%s wins by forfeit (link dropped mid-bout)" % rival["name"], WIN_CREDITS, String(bout.get("bout", "")), String(bout.get("div", "")), true)
	else:
		var taken: Array = res.get("taken", [0, 0])
		# Ring bots fight on boosted HP, so the bill reads the share lost.
		# Results saved before start_hp existed: your build's HP x the Ring's.
		var start: Array = res.get("start_hp", [])
		if start.size() < 2:
			var mine := ArenaSim.max_hp(GameState.loadout, GameState.equipped_instances())
			var tot := 0.0
			for k in mine:
				tot += float(mine[k])
			var ring_mult: float = load("res://scripts/hub/arena/ring_fight.gd").RING_HP_MULT
			start = [tot * ring_mult, tot * ring_mult]
		summary = _apply_ranked(bool(res.get("won", false)), rival, _share(float(taken[0]), start[0]), _share(float(taken[1]), start[1]),
			"PILOTED: " + String(res.get("line", "")), int(bout.get("purse", WIN_CREDITS)), String(bout.get("bout", "")), String(bout.get("div", "")),
			String(res.get("method", "")) == "forfeit")
	summary["piloted"] = true
	summary["names"] = bout.get("names", [player_name(), rival["name"]])
	summary["result"] = {"winner": 0 if bool(summary["won"]) else 1}
	last_summary = summary
	HubState.save_game()
	return summary


## Back from a piloted bout: stand at the terminal, slip printed, result on
## the big screen.
func _welcome_back(summary: Dictionary) -> void:
	if hub.pilot and terminal:
		hub.pilot.global_position = terminal.to_global(Vector3(0, 0.1, 1.3))
	_ranked_result(summary)
	_refresh_screens()


func reveal_ranked_quick() -> Dictionary:
	_clear_waiting_rival()
	var summary := settle_ranked()
	if not summary.is_empty():
		_ranked_result(summary)
	return summary


## Plays the sealed ranked fight in the ring and takes the camera to the
## stands. Settles when it ends (or when skipped).
func watch_ranked_live() -> ArenaPlayback:
	if pending.is_empty():
		return null
	var payload := {"result": pending["result"], "names": pending["names"], "title": pending["title"], "kind": "ranked"}
	_clear_waiting_rival()
	var pb := start_playback(payload, false, func(_pb: ArenaPlayback) -> void:
		var summary := settle_ranked()
		if not summary.is_empty():
			_ranked_result(summary), INTRO_TIME)
	pb.set_meta("watched", true)
	# the rival is already standing on its mark: only your robot rolls in
	pb.gate_from[1] = _start_mark(pb.result, 1)
	watch_from_stands()
	return pb


## A ranked fight was settled: slip from the terminal, the call on the PA,
## the result on the big screen (and a toast if you are elsewhere).
func _ranked_result(summary: Dictionary) -> void:
	var won := bool(summary["won"])
	var lines: Array = summary["lines"]
	if terminal:
		terminal.print_slip(summary)
	_show_screen_result(("VICTORY!  " if won else "DEFEAT  ") + String(lines[0]), HubUI.GOOD if won else HubUI.BAD)
	hub.announce(("VICTORY!  " if won else "DEFEAT.  ") + String(lines[0]), 4.0, HubUI.GOOD if won else HubUI.BAD)
	if not watching and not (terminal and terminal.is_focused()):
		hub.toast("RANKED: %s   (%s%s Cr net)" % [String(lines[0]), "+" if int(summary["net"]) >= 0 else "", int(summary["net"])], 6.0)
	_announcer_say("%s! What a bout!" % String(summary["names"][int((summary["result"] as Dictionary)["winner"])]))
	# Title bouts and season ends get their own call on the big screen (C94).
	var div := String(summary.get("div", FameRank.division()))
	match String(summary.get("title_event", "")):
		"won":
			_show_screen_result("NEW %s CHAMPION:  %s" % [div.to_upper(), player_name()], RingTitleCase.GOLD)
			_announcer_say("And NEW %s champion... %s!" % [div, player_name()])
			ArenaProps.confetti(self, Vector3(center.x, FLOOR_Y, center.z), 90)
		"defended":
			_show_screen_result("%s KEEPS THE %s BELT" % [player_name().to_upper(), div.to_upper()], RingTitleCase.GOLD)
			_announcer_say("%s defends the belt!" % player_name())
		"lost_belt":
			_show_screen_result("NEW %s CHAMPION:  %s" % [div.to_upper(), String(summary["names"][1])], HubUI.BAD)
	if summary.has("season_end"):
		var rep: Dictionary = summary["season_end"]
		hub.announce(String((rep["lines"] as Array)[0]), 5.0, HubUI.ACCENT)
	if title_case:
		title_case.refresh()


# ============================================================== playback
func start_playback(payload: Dictionary, spectate: bool, done_cb: Callable, intro: float = 0.0) -> ArenaPlayback:
	if is_live():
		playback.skip()
	var pb := ArenaPlayback.new()
	pb.name = "Playback"
	pb.position = Vector3(center.x, FLOOR_Y, center.z)
	pb.intro = intro
	pb.gate_from = [Vector3(-GATE_X, 0, 0), Vector3(GATE_X, 0, 0)]
	add_child(pb)
	pb.setup(hub, payload)
	pb.on_done = done_cb
	pb.impact.connect(_on_impact)
	pb.callout.connect(_on_callout)
	playback = pb
	get_tree().create_timer(maxf(intro, 0.05)).timeout.connect(func() -> void:
		if is_instance_valid(pb) and pb.is_inside_tree():
			SoundKit.cue_at("ring_bell", pb, -6.0, 70.0, 0.5))
	_ko_fx_done = false
	if intro > 0.0:
		_open_gates(intro)
	if spectate:
		pb.set_meta("watched", true)
		pb.set_spectating(true)
	_refresh_screens()
	return pb


## Where a robot stands at tick 0 (playback-local position).
func _start_mark(res: Dictionary, side: int) -> Vector3:
	var f := ArenaSim.frame_of(res["frames"], 0, side)
	var p: Vector2 = f["pos"]
	return Vector3(p.x, 0, p.y)


func _on_callout(text: String) -> void:
	if watching:
		hub.announce(text, 1.6, HubUI.BAD)


func _on_impact(strength: float) -> void:
	excitement = minf(1.6, excitement + strength * 0.02)
	if is_live():
		SoundKit.cue_at("arena_hit", playback, clampf(-12.0 + strength * 0.4, -12.0, 0.0), 70.0, 0.08)
		if strength >= 15.0:
			SoundKit.cue_at("crowd_oh", playback, -6.0, 70.0, 1.0)


# ============================================================ exhibitions
func _card_payload(cf: Dictionary) -> Dictionary:
	var a := card_fighter(cf, 0)
	var b := card_fighter(cf, 1)
	var res := ArenaSim.simulate(a["loadout"], b["loadout"], int(cf["seed"]), {"inst_a": a.get("insts", {}), "inst_b": b.get("insts", {})})
	var title := "EXHIBITION #%d  -  %s vs %s" % [int(cf["index"]), a["cls"], b["cls"]]
	if RingBets.is_grudge(cf):
		title = "GRUDGE CARD #%d  -  YOUR NEMESIS %s vs %s" % [int(cf["index"]), String(a["name"]).to_upper(), String(b["name"]).to_upper()]
	return {"result": res, "names": [String(a["name"]), String(b["name"])], "kind": "exhibition", "title": title}


func card_loadouts(cf: Dictionary) -> Array:
	return [card_fighter(cf, 0)["loadout"], card_fighter(cf, 1)["loadout"]]


## Places a bet in Chips. Returns "" on success, or the reason it failed.
## expect_index guards against the card rolling while a window was open.
func place_bet(card_i: int, side: int, amount: int, expect_index: int = -1) -> String:
	_ensure_card()
	var c := card()
	if card_i < 0 or card_i >= c.size():
		return "No such fight on the card."
	var cf: Dictionary = c[card_i]
	if expect_index >= 0 and int(cf["index"]) != expect_index:
		return "The card has moved on. Check the new fights."
	if bool(cf.get("live", false)):
		return "Bets are locked: this fight has started."
	if ArenaBetting.build_in_fight(card_loadouts(cf), GameState.loadout):
		return "You cannot bet on a fight your own build is in."
	if amount < ArenaBetting.MIN_BET:
		return "Minimum bet is %d Chips." % ArenaBetting.MIN_BET
	if int(cf["bet_side"]) >= 0 and int(cf["bet_side"]) != side:
		return "You already backed the other robot in this fight."
	if not HubState.change("chips", -amount, "bet_stake"):
		return "Not enough Chips. Buy Chips with Credits at the casino cashier."
	cf["bet"] = int(cf["bet"]) + amount
	cf["bet_side"] = side
	var pools: Array = cf["pools"]
	pools[side] = int(pools[side]) + amount
	HubState.save_game()
	return ""


## Takes Chips back off an open bet (before it locks). Returns "" or why not.
func remove_bet(card_i: int, side: int, amount: int, expect_index: int = -1) -> String:
	var c := card()
	if card_i < 0 or card_i >= c.size():
		return "No such fight on the card."
	var cf: Dictionary = c[card_i]
	if expect_index >= 0 and int(cf["index"]) != expect_index:
		return "The card has moved on."
	if bool(cf.get("live", false)):
		return "Bets are locked: this fight has started."
	if int(cf["bet_side"]) != side or int(cf["bet"]) <= 0:
		return "Nothing on that robot."
	amount = mini(amount, int(cf["bet"]))
	HubState.change("chips", amount, "bet_refund")
	cf["bet"] = int(cf["bet"]) - amount
	var pools: Array = cf["pools"]
	pools[side] = maxi(0, int(pools[side]) - amount)
	if int(cf["bet"]) <= 0:
		cf["bet"] = 0
		cf["bet_side"] = -1
	HubState.save_game()
	return ""


## Starts the next card fight. mode: "live" (watch from the stands),
## "quick" (result now) or "ambient" (plays in the ring for the crowd).
## Bets lock as it starts. Returns the summary for quick, else {}.
func start_card_fight(mode: String) -> Dictionary:
	_ensure_card()
	if is_live() and _live_card_index >= 0:
		if mode == "live":
			playback.set_meta("watched", true)
			watch_from_stands()
		elif mode == "quick":
			playback.set_meta("watched", true)
			playback.skip()
		return {}
	var cf: Dictionary = card()[0]
	cf["live"] = true
	cf["fee"] = ArenaBetting.live_fee()   # the cut is fixed when bets lock (C101)
	if booth:
		booth.on_fight_locked(cf)
	# Save the lock now: quitting mid-fight must settle it on the next boot,
	# not hand the bet back (RING-4).
	HubState.save_game()
	var payload := _card_payload(cf)
	if mode == "quick":
		var summary := _settle_card(cf, payload["result"], payload["names"])
		_card_result(summary)
		return summary
	_live_card_index = int(cf["index"])
	_announcer_say("Bets are closed! %s versus %s!" % [payload["names"][0], payload["names"][1]])
	start_playback(payload, false, func(pb: ArenaPlayback) -> void:
		_live_card_index = -1
		var summary := _settle_card(cf, pb.result, pb.names)
		_card_result(summary), INTRO_TIME)
	if mode == "live":
		playback.set_meta("watched", true)
		watch_from_stands()
	return {}


## Result of an exhibition: the PA call while watching, the big screen
## always, a toast when you are elsewhere (the booth pays winning tickets).
func _card_result(summary: Dictionary) -> void:
	var lines: Array = summary["lines"]
	_show_screen_result(String(lines[0]), ArenaBooth.MAGENTA)
	var payout := int(summary.get("payout", 0))
	var bet := int(summary.get("bet", 0))
	if watching or (booth and booth.is_focused()):
		var txt := String(lines[0])
		if bet > 0:
			txt += "   -   your ticket pays %d" % payout if payout > 0 else "   -   your ticket lost"
		hub.announce(txt, 4.0, HubUI.GOOD if payout > bet else HubUI.ACCENT)
	elif zone_is_here():
		hub.toast("THE RING: " + String(lines[0]), 5.0)


func zone_is_here() -> bool:
	return hub.pilot != null and hub.zone_at(hub.pilot.global_position) == "arena"


func _settle_card(cf: Dictionary, res: Dictionary, names: Array) -> Dictionary:
	var s := state()
	var winner := int(res["winner"])
	var pools: Array = cf["pools"]
	var lines: Array[String] = [ArenaSim.describe(res, names)]
	var payout := 0
	var bet := int(cf["bet"])
	if bet > 0:
		payout = ArenaBetting.payout(bet, int(cf["bet_side"]), pools, winner, ArenaBetting.card_fee(cf))
		if payout > 0:
			HubState.change("chips", payout, "bet_payout")
		if payout > bet:
			HubState.bump_stat("arena_bets_won")
		lines.append("Your bet: %s on %s  ->  paid %s" % [HubUI.money(bet, "chips"), names[int(cf["bet_side"])], HubUI.money(payout, "chips")])
	var st := ArenaBetting.settle(pools, winner, ArenaBetting.card_fee(cf))
	lines.append("Pools: %s / %s Chips   house fee %s" % [pools[0], pools[1], HubUI.money(int(st["fee"]), "chips")] + ("   (refunded: one side had no bets)" if bool(st["refund"]) else ""))
	var ok := ArenaBetting.verify(String(cf["seed_str"]), String(cf["commit"]))
	lines.append("Seed revealed: %s   sha256 matches the commit: %s" % [cf["seed_str"], "YES" if ok else "NO"])
	var grudge := RingBets.is_grudge(cf)
	var ra := card_fighter(cf, 0)
	var rb := card_fighter(cf, 1)
	var elos := ArenaRivals.elo_update(int(ra["elo"]), int(rb["elo"]), 1.0 if winner == 0 else 0.0)
	rb["elo"] = elos[1]
	if grudge:
		# the nemesis isn't on the Ring ladder: only the rival's record moves
		if winner == 1:
			rb["wins"] = int(rb["wins"]) + 1
		else:
			rb["losses"] = int(rb["losses"]) + 1
		lines.append("Grudge card: %s %s" % [String(ra["name"]), "wins. They'll be harder to put down." if winner == 0 else "beaten in the Ring. Good."])
	else:
		ra["elo"] = elos[0]
		var rw: Dictionary = ra if winner == 0 else rb
		var rl: Dictionary = rb if winner == 0 else ra
		rw["wins"] = int(rw["wins"]) + 1
		rl["losses"] = int(rl["losses"]) + 1
		_save_rival(ra)
	_save_rival(rb)
	_push_history({"kind": "exhibition", "title": ("GRUDGE CARD #%d" if grudge else "EXHIBITION #%d") % int(cf["index"]), "seed": int(cf["seed"]),
		"loadouts": res["loadouts"], "insts": res["insts"], "names": names, "winner": winner, "method": res["method"], "duration": res["duration"]})
	var results: Array = s["results"]
	results.append({"index": int(cf["index"]), "text": lines[0], "seed_str": cf["seed_str"], "commit": cf["commit"],
		"verified": ok, "pools": pools.duplicate(), "bet": bet, "bet_side": int(cf["bet_side"]), "payout": payout})
	while results.size() > RESULTS_MAX:
		results.pop_front()
	var c := card()
	var i := c.find(cf)
	if i >= 0:
		c.remove_at(i)
	_ensure_card()
	card_countdown = INTERMISSION
	HubState.save_game()
	last_summary = {"won": payout > bet, "lines": lines, "result": res, "names": names, "payout": payout, "bet": bet}
	_refresh_screens()
	if booth:
		booth.on_fight_settled(cf, last_summary)
	if shelf:
		shelf.refresh()
	return last_summary


## Re-watch one of the last fights (re-simulated from its seed and builds).
## It plays in the ring; use play_replay_from_stands() to also take a seat.
func watch_replay(i: int) -> ArenaPlayback:
	var h := history()
	if i < 0 or i >= h.size():
		return null
	var e: Dictionary = h[i]
	var los: Array = e["loadouts"]
	var ins: Array = e.get("insts", [{}, {}])
	var res := ArenaSim.simulate(los[0], los[1], int(e["seed"]), {"inst_a": ins[0], "inst_b": ins[1]})
	var pb := start_playback({"result": res, "names": e["names"], "title": "REPLAY  -  " + String(e["title"]), "kind": "replay"}, false, func(_pb: ArenaPlayback) -> void:
		_show_screen_result("REPLAY: " + ArenaSim.describe(res, e["names"]), HubUI.ACCENT), 2.0)
	pb.set_meta("watched", true)
	return pb


func play_replay_from_stands(i: int) -> ArenaPlayback:
	if is_live() and _live_card_index >= 0:
		hub.toast("A fight is on right now. Replays play between fights.")
		return null
	if not pending.is_empty() and is_live():
		return null
	var pb := watch_replay(i)
	if pb:
		hub.announce("REPLAY  -  " + String((history()[i] as Dictionary)["title"]), 2.5, HubUI.ACCENT)
		watch_from_stands()
	return pb


# ================================================================ stands
## Seat in the west stands: the ring in front, the big screen behind it.
func stands_view() -> Transform3D:
	return Hub.view(STANDS_EYE + Vector3(center.x, 0, center.z), _ring_look())


func _ring_look() -> Vector3:
	return Vector3(center.x - 0.8, FLOOR_Y + 1.9, center.z - 3.5)


## Takes a seat in the stands (in-world: the camera pans there). Cameras:
## C cycles Stands / Drone / POV A / POV B; F speed; Space skips to the
## result; B rings the bell for the next card fight. Esc leaves.
func watch_from_stands() -> void:
	watching = true
	watch_cam = 0
	_watch_settle = 1.3
	_watch_look = _ring_look()
	hub.focus_view(self, stands_view(), _stands_hint(), _on_leave_stands, 1.3)
	hub.move_focus(stands_view(), 1.3, 58.0)
	if not is_live():
		var cf: Array = card()
		if pending.is_empty() and cf.size() > 0:
			_announcer_say("Next up: %s! Bell in %s." % [_card_names(cf[0]), ArenaSim.clock(card_countdown)])


func leave_stands() -> void:
	if watching and hub.focus_owner == self:
		hub.end_focus()
	watching = false


func _on_leave_stands() -> void:
	watching = false
	watch_cam = 0
	if hub.focus_cam:
		hub.focus_cam.cull_mask = ArenaPlayback.ALL_LAYERS


func _stands_hint() -> String:
	if is_live():
		return "C: camera (%s)   F: speed x%d   Space: skip to result   Esc: leave the stands" % [_cam_name(), int(playback.speed())]
	return "Waiting for the next bout   B: ring the bell now   Esc: leave the stands"


func _cam_name() -> String:
	match watch_cam:
		1: return "Drone"
		2: return "POV " + String(playback.names[0]) if is_live() else "POV"
		3: return "POV " + String(playback.names[1]) if is_live() else "POV"
	return "Stands"


func cycle_watch_cam() -> void:
	watch_cam = (watch_cam + 1) % 4 if is_live() else 0
	if is_live():
		for side in 2:
			(playback.bots[side]["tag"] as Label3D).visible = watch_cam <= 1
	if watching:
		hub.set_hint(_stands_hint())


func _unhandled_input(event: InputEvent) -> void:
	if not watching or hub.focus_owner != self:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).physical_keycode
		var handled := true
		match k:
			KEY_C:
				cycle_watch_cam()
			KEY_F:
				if is_live():
					playback.cycle_speed()
					hub.set_hint(_stands_hint())
			KEY_SPACE:
				if is_live():
					playback.skip()
			KEY_B:
				if booth and not is_live():
					booth.ring_bell()
			_:
				handled = false
		if handled:
			get_viewport().set_input_as_handled()


func _update_watch_camera(delta: float) -> void:
	if not watching or hub.focus_owner != self:
		return
	if _watch_settle > 0.0:
		_watch_settle -= delta
		return
	var cam := hub.focus_cam
	var live := is_live()
	if not live and watch_cam != 0:
		watch_cam = 0
		hub.set_hint(_stands_hint())
	cam.cull_mask = ArenaPlayback.pov_cull_mask(watch_cam - 2) if live and watch_cam >= 2 else ArenaPlayback.ALL_LAYERS
	if watch_cam == 0:
		var target := _ring_look()
		if live and not playback.in_intro():
			var pa: Vector3 = (playback.bots[0]["root"] as Node3D).global_position
			var pb: Vector3 = (playback.bots[1]["root"] as Node3D).global_position
			target = target.lerp((pa + pb) * 0.5 + Vector3(0, 0.9, 0), 0.35)
		_watch_look = _watch_look.lerp(target, clampf(delta * 2.0, 0.0, 1.0))
		var eye := STANDS_EYE + Vector3(center.x, 0, center.z)
		cam.global_transform = cam.global_transform.interpolate_with(Hub.view(eye, _watch_look), clampf(delta * 4.0, 0.0, 1.0))
		cam.fov = lerpf(cam.fov, 58.0, clampf(delta * 4.0, 0.0, 1.0))
		return
	var tg: Array = playback.camera_target(watch_cam - 1)
	var pos: Vector3 = tg[0]
	var look: Vector3 = tg[1]
	if not bool(tg[2]):
		pos = cam.global_position.lerp(pos, clampf(delta * 3.0, 0.0, 1.0))
	if pos.distance_to(look) > 0.1:
		cam.global_transform = Hub.view(pos, look)
	cam.fov = 80.0 if watch_cam >= 2 else 65.0


# ============================================================ ring life
func _card_names(cf: Dictionary) -> String:
	var n := "%s versus %s" % [card_fighter(cf, 0)["name"], card_fighter(cf, 1)["name"]]
	return "a GRUDGE CARD: " + n if RingBets.is_grudge(cf) else n


func _announcer_say(text: String) -> void:
	if announcer and announcer.visible:
		HubFX.say(announcer, text, 3.5, 2.3, HubUI.ACCENT)


## The ring announcer walks to the middle between fights and works the
## crowd; when a fight starts he hops out through the ropes.
func _update_announcer(delta: float) -> void:
	if announcer == null:
		return
	var live := is_live()
	var want_out := live
	if want_out != _announcer_out:
		_announcer_out = want_out
		var tw := announcer.create_tween()
		if want_out:
			tw.tween_property(announcer, "position", Vector3(center.x - 2.0, FLOOR_Y, center.z + RING_R - 0.6), 1.0)
			tw.tween_property(announcer, "position:y", -2.5, 0.3)
			tw.tween_callback(func() -> void: announcer.visible = false)
		else:
			announcer.visible = true
			announcer.position = Vector3(center.x - 2.0, FLOOR_Y, center.z + RING_R - 0.6)
			tw.tween_property(announcer, "position", Vector3(center.x, FLOOR_Y, center.z + 1.5), 1.6).set_trans(Tween.TRANS_SINE)
	if not announcer.visible:
		return
	# turns slowly to work each side of the crowd, mic arm up
	announcer.rotation.y = sin(_t * 0.35) * 1.4
	if announcer_parts.has("arm_r"):
		# Mic to the mouth with the right hand, the left works the crowd.
		(announcer_parts["arm_r"] as Node3D).rotation.x = 0.7 + sin(_t * 3.0) * 0.04
		(announcer_parts["elbow_r"] as Node3D).rotation = Vector3(1.75 + sin(_t * 3.0) * 0.05, 0, -0.35)
		(announcer_parts["arm_l"] as Node3D).rotation.x = 0.4 + absf(sin(_t * 1.3)) * 1.6
	_announcer_timer -= delta
	if _announcer_timer <= 0.0:
		_announcer_timer = randf_range(7.0, 11.0)
		var c := card()
		var lines: Array[String] = ["Are you ready for some scrap?!", "Get your Chips on the trays, the bookie is open!", "Ranked pilots: the terminal by the gate is taking entries!"]
		if c.size() > 0 and pending.is_empty():
			lines.append("Next up: %s!" % _card_names(c[0]))
			if auto_card:
				lines.append("Bell in %s!" % ArenaSim.clock(card_countdown))
		elif not pending.is_empty():
			lines.append("A ranked challenger is in the ring!")
		_announcer_say(lines[randi() % lines.size()])


## Rival robot rolls in from its gate and waits on its mark (sealed ranked fight).
func rival_roll_in() -> void:
	_clear_waiting_rival()
	if pending.is_empty():
		return
	var res: Dictionary = pending["result"]
	var los: Array = res["loadouts"]
	var root := Node3D.new()
	root.name = "WaitingRival"
	root.position = Vector3(center.x + GATE_X, FLOOR_Y, center.z)
	add_child(root)
	RobotBuilder.build(root, los[1], "enemy")
	var tag := HubFX.text(root, Vector3(0, 2.6, 0), String(pending["names"][1]), ArenaPlayback.SIDE_COLORS[1], 48, 0.01)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	var mark := _start_mark(res, 1) + Vector3(center.x, FLOOR_Y, center.z)
	var d := mark - root.position
	root.rotation.y = atan2(-d.x, -d.z)
	_open_gates(INTRO_TIME)
	var tw := root.create_tween()
	tw.tween_property(root, "position", mark, INTRO_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(root, "rotation:y", atan2(1.0, 0.0), 0.5)
	rival_waiting = root
	_announcer_say("A ranked challenger! %s steps into the ring!" % String(pending["names"][1]))


func _clear_waiting_rival() -> void:
	if rival_waiting and is_instance_valid(rival_waiting):
		rival_waiting.queue_free()
	rival_waiting = null


## Drops both ring gates for `secs` while robots roll through.
func _open_gates(secs: float) -> void:
	for g in gates:
		var gate: Node3D = g
		var tw := gate.create_tween()
		tw.tween_property(gate, "position:y", gate.get_meta("down"), 0.4)
		tw.tween_interval(maxf(0.2, secs - 0.2))
		tw.tween_property(gate, "position:y", gate.get_meta("up"), 0.5)


func _update_crowd_facing(delta: float) -> void:
	var focus_pt := Vector3(center.x, 0, center.z)
	if is_live():
		var pa: Vector3 = (playback.bots[0]["root"] as Node3D).global_position
		var pb: Vector3 = (playback.bots[1]["root"] as Node3D).global_position
		focus_pt = (pa + pb) * 0.5
	elif announcer and announcer.visible:
		focus_pt = announcer.global_position
	var k := clampf(delta * 2.5, 0.0, 1.0)
	for s in crowd:
		var node: Node3D = s["node"]
		var d := focus_pt - node.position
		node.rotation.y = lerp_angle(node.rotation.y, atan2(-d.x, -d.z), k)


func _ko_fx() -> void:
	if _ko_fx_done or not is_live() or not playback.ending:
		return
	_ko_fx_done = true
	var res: Dictionary = playback.result
	var loser: Dictionary = playback.bots[int(res["loser"])]
	var winner: Dictionary = playback.bots[int(res["winner"])]
	var lp: Vector3 = (loser["root"] as Node3D).global_position
	if String(res["method"]) == "KO":
		ArenaProps.sparks(self, lp + Vector3(0, 0.8, 0), Color(1.0, 0.7, 0.2), 24)
	ArenaProps.confetti(self, (winner["root"] as Node3D).global_position, 70, 4.5, 6.0)
	excitement = 1.6
	SoundKit.cue_at("ring_bell", playback, -4.0, 70.0, 0.5)
	SoundKit.cue_at("crowd_cheer", playback, -2.0, 70.0, 0.5)
	for s in crowd:
		var node: Node3D = s["node"]
		var tw := node.create_tween()
		tw.tween_property(node, "position:y", float(s["base_y"]) + 0.35, 0.18).set_delay(randf() * 0.4)
		tw.tween_property(node, "position:y", float(s["base_y"]), 0.25)
	if watching:
		hub.announce(playback._end_text(), 3.0, HubUI.ACCENT)


# ====================================================== big-screen live
func _build_live_panel(root: Node3D) -> void:
	live_panel = Node3D.new()
	live_panel.position = Vector3(0, 0, -0.2)
	live_panel.visible = false
	root.add_child(live_panel)
	live_ui["timer"] = _screen_label(live_panel, Vector3(0, 10.0, 0.01), 56, Color.WHITE)
	live_ui["status"] = _screen_label(live_panel, Vector3(0, 4.45, 0.01), 44, HubUI.BAD)
	for side in 2:
		var x0 := -7.5 if side == 0 else 0.5
		var col: Color = ArenaPlayback.SIDE_COLORS[side]
		var nl := _screen_label(live_panel, Vector3(x0, 9.4, 0.01), 54, col)
		nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		live_ui["name%d" % side] = nl
		var rows := {}
		var y := 8.75
		for slot in PartDB.SLOTS + ["heat"]:
			var lab := _screen_label(live_panel, Vector3(x0, y, 0.01), 38, HubUI.ACCENT if slot == "heat" else HubUI.DIM)
			lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			lab.text = "HEAT" if slot == "heat" else String(ArenaPlayback.SLOT_SHORT[slot]).to_upper()
			HubFX.box(live_panel, Vector3(BAR_W, 0.32, 0.02), Vector3(x0 + 1.6 + BAR_W / 2, y, 0.0), Color(0.12, 0.12, 0.15))
			var fill := HubFX.box(live_panel, Vector3(BAR_W, 0.3, 0.03), Vector3(x0 + 1.6 + BAR_W / 2, y, 0.01), Color(0.4, 1.0, 0.5), 1.6)
			fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			rows[slot] = {"fill": fill, "label": lab, "x0": x0 + 1.6}
			y -= 0.6
		live_ui["rows%d" % side] = rows


func _screen_label(parent: Node3D, pos: Vector3, size: int, col: Color) -> Label3D:
	var l := Label3D.new()
	l.font_size = size
	l.pixel_size = 0.0105
	l.modulate = col
	l.outline_size = 8
	l.outline_modulate = Color(0, 0, 0, 0.9)
	l.position = pos
	parent.add_child(l)
	return l


func _update_live_panel() -> void:
	if live_panel == null:
		return
	var live := is_live()
	live_panel.visible = live
	screen_now.visible = not live
	screen_board.visible = not live
	if not live:
		return
	var pb := playback
	var tf := float(pb.current_tick())
	(live_ui["timer"] as Label3D).text = "ROLLING IN" if pb.in_intro() else "%s / 3:00" % ArenaSim.clock(tf / ArenaSim.TICK_RATE)
	var st := pb.title
	var st_col := HubUI.DIM
	if pb.ending:
		st = pb._end_text()
		st_col = HubUI.ACCENT
	elif ArenaSim.hazards_live(int(tf)):
		st = "HAZARDS LIVE" + ("  -  FLAME VENTS" if ArenaSim.vent_active(int(tf)) else "")
		st_col = HubUI.BAD
	(live_ui["status"] as Label3D).text = st
	(live_ui["status"] as Label3D).modulate = st_col
	for side in 2:
		(live_ui["name%d" % side] as Label3D).text = String(pb.names[side]).to_upper()
		var rows: Dictionary = live_ui["rows%d" % side]
		for slot in rows:
			var row: Dictionary = rows[slot]
			var fill: MeshInstance3D = row["fill"]
			var v := pb.heat_fraction(side) if slot == "heat" else pb.part_fraction(side, String(slot))
			var present := v >= 0.0
			fill.visible = present and v > 0.001
			(row["label"] as Label3D).modulate.a = 1.0 if present else 0.25
			if not present:
				continue
			fill.scale.x = maxf(0.001, v)
			fill.position.x = float(row["x0"]) + BAR_W * v * 0.5
			var m := fill.material_override as StandardMaterial3D
			var c := Color(1.0, 0.55, 0.15) if slot == "heat" else Color(0.4, 1.0, 0.5).lerp(Color(1.0, 0.25, 0.2), 1.0 - v)
			m.albedo_color = c
			m.emission = c


func _show_screen_result(text: String, col: Color) -> void:
	if screen_result == null:
		return
	screen_result.text = text
	screen_result.modulate = col
	screen_result.visible = true
	_screen_result_t = 14.0




# ============================================================== per frame
var _gate := FarGate.new("arena", 45.0)


func _process(delta: float) -> void:
	_t += delta
	if ratings.is_empty() and ArenaCalibration.poll():
		_apply_ratings()
		_refresh_screens()
	var live := is_live()
	if auto_card and not live and pending.is_empty():
		card_countdown -= delta
		if card_countdown <= 0.0:
			card_countdown = INTERMISSION
			start_card_fight("ambient")
			live = is_live()
	_npc_timer -= delta
	if _npc_timer <= 0.0:
		_npc_timer = 3.0
		var c := card()
		for i in c.size():
			var cf: Dictionary = c[i]
			if not bool(cf.get("live", false)):
				var added := ArenaBetting.npc_add(_npc_rng, cf)
				if i == 0 and booth:
					booth.on_npc_bets(cf, added)
	var target := 0.25
	var tick := -1
	if live:
		target = 1.3 if playback.ending else 0.8
		tick = playback.current_tick()
	excitement = lerpf(excitement, target, clampf(delta * 1.5, 0.0, 1.0))
	_animate_hazards(delta, tick)
	# Crowd wave, crowd facing and neon pulse: every frame near the ring, a
	# quarter of the frames (banked delta) when the pilot is far away.
	var fd := _gate.step(hub, delta)
	if fd >= 0.0:
		_animate_crowd()
		_update_crowd_facing(fd)
		for i in neon_mats.size():
			var m: StandardMaterial3D = neon_mats[i]
			m.emission_energy_multiplier = 2.2 + sin(_t * 3.0 + i * 1.7) * 0.8 + (0.8 * excitement)
	_screen_timer -= delta
	if _screen_timer <= 0.0:
		_screen_timer = 0.5
		_refresh_screens()
		if watching and hub.focus_owner == self:
			hub.set_hint(_stands_hint())
	_update_live_panel()
	_update_watch_camera(delta)
	_update_announcer(delta)
	_ko_fx()
	if _screen_result_t > 0.0:
		_screen_result_t -= delta
		if _screen_result_t <= 0.0 and screen_result:
			screen_result.visible = false


func _animate_crowd() -> void:
	var ex := excitement
	for s in crowd:
		var node: Node3D = s["node"]
		var ph := float(s["phase"])
		var rate := float(s["rate"])
		node.position.y = float(s["base_y"]) + absf(sin(_t * rate + ph)) * (0.02 + 0.16 * ex)
		var parts: Dictionary = s["parts"]
		var up := clampf(ex * (0.55 + 0.45 * sin(_t * rate * 0.5 + ph)), 0.0, 1.0)
		if parts.has("arm_l"):
			(parts["arm_l"] as Node3D).rotation.x = up * 2.7
			(parts["arm_r"] as Node3D).rotation.x = up * 2.7 * (0.6 + 0.4 * sin(_t * 2.0 + ph))


func _animate_hazards(delta: float, tick: int) -> void:
	var hz := tick >= 0 and ArenaSim.hazards_live(tick)
	var vent := tick >= 0 and ArenaSim.vent_active(tick)
	for sp in saws:
		var pv: Node3D = sp
		var target_y := FLOOR_Y + 0.12 if hz else FLOOR_Y - 0.58
		pv.position.y = lerpf(pv.position.y, target_y, clampf(delta * 3.0, 0.0, 1.0))
		pv.rotation.z += delta * (24.0 if hz else 1.5)
	for f in vent_flames:
		var m: MeshInstance3D = f
		m.visible = vent
		if vent:
			m.scale = Vector3(1.0, 0.8 + randf() * 0.5, 1.0)
	if flame_light:
		flame_light.light_energy = (2.5 + randf() * 1.5) if vent else 0.0
	if ring_light:
		ring_light.light_energy = 2.0 + excitement * 1.2


func _refresh_screens() -> void:
	if screen_now == null:
		return
	_ensure_card()
	var c := card()
	var lines: Array[String] = []
	if is_live():
		var pb := playback
		lines.append("LIVE NOW   %s" % ArenaSim.clock(float(pb.current_tick()) / ArenaSim.TICK_RATE))
		lines.append("%s  vs  %s" % [pb.names[0], pb.names[1]])
		lines.append(pb.title)
	elif not pending.is_empty():
		lines.append("RANKED FIGHT SEALED")
		lines.append("%s  vs  %s" % [pending["names"][0], pending["names"][1]])
	else:
		lines.append("NEXT FIGHT  %s" % (ArenaSim.clock(card_countdown) if auto_card else ""))
	if c.size() > 0:
		var cf: Dictionary = c[0]
		if not bool(cf.get("live", false)):
			var a := card_fighter(cf, 0)
			var b := card_fighter(cf, 1)
			lines.append("#%d  %s%s vs %s" % [int(cf["index"]), "GRUDGE  " if RingBets.is_grudge(cf) else "", a["name"], b["name"]])
			lines.append("    odds %.2f / %.2f" % [ArenaBetting.pool_odds(cf["pools"], 0, ArenaBetting.card_fee(cf)), ArenaBetting.pool_odds(cf["pools"], 1, ArenaBetting.card_fee(cf))])
		if c.size() > 1:
			var cf2: Dictionary = c[1]
			lines.append("THEN  %s%s vs %s" % ["GRUDGE  " if RingBets.is_grudge(cf2) else "", card_fighter(cf2, 0)["name"], card_fighter(cf2, 1)["name"]])
	var results: Array = state()["results"]
	if results.size() > 0:
		lines.append("LAST: " + String((results[results.size() - 1] as Dictionary)["text"]))
	screen_now.text = "\n".join(lines)

	var board: Array[String] = ["SEASON %d  -  TOP BUILDS BY RATING" % int((state()["season"] as Dictionary)["n"])]
	var rows := leaderboard()
	for k in mini(8, rows.size()):
		var r: Dictionary = rows[k]
		board.append("%d. %s%s   %d   %s   %s" % [k + 1, r["name"], " (YOU)" if bool(r["you"]) else "", int(r["elo"]), r["cls"], r["record"]])
	screen_board.text = "\n".join(board)
	if odds_board and c.size() > 0:
		var cf: Dictionary = c[0]
		odds_board.text = "%s  #%d\n%s  %.2f\n%s  %.2f" % ["GRUDGE" if RingBets.is_grudge(cf) else "NEXT", int(cf["index"]), card_fighter(cf, 0)["name"], ArenaBetting.pool_odds(cf["pools"], 0, ArenaBetting.card_fee(cf)), card_fighter(cf, 1)["name"], ArenaBetting.pool_odds(cf["pools"], 1, ArenaBetting.card_fee(cf))]


# ============================================================== building
## z of the south wall (the gate side).
func _south() -> float:
	var r: Rect2 = Hub.ZONES["arena"]
	return r.position.y + r.size.y


func _neon(parent: Node3D, size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	var m := RobotBuilder.add_box(parent, size, pos, color, true)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	neon_mats.append(m.material_override)
	return m


func _build_shell() -> void:
	var r: Rect2 = Hub.ZONES["arena"]
	var x0 := r.position.x
	var x1 := r.position.x + r.size.x
	var z0 := r.position.y
	var z1 := r.position.y + r.size.y
	var wall := Color(0.13, 0.12, 0.16)
	var h := 6.0
	Hub.solid_box(self, Vector3(r.size.x, h, 0.4), Vector3(0, h / 2, z0), wall)
	Hub.solid_box(self, Vector3(0.4, h, r.size.y), Vector3(x0, h / 2, (z0 + z1) / 2), wall)
	Hub.solid_box(self, Vector3(0.4, h, r.size.y), Vector3(x1, h / 2, (z0 + z1) / 2), wall)
	var seg := (r.size.x / 2.0) - GATE_HALF
	Hub.solid_box(self, Vector3(seg, h, 0.4), Vector3(x0 + seg / 2, h / 2, z1), wall)
	Hub.solid_box(self, Vector3(seg, h, 0.4), Vector3(x1 - seg / 2, h / 2, z1), wall)
	# floor and a neon trim along the top of the walls
	Architecture.apron(self, r, center)
	RobotBuilder.add_box(self, Vector3(2 * GATE_HALF, 0.025, 10), Vector3(0, 0.02, z1 - 5), Color(0.2, 0.08, 0.16))  # entrance carpet
	_neon(self, Vector3(r.size.x, 0.08, 0.1), Vector3(0, h - 0.1, z0 + 0.25), MAGENTA)
	_neon(self, Vector3(0.1, 0.08, r.size.y), Vector3(x0 + 0.25, h - 0.1, (z0 + z1) / 2), HubUI.CYAN)
	_neon(self, Vector3(0.1, 0.08, r.size.y), Vector3(x1 - 0.25, h - 0.1, (z0 + z1) / 2), HubUI.CYAN)


func _build_ring() -> void:
	var c := Vector3(center.x, 0, center.z)
	var plat := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = RING_R
	cm.bottom_radius = RING_R + 0.2
	cm.height = FLOOR_Y
	cm.radial_segments = 8
	plat.mesh = cm
	plat.rotation.y = PI / 8
	plat.position = c + Vector3(0, FLOOR_Y / 2, 0)
	plat.material_override = RobotBuilder.make_mat(Color(0.22, 0.22, 0.25))
	add_child(plat)
	# floor markings
	var ring_line := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 2.0
	tm.outer_radius = 2.12
	ring_line.mesh = tm
	ring_line.scale = Vector3(1, 0.05, 1)
	ring_line.position = c + Vector3(0, FLOOR_Y + 0.005, 0)
	ring_line.material_override = RobotBuilder.make_mat(MAGENTA, true, 2.0)
	add_child(ring_line)
	for sx in [-1.0, 1.0]:
		RobotBuilder.add_box(self, Vector3(0.8, 0.01, 0.8), c + Vector3(sx * 4.2, FLOOR_Y + 0.006, 0), HubUI.CYAN.darkened(0.3) if sx < 0 else HubUI.BAD.darkened(0.3), true)
	# octagonal barrier (collides, so the pilot stays out of the ring)
	var apo := RING_R * cos(PI / 8) + 0.1
	var edge := 2.0 * apo * tan(PI / 8)
	for i in 8:
		var a := float(i) * TAU / 8.0
		var n := Vector3(cos(a), 0, sin(a))
		var va := a + PI / 8
		var post := c + Vector3(cos(va), 0, sin(va)) * (RING_R + 0.15)
		RobotBuilder.add_cylinder(self, 0.14, 1.5, post + Vector3(0, 0.75, 0), Vector3.ZERO, Color(0.25, 0.25, 0.28))
		_neon(self, Vector3(0.3, 0.12, 0.3), post + Vector3(0, 1.55, 0), HubUI.ACCENT)
		if i == 0 or i == 4:
			continue  # east / west sections are the drop gates (_build_ring_gates)
		var body := Hub.solid_box(self, Vector3(edge, 0.9, 0.25), c + n * apo + Vector3(0, FLOOR_Y + 0.45, 0), Color(0.15, 0.15, 0.18))
		body.rotation.y = PI / 2 - a
		_neon(body, Vector3(edge, 0.06, 0.3), Vector3(0, 0.48, 0), MAGENTA if i % 2 == 0 else HubUI.CYAN)
	# hazards: floor saws and flame vents (positions shared with ArenaSim)
	for s in ArenaSim.SAWS:
		var p := c + Vector3(s.x, 0, s.y)
		RobotBuilder.add_box(self, Vector3(0.12, 0.012, 1.3), p + Vector3(0, FLOOR_Y + 0.007, 0), Color(0.05, 0.05, 0.05))
		var pv := Node3D.new()
		pv.position = p + Vector3(0, FLOOR_Y - 0.58, 0)
		add_child(pv)
		RobotBuilder.add_cylinder(pv, 0.55, 0.05, Vector3.ZERO, Vector3(PI / 2, 0, 0), Color(0.8, 0.8, 0.85))
		for k in 6:
			var ang := float(k) * TAU / 6.0
			RobotBuilder.add_box(pv, Vector3(0.16, 0.16, 0.06), Vector3(cos(ang) * 0.55, sin(ang) * 0.55, 0), Color(0.9, 0.3, 0.2))
		pv.rotation.y = PI / 2
		saws.append(pv)
	for v in ArenaSim.VENTS:
		var p := c + Vector3(v.x, 0, v.y)
		RobotBuilder.add_box(self, Vector3(1.0, 0.02, 1.0), p + Vector3(0, FLOOR_Y + 0.01, 0), Color(0.08, 0.07, 0.06))
		for k in 3:
			RobotBuilder.add_box(self, Vector3(0.8, 0.025, 0.06), p + Vector3(0, FLOOR_Y + 0.013, -0.25 + k * 0.25), Color(1.0, 0.35, 0.05), true)
		var flame := MeshInstance3D.new()
		var fm := CylinderMesh.new()
		fm.top_radius = 0.05
		fm.bottom_radius = 0.45
		fm.height = 2.0
		flame.mesh = fm
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(1.0, 0.45, 0.1, 0.75)
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.4, 0.05)
		mat.emission_energy_multiplier = 3.0
		flame.material_override = mat
		flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flame.position = p + Vector3(0, FLOOR_Y + 1.0, 0)
		flame.visible = false
		add_child(flame)
		vent_flames.append(flame)


func _build_stands() -> void:
	var c := center
	Architecture.stands(self, c)
	var col := Color(0.17, 0.16, 0.2)
	for k in 3:
		var h := 0.5 * float(k + 1)
		for sx in [-1.0, 1.0]:
			var x: float = sx * (11.3 + float(k) * 1.6)
			Hub.solid_box(self, Vector3(1.6, h, 24), Vector3(x, h / 2, c.z + 1), col.lightened(0.04 * k))
			_neon(self, Vector3(0.05, 0.05, 24), Vector3(x - sx * 0.8, h + 0.01, c.z + 1), MAGENTA if k == 0 else HubUI.CYAN.darkened(0.3))
		var z := c.z - 9.3 - float(k) * 1.6
		Hub.solid_box(self, Vector3(21, h, 1.6), Vector3(0, h / 2, z), col.lightened(0.04 * k))
		_neon(self, Vector3(21, 0.05, 0.05), Vector3(0, h + 0.01, z + 0.8), MAGENTA if k == 0 else HubUI.CYAN.darkened(0.3))
	for sx in [-1.0, 1.0]:
		var side_sign := hub.add_sign("THE RING", Vector3(sx * 17.7, 4.3, c.z), MAGENTA, 110, self)
		side_sign.rotation.y = -sx * PI / 2


func _seats() -> Array:
	var seats: Array = []
	var c := center
	for k in 3:
		var y := 0.5 * float(k + 1)
		for sx in [-1.0, 1.0]:
			var x: float = sx * (11.3 + float(k) * 1.6)
			var z := c.z - 10.0
			while z < c.z + 12.0:
				seats.append(Vector3(x, y, z))
				z += 1.25
		var zz := c.z - 9.3 - float(k) * 1.6
		var xx := -9.5
		while xx <= 9.5:
			seats.append(Vector3(xx, y, zz))
			xx += 1.25
	return seats


func _build_crowd() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var seats := _seats()
	# C101: the Fight Night fans sit in seats the regulars leave empty and
	# stay hidden until the event (set_packed).
	var extra := int(HubEvents.def("fight_night").get("extra_crowd", 0))
	for i in CROWD_SIZE + extra:
		if seats.is_empty():
			break
		var seat: Vector3 = seats.pop_at(rng.randi_range(0, seats.size() - 1))
		var mine := STANDS_EYE + Vector3(center.x, 0, center.z)
		if Vector2(seat.x - mine.x, seat.z - mine.z).length() < 2.6:
			continue  # keep your own seat (the stands camera) clear
		var node := Node3D.new()
		node.position = seat
		add_child(node)
		var d := center - seat
		node.rotation.y = atan2(-d.x, -d.z)
		var parts := PilotModel.build(node, PilotModel.random_look(9000 + i))
		var fan := {"node": node, "parts": parts, "phase": rng.randf() * TAU, "rate": rng.randf_range(4.0, 8.0), "base_y": seat.y}
		if i < CROWD_SIZE:
			crowd.append(fan)
		else:
			node.visible = false
			fight_night_fans.append(fan)


## C101 Fight Night: the extra fans take their seats (and join the crowd's
## cheering) or go home. Returns the crowd size.
func set_packed(on: bool) -> int:
	for f in fight_night_fans:
		(f["node"] as Node3D).visible = on
		if on and not crowd.has(f):
			crowd.append(f)
		elif not on:
			crowd.erase(f)
	return crowd.size()


func _build_screen() -> void:
	var z := center.z - 14.9
	var root := Node3D.new()
	root.position = Vector3(0, 0, z)
	add_child(root)
	for sx in [-1.0, 1.0]:
		RobotBuilder.add_box(root, Vector3(0.4, 4.2, 0.4), Vector3(sx * 7.6, 2.1, -0.4), Color(0.12, 0.12, 0.14))
	RobotBuilder.add_box(root, Vector3(16.4, 6.4, 0.3), Vector3(0, 7.3, -0.4), Color(0.04, 0.04, 0.06))
	_neon(root, Vector3(16.6, 0.1, 0.1), Vector3(0, 10.55, -0.2), MAGENTA)
	_neon(root, Vector3(16.6, 0.1, 0.1), Vector3(0, 4.05, -0.2), MAGENTA)
	_neon(root, Vector3(0.06, 6.0, 0.06), Vector3(0, 7.3, -0.2), HubUI.CYAN.darkened(0.4))
	# Label3D with left alignment puts the text's left edge at its origin.
	screen_now = hub.add_sign("", Vector3(-7.8, 7.3, -0.2), Color.WHITE, 40, root)
	screen_now.pixel_size = 0.0105
	screen_now.width = 720
	screen_now.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	screen_now.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	screen_board = hub.add_sign("", Vector3(0.4, 7.3, -0.2), HubUI.ACCENT, 40, root)
	screen_board.pixel_size = 0.0105
	screen_board.width = 720
	screen_board.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	screen_board.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	hub.add_sign("THE RING", Vector3(0, 11.3, -0.3), MAGENTA, 150, root)
	screen_result = hub.add_sign("", Vector3(0, 3.55, -0.2), MAGENTA, 64, root)
	screen_result.pixel_size = 0.0105
	screen_result.visible = false
	_build_live_panel(root)


func _build_gate() -> void:
	var z := _south()
	var root := Node3D.new()
	root.position = Vector3(0, 0, z)
	add_child(root)
	Architecture.entrance(root, GATE_HALF)
	var dark := Color(0.1, 0.1, 0.12)
	for sx in [-1.0, 1.0]:
		Hub.solid_box(root, Vector3(0.7, 5.6, 0.9), Vector3(sx * (GATE_HALF + 0.35), 2.8, 0), dark)
		_neon(root, Vector3(0.08, 5.2, 0.08), Vector3(sx * (GATE_HALF + 0.05), 2.7, 0.47), MAGENTA)
		_neon(root, Vector3(0.08, 5.2, 0.08), Vector3(sx * (GATE_HALF + 0.65), 2.7, 0.47), HubUI.CYAN)
	RobotBuilder.add_box(root, Vector3(2 * GATE_HALF + 1.4, 1.0, 0.9), Vector3(0, 6.0, 0), dark)
	_neon(root, Vector3(2 * GATE_HALF + 1.4, 0.08, 0.08), Vector3(0, 5.45, 0.47), HubUI.CYAN)
	_neon(root, Vector3(2 * GATE_HALF + 1.4, 0.08, 0.08), Vector3(0, 6.55, 0.47), HubUI.CYAN)
	hub.add_sign("THE RING", Vector3(0, 7.4, 0.3), MAGENTA, 170, root)
	hub.add_sign("ROBOT COMBAT  -  ANY WEAPON  -  NO MERCY", Vector3(0, 6.0, 0.5), Color.WHITE, 34, root)
	var inside := hub.add_sign("RANKED RING  |  BETS  |  REPLAYS", Vector3(0, 6.0, -0.5), HubUI.ACCENT, 34, root)
	inside.rotation.y = PI


func _build_kiosks() -> void:
	var zs := _south()
	var tk := Time.get_ticks_usec()
	# --- Bookie's booth: against the south wall, west of the gate (faces north).
	booth = ArenaBooth.new()
	booth.name = "BookieBooth"
	booth.position = Vector3(-8.5, 0, zs)
	booth.rotation.y = PI
	add_child(booth)
	booth.setup(self)
	betting_it = booth.interactable
	hub._tick("arena:kiosk_booth", tk); tk = Time.get_ticks_usec()
	# --- Ranked Ring terminal and the replay shelf, east of the gate.
	terminal = ArenaTerminal.new()
	terminal.name = "RankedTerminal"
	terminal.position = Vector3(7.2, 0, zs - 1.2)
	terminal.rotation.y = PI
	add_child(terminal)
	terminal.setup(self)
	kiosk_it = terminal.interactable
	hub._tick("arena:kiosk_terminal", tk); tk = Time.get_ticks_usec()
	shelf = ArenaReplayShelf.new()
	shelf.name = "ReplayShelf"
	shelf.position = Vector3(13.2, 0, zs - 0.6)
	shelf.rotation.y = PI
	add_child(shelf)
	shelf.setup(self)
	replay_it = shelf.interactable
	hub._tick("arena:kiosk_shelf", tk)
	# --- A seat at the end of the west stands.
	var seat := Node3D.new()
	seat.position = Vector3(center.x - 13.4, 0, center.z + 13.7)
	add_child(seat)
	var pad := HubFX.box(seat, Vector3(1.0, 0.02, 1.0), Vector3(0, 0.02, 0), HubUI.CYAN.darkened(0.3), 1.4)
	pad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hub.add_sign("STANDS  -  TAKE A SEAT", Vector3(0, 1.9, 0), HubUI.CYAN, 28, seat, true)
	stands_it = HubInteractable.make("Take a seat in the stands: watch the fights", watch_from_stands, 2.0)
	seat.add_child(stands_it)


## The title belt case (C94): between the Ranked terminal and the replay
## shelf, facing the gate side like them.
func _build_title_case() -> void:
	title_case = RingTitleCase.new()
	title_case.name = "TitleCase"
	title_case.position = Vector3(10.25, 0, _south() - 0.9)
	title_case.rotation.y = PI
	add_child(title_case)
	title_case.setup(self)


## Robot tunnels at the west and east ends of the ring: a lit arch over a
## barrier section that drops while robots roll through.
func _build_ring_gates() -> void:
	var c := Vector3(center.x, 0, center.z)
	for side in 2:
		var sx := -1.0 if side == 0 else 1.0
		var col: Color = ArenaPlayback.SIDE_COLORS[side]
		var root := Node3D.new()
		root.position = c + Vector3(sx * GATE_X, 0, 0)
		root.rotation.y = PI / 2
		add_child(root)
		# tunnel mouth under the stands
		RobotBuilder.add_box(root, Vector3(2.6, 2.4, 0.6), Vector3(0, 1.2, sx * 0.0), Color(0.02, 0.02, 0.03))
		for px in [-1.0, 1.0]:
			RobotBuilder.add_box(root, Vector3(0.3, 2.7, 0.8), Vector3(px * 1.45, 1.35, 0), Color(0.14, 0.14, 0.17))
			_neon(root, Vector3(0.05, 2.6, 0.05), Vector3(px * 1.3, 1.3, -sx * 0.42), col)
		RobotBuilder.add_box(root, Vector3(3.2, 0.4, 0.8), Vector3(0, 2.9, 0), Color(0.14, 0.14, 0.17))
		_neon(root, Vector3(3.2, 0.05, 0.05), Vector3(0, 2.72, -sx * 0.42), col)
		var lab := hub.add_sign("GATE " + ("A" if side == 0 else "B"), Vector3(0, 3.35, -sx * 0.45), col, 64, root)
		if side == 1:
			lab.rotation.y = PI
		else:
			lab.rotation.y = 0.0
		# drop gate: a grille in the ring barrier line on this side
		var apo := RING_R * cos(PI / 8) + 0.1
		var edge := 2.0 * apo * tan(PI / 8)
		var gate := Node3D.new()
		var up_y := FLOOR_Y + 0.45
		gate.position = c + Vector3(sx * apo, up_y, 0)
		gate.set_meta("up", up_y)
		gate.set_meta("down", FLOOR_Y - 1.0)
		add_child(gate)
		Hub.solid_box(gate, Vector3(0.2, 0.9, edge), Vector3.ZERO, Color(0.2, 0.2, 0.23))
		for k in 4:
			var bar := RobotBuilder.add_box(gate, Vector3(0.24, 0.05, edge), Vector3(0, -0.3 + k * 0.2, 0), col.darkened(0.3), true)
			bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gates.append(gate)


func _build_announcer() -> void:
	announcer = Node3D.new()
	announcer.name = "Announcer"
	announcer.position = Vector3(center.x, FLOOR_Y, center.z + 1.5)
	add_child(announcer)
	var look := PilotModel.random_look(31337)
	look["jacket"] = Color(0.85, 0.1, 0.45)
	announcer_parts = PilotModel.build(announcer, look)
	# bow tie and a microphone in the right hand
	var torso: Node3D = announcer_parts.get("torso")
	if torso:
		RobotBuilder.add_box(torso, Vector3(0.16, 0.06, 0.04), Vector3(0, 0.55, -0.16), HubUI.ACCENT, true)
	var elbow: Node3D = announcer_parts.get("elbow_r")
	if elbow:
		var mic := Node3D.new()
		mic.name = "Mic"
		mic.position = Vector3(0, -PilotModel.HAND_REACH - 0.02, -0.03)
		mic.rotation.x = -PI / 2.0   # stands up out of a level fist
		elbow.add_child(mic)
		RobotBuilder.add_cylinder(mic, 0.02, 0.18, Vector3(0, 0.02, 0), Vector3.ZERO, Color(0.1, 0.1, 0.1))
		RobotBuilder.add_sphere(mic, 0.045, Vector3(0, 0.12, 0), Color(0.6, 0.6, 0.65))


func _build_lights() -> void:
	var c := Vector3(center.x, 0, center.z)
	var zs := _south()
	ring_light = Hub.light(self, c + Vector3(0, 4.5, 0), Color(1.0, 0.35, 0.8), 2.0, 14.0)
	flame_light = Hub.light(self, c + Vector3(0, 1.5, 0), Color(1.0, 0.5, 0.15), 0.0, 9.0)
	Hub.light(self, Vector3(0, 4.5, zs - 1.0), MAGENTA, 2.0, 9.0)
	Hub.light(self, Vector3(-8.5, 2.8, zs - 2.5), Color(1.0, 0.4, 0.9), 1.8, 7.0)
	Hub.light(self, Vector3(10.0, 2.8, zs - 2.5), HubUI.CYAN, 1.6, 8.0)
	Hub.light(self, Vector3(0, 7.0, center.z - 13.5), Color(0.6, 0.7, 1.0), 1.5, 12.0)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var mast := c + Vector3(sx * 12.5, 0, sz * 11.5)
			RobotBuilder.add_cylinder(self, 0.15, 10.0, mast + Vector3(0, 5.0, 0), Vector3.ZERO, Color(0.2, 0.2, 0.22))
			RobotBuilder.add_box(self, Vector3(1.2, 0.6, 0.4), mast + Vector3(0, 10.2, 0), Color(0.9, 0.95, 1.0), true)
			var spot := SpotLight3D.new()
			spot.position = mast + Vector3(0, 10.0, 0)
			spot.light_energy = 5.0
			spot.spot_range = 28.0
			spot.spot_angle = 24.0
			spot.light_color = Color(0.95, 0.95, 1.0)
			spot.shadow_enabled = false
			add_child(spot)
			spot.look_at(c + Vector3(0, FLOOR_Y, 0), Vector3.UP)
