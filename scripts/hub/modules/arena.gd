extends Node3D
## THE RING: the hub's robot combat venue (zone "arena", north of the plaza).
##
##  - octagonal ring with barrier, floor saws and flame vents, tiered stands
##    with a cheering crowd, floodlights, a big screen (current/next fight and
##    the leaderboard) and the neon "THE RING" entrance arch
##  - Ranked Ring kiosk: submit your current build (25 Cr entry) against a
##    rival in your weight class matched by Elo; watch live or get a quick
##    result. Parts are never lost in the Ring.
##  - Betting window: rolling card of NPC exhibition fights with pool betting
##    in Chips (7% house fee, seed hash committed before betting)
##  - Replay booth: re-watch any of the last 5 fights
##
## Fights are simulated by ArenaSim (deterministic) and played back by
## ArenaPlayback. Persistent state lives in HubState.flags["arena"].

const ENTRY_FEE := 25
const WIN_CREDITS := 120
const WIN_FAME := 10
const REPAIR_PER_HP := 0.2
const HISTORY_MAX := 5
const RESULTS_MAX := 5
const CARD_SIZE := 3
const POOL_SEED := 4242
const INTERMISSION := 75.0
const FLOOR_Y := 0.3
const RING_R := 7.2          # octagon circumradius
const CROWD_SIZE := 44
const MAGENTA := Color(1.0, 0.2, 0.75)
const GATE_HALF := 3.0

var hub: Hub
var center: Vector3
var pool: Array = []
var playback: ArenaPlayback
var pending: Dictionary = {}          # sealed ranked fight waiting to be revealed
var auto_card: bool = true            # exhibition fights start by themselves
var card_countdown: float = INTERMISSION
var excitement: float = 0.2
var crowd: Array = []
var saws: Array = []
var vent_flames: Array = []
var neon_mats: Array = []
var flame_light: OmniLight3D
var ring_light: OmniLight3D
var screen_now: Label3D
var screen_board: Label3D
var odds_board: Label3D
var kiosk_it: HubInteractable
var betting_it: HubInteractable
var replay_it: HubInteractable
var last_summary: Dictionary = {}
var _live_card_index: int = -1
var _t: float = 0.0
var _npc_timer: float = 0.0
var _screen_timer: float = 0.0
var _npc_rng := RandomNumberGenerator.new()


func setup(p_hub: Hub) -> void:
	hub = p_hub
	center = Hub.zone_center("arena") + Vector3(0, 0, -1)
	_npc_rng.seed = int(Time.get_ticks_usec())
	_load_state()
	_build_shell()
	_build_ring()
	_build_stands()
	_build_crowd()
	_build_screen()
	_build_gate()
	_build_kiosks()
	_build_lights()
	_refresh_screens()


func _exit_tree() -> void:
	# Leaving the hub mid-fight: the entry fee is paid, so settle the result.
	if not pending.is_empty():
		settle_ranked()


# ================================================================== state
func state() -> Dictionary:
	if typeof(HubState.flags.get("arena")) != TYPE_DICTIONARY:
		HubState.flags["arena"] = {}
	var s: Dictionary = HubState.flags["arena"]
	var defaults := {"elo": ArenaRivals.START_ELO, "wins": 0, "losses": 0, "fights": 0,
		"rivals": {}, "history": [], "card": [], "card_next": 0, "results": []}
	for k in defaults:
		if not s.has(k):
			s[k] = defaults[k]
	return s


func _load_state() -> void:
	var s := state()
	pool = ArenaRivals.generate_pool(POOL_SEED)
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


func _normalise_card_fight(cf: Dictionary) -> void:
	for k in ["index", "a", "b", "seed", "bet_side", "bet"]:
		cf[k] = int(cf.get(k, 0))
	var pools: Array = cf.get("pools", [0, 0])
	cf["pools"] = [int(pools[0]), int(pools[1])]


func _save_rival(r: Dictionary) -> void:
	(state()["rivals"] as Dictionary)[r["id"]] = {"elo": int(r["elo"]), "w": int(r["wins"]), "l": int(r["losses"])}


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
		c.append(ArenaBetting.make_card_fight(int(s["card_next"]), pool, POOL_SEED))
		s["card_next"] = int(s["card_next"]) + 1


func history() -> Array:
	return state()["history"]


func _push_history(entry: Dictionary) -> void:
	var h := history()
	h.append(entry)
	while h.size() > HISTORY_MAX:
		h.pop_front()


static func repair_cost(damage_taken: float) -> int:
	return int(round(damage_taken * REPAIR_PER_HP))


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


func match_opponent() -> int:
	return ArenaRivals.pick_opponent(pool, ArenaRivals.weight_class(GameState.loadout), player_elo(), int(state()["fights"]), GameState.loadout)


## Pays the entry fee and seals a fight. Returns {ok, error, opp}.
func submit_ranked(seed_value: int = -1) -> Dictionary:
	if not pending.is_empty():
		settle_ranked()
	var err := ranked_check()
	if err != "":
		return {"ok": false, "error": err}
	if not HubState.change("credits", -ENTRY_FEE, "arena_entry"):
		return {"ok": false, "error": "Not enough Credits."}
	var opp := match_opponent()
	if seed_value < 0:
		seed_value = randi_range(1, 0x7ffffffe)
	var rival: Dictionary = pool[opp]
	var lo := GameState.loadout.duplicate()
	var res := ArenaSim.simulate(lo, rival["loadout"], seed_value)
	pending = {
		"kind": "ranked", "opp": opp, "seed": seed_value, "result": res,
		"names": [player_name(), String(rival["name"])],
		"title": "RANKED  -  %s CLASS" % String(rival["cls"]).to_upper(),
	}
	return {"ok": true, "error": "", "opp": opp}


## Applies the sealed fight's outcome. Returns a summary {won, lines, ...}.
func settle_ranked() -> Dictionary:
	if pending.is_empty():
		return {}
	var p := pending
	pending = {}
	var res: Dictionary = p["result"]
	var s := state()
	var rival: Dictionary = pool[int(p["opp"])]
	var won := int(res["winner"]) == 0
	var lines: Array[String] = [ArenaSim.describe(res, p["names"])]
	var credits_before := HubState.credits
	if won:
		HubState.change("credits", WIN_CREDITS, "arena_win")
		HubState.change("fame", WIN_FAME, "fame_arena")
		HubState.bump_stat("arena_wins")
		s["wins"] = int(s["wins"]) + 1
		rival["losses"] = int(rival["losses"]) + 1
		lines.append("Purse: +%s   +%d Fame" % [HubUI.money(WIN_CREDITS), WIN_FAME])
	else:
		s["losses"] = int(s["losses"]) + 1
		rival["wins"] = int(rival["wins"]) + 1
	HubState.bump_stat("arena_fights")
	s["fights"] = int(s["fights"]) + 1
	var taken: Array = res["taken"]
	var bill := repair_cost(float(taken[0]))
	var paid := mini(bill, HubState.credits)
	if paid > 0:
		HubState.change("credits", -paid, "arena_repair")
	var rival_bill := repair_cost(float(taken[1]))
	lines.append("Repair bill: %s (you)   %s (%s)" % [HubUI.money(paid), HubUI.money(rival_bill), rival["name"]])
	var elos := ArenaRivals.elo_update(player_elo(), int(rival["elo"]), 1.0 if won else 0.0)
	var delta := elos[0] - player_elo()
	s["elo"] = elos[0]
	rival["elo"] = elos[1]
	lines.append("Rating: %d (%s%d)   Record %s" % [elos[0], "+" if delta >= 0 else "", delta, player_record()])
	lines.append("Your parts are never lost in the Ring.")
	_save_rival(rival)
	_push_history({"kind": "ranked", "title": p["title"], "seed": int(p["seed"]), "loadouts": res["loadouts"],
		"names": p["names"], "winner": int(res["winner"]), "method": res["method"], "duration": res["duration"]})
	HubState.save_game()
	last_summary = {"won": won, "lines": lines, "result": res, "names": p["names"], "net": HubState.credits - credits_before, "repair": paid}
	_refresh_screens()
	return last_summary


func reveal_ranked_quick() -> Dictionary:
	var summary := settle_ranked()
	if not summary.is_empty():
		_show_result_panel("RANKED RESULT", summary, true)
	return summary


func watch_ranked_live() -> ArenaPlayback:
	if pending.is_empty():
		return null
	var payload := {"result": pending["result"], "names": pending["names"], "title": pending["title"], "kind": "ranked"}
	return start_playback(payload, true, func(_pb: ArenaPlayback) -> void:
		var summary := settle_ranked()
		if not summary.is_empty():
			_show_result_panel("RANKED RESULT", summary, true))


# ============================================================== playback
func start_playback(payload: Dictionary, spectate: bool, done_cb: Callable) -> ArenaPlayback:
	if is_live():
		playback.skip()
	var pb := ArenaPlayback.new()
	pb.name = "Playback"
	pb.position = Vector3(center.x, FLOOR_Y, center.z)
	add_child(pb)
	pb.setup(hub, payload)
	pb.on_done = done_cb
	pb.impact.connect(_on_impact)
	playback = pb
	if spectate:
		pb.set_meta("watched", true)
		pb.set_spectating(true)
	_refresh_screens()
	return pb


func _on_impact(strength: float) -> void:
	excitement = minf(1.6, excitement + strength * 0.02)


# ============================================================ exhibitions
func _card_payload(cf: Dictionary) -> Dictionary:
	var a: Dictionary = pool[int(cf["a"])]
	var b: Dictionary = pool[int(cf["b"])]
	var res := ArenaSim.simulate(a["loadout"], b["loadout"], int(cf["seed"]))
	return {"result": res, "names": [String(a["name"]), String(b["name"])], "kind": "exhibition",
		"title": "EXHIBITION #%d  -  %s vs %s" % [int(cf["index"]), a["cls"], b["cls"]]}


func card_loadouts(cf: Dictionary) -> Array:
	return [pool[int(cf["a"])]["loadout"], pool[int(cf["b"])]["loadout"]]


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


## Starts the next card fight. mode: "live" (watch with the camera),
## "quick" (result now) or "ambient" (plays in the ring for the crowd).
## Bets lock as it starts. Returns the summary for quick, else {}.
func start_card_fight(mode: String) -> Dictionary:
	_ensure_card()
	if is_live() and _live_card_index >= 0:
		if mode == "live":
			playback.set_meta("watched", true)
			playback.set_spectating(true)
		elif mode == "quick":
			playback.set_meta("watched", true)
			playback.skip()
		return {}
	var cf: Dictionary = card()[0]
	cf["live"] = true
	var payload := _card_payload(cf)
	if mode == "quick":
		var summary := _settle_card(cf, payload["result"], payload["names"])
		_show_result_panel("EXHIBITION RESULT", summary, false)
		return summary
	_live_card_index = int(cf["index"])
	start_playback(payload, mode == "live", func(pb: ArenaPlayback) -> void:
		_live_card_index = -1
		var summary := _settle_card(cf, pb.result, pb.names)
		if pb.has_meta("watched"):
			_show_result_panel("EXHIBITION RESULT", summary, false)
		else:
			hub.toast("THE RING: " + String(summary["lines"][0]), 5.0)
			if int(summary.get("payout", 0)) > 0:
				hub.toast("Bet paid out %s." % HubUI.money(int(summary["payout"]), "chips"), 5.0))
	return {}


func _settle_card(cf: Dictionary, res: Dictionary, names: Array) -> Dictionary:
	var s := state()
	var winner := int(res["winner"])
	var pools: Array = cf["pools"]
	var lines: Array[String] = [ArenaSim.describe(res, names)]
	var payout := 0
	var bet := int(cf["bet"])
	if bet > 0:
		payout = ArenaBetting.payout(bet, int(cf["bet_side"]), pools, winner)
		if payout > 0:
			HubState.change("chips", payout, "bet_payout")
		if payout > bet:
			HubState.bump_stat("arena_bets_won")
		lines.append("Your bet: %s on %s  ->  paid %s" % [HubUI.money(bet, "chips"), names[int(cf["bet_side"])], HubUI.money(payout, "chips")])
	var st := ArenaBetting.settle(pools, winner)
	lines.append("Pools: %s / %s Chips   house fee %s" % [pools[0], pools[1], HubUI.money(int(st["fee"]), "chips")] + ("   (refunded: one side had no bets)" if bool(st["refund"]) else ""))
	var ok := ArenaBetting.verify(String(cf["seed_str"]), String(cf["commit"]))
	lines.append("Seed revealed: %s   sha256 matches the commit: %s" % [cf["seed_str"], "YES" if ok else "NO"])
	var ra: Dictionary = pool[int(cf["a"])]
	var rb: Dictionary = pool[int(cf["b"])]
	var elos := ArenaRivals.elo_update(int(ra["elo"]), int(rb["elo"]), 1.0 if winner == 0 else 0.0)
	ra["elo"] = elos[0]
	rb["elo"] = elos[1]
	var rw: Dictionary = ra if winner == 0 else rb
	var rl: Dictionary = rb if winner == 0 else ra
	rw["wins"] = int(rw["wins"]) + 1
	rl["losses"] = int(rl["losses"]) + 1
	_save_rival(ra)
	_save_rival(rb)
	_push_history({"kind": "exhibition", "title": "EXHIBITION #%d" % int(cf["index"]), "seed": int(cf["seed"]),
		"loadouts": res["loadouts"], "names": names, "winner": winner, "method": res["method"], "duration": res["duration"]})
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
	return last_summary


## Re-watch one of the last fights (re-simulated from its seed and builds).
func watch_replay(i: int) -> ArenaPlayback:
	var h := history()
	if i < 0 or i >= h.size():
		return null
	var e: Dictionary = h[i]
	var los: Array = e["loadouts"]
	var res := ArenaSim.simulate(los[0], los[1], int(e["seed"]))
	return start_playback({"result": res, "names": e["names"], "title": "REPLAY  -  " + String(e["title"]), "kind": "replay"}, true, Callable())


# ================================================================ panels
func open_kiosk() -> void:
	var w := HubUI.window("RANKED RING", Vector2(840, 620), HubUI.CYAN)
	var body: VBoxContainer = w["body"]
	if not pending.is_empty():
		_kiosk_sealed(body)
		hub.open_panel(w["root"])
		return
	var lo := GameState.loadout
	var st := GameState.compute_stats(lo)
	var cls := ArenaRivals.weight_class(lo)
	body.add_child(HubUI.label("YOUR BUILD", 18, HubUI.CYAN))
	body.add_child(HubUI.wrap_label(ArenaRivals.build_summary(lo), 15))
	body.add_child(HubUI.label("%s class (%d kg)   Part rating %d   Ring rating %d   Record %s" % [cls, int(st["weight"]), int(st["rating"]), player_elo(), player_record()], 15, HubUI.DIM))
	var err := ranked_check()
	body.add_child(HSeparator.new())
	var opp := match_opponent()
	var r: Dictionary = pool[opp]
	body.add_child(HubUI.label("LIKELY OPPONENT", 18, HubUI.BAD))
	body.add_child(HubUI.label("%s  (%s)   %s class   Rating %d   Record %d-%d" % [r["name"], r["team"], r["cls"], int(r["elo"]), int(r["wins"]), int(r["losses"])], 16))
	body.add_child(HubUI.wrap_label(ArenaRivals.build_summary(r["loadout"]), 15, HubUI.DIM))
	var p := ArenaRivals.expected(player_elo(), int(r["elo"]))
	body.add_child(HubUI.label("Bookmakers give you a %d%% chance." % int(round(p * 100)), 15, HubUI.ACCENT))
	body.add_child(HSeparator.new())
	body.add_child(HubUI.wrap_label("Entry %s. Win: +%s and +%d Fame. Both sides pay a repair bill for the damage they take. Matched in your weight class by rating. Owned parts are never lost in the Ring. Open combat: guns, lasers, blades, saws, fists. Floor saws and flame vents switch on after 60 s; 3 minutes, then the judges score damage dealt." % [HubUI.money(ENTRY_FEE), HubUI.money(WIN_CREDITS), WIN_FAME], 14, HubUI.DIM))
	if err != "":
		body.add_child(HubUI.wrap_label(err, 16, HubUI.BAD))
	var b := HubUI.button("Submit build and pay %s entry" % HubUI.money(ENTRY_FEE), func() -> void:
		var out := submit_ranked()
		if bool(out["ok"]):
			open_kiosk()
		else:
			hub.toast(String(out["error"])), 340, 18)
	b.disabled = err != ""
	body.add_child(b)
	hub.open_panel(w["root"])


func _kiosk_sealed(body: VBoxContainer) -> void:
	var names: Array = pending["names"]
	var r: Dictionary = pool[int(pending["opp"])]
	body.add_child(HubUI.label("FIGHT SEALED", 22, HubUI.ACCENT))
	body.add_child(HubUI.label("%s  vs  %s" % [names[0], names[1]], 26))
	body.add_child(HubUI.label("%s   Rating %d   Record %d-%d" % [r["team"], int(r["elo"]), int(r["wins"]), int(r["losses"])], 15, HubUI.DIM))
	body.add_child(HubUI.wrap_label(ArenaRivals.build_summary(r["loadout"]), 15, HubUI.DIM))
	body.add_child(HubUI.label("Seed hash: " + str(pending["seed"]).sha256_text().substr(0, 32) + "...", 13, HubUI.DIM))
	body.add_child(HSeparator.new())
	body.add_child(HubUI.label("How do you want to see it?", 18))
	var row := HubUI.hbox(12)
	row.add_child(HubUI.button("Watch live in the ring", func() -> void: watch_ranked_live(), 260, 18))
	row.add_child(HubUI.button("Quick result", func() -> void: reveal_ranked_quick(), 200, 18))
	body.add_child(row)


func _show_result_panel(title: String, summary: Dictionary, ranked: bool) -> void:
	var w := HubUI.window(title, Vector2(780, 460), HubUI.GOOD if bool(summary.get("won", false)) else HubUI.ACCENT)
	var body: VBoxContainer = w["body"]
	var lines: Array = summary["lines"]
	var res: Dictionary = summary["result"]
	var names: Array = summary["names"]
	if ranked:
		body.add_child(HubUI.label("VICTORY" if bool(summary["won"]) else "DEFEAT", 34, HubUI.GOOD if bool(summary["won"]) else HubUI.BAD))
	for i in lines.size():
		body.add_child(HubUI.wrap_label(String(lines[i]), 20 if i == 0 else 15, Color.WHITE if i == 0 else HubUI.DIM))
	var dealt: Array = res["dealt"]
	var oh: Array = res["overheats"]
	var acc: Array = res["accuracy"]
	for side in 2:
		body.add_child(HubUI.label("%s: dealt %d, took %d, accuracy %d%%, overheats %d" % [names[side], int(dealt[side]), int((res["taken"] as Array)[side]), int(float(acc[side]) * 100), int(oh[side])], 14, HubUI.DIM))
	var row := HubUI.hbox(12)
	row.add_child(HubUI.button("Watch the replay", func() -> void: watch_replay(history().size() - 1), 200))
	body.add_child(row)
	hub.open_panel(w["root"])


func open_betting() -> void:
	_ensure_card()
	var w := HubUI.window("BETTING WINDOW  -  EXHIBITION CARD", Vector2(940, 700), MAGENTA)
	var body: VBoxContainer = w["body"]
	body.add_child(HubUI.wrap_label("Pool betting in Chips. One pool per robot; winners split the losing pool pro rata after a 7%% house fee. The fight seed is locked before betting (hash shown) and revealed after. Bets lock when the fight starts. You have %s." % HubUI.money(HubState.chips, "chips"), 14, HubUI.DIM))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	var list := HubUI.vbox(10)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	var c := card()
	for i in c.size():
		list.add_child(_card_box(i, c[i]))
	var results: Array = state()["results"]
	if results.size() > 0:
		list.add_child(HubUI.label("RECENT RESULTS", 18, MAGENTA))
		for k in range(results.size() - 1, -1, -1):
			var e: Dictionary = results[k]
			var txt := "#%d  %s\n     seed %s  hash %s...  verified: %s" % [int(e["index"]), e["text"], e["seed_str"], String(e["commit"]).substr(0, 16), "YES" if bool(e["verified"]) else "NO"]
			if int(e["bet"]) > 0:
				txt += "   your bet %d -> paid %d" % [int(e["bet"]), int(e["payout"])]
			list.add_child(HubUI.wrap_label(txt, 13, HubUI.DIM))
	hub.open_panel(w["root"])


func _card_box(i: int, cf: Dictionary) -> Control:
	var panel := PanelContainer.new()
	var live := bool(cf.get("live", false))
	panel.add_theme_stylebox_override("panel", HubUI.style_box(Color(0.09, 0.08, 0.12), MAGENTA if i == 0 else HubUI.DIM, 1, 6))
	var v := HubUI.vbox(5)
	panel.add_child(v)
	var head := "FIGHT #%d   " % int(cf["index"])
	if live:
		head += "LIVE NOW - bets locked"
	elif i == 0:
		head += "NEXT - starts in %s" % ArenaSim.clock(card_countdown) if auto_card else "NEXT"
	else:
		head += "UPCOMING"
	v.add_child(HubUI.label(head, 17, MAGENTA if i == 0 else Color.WHITE))
	var cols := HubUI.hbox(16)
	var pools: Array = cf["pools"]
	var p_a := float(cf.get("p_a", 0.5))
	for side in 2:
		var r: Dictionary = pool[int(cf["a"] if side == 0 else cf["b"])]
		var col := HubUI.vbox(2)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(HubUI.label(String(r["name"]), 18, ArenaPlayback.SIDE_COLORS[side]))
		col.add_child(HubUI.label("%s class   Rating %d   %d-%d" % [r["cls"], int(r["elo"]), int(r["wins"]), int(r["losses"])], 13, HubUI.DIM))
		col.add_child(HubUI.wrap_label(ArenaRivals.build_summary(r["loadout"]), 12, HubUI.DIM))
		var open_odds := ArenaBetting.opening_odds(p_a if side == 0 else 1.0 - p_a)
		col.add_child(HubUI.label("Opening %.2f   Now %.2f   Pool %s" % [open_odds, ArenaBetting.pool_odds(pools, side), HubUI.money(int(pools[side]), "chips")], 14, HubUI.ACCENT))
		cols.add_child(col)
	v.add_child(cols)
	v.add_child(HubUI.label("Seed commit (sha256): " + String(cf["commit"]), 11, HubUI.DIM))
	if int(cf["bet"]) > 0:
		var nm := String(pool[int(cf["a"] if int(cf["bet_side"]) == 0 else cf["b"])]["name"])
		v.add_child(HubUI.label("Your bet: %s on %s" % [HubUI.money(int(cf["bet"]), "chips"), nm], 14, HubUI.GOOD))
	var row := HubUI.hbox(8)
	if live:
		row.add_child(HubUI.label("Bets are locked.", 14, HubUI.DIM))
	elif ArenaBetting.build_in_fight(card_loadouts(cf), GameState.loadout):
		row.add_child(HubUI.label("Your own build is in this fight: no betting.", 14, HubUI.BAD))
	else:
		var amt := SpinBox.new()
		amt.min_value = ArenaBetting.MIN_BET
		amt.max_value = maxi(ArenaBetting.MIN_BET, HubState.chips)
		amt.step = 5
		amt.value = clampi(50, ArenaBetting.MIN_BET, maxi(ArenaBetting.MIN_BET, HubState.chips))
		amt.suffix = "Chips"
		row.add_child(amt)
		var fight_index := int(cf["index"])
		for side in 2:
			var r: Dictionary = pool[int(cf["a"] if side == 0 else cf["b"])]
			var bside := side
			row.add_child(HubUI.button("Back " + String(r["name"]), func() -> void:
				var e := place_bet(i, bside, int(amt.value), fight_index)
				hub.toast(e if e != "" else "Bet placed: %d Chips." % int(amt.value))
				open_betting(), 0, 14))
	v.add_child(row)
	if i == 0:
		var row2 := HubUI.hbox(8)
		row2.add_child(HubUI.button("Watch live in the ring" if live else "Start now: watch live", func() -> void: start_card_fight("live"), 0, 14))
		row2.add_child(HubUI.button("Skip to result" if live else "Start now: quick result", func() -> void: start_card_fight("quick"), 0, 14))
		v.add_child(row2)
	return panel


func open_replays() -> void:
	var w := HubUI.window("REPLAY BOOTH", Vector2(760, 480), HubUI.ACCENT)
	var body: VBoxContainer = w["body"]
	var h := history()
	if h.is_empty():
		body.add_child(HubUI.label("No fights recorded yet. Fight or watch one first.", 16, HubUI.DIM))
	body.add_child(HubUI.label("The last %d fights, rebuilt from their seed and builds." % HISTORY_MAX, 14, HubUI.DIM))
	for i in range(h.size() - 1, -1, -1):
		var e: Dictionary = h[i]
		var row := HubUI.hbox(10)
		var names: Array = e["names"]
		var l := HubUI.wrap_label("%s\n%s vs %s  -  %s wins by %s at %s" % [e["title"], names[0], names[1], names[int(e["winner"])], e["method"], ArenaSim.clock(float(e["duration"]))], 14)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		var idx := i
		row.add_child(HubUI.button("Watch", func() -> void: watch_replay(idx), 110))
		body.add_child(row)
	hub.open_panel(w["root"])


# ============================================================== per frame
func _process(delta: float) -> void:
	_t += delta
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
		for cf in card():
			if not bool(cf.get("live", false)):
				ArenaBetting.npc_add(_npc_rng, cf)
	var target := 0.25
	var tick := -1
	if live:
		target = 1.3 if playback.ending else 0.8
		tick = playback.current_tick()
	excitement = lerpf(excitement, target, clampf(delta * 1.5, 0.0, 1.0))
	_animate_crowd()
	_animate_hazards(delta, tick)
	for i in neon_mats.size():
		var m: StandardMaterial3D = neon_mats[i]
		m.emission_energy_multiplier = 2.2 + sin(_t * 3.0 + i * 1.7) * 0.8 + (0.8 * excitement)
	_screen_timer -= delta
	if _screen_timer <= 0.0:
		_screen_timer = 0.5
		_refresh_screens()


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
			var a: Dictionary = pool[int(cf["a"])]
			var b: Dictionary = pool[int(cf["b"])]
			lines.append("#%d  %s vs %s" % [int(cf["index"]), a["name"], b["name"]])
			lines.append("    odds %.2f / %.2f" % [ArenaBetting.pool_odds(cf["pools"], 0), ArenaBetting.pool_odds(cf["pools"], 1)])
		if c.size() > 1:
			var cf2: Dictionary = c[1]
			lines.append("THEN  %s vs %s" % [pool[int(cf2["a"])]["name"], pool[int(cf2["b"])]["name"]])
	var results: Array = state()["results"]
	if results.size() > 0:
		lines.append("LAST: " + String((results[results.size() - 1] as Dictionary)["text"]))
	screen_now.text = "\n".join(lines)

	var board: Array[String] = ["TOP BUILDS BY RATING"]
	var rows := leaderboard()
	for k in mini(8, rows.size()):
		var r: Dictionary = rows[k]
		board.append("%d. %s%s   %d   %s   %s" % [k + 1, r["name"], " (YOU)" if bool(r["you"]) else "", int(r["elo"]), r["cls"], r["record"]])
	screen_board.text = "\n".join(board)
	if odds_board and c.size() > 0:
		var cf: Dictionary = c[0]
		odds_board.text = "NEXT  #%d\n%s  %.2f\n%s  %.2f" % [int(cf["index"]), pool[int(cf["a"])]["name"], ArenaBetting.pool_odds(cf["pools"], 0), pool[int(cf["b"])]["name"], ArenaBetting.pool_odds(cf["pools"], 1)]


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
	RobotBuilder.add_box(self, Vector3(r.size.x - 0.8, 0.02, r.size.y - 0.8), Vector3(0, 0.015, (z0 + z1) / 2), Color(0.1, 0.1, 0.12))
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
		var body := Hub.solid_box(self, Vector3(edge, 0.9, 0.25), c + n * apo + Vector3(0, FLOOR_Y + 0.45, 0), Color(0.15, 0.15, 0.18))
		body.rotation.y = PI / 2 - a
		_neon(body, Vector3(edge, 0.06, 0.3), Vector3(0, 0.48, 0), MAGENTA if i % 2 == 0 else HubUI.CYAN)
		var va := a + PI / 8
		var post := c + Vector3(cos(va), 0, sin(va)) * (RING_R + 0.15)
		RobotBuilder.add_cylinder(self, 0.14, 1.5, post + Vector3(0, 0.75, 0), Vector3.ZERO, Color(0.25, 0.25, 0.28))
		_neon(self, Vector3(0.3, 0.12, 0.3), post + Vector3(0, 1.55, 0), HubUI.ACCENT)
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
	for i in CROWD_SIZE:
		if seats.is_empty():
			break
		var seat: Vector3 = seats.pop_at(rng.randi_range(0, seats.size() - 1))
		var node := Node3D.new()
		node.position = seat
		add_child(node)
		var d := center - seat
		node.rotation.y = atan2(-d.x, -d.z)
		var parts := PilotModel.build(node, PilotModel.random_look(9000 + i))
		crowd.append({"node": node, "parts": parts, "phase": rng.randf() * TAU, "rate": rng.randf_range(4.0, 8.0), "base_y": seat.y})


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


func _build_gate() -> void:
	var z := _south()
	var root := Node3D.new()
	root.position = Vector3(0, 0, z)
	add_child(root)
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
	# --- Betting window: booth against the south wall, west of the gate.
	var bw := Node3D.new()
	bw.position = Vector3(-8.5, 0, zs)
	add_child(bw)
	var wood := Color(0.16, 0.1, 0.14)
	RobotBuilder.add_box(bw, Vector3(4.4, 3.2, 0.2), Vector3(0, 1.6, -0.35), Color(0.08, 0.06, 0.09))
	Hub.solid_box(bw, Vector3(4.4, 1.1, 0.6), Vector3(0, 0.55, -2.0), wood)
	RobotBuilder.add_box(bw, Vector3(4.5, 0.06, 0.7), Vector3(0, 1.13, -2.0), Color(0.3, 0.25, 0.3))
	for sx in [-1.0, 1.0]:
		Hub.solid_box(bw, Vector3(0.2, 3.2, 2.0), Vector3(sx * 2.2, 1.6, -1.3), wood)
	RobotBuilder.add_box(bw, Vector3(4.8, 0.15, 2.4), Vector3(0, 3.25, -1.2), wood.darkened(0.3))
	_neon(bw, Vector3(4.8, 0.08, 0.08), Vector3(0, 3.15, -2.42), MAGENTA)
	var sign_b := hub.add_sign("BETS", Vector3(0, 3.8, -2.3), MAGENTA, 120, bw)
	sign_b.rotation.y = PI
	odds_board = hub.add_sign("", Vector3(0, 2.55, -0.5), HubUI.ACCENT, 26, bw)
	odds_board.rotation.y = PI
	var bookie := Node3D.new()
	bookie.position = Vector3(0, 0, -1.2)
	bw.add_child(bookie)
	PilotModel.build(bookie, PilotModel.random_look(4242))
	betting_it = HubInteractable.make("Betting window (exhibition card, Chips)", open_betting, 2.4)
	betting_it.position = Vector3(0, 0, -2.8)
	bw.add_child(betting_it)

	# --- Ranked Ring kiosk and Replay booth, east of the gate path.
	var specs := [
		[Vector3(5.5, 0, zs - 6.0), HubUI.CYAN, "RANKED RING", "Ranked Ring: submit your build (%s entry)" % HubUI.money(ENTRY_FEE), open_kiosk],
		[Vector3(10.5, 0, zs - 6.0), HubUI.ACCENT, "REPLAYS", "Replay booth: re-watch the last fights", open_replays],
	]
	for sp in specs:
		var k := Node3D.new()
		k.position = sp[0]
		add_child(k)
		var col: Color = sp[1]
		Hub.solid_box(k, Vector3(1.2, 1.0, 0.8), Vector3(0, 0.5, 0), Color(0.12, 0.12, 0.15))
		RobotBuilder.add_box(k, Vector3(0.9, 1.2, 0.25), Vector3(0, 1.6, 0), Color(0.1, 0.1, 0.12))
		for sz in [-1.0, 1.0]:
			_neon(k, Vector3(0.75, 0.95, 0.02), Vector3(0, 1.6, sz * 0.14), col.darkened(0.35))
		_neon(k, Vector3(1.3, 0.06, 0.9), Vector3(0, 1.02, 0), col)
		hub.add_sign(String(sp[2]), Vector3(0, 2.7, 0), col, 56, k, true)
		var it := HubInteractable.make(String(sp[3]), sp[4], 2.2)
		it.position = Vector3(0, 0, 0.9)
		k.add_child(it)
		if String(sp[2]) == "RANKED RING":
			kiosk_it = it
		else:
			replay_it = it


func _build_lights() -> void:
	var c := Vector3(center.x, 0, center.z)
	var zs := _south()
	ring_light = Hub.light(self, c + Vector3(0, 4.5, 0), Color(1.0, 0.35, 0.8), 2.0, 14.0)
	flame_light = Hub.light(self, c + Vector3(0, 1.5, 0), Color(1.0, 0.5, 0.15), 0.0, 9.0)
	Hub.light(self, Vector3(0, 4.5, zs - 1.0), MAGENTA, 2.0, 9.0)
	Hub.light(self, Vector3(-8.5, 2.8, zs - 2.5), Color(1.0, 0.4, 0.9), 1.8, 7.0)
	Hub.light(self, Vector3(8.0, 2.8, zs - 6.5), HubUI.CYAN, 1.6, 8.0)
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
