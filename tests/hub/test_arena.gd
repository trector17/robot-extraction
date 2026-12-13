extends RefCounted
## Tests for The Ring (arena module): fight sim, rivals, pool betting,
## ranked flow through HubState, in-world booth / terminal / stands / replay shelf.

const STARTER := {"chassis": "light_frame", "legs": "scout_wheels", "weapon_l": "scrap_rifle", "weapon_r": "buzz_saw", "core": "battery_core"}
const HOT := {"chassis": "brawler_hull", "legs": "walker_legs", "weapon_l": "ion_laser", "weapon_r": "ion_laser", "core": "battery_core"}
const BRUTE := {"chassis": "brawler_hull", "legs": "heavy_treads", "weapon_l": "buzz_saw", "weapon_r": "power_fist", "core": "reactor_core"}
const SNIPER := {"chassis": "siege_body", "legs": "heavy_treads", "weapon_l": "slug_cannon", "weapon_r": "ion_laser", "core": "overclock_core"}


static func run(t: Node, hub: Hub) -> void:
	var arena: Node3D = hub.module("arena")
	t.check(arena != null, "arena module loaded")
	if arena == null:
		return
	arena.auto_card = false
	if arena.is_live():
		arena.playback.skip()
	hub.close_panel()

	_test_sim(t)
	_test_rivals(t, arena)
	_test_pool_math(t)
	await _test_ranked(t, hub, arena)
	_test_worn_terminal(t, arena)
	await _test_piloted(t, hub, arena)
	await _test_betting(t, hub, arena)
	await _test_live(t, hub, arena)

	hub.end_focus(0.0)
	hub.close_panel()
	arena.auto_card = true
	hub.pilot.camera.current = true
	hub.pilot.controls_enabled = true


static func _same(a: Dictionary, b: Dictionary) -> bool:
	return a["frames"] == b["frames"] and JSON.stringify(a["events"]) == JSON.stringify(b["events"]) \
		and int(a["winner"]) == int(b["winner"]) and int(a["ticks"]) == int(b["ticks"]) and String(a["method"]) == String(b["method"])


static func _test_sim(t: Node) -> void:
	var r1 := ArenaSim.simulate(STARTER, BRUTE, 12345)
	var r2 := ArenaSim.simulate(STARTER, BRUTE, 12345)
	t.check(_same(r1, r2), "sim: same seed and builds give an identical fight")
	var r3 := ArenaSim.simulate(STARTER, BRUTE, 54321)
	t.check(not _same(r1, r3), "sim: a different seed gives a different fight")
	t.check(int(r1["ticks"]) <= ArenaSim.MAX_TICKS and float(r1["duration"]) <= 180.0, "sim: capped at 3 minutes")
	t.check((r1["frames"] as PackedFloat32Array).size() == (int(r1["ticks"]) + 1) * ArenaSim.FRAME_STRIDE, "sim: one sampled frame per tick for playback")
	var kinds := {}
	for e in r1["events"]:
		kinds[String(e["k"])] = true
	t.check(kinds.has("shot") and kinds.has("destroyed"), "sim: timeline has shots and destroyed parts")

	# varied winners and KOs across seeds and matchups
	var wins := [0, 0]
	var ko := 0
	var ko_core := true
	var matchups := [[STARTER, STARTER], [STARTER, BRUTE], [BRUTE, SNIPER], [HOT, STARTER]]
	for m in matchups:
		for s in 6:
			var r := ArenaSim.simulate(m[0], m[1], 1000 + s * 7)
			wins[int(r["winner"])] += 1
			if String(r["method"]) == "KO":
				ko += 1
				var loser_parts: Dictionary = (r["parts"] as Array)[int(r["loser"])]
				ko_core = ko_core and bool(loser_parts["core"]["destroyed"])
	t.check(wins[0] > 0 and wins[1] > 0, "sim: both sides win across seeds/matchups (%d / %d)" % [wins[0], wins[1]])
	t.check(ko > 0, "sim: KO by core destruction happens (%d of 24)" % ko)
	t.check(ko_core, "sim: every KO loser has a destroyed core")

	# timeout -> judges' decision on damage dealt
	var d := ArenaSim.simulate(SNIPER, BRUTE, 77, {"max_ticks": 200})
	var dealt: Array = d["dealt"]
	t.check(String(d["method"]) == "Decision" and int(d["ticks"]) == 200, "sim: time limit goes to the judges")
	t.check(float(dealt[int(d["winner"])]) >= float(dealt[int(d["loser"])]), "sim: decision goes to the robot that dealt more damage")

	# hot builds overheat
	var oh := 0
	for s in 8:
		var r := ArenaSim.simulate(HOT, BRUTE, 300 + s)
		oh += int((r["overheats"] as Array)[0])
	t.check(oh > 0, "sim: dual-laser build overheats (%d shutdowns in 8 fights)" % oh)
	var forced := ArenaSim.simulate(HOT, HOT, 5, {"no_throttle": true})
	var oh_ev := false
	for e in forced["events"]:
		if String(e["k"]) == "overheat":
			oh_ev = true
	t.check(oh_ev, "sim: overheat events appear in the timeline")
	t.check(ArenaSim.vent_active(600) and not ArenaSim.vent_active(599) and ArenaSim.hazards_live(600), "sim: hazards switch on at 60 s")
	# owned parts untouched
	var inv_before := JSON.stringify(GameState.inventory)
	ArenaSim.simulate(GameState.loadout, BRUTE, 9)
	t.check(JSON.stringify(GameState.inventory) == inv_before, "sim: owned parts are never lost")


static func _test_rivals(t: Node, arena: Node3D) -> void:
	var pool: Array = arena.pool
	t.check(pool.size() >= 12, "rivals: pool of %d rival pilots" % pool.size())
	var legal := true
	var classes := {}
	var names := {}
	for r in pool:
		var lo: Dictionary = r["loadout"]
		legal = legal and (GameState.compute_stats(lo)["errors"] as Array).is_empty()
		classes[String(r["cls"])] = true
		names[String(r["name"])] = true
		legal = legal and ArenaRivals.weight_class(lo) == String(r["cls"])
	t.check(legal, "rivals: every rival build passes the build budgets and matches its weight class")
	t.check(classes.size() == 3, "rivals: Light, Middle and Heavy classes all present")
	t.check(names.size() == pool.size(), "rivals: unique names")
	var p2 := ArenaRivals.generate_pool(ArenaRivals.POOL_SIZE)
	t.check(JSON.stringify(ArenaRivals.generate_pool(ArenaRivals.POOL_SIZE)) == JSON.stringify(p2), "rivals: pool is deterministic for a seed")
	var opp := ArenaRivals.pick_opponent(pool, "Light", 1000, 0)
	t.check(String(pool[opp]["cls"]) == "Light", "rivals: matched within the weight class")
	var e := ArenaRivals.elo_update(1000, 1000, 1.0)
	t.check(e[0] == 1016 and e[1] == 984, "rivals: Elo update (K=32, even match)")
	_test_economy_fix(t, arena)


## C12-C15: full rival builds, calibrated Elo/odds, per-save exhibition
## seeds, the Ring reading real parts, POV cameras.
static func _test_economy_fix(t: Node, arena: Node3D) -> void:
	var pool: Array = arena.pool
	var full := true
	for r in pool:
		var lo: Dictionary = r["loadout"]
		full = full and String(lo.get("head", "")) != "" and String(lo.get("chip", "")) != "" and not (r.get("insts", {}) as Dictionary).is_empty()
	t.check(full, "rivals: every rival fields a head and an AI chip and owns its parts as instances")
	# ratings: the shipped calibration matches the current part data
	var cal := ArenaCalibration.ratings_for(pool)
	t.check(not cal.is_empty() and not ArenaCalibration.busy(), "ratings: shipped arena_ratings.json matches the current parts (else rerun tests/arena_calibrate.tscn)")
	if cal.is_empty():
		ArenaCalibration.wait()
		cal = ArenaCalibration.ratings_for(pool)
	var elo: Dictionary = cal.get("elo", {})
	t.check(int(elo.get(ArenaCalibration.STARTER_ID, 0)) == ArenaRivals.START_ELO, "ratings: the free starter build anchors the ladder at %d" % ArenaRivals.START_ELO)
	var calibrated := true
	for r in pool:
		calibrated = calibrated and elo.has(r["id"])
	t.check(calibrated, "ratings: every rival has a sim-calibrated rating")
	# the matched rival for a new pilot is a real contest, not a 93% farm
	var lo0: Dictionary = PartDB.starter_loadout
	var opp := ArenaRivals.pick_opponent(pool, ArenaRivals.weight_class(lo0), ArenaRivals.START_ELO, 0, lo0)
	var p := ArenaCalibration.estimate(lo0, {}, pool[opp]["loadout"], pool[opp]["insts"], 16, 3)
	t.check(p > 0.15 and p < 0.85, "economy: starter vs its first matched rival is a contest (%d%%)" % int(p * 100))
	var champ_wins := 0
	for r in pool:
		if r.get("champion", false):
			champ_wins += int(round(ArenaCalibration.estimate(lo0, {}, r["loadout"], r["insts"], 6, 1) * 8.0 - 1.0))
	t.check(champ_wins <= 3, "economy: the starter build can't farm champions (%d wins in %d fights)" % [champ_wins, 6 * 5])
	# real parts: condition, stars and refines change the fight
	var worn := {}
	var tuned := {}
	for slot in BRUTE:
		worn[slot] = {"id": BRUTE[slot], "condition": 0.0, "stars": 0, "refine": 0, "affixes": []}
		tuned[slot] = {"id": BRUTE[slot], "condition": 1.0, "stars": 3, "refine": 2, "affixes": []}
	var hp_worn: Dictionary = ArenaSim.max_hp(BRUTE, worn)
	var hp_tuned: Dictionary = ArenaSim.max_hp(BRUTE, tuned)
	t.check(float(hp_worn["chassis"]) < float(ArenaSim.max_hp(BRUTE)["chassis"]) and float(hp_tuned["chassis"]) > float(ArenaSim.max_hp(BRUTE)["chassis"]), "parts: condition lowers and stars/refines raise Ring part health")
	var w_tuned := 0
	for s in 8:
		var r := ArenaSim.simulate(BRUTE, BRUTE, 900 + s, {"inst_a": tuned, "inst_b": worn})
		w_tuned += 1 if int(r["winner"]) == 0 else 0
	t.check(w_tuned >= 7, "parts: an upgraded build beats the same build in wrecked condition (%d/8)" % w_tuned)
	var rt := ArenaSim.simulate(BRUTE, BRUTE, 41, {"inst_a": tuned, "inst_b": worn})
	t.check(_same(rt, ArenaSim.simulate(BRUTE, BRUTE, 41, {"inst_a": tuned, "inst_b": worn})) and (rt["max_hp"] as Array).size() == 2, "parts: fights with instances stay deterministic and carry max hp for playback")
	# weapon behaviour profiles: a cannon splashes a second part
	var splash := false
	for e in ArenaSim.simulate(SNIPER, BRUTE, 5)["events"]:
		splash = splash or String(e["k"]) == "splash"
	t.check(splash, "parts: cannon shots splash a second part (weapon behaviour profiles)")
	# per-save exhibition seeds
	var f1 := ArenaBetting.make_card_fight(0, pool, 111)
	var f2 := ArenaBetting.make_card_fight(0, pool, 222)
	t.check(int(f1["seed"]) != int(f2["seed"]), "exhibitions: card fight #0 differs between saves (salted seed)")
	t.check(int(arena.state()["card_salt"]) != 0, "exhibitions: this save has its own card salt")
	# legacy cards (indices only, old 15-rival roster) keep their fighters
	var legacy := {"index": 9, "a": 16, "b": 3, "seed": 5, "bet_side": -1, "bet": 0, "pools": [10, 10]}
	arena._normalise_card_fight(legacy)
	t.check(String(pool[int(legacy["a"])]["id"]) == "c1" and String(pool[int(legacy["b"])]["id"]) == "r3", "exhibitions: legacy saved cards map old champion indices to the same champion")
	t.check(String(f1["a_id"]) == String(pool[int(f1["a"])]["id"]), "exhibitions: card fights store stable rival ids")
	var cf := ArenaBetting.make_card_fight(5, pool, 333, arena.matchup_p)
	t.check(is_equal_approx(float(cf["p_a"]), float(arena.matchup_p(int(cf["a"]), int(cf["b"])))), "exhibitions: opening odds come from the calibrated matchup")
	var opp0: int = arena.match_opponent(0)
	var odds: float = arena.ranked_odds(opp0)
	arena._odds_cache.clear()
	t.check(odds > 0.0 and odds < 1.0 and is_equal_approx(odds, float(arena.ranked_odds(opp0))), "terminal: bookmaker line comes from sims of your build (%d%%) and is steady between visits" % int(odds * 100))
	var bracket: Array = arena.ranked_bracket()
	var bo: float = arena.bracket_odds()
	t.check(bracket.size() >= 1 and bracket.size() <= 3 and bracket.has(opp0) and bo > 0.0 and bo < 1.0, "terminal: pre-entry line covers the %d rivals you can draw (~%d%%)" % [bracket.size(), int(bo * 100)])
	var drawn := {}
	for k in 40:
		drawn[arena.match_opponent()] = true
	t.check(drawn.size() == bracket.size() and bracket.all(func(i: int) -> bool: return drawn.has(i)), "ranked: the rival is drawn at random from the bracket (not predictable from the fight count)")
	t.check(is_equal_approx(float(arena.ranked_odds()), -1.0) or not arena.pending.is_empty(), "terminal: no sealed line before a fight is sealed")
	_test_ring_economy(t, arena)
	# POV: own body hidden from its own camera
	t.check((ArenaPlayback.pov_cull_mask(0) & ArenaPlayback.POV_LAYERS[0]) == 0 and (ArenaPlayback.pov_cull_mask(0) & ArenaPlayback.POV_LAYERS[1]) != 0, "pov: each robot's camera culls its own body but sees the rival")


static func _test_pool_math(t: Node) -> void:
	# 1000 on A, 500 on B, A wins: 100 staked on A returns 100 + 100/1000*500*0.93
	t.check(ArenaBetting.payout(100, 0, [1000, 500], 0) == 146, "pool: winner gets stake + pro rata share after 7% fee")
	t.check(ArenaBetting.payout(100, 1, [1000, 500], 0) == 0, "pool: losing bet pays nothing")
	t.check(ArenaBetting.payout(250, 1, [1000, 500], 1) == 250 + int(floor(250.0 / 500.0 * 1000.0 * 0.93)), "pool: underdog payout")
	t.check(ArenaBetting.payout(80, 0, [80, 0], 1) == 80 and ArenaBetting.payout(80, 0, [80, 0], 0) == 80, "pool: refund when one side has no bets")
	var st := ArenaBetting.settle([1000, 500], 0)
	t.check(int(st["fee"]) == 35 and not bool(st["refund"]), "pool: house keeps 7% of the losing pool")
	t.check(bool(ArenaBetting.settle([0, 300], 1)["refund"]), "pool: settle flags refunds")
	var total := 0
	for stake in [600, 400]:
		total += ArenaBetting.payout(stake, 0, [1000, 500], 0)
	t.check(total <= 1500 - 35 and total >= 1500 - 37, "pool: payouts never exceed the pools minus the fee")
	t.check(absf(ArenaBetting.pool_odds([1000, 500], 0) - 1.465) < 0.001, "pool: live odds from pools")
	var ss := ArenaBetting.seed_string(3, 999)
	t.check(ArenaBetting.verify(ss, ss.sha256_text()) and not ArenaBetting.verify(ss + "x", ss.sha256_text()), "pool: seed commit verifies with sha256")


static func _test_ranked(t: Node, hub: Hub, arena: Node3D) -> void:
	HubState.change("credits", 2000, "test_arena")
	var lo_before := GameState.loadout.duplicate()
	var inv_before := JSON.stringify(GameState.inventory)
	var term: ArenaTerminal = arena.terminal
	t.check(term != null and arena.kiosk_it != null and arena.kiosk_it.is_inside_tree() and arena.betting_it != null and arena.replay_it != null and arena.stands_it != null, "kiosk: terminal, booth, shelf and stands interactables exist")
	arena.kiosk_it.trigger()
	await t.frames(2)
	t.check(hub.is_focused() and hub.focus_owner == term and not hub.is_panel_open(), "kiosk: walking up focuses the camera on the terminal (no popup)")
	t.check(term.btn_enter.enabled and term.btn_pilot.enabled and not term.btn_watch.enabled and not term.btn_quick.enabled, "kiosk: SIM BOUT and PILOT are lit before a fight is sealed")
	var pre := String((term._screen["rival"] as Label3D).text)
	t.check(pre.begins_with("? ? ?") and not term._minis[1].visible, "kiosk: the rival stays hidden until you pay (no pick-the-mode-per-matchup)")
	for i in arena.ranked_bracket():
		t.check(not pre.contains(String(arena.pool[int(i)]["name"]).to_upper()), "kiosk: hidden rival %s is not named before entry" % arena.pool[int(i)]["name"])

	# illegal build is blocked
	GameState.loadout = {"chassis": "light_frame", "legs": "scout_wheels", "weapon_l": "", "weapon_r": "", "core": "battery_core"}
	var bad: Dictionary = arena.submit_ranked(1)
	t.check(not bool(bad["ok"]) and String(bad["error"]).contains("weapon"), "ranked: build with errors is refused")
	term.refresh()
	t.check(not term.btn_enter.enabled and not term.btn_pilot.enabled, "kiosk: SIM BOUT and PILOT are dark for an illegal build")
	GameState.loadout = lo_before.duplicate()
	term.refresh()

	var c0 := HubState.credits
	var fights0 := int(HubState.stats.get("arena_fights", 0))
	var wins0 := int(HubState.stats.get("arena_wins", 0))
	var fame0 := HubState.fame
	var entry0 := HubState.ledger_total("credits", "arena_entry")
	term.btn_enter.click()
	await t.frames(2)
	t.check(not arena.pending.is_empty(), "ranked: SIM BOUT button seals a fight")
	t.check(HubState.credits == c0 - arena.ENTRY_FEE and HubState.ledger_total("credits", "arena_entry") == entry0 - arena.ENTRY_FEE, "ranked: 25 Cr entry fee charged with reason arena_entry")
	t.check(arena.rival_waiting != null and is_instance_valid(arena.rival_waiting), "ranked: rival robot rolls into the ring")
	t.check(term.btn_watch.enabled and term.btn_quick.enabled and not term.btn_enter.enabled and not term.btn_pilot.enabled, "kiosk: WATCH LIVE / QUICK RESULT light up once sealed; PILOT can't take over a sealed sim fight")
	t.check(String((term._screen["rival"] as Label3D).text).contains(String(arena.pool[int(arena.pending["opp"])]["name"]).to_upper()) and term._minis[1].visible, "kiosk: the drawn rival is shown once you've paid")
	t.check(String((term._screen["status"] as Label3D).text).contains("SIM LINE"), "kiosk: the sim line stays on screen while you choose WATCH / QUICK")
	t.check(not bool(arena.pilot_ranked(-1, false)["ok"]), "ranked: a sealed sim fight can't be switched to a piloted one")
	var res: Dictionary = arena.pending["result"]
	var opp: Dictionary = arena.pool[int(arena.pending["opp"])]
	var purse: int = int(arena.pending["purse"])
	t.check(purse == arena.purse_for(arena.ranked_odds()), "ranked: the purse is fixed at the draw from the sim line (+%d)" % purse)
	t.check(String((term._screen["status"] as Label3D).text).contains("WIN PAYS +%s" % HubUI.money(purse)), "kiosk: the sealed screen shows the purse")
	t.check(String(opp["cls"]) == ArenaRivals.weight_class(GameState.loadout), "ranked: rival from the same weight class")
	var won := int(res["winner"]) == 0
	var c1 := HubState.credits
	term.btn_quick.click()
	await t.frames(2)
	t.check(arena.pending.is_empty() and not hub.is_panel_open(), "ranked: QUICK RESULT settles without a popup")
	t.check(term.slip != null and is_instance_valid(term.slip) and String((term.slip.get_meta("label") as Label3D).text).contains("RESULT SLIP"), "ranked: terminal prints a result slip")
	t.check(arena.screen_result.visible and arena.screen_result.text != "", "ranked: result on the big screen")
	t.check(arena.rival_waiting == null, "ranked: waiting rival cleared")
	t.check(int(HubState.stats.get("arena_fights", 0)) == fights0 + 1, "ranked: arena_fights bumped")
	var repair: int = mini(arena.repair_bill(arena._share(float((res["taken"] as Array)[0]), res["max_hp"][0])), c1 + (purse if won else 0))
	if won:
		t.check(int(HubState.stats.get("arena_wins", 0)) == wins0 + 1 and HubState.fame == fame0 + arena.WIN_FAME, "ranked: win bumps arena_wins and pays Fame")
		t.check(HubState.credits == c1 + purse - repair, "ranked: win purse minus repair bill")
	else:
		t.check(int(HubState.stats.get("arena_wins", 0)) == wins0 and HubState.fame == fame0, "ranked: loss pays no purse")
		t.check(HubState.credits == c1 - repair, "ranked: loss pays the repair bill")
	t.check(HubState.ledger_total("credits", "arena_repair") <= 0, "ranked: repair bill uses reason arena_repair")
	t.check((arena.history() as Array).size() >= 1, "ranked: fight stored for replays")
	t.check(int(arena.state()["elo"]) != ArenaRivals.START_ELO or int(arena.state()["fights"]) >= 1, "ranked: rating stored in HubState.flags")
	t.check(HubState.flags.has("arena"), "ranked: state lives in HubState.flags[\"arena\"]")
	t.check(JSON.stringify(GameState.inventory) == inv_before, "ranked: owned parts are never lost")
	hub.end_focus(0.0)
	await t.frames(2)
	t.check(hub.pilot.camera.current and hub.pilot.controls_enabled, "kiosk: Esc returns to the pilot")
	# force a known win to check the reason codes
	var s_win := -1
	for s in range(1, 60):
		var opp_i: int = arena.match_opponent(0)
		var r := ArenaSim.simulate(GameState.loadout, arena.pool[opp_i]["loadout"], s, {"inst_a": arena.fight_insts(GameState.equipped_instances()), "inst_b": arena.pool[opp_i].get("insts", {})})
		if int(r["winner"]) == 0:
			s_win = s
			break
	if s_win > 0:
		var win_led := HubState.ledger_total("credits", "arena_win")
		var fame_led := HubState.ledger_total("fame", "fame_arena")
		arena.submit_ranked(s_win, 0)
		var pw := int(arena.pending["purse"])
		var sw: Dictionary = arena.settle_ranked()
		t.check(int(sw["net"]) == pw - int(sw["repair"]) - arena.ENTRY_FEE, "ranked: the result's net includes the entry fee")
		t.check(HubState.ledger_total("credits", "arena_win") == win_led + pw and HubState.ledger_total("fame", "fame_arena") == fame_led + arena.WIN_FAME, "ranked: win paid with reasons arena_win and fame_arena")
	else:
		t.check(false, "ranked: found a winning seed for the starter build")


static func _test_betting(t: Node, hub: Hub, arena: Node3D) -> void:
	var booth: ArenaBooth = arena.booth
	var card: Array = arena.card()
	t.check(card.size() == arena.CARD_SIZE, "betting: rolling card of %d fights" % card.size())
	var cf: Dictionary = card[0]
	t.check(String(cf["commit"]) == String(cf["seed_str"]).sha256_text() and String(cf["commit"]).length() == 64, "betting: seed committed as sha256 before betting")
	arena.betting_it.trigger()
	await t.frames(2)
	t.check(hub.is_focused() and hub.focus_owner == booth and not hub.is_panel_open(), "booth: walking up focuses on the bookie's counter (no popup)")
	t.check(String((booth._board["odds0"] as Label3D).text).length() > 0 and String((booth._board["ticker"] as Label3D).text).length() > 20, "booth: odds board shows live odds and the seed ticker")

	HubState.buy_chips(300)
	var chips0 := HubState.chips
	t.check(arena.place_bet(0, 0, 999999) != "", "betting: cannot bet more Chips than you have")
	t.check(HubState.chips == chips0, "betting: failed bet costs nothing")
	var pool_a0 := int(cf["pools"][0])
	var stake0 := HubState.ledger_total("chips", "bet_stake")
	booth.select(2)   # 100-chip
	(booth.trays[0] as HubClickable).click(MOUSE_BUTTON_LEFT)
	await t.frames(2)
	t.check(HubState.chips == chips0 - 100 and HubState.ledger_total("chips", "bet_stake") == stake0 - 100, "booth: clicking a tray stacks 100 Chips (reason bet_stake)")
	t.check(int(cf["pools"][0]) == pool_a0 + 100 and int(cf["bet"]) == 100, "booth: stake added to the robot's pool")
	t.check(booth._tray_stacks[0] != null and HubChips.stack_amount(booth._tray_stacks[0]) == 100, "booth: chip stack sits on the tray")
	booth.select(0)   # 5-chip
	(booth.trays[0] as HubClickable).click(MOUSE_BUTTON_LEFT)
	(booth.trays[0] as HubClickable).click(MOUSE_BUTTON_RIGHT)
	await t.frames(2)
	t.check(int(cf["bet"]) == 100 and HubState.chips == chips0 - 100 and int(cf["pools"][0]) == pool_a0 + 100, "booth: right-click takes the last chip back")
	var chips_b := HubState.chips
	(booth.trays[1] as HubClickable).click(MOUSE_BUTTON_LEFT)
	t.check(HubState.chips == chips_b and int(cf["bet_side"]) == 0, "booth: cannot back both robots")
	t.check(arena.place_bet(0, 0, 10, int(cf["index"]) + 1).contains("moved on"), "betting: stale window cannot bet on a different fight")
	booth._on_wheel(1)
	t.check(booth.selected == 1, "booth: mouse wheel changes the chip size")

	# own build in the fight: no betting
	var lo_before := GameState.loadout.duplicate()
	GameState.loadout = (arena.pool[int(card[1]["a"])]["loadout"] as Dictionary).duplicate()
	t.check(arena.place_bet(1, 0, 10).contains("own build"), "betting: cannot bet on a fight your own build is in")
	GameState.loadout = lo_before

	# bell: bets lock, ticket printed, fight plays in the ring
	var pools: Array = (cf["pools"] as Array).duplicate()
	var idx := int(cf["index"])
	var payout_led := HubState.ledger_total("chips", "bet_payout")
	booth.bell.click()
	await t.frames(2)
	t.check(arena.is_live() and bool(cf["live"]), "booth: ringing the bell starts the fight")
	t.check(booth.ticket != null and is_instance_valid(booth.ticket) and int(booth.ticket_info["bet"]) == 100 and String((booth.ticket.get_meta("label") as Label3D).text).contains("TICKET"), "booth: bookie prints a ticket when bets lock")
	var chips_l := HubState.chips
	(booth.trays[0] as HubClickable).click(MOUSE_BUTTON_LEFT)
	t.check(HubState.chips == chips_l and arena.place_bet(0, 0, 10).contains("locked"), "booth: bets are locked once the fight starts")
	t.check(hub.focus_owner == booth and arena.playback.camera == null, "betting: the fight does not steal the camera")
	var chips1 := HubState.chips
	arena.playback.skip()
	await t.frames(2)
	var results: Array = arena.state()["results"]
	var last: Dictionary = results[results.size() - 1]
	var winner := 0 if int(last["payout"]) > 0 else 1
	var expect := ArenaBetting.payout(100, 0, pools, winner)
	t.check(int(last["index"]) == idx and HubState.chips == chips1 + expect and HubState.ledger_total("chips", "bet_payout") == payout_led + expect, "booth: payout %d matches pool math (reason bet_payout)" % expect)
	t.check(int(booth.ticket_info["paid"]) == expect, "booth: ticket marked paid")
	t.check(bool(last["verified"]) and booth.last_reveal.contains("MATCHES"), "booth: seed revealed on the board and verified")
	t.check(int(arena.card()[0]["index"]) != idx and arena.card().size() == arena.CARD_SIZE, "betting: card rolls to the next fight")
	t.check(not hub.is_panel_open(), "betting: no popup after the fight")
	hub.end_focus(0.0)
	await t.frames(2)

	# quick result through the module API still works
	var cf2: Dictionary = arena.card()[0]
	arena.place_bet(0, 1, 10)
	var summary: Dictionary = arena.start_card_fight("quick")
	t.check(not summary.is_empty() and not hub.is_panel_open() and int(arena.card()[0]["index"]) != int(cf2["index"]), "betting: quick result settles without a popup")
	# ambient fights do not take the camera
	arena.start_card_fight("ambient")
	await t.frames(2)
	t.check(arena.is_live() and hub.pilot.camera.current and arena.playback.camera == null, "betting: ambient fight does not take the camera")
	t.check(arena.playback.in_intro() and arena.announcer != null, "venue: robots roll in from the gates")
	var saved_txt := FileAccess.get_file_as_string(HubState.save_path)
	var saved_card: Array = (JSON.parse_string(saved_txt) as Dictionary).get("flags", {}).get("arena", {}).get("card", []) if saved_txt != "" else []
	t.check(saved_card.size() > 0 and bool((saved_card[0] as Dictionary).get("live", false)), "betting: the bet lock (live flag) is saved as the fight starts, so quitting can't take a bet back")
	arena.start_card_fight("quick")  # skip to the result
	await t.frames(2)
	t.check(not arena.is_live(), "betting: live exhibition can be skipped to the result")
	# Leaving the hub mid-exhibition: on reload the fight is settled, not reopened for bets.
	var stale: Dictionary = arena.card()[0]
	var stale_idx := int(stale["index"])
	var nres := (arena.state()["results"] as Array).size()
	stale["live"] = true
	arena._load_state()
	t.check(int(arena.card()[0]["index"]) != stale_idx, "betting: a fight live when the hub was left is not reopened")
	var res_after: Array = arena.state()["results"]
	t.check(res_after.size() >= mini(nres + 1, arena.RESULTS_MAX) and int(res_after[res_after.size() - 1]["index"]) == stale_idx, "betting: that fight is settled on reload")
	await _test_quit_mid_exhibition(t, arena)


## C110 / RING-4: back a robot, let the fight start, then "quit" (drop the
## running fight and reload the save from disk). The bet must be settled on
## the reboot, never handed back.
static func _test_quit_mid_exhibition(t: Node, arena: Node3D) -> void:
	if arena.is_live():
		arena.playback.skip()
	HubState.change("chips", 200, "test_arena")
	var cf: Dictionary = arena.card()[0]
	var idx := int(cf["index"])
	var err: String = arena.place_bet(0, 0, 50)
	t.check(err == "", "quit-exploit: bet placed (%s)" % err)
	var chips_bet := HubState.chips
	arena.start_card_fight("ambient")
	var pb: ArenaPlayback = arena.playback
	pb.on_done = Callable()  # the game closes before the fight ends
	pb.done = true
	pb.queue_free()
	arena._live_card_index = -1
	await t.frames(2)
	t.check(int(arena.card()[0]["index"]) == idx and bool(arena.card()[0]["live"]) and HubState.chips == chips_bet, "quit-exploit: the fight was still unsettled when the game closed")
	HubState.load_game()  # reboot: only what was saved survives
	arena._load_state()
	var results: Array = arena.state()["results"]
	var last: Dictionary = results[results.size() - 1]
	t.check(int(last["index"]) == idx and int(last["bet"]) == 50 and int(last["bet_side"]) == 0, "quit-exploit: on reboot the locked fight is settled with the bet still on it")
	t.check(HubState.chips == chips_bet + int(last["payout"]), "quit-exploit: Chips change only by the ticket's payout (%d), no refund of the stake" % int(last["payout"]))
	t.check(int(arena.card()[0]["index"]) != idx and arena.remove_bet(0, 0, 50) != "", "quit-exploit: the settled fight is off the card; nothing to take back")


static func _test_live(t: Node, hub: Hub, arena: Node3D) -> void:
	arena.submit_ranked(777)
	arena.rival_roll_in()
	var pb: ArenaPlayback = arena.watch_ranked_live()
	await t.frames(20)
	t.check(pb != null and is_instance_valid(pb) and pb.camera == null and hub.is_focused() and hub.focus_owner == arena and arena.watching, "stands: watching live takes a seat in the stands")
	t.check(not hub.pilot.controls_enabled, "stands: pilot controls disabled while watching")
	t.check(hub.hud_root.find_child("ArenaOverlay", true, false) == null, "stands: no 2D overlay, the big screen shows the fight")
	t.check(arena.live_panel.visible and not arena.screen_board.visible, "stands: big screen shows live part-health bars")
	t.check(pb.intro_t > 0.0 and arena.rival_waiting == null, "stands: robots roll in before the fight")
	pb.intro_t = pb.intro
	await t.frames(10)
	t.check(pb.t > 0.0, "stands: playback advances")
	arena.cycle_watch_cam()
	t.check(arena.watch_cam == 1, "stands: C switches to the drone camera")
	arena.cycle_watch_cam()
	await t.frames(80)   # the pan to the seat has finished
	t.check(arena.watch_cam == 2 and arena._cam_name().begins_with("POV"), "stands: robot POV camera")
	var eye: Vector3 = (pb.camera_target(1) as Array)[0]
	t.check(hub.focus_cam.global_position.distance_to(eye) < 1.5, "stands: focus camera follows the POV")
	t.check((hub.focus_cam.cull_mask & ArenaPlayback.POV_LAYERS[0]) == 0, "stands: POV camera doesn't render its own robot's body (no visor washout)")
	arena.cycle_watch_cam()
	arena.cycle_watch_cam()
	await t.frames(2)
	t.check(arena.watch_cam == 0, "stands: back to the stands view")
	t.check(hub.focus_cam.cull_mask == ArenaPlayback.ALL_LAYERS, "stands: the stands view renders everything again")
	var fights0 := int(HubState.stats.get("arena_fights", 0))
	pb.skip()
	await t.frames(3)
	t.check(int(HubState.stats.get("arena_fights", 0)) == fights0 + 1 and arena.pending.is_empty(), "stands: fight settled when skipped")
	t.check(not is_instance_valid(pb) or pb.done, "stands: playback finished")
	t.check(arena.watching and hub.focus_owner == arena and not hub.is_panel_open(), "stands: you stay in your seat after the result (no popup)")
	t.check(arena.terminal.slip != null and is_instance_valid(arena.terminal.slip), "stands: result slip printed at the terminal")
	hub.end_focus()
	await t.frames(60)
	t.check(not arena.watching and hub.pilot.camera.current and hub.pilot.controls_enabled and not hub.is_focused(), "stands: leaving restores the pilot camera and controls")
	# seat interactable
	arena.stands_it.trigger()
	await t.frames(2)
	t.check(arena.watching and hub.focus_owner == arena, "stands: the seat marker takes you to the stands")
	hub.end_focus(0.0)
	await t.frames(2)

	# replay shelf
	var shelf: ArenaReplayShelf = arena.shelf
	arena.replay_it.trigger()
	await t.frames(2)
	t.check(hub.focus_owner == shelf and not hub.is_panel_open(), "replay: walking up focuses on the tape shelf")
	var h: Array = arena.history()
	t.check(h.size() >= 1 and h.size() <= arena.HISTORY_MAX and shelf.tapes.size() == h.size(), "replay: one tape per stored fight (%d, max %d)" % [h.size(), arena.HISTORY_MAX])
	(shelf.tapes[0] as HubClickable).click()
	await t.frames(5)
	var rp: ArenaPlayback = arena.playback
	t.check(arena.is_live() and arena.watching and hub.focus_owner == arena, "replay: clicking a tape plays it in the ring, watched from the stands")
	var e: Dictionary = h[h.size() - 1]
	t.check(int(rp.result["winner"]) == int(e["winner"]) and String(rp.result["method"]) == String(e["method"]), "replay: newest tape rebuilds the recorded fight")
	rp.skip()
	await t.frames(3)
	hub.end_focus(0.0)
	await t.frames(2)
	t.check(hub.pilot.camera.current and hub.pilot.controls_enabled and not hub.is_panel_open(), "replay: leaving restores the pilot camera")
	t.check(String(arena.screen_board.text).contains("TOP BUILDS"), "screen: leaderboard on the big screen")
	t.check((arena.leaderboard() as Array).size() == arena.pool.size() + 1, "screen: leaderboard ranks rivals and you")
	t.check(arena.crowd.size() >= 30 and arena.crowd.size() <= 60, "venue: %d spectators" % arena.crowd.size())


## Playtest 2 RING-6/7/8/9: purse follows the line, repair follows the share
## of HP lost, no near-0% rival in the bracket, close exhibition matchups.
static func _test_ring_economy(t: Node, arena: Node3D) -> void:
	t.check(arena.purse_for(0.5) == 175 and arena.purse_for(0.99) == arena.PURSE_MIN and arena.purse_for(0.0) <= arena.PURSE_MAX, "economy: purse 175 at even odds, the minimum for a sure thing")
	t.check(arena.purse_for(0.2) > arena.purse_for(0.8), "economy: a tougher rival pays more")
	t.check(arena.repair_bill(1.0) == arena.REPAIR_FULL and arena.repair_bill(0.5) == int(round(arena.REPAIR_FULL * 0.5)), "economy: repair is the share of HP lost x REPAIR_FULL")
	var heavy := {"chassis": 600.0}
	var light := {"chassis": 200.0}
	t.check(arena.repair_bill(arena._share(300.0, heavy)) < arena.repair_bill(arena._share(150.0, light)), "economy: a heavy frame losing more HP but a smaller share pays less (RING-9)")
	# bracket: a rival far above you is left out while enough others remain
	var pool: Array = arena.pool
	var b := ArenaRivals.bracket(pool, "Light", 1000, {}, true)
	var top := b.slice(0, ArenaRivals.BRACKET_SIZE)
	t.check(top.all(func(i: int) -> bool: return int(pool[i]["elo"]) <= 1000 + ArenaRivals.BRACKET_REACH), "bracket: no rival more than %d above you (RING-6)" % ArenaRivals.BRACKET_REACH)
	var fair := true
	for i in arena.ranked_bracket():
		fair = fair and float(arena.ranked_odds(int(i), arena.BRACKET_FIGHTS)) >= arena.LONG_SHOT
	t.check(fair, "bracket: no near-0%% long shot in your draw (line >= %d%%)" % int(arena.LONG_SHOT * 100))
	# exhibitions: most card fights are a real contest
	var lop := 0
	var n := 120
	for k in n:
		var cf := ArenaBetting.make_card_fight(k, pool, 777, arena.matchup_p)
		if maxf(float(cf["p_a"]), 1.0 - float(cf["p_a"])) >= 0.95:
			lop += 1
	t.check(lop * 100 / n <= 35, "exhibitions: %d%% of card fights have a 95%%+ favourite (was 60%%, RING-7)" % (lop * 100 / n))


## Playtest 2 ECON-2 / RING-16: the terminal shows condition and says when
## worn parts are why the line is bad.
static func _test_worn_terminal(t: Node, arena: Node3D) -> void:
	if not arena.pending.is_empty():
		arena.settle_ranked()
	var insts := GameState.equipped_instances()
	var keep := {}
	for slot in insts:
		keep[slot] = float(insts[slot].get("condition", 1.0))
	for slot in insts:
		insts[slot]["condition"] = 1.0
	arena.terminal.refresh()
	var you := String((arena.terminal._screen["you"] as Label3D).text)
	t.check(you.contains("CONDITION ALL 100%") and not you.contains("!"), "terminal: YOUR BUILD shows condition: %s" % you)
	t.check(not String((arena.terminal._screen["status"] as Label3D).text).contains("WORN"), "terminal: no worn warning at full condition")
	insts["chassis"]["condition"] = 0.0
	insts["legs"]["condition"] = 0.4
	arena.terminal.refresh()
	you = String((arena.terminal._screen["you"] as Label3D).text)
	var status := String((arena.terminal._screen["status"] as Label3D).text)
	t.check(you.contains("  0%!") and you.contains("40%!") and you.contains("CONDITION LOWEST 0%"), "terminal: worn parts are flagged in YOUR BUILD: %s" % you)
	t.check(status.contains("2 WORN PARTS (LOWEST 0%)") and status.contains("REPAIR"), "terminal: status line says worn parts cut the odds: %s" % status)
	t.check(String(arena.terminal.btn_pilot.tooltip).contains("worn"), "terminal: PILOT tooltip mentions worn parts")
	# Codex P2 on PR 91: the widest row (longest name, 3 stars, +3, worn)
	# must stay inside the left column (about 34 characters at this size).
	var longest := ""
	for id in PartDB.parts:
		if PartDB.part_name(String(id)).length() > longest.length():
			longest = PartDB.part_name(String(id))
	var save_ch: Dictionary = insts["chassis"].duplicate()
	var save_name: String = PartDB.parts[insts["chassis"]["id"]].get("name", "")
	PartDB.parts[insts["chassis"]["id"]]["name"] = longest
	insts["chassis"]["stars"] = 3
	insts["chassis"]["refine"] = 3
	insts["chassis"]["condition"] = 0.73
	var widest := 0
	for row in ArenaTerminal.build_lines().split("\n"):
		widest = maxi(widest, row.length())
	t.check(widest <= 34, "terminal: widest build row fits the column (%d chars, longest name '%s')" % [widest, longest])
	PartDB.parts[insts["chassis"]["id"]]["name"] = save_name
	for k in save_ch:
		insts["chassis"][k] = save_ch[k]
	for slot in keep:
		insts[slot]["condition"] = keep[slot]
	arena.terminal.refresh()


## PILOT IT: the sealed bout leaves for the RingFight scene and settles from
## the saved result when the hub loads again (or as a forfeit).
static func _test_piloted(t: Node, hub: Hub, arena: Node3D) -> void:
	# NB: awaited by run()
	if arena.is_live():
		arena.playback.skip()
	HubState.change("credits", 500, "test_arena")
	if not arena.pending.is_empty():
		arena.settle_ranked()
	arena.terminal.refresh()
	t.check(arena.terminal.btn_pilot.enabled, "pilot: PILOT is lit with no sealed fight")
	var cf0 := HubState.credits
	var out: Dictionary = arena.pilot_ranked(0, false)
	var rival: Dictionary = arena.pool[int(out["opp"])]
	t.check(bool(out["ok"]) and HubState.credits == cf0 - arena.ENTRY_FEE and arena.pending.is_empty(), "pilot: PILOT pays the entry and draws the rival (no sim fight sealed)")
	var s: Dictionary = arena.state()
	t.check(not bool(arena.pilot_ranked(0, false)["ok"]) and HubState.credits == cf0 - arena.ENTRY_FEE, "pilot: can't enter a second bout while one is under way")
	t.check(s.has("piloting") and String(s["piloting"]["rival_id"]) == String(rival["id"]), "pilot: the bout is saved for the ring scene")
	var c0 := HubState.credits
	var w0 := int(s["wins"])
	var fame0 := HubState.fame
	var pp := int(s["piloting"]["purse"])
	t.check(pp == arena.purse_for(arena.ranked_odds(int(out["opp"]))), "pilot: the purse is fixed at the draw (+%d)" % pp)
	s["pilot_result"] = {"won": true, "method": "KO", "duration": 71.0, "taken": [1000.0, 3000.0], "dealt": [3000.0, 1000.0], "start_hp": [2000.0, 3000.0], "line": "Rookie wins by KO at 1:11", "rival_id": rival["id"]}
	var sum: Dictionary = arena.settle_piloted()
	t.check(bool(sum.get("won", false)) and bool(sum.get("piloted", false)), "pilot: a saved win settles as a win")
	t.check(HubState.credits == c0 + pp - arena.repair_bill(0.5) and int(s["wins"]) == w0 + 1 and HubState.fame == fame0 + arena.WIN_FAME, "pilot: purse, Fame and repair bill from the real fight")
	t.check(not s.has("piloting") and not s.has("pilot_result"), "pilot: settled bouts are cleared")
	# closing the game mid-bout = forfeit
	arena.pilot_ranked(1, false)
	var l0 := int(s["losses"])
	var c1 := HubState.credits
	var f: Dictionary = arena.settle_piloted()
	t.check(not bool(f.get("won", true)) and int(s["losses"]) == l0 + 1 and HubState.credits == c1 and int(f["net"]) == -arena.ENTRY_FEE, "pilot: a bout with no result (game closed) is a forfeit loss, no purse (net -%d)" % arena.ENTRY_FEE)
	# a rival that left the roster still settles (fee and result count)
	arena.pilot_ranked(2, false)
	s["piloting"]["rival_id"] = "gone_rival"
	s["_gone_purse"] = int(s["piloting"]["purse"])
	s["pilot_result"] = {"won": true, "taken": [0.0, 50.0], "line": "Rookie wins by KO at 0:40"}
	var c2 := HubState.credits
	var g: Dictionary = arena.settle_piloted()
	t.check(bool(g.get("won", false)) and HubState.credits == c2 + int(s.get("_gone_purse", 0)) and not s.has("piloting"), "pilot: a bout whose rival left the roster still pays out")
	var back := hub.pilot.global_position
	arena._welcome_back(f)
	t.check(hub.pilot.global_position.distance_to(arena.terminal.global_position) < 2.5, "pilot: back from the bout you stand at the terminal with the slip")
	hub.pilot.global_position = back
	await t.frames(2)

