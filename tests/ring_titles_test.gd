extends Node
## Ring title bouts and seasons (C94): RingTitles bookkeeping, then the real
## hub's Ring: earn a title shot, arm it on the terminal, win the belt, a due
## defense, lose the belt to the challenger, and a season rolling over by
## bouts and by days with its payout.
## Run headless:  godot --headless --path . res://tests/ring_titles_test.tscn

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
	print("== Ring titles and seasons test ==")
	GameState.save_path = "user://ring_titles_test_game.json"
	GameState.new_game()
	HubState.save_path = "user://ring_titles_test_hub.json"
	HubState.new_game()
	HubState.profile["created"] = true
	_test_logic()
	await _test_hub()
	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_logic() -> void:
	var pool := ArenaRivals.generate_pool(4242)
	var s := RingTitles.ensure({}, 1000, "2026-12-01")
	check(int(s["season"]["n"]) == 1 and int(s["season"]["bouts"]) == 0, "logic: a new save starts in season 1")
	var div := FameRank.division(0)
	var champ := RingTitles.champion_id(s, pool, div, 0)
	var ci := -1
	for i in pool.size():
		if String(pool[i]["id"]) == champ:
			ci = i
	check(ci >= 0, "logic: the %s has a champion (%s)" % [div, champ])
	var cap_elo := int((RingTitles.data()["champion_max_elo"] as Dictionary)[div])
	check(ci >= 0 and int(pool[ci]["elo"]) <= cap_elo and ArenaRivals.rival_tier(pool[ci]) <= FameRank.rival_max_tier(0) and not bool(pool[ci].get("champion", false)),
		"logic: the champion fits the division (rated %d <= %d, parts within the tier cap)" % [int(pool[ci]["elo"]) if ci >= 0 else 0, cap_elo])
	check(RingTitles.champion_id(s, pool, div, 0) == champ, "logic: the champion is remembered")
	# contender wins
	var need := RingTitles.shot_wins_needed()
	check(not RingTitles.shot_ready(s), "logic: no title shot before any wins")
	for i in need - 1:
		RingTitles.after_bout(s, "", true, "r0", div)
	check(not RingTitles.shot_ready(s) and RingTitles.title_line(s).contains("%d/%d" % [need - 1, need]), "logic: %d wins shows %d/%d" % [need - 1, need - 1, need])
	RingTitles.after_bout(s, "", false, "r0", div)
	check(RingTitles.contender_wins(s) == need - 1, "logic: an ordinary loss doesn't wipe contender wins")
	var t := RingTitles.after_bout(s, "", true, "r0", div)
	check(RingTitles.shot_ready(s) and String((t["lines"] as Array)[0]).contains("TITLE SHOT EARNED"), "logic: %d ranked wins earn a title shot" % need)
	# lose the shot
	t = RingTitles.after_bout(s, "title", false, champ, div)
	check(String(t["event"]) == "lost_shot" and RingTitles.contender_wins(s) == 0 and int(t["credits"]) == 0, "logic: a lost title shot resets contender wins, no bonus")
	# win it
	s["contender"]["wins"] = need
	t = RingTitles.after_bout(s, "title", true, champ, div)
	check(String(t["event"]) == "won" and RingTitles.holds_belt(s) and RingTitles.champion_id(s, pool, div, 0) == RingTitles.YOU, "logic: winning the title bout gives you the belt")
	check(int(t["credits"]) == int(RingTitles.num("title_bonus", 0)) and int(t["fame"]) == int(RingTitles.num("title_fame", 0)), "logic: the belt pays its bonus and Fame")
	check((s["belts"] as Array).size() == 1 and int(s["season"]["titles"]) == 1, "logic: the belt goes in your trophy list")
	# defenses
	for i in RingTitles.defense_every():
		check(not RingTitles.defense_due(s), "logic: no defense due after %d bouts" % i)
		RingTitles.after_bout(s, "", true, "r1", div)
	check(RingTitles.defense_due(s) and RingTitles.title_line(s).contains("DEFENSE DUE"), "logic: a defense is due after %d bouts" % RingTitles.defense_every())
	t = RingTitles.after_bout(s, "defense", true, "r1", div)
	check(String(t["event"]) == "defended" and int(s["belt"]["defenses"]) == 1 and not RingTitles.defense_due(s), "logic: a won defense keeps the belt and resets the clock")
	check(int((s["belts"] as Array)[0]["defenses"]) == 1, "logic: the trophy list counts defenses")
	s["belt"]["since"] = RingTitles.defense_every()
	t = RingTitles.after_bout(s, "defense", false, "r1", div)
	check(String(t["event"]) == "lost_belt" and not RingTitles.holds_belt(s) and RingTitles.champion_id(s, pool, div, 0) == "r1", "logic: losing a defense hands the belt to the challenger")
	check(bool((s["belts"] as Array)[0]["lost"]), "logic: a lost belt is marked in the trophy list")
	# rank up vacates the old belt
	s["contender"]["wins"] = need
	RingTitles.after_bout(s, "title", true, "r1", div)
	RingTitles.sync(s, FameRank.division(1))
	check(not RingTitles.holds_belt(s) and RingTitles.contender_wins(s) == 0 and not (s["champions"] as Dictionary).has(div), "logic: a new division vacates the old belt and restarts contender wins")
	# seasons by bouts
	var bouts := int(s["season"]["bouts"])
	check(bouts > 0, "logic: bouts are counted in the season (%d)" % bouts)
	s["season"]["bouts"] = RingTitles.season_bouts() - 1
	check(RingTitles.roll_season(s, pool, 1100, "2026-12-02").is_empty(), "logic: the season goes on until its last bout")
	s["season"]["bouts"] = RingTitles.season_bouts()
	s["season"]["wins"] = 7
	s["season"]["losses"] = RingTitles.season_bouts() - 7
	var rep := RingTitles.roll_season(s, pool, 1100, "2026-12-02")
	var st: Array = RingTitles.standing(pool, 1100)
	var expect := 7 * int(RingTitles.season_cfg("per_win", 0)) + RingTitles.standing_bonus(int(st[0]))
	check(not rep.is_empty() and int(rep["n"]) == 1 and int(s["season"]["n"]) == 2 and int(s["season"]["bouts"]) == 0, "logic: the season rolls over after %d bouts" % RingTitles.season_bouts())
	check(int(rep["payout"]) == expect and int(rep["place"]) == int(st[0]), "logic: season payout = wins + standing bonus (%d Cr, place %d of %d)" % [expect, int(st[0]), int(st[1])])
	check(String((rep["lines"] as Array)[0]).contains("SEASON 1 FINAL"), "logic: the season report reads SEASON 1 FINAL")
	# seasons by days
	check(RingTitles.roll_season(s, pool, 1100, "2026-12-20").is_empty() and String(s["season"]["start"]) == "2026-12-20" and int(s["season"]["n"]) == 2,
		"logic: an empty season that ran out of days just restarts the clock")
	RingTitles.after_bout(s, "", true, "r0", FameRank.division(1))
	check(RingTitles.days_left(s, "2026-12-22") == RingTitles.season_days() - 2, "logic: days left counts down")
	s["contender"]["wins"] = need
	RingTitles.after_bout(s, "title", true, "r0", FameRank.division(1))
	rep = RingTitles.roll_season(s, pool, 1100, "2026-12-%d" % (20 + RingTitles.season_days()))
	check(not rep.is_empty() and int(rep["n"]) == 2 and String(rep["belt"]) == FameRank.division(1) and int(rep["payout"]) >= int(RingTitles.season_cfg("belt_stipend", 0)) and int(rep["fame"]) > 0,
		"logic: the season ends after %d days; a belt holder gets the stipend and Fame" % RingTitles.season_days())
	check((s["seasons"] as Array).size() == 2, "logic: season reports are kept")
	check(RingTitles.bout_title("title", div).contains("TITLE BOUT") and RingTitles.bout_title("", div) == "", "logic: title bouts are billed as such")


func _test_hub() -> void:
	var hub: Hub = HubScript.new()
	add_child(hub)
	await frames(10)
	var arena: Node3D = hub.module("arena")
	arena.auto_card = false
	if arena.is_live():
		arena.playback.skip()
	HubState.change("credits", 5000, "test")
	# Regular rank (Tin League, 30 of 75 Fame): a title win's Fame doesn't
	# promote you out of the division (a rank-up vacates the belt, above).
	HubState.change("fame", 30, "test")
	var s: Dictionary = arena.state()
	arena.title_case.refresh()
	check(s.has("season") and s.has("champions") and arena.title_case != null, "hub: the Ring has a season, champions and the belt case")
	var term: ArenaTerminal = arena.terminal
	term.refresh()
	check(not term.btn_title.enabled, "hub: TITLE SHOT is dark until you earn it")
	check(arena.toggle_title_shot() != "" and not arena.title_armed, "hub: TITLE SHOT refuses before the wins are in")
	var champ_i: int = arena.champion_index()
	check(champ_i >= 0 and String(arena.title_case._name_plate.text).contains(String(arena.pool[champ_i]["name"]).to_upper()), "hub: the belt case names the champion")
	check(String(arena.title_case._title_sign.text) == "%s TITLE" % FameRank.division().to_upper(), "hub: the belt case is lettered with your division")
	# earn and arm the shot
	s["contender"]["wins"] = RingTitles.shot_wins_needed()
	term.refresh()
	check(term.btn_title.enabled, "hub: TITLE SHOT lights up once earned")
	term.btn_title.click()
	await frames(2)
	check(arena.title_armed and arena.title_kind() == "title", "hub: TITLE SHOT arms the next entry")
	check(String((term._screen["head"] as Label3D).text).contains("TITLE BOUT") and String((term._screen["rival"] as Label3D).text).contains(String(arena.pool[champ_i]["name"]).to_upper()) and term._minis[1].visible,
		"hub: the terminal bills a title bout and shows the champion before you pay")
	# find a seed where you beat the champion
	var mine: Dictionary = arena.fight_insts(GameState.equipped_instances())
	var champ: Dictionary = arena.pool[champ_i]
	var win_seed := -1
	var lose_seed := -1
	for sd in range(1, 400):
		var r := ArenaSim.simulate(GameState.loadout, champ["loadout"], sd, {"inst_a": mine, "inst_b": champ.get("insts", {})})
		if int(r["winner"]) == 0 and win_seed < 0:
			win_seed = sd
		if win_seed > 0:
			break
	check(win_seed > 0, "hub: a seed where the starter beats the champion exists (%d)" % win_seed)
	var out: Dictionary = arena.submit_ranked(win_seed)
	check(bool(out["ok"]) and int(out["opp"]) == champ_i and String(out["bout"]) == "title" and not arena.title_armed, "hub: the armed entry fights the champion")
	var purse := int(arena.pending["purse"])
	check(purse == arena.bout_purse(champ_i, "title") and purse >= arena.purse_for(arena.ranked_odds(champ_i)), "hub: the title purse is the line's purse x %.1f (%d)" % [RingTitles.num("title_purse_mult", 0), purse])
	check(String(arena.pending["title"]).contains("TITLE BOUT"), "hub: the bout is billed as a title bout")
	var led0 := HubState.ledger_total("credits", "arena_title")
	var sum: Dictionary = arena.reveal_ranked_quick()
	check(bool(sum["won"]) and String(sum["title_event"]) == "won" and RingTitles.holds_belt(s), "hub: winning the title bout takes the belt")
	check(HubState.ledger_total("credits", "arena_title") == led0 + int(RingTitles.num("title_bonus", 0)), "hub: the belt bonus is paid with reason arena_title")
	check(String(arena.screen_result.text).contains("CHAMPION"), "hub: the big screen calls the new champion")
	check(String((term.slip.get_meta("label") as Label3D).text).contains("CHAMPION"), "hub: the result slip records the title")
	arena.title_case.refresh()
	check(String(arena.title_case._name_plate.text).contains(String(arena.player_name()).to_upper()) and arena.title_case._rail.get_children().any(func(c: Node) -> bool: return c.has_meta("trophy")),
		"hub: the belt case shows your name and a buckle on the trophy rail")
	# defense comes due
	s["belt"]["since"] = RingTitles.defense_every()
	term.refresh()
	check(arena.title_kind() == "defense" and String((term._screen["head"] as Label3D).text).contains("DEFENSE"), "hub: a due defense is your next entry")
	var chal: int = arena.challenger_index()
	var chal_r: Dictionary = arena.pool[chal]
	for sd in range(1, 300):
		var r := ArenaSim.simulate(GameState.loadout, chal_r["loadout"], sd, {"inst_a": mine, "inst_b": chal_r.get("insts", {})})
		if int(r["winner"]) == 1:
			lose_seed = sd
			break
	check(lose_seed > 0, "hub: a seed where the challenger wins exists (%d)" % lose_seed)
	out = arena.submit_ranked(lose_seed)
	check(int(out["opp"]) == chal and String(out["bout"]) == "defense", "hub: the defense is against the top contender of your bracket")
	sum = arena.reveal_ranked_quick()
	check(not bool(sum["won"]) and String(sum["title_event"]) == "lost_belt" and not RingTitles.holds_belt(s) and arena.champion_index() == chal, "hub: losing the defense hands the belt to the challenger")
	# a piloted title shot carries the title through the ring scene
	s["contender"]["wins"] = RingTitles.shot_wins_needed()
	check(arena.toggle_title_shot() == "" and arena.title_armed, "hub: re-armed a title shot against the new champion")
	out = arena.pilot_ranked(-1, false)
	check(bool(out["ok"]) and int(out["opp"]) == chal and String((s["piloting"] as Dictionary).get("bout", "")) == "title" and String(s["piloting"]["title"]).contains("TITLE BOUT"),
		"hub: PILOT on an armed shot flies the title bout against the champion")
	s["pilot_result"] = {"won": false, "taken": [10.0, 5.0], "start_hp": [100.0, 100.0], "line": "KO"}
	sum = arena.settle_piloted()
	check(String(sum["title_event"]) == "lost_shot" and RingTitles.contender_wins(s) == 0, "hub: a lost piloted title shot resets your contender wins")
	# season rollover after its last bout, with the payout
	s["season"]["bouts"] = RingTitles.season_bouts() - 1
	var n0 := int(s["season"]["n"])
	var sled := HubState.ledger_total("credits", "arena_season")
	out = arena.submit_ranked(5)
	check(String(out["bout"]) == "", "hub: back to ordinary ranked bouts")
	sum = arena.reveal_ranked_quick()
	check(sum.has("season_end") and int(s["season"]["n"]) == n0 + 1, "hub: the season's last bout closes the season")
	var rep: Dictionary = sum.get("season_end", {})
	check(HubState.ledger_total("credits", "arena_season") == sled + int(rep.get("payout", -1)), "hub: the season payout is paid with reason arena_season (%d)" % int(rep.get("payout", 0)))
	check(String((term.slip.get_meta("label") as Label3D).text).contains("SEASON %d FINAL" % n0), "hub: the slip carries the season report")
	arena.title_case.refresh()
	check(String(arena.title_case._board.text).contains("SEASON %d" % (n0 + 1)) and String(arena.title_case._board.text).contains("LAST: S%d" % n0), "hub: the season board shows the new season and last season's line")
	check(String(arena.screen_board.text).begins_with("SEASON %d" % (n0 + 1)), "hub: the big screen leaderboard is headed with the season")
	# days: a season that ran out while you were away is closed on entry
	RingTitles.after_bout(s, "", true, "r0")
	s["season"]["start"] = "2000-01-01"
	var rep2: Dictionary = arena._roll_season()
	check(not rep2.is_empty() and int(s["season"]["n"]) == n0 + 2, "hub: a season past its %d days closes when you come in" % RingTitles.season_days())
	# a ranked win whose Fame promotes you vacates the belt you hold
	var div0 := FameRank.division()
	s["belt"] = {"div": div0, "season": int(s["season"]["n"]), "defenses": 0, "since": 0}
	s["champions"][div0] = RingTitles.YOU
	(s["belts"] as Array).append({"div": div0, "season": int(s["season"]["n"]), "defenses": 0, "lost": false})
	HubState.change("fame", FameRank.to_next() - 1, "test")
	HubState.flags.erase("pending_rank_up")
	var vs: Dictionary = arena._apply_ranked(true, arena.pool[0], 0.0, 0.0, "test bout")
	var vac := (vs["lines"] as Array).any(func(l: String) -> bool: return l.contains("vacated"))
	check(FameRank.division() != div0 and not RingTitles.holds_belt(s) and vac, "hub: a win that promotes you out of the %s vacates its belt, with a line on the slip" % div0)
	arena.title_case.refresh()
	check(arena.champion_index() >= 0 and String(arena.title_case._title_sign.text) == "%s TITLE" % FameRank.division().to_upper(), "hub: the case moves on to the new division's belt and champion")
	# saves round-trip
	HubState.save_game()
	HubState.load_game()
	var s2: Dictionary = HubState.flags["arena"]
	check(int((s2["season"] as Dictionary)["n"]) == n0 + 2 and (s2["belts"] as Array).size() == 2, "hub: season and belts survive save and load")
	# A sealed title bout is fought for the belt of the division it was sealed
	# in, even when Fame earned before the reveal promotes you.
	s = arena.state()
	var div1 := FameRank.division()
	s["contender"]["wins"] = RingTitles.shot_wins_needed()
	check(arena.toggle_title_shot() == "" and arena.title_armed, "hub: armed a title shot in the %s" % div1)
	out = arena.submit_ranked(7)
	check(String(out["bout"]) == "title" and String(arena.pending.get("div", "")) == div1, "hub: the sealed title bout keeps its division")
	(arena.pending["result"] as Dictionary)["winner"] = 0
	while FameRank.division() == div1 and FameRank.to_next() > 0:
		HubState.change("fame", FameRank.to_next(), "test")
	HubState.flags.erase("pending_rank_up")
	var div2 := FameRank.division()
	var nbelts := (s["belts"] as Array).size()
	sum = arena.reveal_ranked_quick()
	var got: Dictionary = (s["belts"] as Array).back()
	check(div2 != div1 and String(sum["title_event"]) == "won" and String(sum["div"]) == div1 and (s["belts"] as Array).size() == nbelts + 1 and String(got["div"]) == div1
		and String((s["champions"] as Dictionary).get(div2, "")) != RingTitles.YOU,
		"hub: a Fame jump before the reveal still awards the %s belt, not the %s's" % [div1, div2])
	# A belt holder promoted before the season closes gets no stale stipend.
	RingTitles.after_bout(s, "", true, "r0", div1)
	s["belt"] = {"div": div1, "season": int(s["season"]["n"]), "defenses": 0, "since": 0}
	s["champions"][div1] = RingTitles.YOU
	s["season"]["start"] = "2000-01-01"
	var rep3: Dictionary = arena._roll_season()
	check(not rep3.is_empty() and String(rep3["belt"]) == "" and not RingTitles.holds_belt(s) and int(rep3["fame"]) == 0,
		"hub: a belt you were promoted out of earns no season stipend")
	hub.queue_free()
	await frames(2)
