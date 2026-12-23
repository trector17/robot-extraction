extends Node
## Ring side bets and grudge cards (C97): back yourself on your own ranked
## bout (Chips, odds from the bookmakers' line, locked when sealed, forfeits
## and killed sim bouts lose it), and nemesis grudge cards at the bookie.
## Run headless:  godot --headless --path . res://tests/ring_bets_test.tscn

const HubScript := preload("res://scripts/hub/hub.gd")

var failures: int = 0
var checks: int = 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	print("== Ring side bets and grudge cards test ==")
	GameState.save_path = "user://ring_bets_test_game.json"
	GameState.new_game()
	HubState.save_path = "user://ring_bets_test_hub.json"
	HubState.new_game()
	HubState.profile["created"] = true
	# C101 hub events run on the real-time clock: during Fight Night the
	# exhibition pool cut is 0, which changes the exact payouts checked here.
	# Pin them off (as hub_test does); c101_hub_events_test covers the events.
	HubEvents.enabled = false
	_test_logic()
	await _test_hub()
	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_logic() -> void:
	var o := RingBets.self_odds(0.5)
	check(absf(o - 1.93) < 0.011, "logic: an even line backs yourself at about x1.93 (house fee in): %.2f" % o)
	check(RingBets.self_odds(0.5, "pilot") < o and RingBets.self_odds(0.5, "pilot") > 1.0, "logic: piloted bouts pay a cut of the winnings (%.2f)" % RingBets.self_odds(0.5, "pilot"))
	check(RingBets.self_odds(0.9) < RingBets.self_odds(0.3), "logic: a favourite pays less than a long shot")
	# EV of backing yourself at the true line is never positive (sim bouts)
	var worst := -1.0
	for k in range(5, 96, 5):
		var p := float(k) / 100.0
		worst = maxf(worst, p * RingBets.self_odds(p) - 1.0)
	check(worst <= 0.0, "logic: backing yourself at the line never has a positive edge (best EV %.3f)" % worst)
	check(RingBets.self_payout(50, 1.93, true) == 96 and RingBets.self_payout(50, 1.93, false) == 0, "logic: a win pays stake x odds, a loss pays nothing")
	var steps := RingBets.stake_steps()
	check(steps[0] == 0 and steps.size() >= 3, "logic: stake steps start at none (%s)" % str(steps))
	check(RingBets.next_stake(0, 1000) == steps[1] and RingBets.next_stake(steps[steps.size() - 1], 1000) == 0, "logic: the stake steps up and wraps to none")
	check(RingBets.next_stake(steps[1], steps[1]) == 0, "logic: a stake you can't afford is skipped")
	check(RingBets.self_line({"stake": 50, "odds": 1.9}, 0, true).contains("forfeit"), "logic: a forfeited side bet says so on the slip")


func _test_hub() -> void:
	var hub: Hub = HubScript.new()
	add_child(hub)
	await frames(10)
	var arena: Node3D = hub.module("arena")
	arena.auto_card = false
	if arena.is_live():
		arena.playback.skip()
	HubState.change("credits", 5000, "test")
	HubState.change("chips", 1000, "test")
	var s: Dictionary = arena.state()
	var term: ArenaTerminal = arena.terminal
	term.warm_now()   # the terminal works its lines out over the first frames; the test wants them now
	term.refresh()
	check(term.btn_stake != null and term.btn_stake.enabled and String((term._screen["side_bet"] as Label3D).text).contains("BACK YOURSELF"), "hub: the terminal has a BACK YOURSELF side-bet button")

	# --- arm, seal, win
	term.btn_stake.click()
	term.btn_stake.click()
	check(int(arena.self_stake) == RingBets.stake_steps()[2], "hub: [6] steps the armed stake (%d)" % int(arena.self_stake))
	term.refresh()
	check(String((term._screen["side_bet"] as Label3D).text).contains("SIDE BET ARMED") and term._stake_stack != null, "hub: the armed stake shows on the screen and as chips on the felt pad")
	var stake := int(arena.self_stake)
	var chips0 := HubState.chips
	var out: Dictionary = arena.submit_ranked(11, 0)
	check(bool(out["ok"]), "hub: SIM BOUT with a side bet armed seals the bout")
	var bet: Dictionary = s.get("self_bet", {})
	var opp := int(out["opp"])
	check(HubState.chips == chips0 - stake and int(bet.get("stake", 0)) == stake and int(arena.self_stake) == 0, "hub: the stake is taken as the bout is sealed (one bout only)")
	check(absf(float(bet.get("odds", 0.0)) - RingBets.self_odds(arena.ranked_odds(opp))) < 0.001 and String(bet.get("mode", "")) == "sim", "hub: odds are fixed from the bookmakers' line vs the drawn rival (x%.2f)" % float(bet.get("odds", 0.0)))
	check(String(bet.get("rival_id", "")) == String(arena.pool[opp]["id"]), "hub: the bet records the rival")
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(HubState.save_path))
	check(((saved.get("flags", {}) as Dictionary).get("arena", {}) as Dictionary).has("self_bet"), "hub: the sealed side bet is saved at once")
	term.refresh()
	check(arena.cycle_self_stake() != "" and not term.btn_stake.enabled, "hub: the side bet can't be changed once the bout is sealed")
	term.refresh()
	check(String((term._screen["side_bet"] as Label3D).text).contains("SIDE BET LOCKED"), "hub: the screen shows the locked side bet")
	(arena.pending["result"] as Dictionary)["winner"] = 0
	var paid := RingBets.self_payout(stake, float(bet["odds"]), true)
	var led := HubState.ledger_total("chips", "bet_payout")
	var sum: Dictionary = arena.reveal_ranked_quick()
	check(bool(sum["won"]) and HubState.chips == chips0 - stake + paid and HubState.ledger_total("chips", "bet_payout") == led + paid, "hub: a win pays the side bet (%d Chips back on %d)" % [paid, stake])
	check((sum["lines"] as Array).any(func(l: String) -> bool: return l.contains("Side bet") and l.contains("paid")) and not s.has("self_bet"), "hub: the result slip carries the side bet")
	check(String((term.slip.get_meta("label") as Label3D).text).contains("Side bet"), "hub: the printed slip shows it")

	# --- a loss keeps nothing
	arena.self_stake = RingBets.stake_steps()[1]
	chips0 = HubState.chips
	out = arena.submit_ranked(12, 1)
	(arena.pending["result"] as Dictionary)["winner"] = 1
	sum = arena.reveal_ranked_quick()
	check(not bool(sum["won"]) and HubState.chips == chips0 - RingBets.stake_steps()[1], "hub: a lost bout loses the side bet")

	# --- can't afford: nothing is charged
	var cr0 := HubState.credits
	HubState.change("chips", -HubState.chips, "test")
	arena.self_stake = RingBets.stake_steps()[1]
	out = arena.submit_ranked(13, 0)
	check(not bool(out["ok"]) and HubState.credits == cr0 and arena.pending.is_empty(), "hub: an armed bet you can't cover stops the entry before the fee")
	arena.self_stake = 0
	check(arena.cycle_self_stake() != "" and int(arena.self_stake) == 0, "hub: with no Chips the stake can't be armed")
	HubState.change("chips", 1000, "test")

	# --- piloted bout: lower odds, a forfeit loses the bet
	arena.self_stake = RingBets.stake_steps()[3]
	chips0 = HubState.chips
	out = arena.pilot_ranked(0, false)
	bet = s.get("self_bet", {})
	check(bool(out["ok"]) and String(bet.get("mode", "")) == "pilot" and absf(float(bet["odds"]) - RingBets.self_odds(arena.ranked_odds(int(out["opp"])), "pilot")) < 0.001, "hub: PILOT locks the side bet at the piloted odds")
	sum = arena.settle_piloted()  # no result saved: the link dropped = forfeit
	check(not bool(sum["won"]) and HubState.chips == chips0 - RingBets.stake_steps()[3] and not s.has("self_bet"), "hub: a forfeit loses the side bet")
	check((sum["lines"] as Array).any(func(l: String) -> bool: return l.contains("forfeit") and l.contains("Side bet")), "hub: the slip says the side bet was lost to the forfeit")
	# conceded in the ring (method forfeit) is the same
	arena.self_stake = RingBets.stake_steps()[1]
	out = arena.pilot_ranked(0, false)
	s["pilot_result"] = {"won": false, "method": "forfeit", "taken": [0.0, 0.0], "start_hp": [100.0, 100.0], "line": "Rival wins by forfeit"}
	sum = arena.settle_piloted()
	check((sum["lines"] as Array).any(func(l: String) -> bool: return l.contains("lost (forfeit)")), "hub: conceding the bout is a forfeit for the side bet")
	# a piloted win pays
	arena.self_stake = RingBets.stake_steps()[1]
	chips0 = HubState.chips
	out = arena.pilot_ranked(0, false)
	bet = s["self_bet"]
	s["pilot_result"] = {"won": true, "method": "KO", "taken": [10.0, 100.0], "start_hp": [100.0, 100.0], "line": "You win by KO"}
	sum = arena.settle_piloted()
	check(bool(sum["won"]) and HubState.chips == chips0 - int(bet["stake"]) + RingBets.self_payout(int(bet["stake"]), float(bet["odds"]), true), "hub: a piloted win pays the side bet")

	# --- killed mid sim bout: the bet is lost, not refunded
	arena.self_stake = RingBets.stake_steps()[1]
	chips0 = HubState.chips
	out = arena.submit_ranked(14, 0)
	HubState.save_game()
	arena.pending = {}  # the sealed sim bout is gone, as after a hard quit
	arena._load_state()
	check(not s.has("self_bet") and not (arena.state() as Dictionary).has("self_bet") and HubState.chips == chips0 - RingBets.stake_steps()[1], "hub: a side bet whose sim bout never settled is lost on the next visit (no refund by killing the game)")

	# --- grudge cards
	var nem := NemesisRoster.new_pilot("hunter")
	nem["grudge"] = 2
	nem["grudge_kind"] = "nemesis"
	if arena.is_live():
		arena.playback.skip()
	(arena.card() as Array).clear()
	arena.force_grudge = 1
	arena._ensure_card()
	var c: Array = arena.card()
	var cf: Dictionary = c[0]
	check(RingBets.is_grudge(cf) and String(cf["a_id"]) == String(nem["id"]) and String(cf["grudge"]["name"]) == String(nem["callsign"]), "grudge: your nemesis %s headlines a grudge card" % String(nem["callsign"]))
	check(c.filter(func(x: Dictionary) -> bool: return RingBets.is_grudge(x)).size() == 1, "grudge: only one grudge card at a time")
	var rb: Dictionary = arena.pool[int(cf["b"])]
	check(String(rb["cls"]) == String(cf["grudge"]["cls"]), "grudge: against a Ring rival (%s, %s class)" % [String(rb["name"]), String(rb["cls"])])
	check(ArenaBetting.verify(String(cf["seed_str"]), String(cf["commit"])) and float(cf["p_a"]) > 0.0 and float(cf["p_a"]) < 1.0, "grudge: the seed is committed and the line comes from the sim (%.2f)" % float(cf["p_a"]))
	var booth: ArenaBooth = arena.booth
	booth.refresh()
	check(String((booth._board["head"] as Label3D).text).begins_with("GRUDGE CARD") and String((booth._board["name0"] as Label3D).text) == String(nem["callsign"]).to_upper(), "grudge: the bookie's odds board bills the grudge card")
	check(booth._greeting(cf).contains(String(nem["callsign"])), "grudge: the bookie talks it up")
	arena._refresh_screens()
	check(String(arena.screen_now.text).contains("GRUDGE"), "grudge: the big screen lists the grudge card")
	# a nemesis ranking up before the bell can't change the sealed fight
	var payload0: Dictionary = arena._card_payload(cf)
	nem["rank"] = 4
	nem["build"] = NemesisRoster.build_for(nem)
	var cf_rt: Dictionary = JSON.parse_string(JSON.stringify(cf))
	arena._normalise_card_fight(cf_rt)
	var payload1: Dictionary = arena._card_payload(cf_rt)
	check(int(payload0["result"]["winner"]) == int(payload1["result"]["winner"]) and float(payload0["result"]["duration"]) == float(payload1["result"]["duration"]) and int(cf_rt["a"]) == -1,
		"grudge: the nemesis is snapshotted: the sealed fight survives a save and a rank-up")
	# bet on it, settle it
	chips0 = HubState.chips
	var err: String = booth.bet(0)
	check(err == "" and int(cf["bet"]) > 0 and int(cf["bet_side"]) == 0, "grudge: you can bet on the grudge card at the booth")
	var my_bet := int(cf["bet"])
	var pools_before: Array = (cf["pools"] as Array).duplicate()
	var rb_w := int(rb["wins"]) + int(rb["losses"])
	sum = arena.start_card_fight("quick")
	var winner := int((sum["result"] as Dictionary)["winner"])
	check(int(sum["payout"]) == ArenaBetting.payout(my_bet, 0, pools_before, winner, ArenaBetting.card_fee(cf)) and HubState.chips == chips0 - my_bet + int(sum["payout"]), "grudge: the ticket settles with the usual pool maths (paid %d)" % int(sum["payout"]))
	check((sum["lines"] as Array).any(func(l: String) -> bool: return l.begins_with("Grudge card:")) and int(rb["wins"]) + int(rb["losses"]) == rb_w + 1, "grudge: the result is called and the rival's record moves")
	var hist: Array = arena.history()
	check(String((hist.back() as Dictionary)["title"]).begins_with("GRUDGE CARD"), "grudge: the replay shelf keeps it as a grudge card")
	check(not RingBets.is_grudge(arena.card()[0]) or int(arena.card()[0]["index"]) != int(cf["index"]), "grudge: the card moves on")
	# no nemesis: no grudge cards
	nem["retired"] = true
	(arena.card() as Array).clear()
	arena.force_grudge = 1
	arena._ensure_card()
	check(not (arena.card() as Array).any(func(x: Dictionary) -> bool: return RingBets.is_grudge(x)), "grudge: no active nemesis, no grudge card")
	arena.force_grudge = -1
	hub.queue_free()
	await frames(3)
