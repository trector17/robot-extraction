extends RefCounted
## Tests for The Ring (arena module): fight sim, rivals, pool betting,
## ranked flow through HubState, kiosks/panels, live playback + skip.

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
	await _test_betting(t, hub, arena)
	await _test_live(t, hub, arena)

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
	arena.open_kiosk()
	await t.frames(2)
	t.check(hub.is_panel_open(), "kiosk: Ranked Ring kiosk opens a panel")
	t.check(arena.kiosk_it != null and arena.kiosk_it.is_inside_tree() and arena.betting_it != null and arena.replay_it != null, "kiosk: interactables exist")
	hub.close_panel()

	# illegal build is blocked
	GameState.loadout = {"chassis": "light_frame", "legs": "scout_wheels", "weapon_l": "", "weapon_r": "", "core": "battery_core"}
	var bad: Dictionary = arena.submit_ranked(1)
	t.check(not bool(bad["ok"]) and String(bad["error"]).contains("weapon"), "ranked: build with errors is refused")
	GameState.loadout = lo_before.duplicate()

	var c0 := HubState.credits
	var fights0 := int(HubState.stats.get("arena_fights", 0))
	var wins0 := int(HubState.stats.get("arena_wins", 0))
	var fame0 := HubState.fame
	var entry0 := HubState.ledger_total("credits", "arena_entry")
	var out: Dictionary = arena.submit_ranked(4242)
	t.check(bool(out["ok"]), "ranked: submit succeeds")
	t.check(HubState.credits == c0 - arena.ENTRY_FEE and HubState.ledger_total("credits", "arena_entry") == entry0 - arena.ENTRY_FEE, "ranked: 25 Cr entry fee charged with reason arena_entry")
	var res: Dictionary = arena.pending["result"]
	var opp: Dictionary = arena.pool[int(out["opp"])]
	t.check(String(opp["cls"]) == ArenaRivals.weight_class(GameState.loadout), "ranked: rival from the same weight class")
	arena.open_kiosk()
	await t.frames(2)
	t.check(hub.is_panel_open(), "ranked: sealed fight offers watch / quick result")
	var won := int(res["winner"]) == 0
	var c1 := HubState.credits
	var summary: Dictionary = arena.reveal_ranked_quick()
	await t.frames(2)
	t.check(not summary.is_empty() and hub.is_panel_open(), "ranked: quick result shows a result panel")
	t.check(int(HubState.stats.get("arena_fights", 0)) == fights0 + 1, "ranked: arena_fights bumped")
	var repair: int = mini(arena.repair_cost(float((res["taken"] as Array)[0])), c1 + (arena.WIN_CREDITS if won else 0))
	if won:
		t.check(int(HubState.stats.get("arena_wins", 0)) == wins0 + 1 and HubState.fame == fame0 + arena.WIN_FAME, "ranked: win bumps arena_wins and pays Fame")
		t.check(HubState.credits == c1 + arena.WIN_CREDITS - repair, "ranked: win purse minus repair bill")
	else:
		t.check(int(HubState.stats.get("arena_wins", 0)) == wins0 and HubState.fame == fame0, "ranked: loss pays no purse")
		t.check(HubState.credits == c1 - repair, "ranked: loss pays the repair bill")
	t.check(HubState.ledger_total("credits", "arena_repair") <= 0, "ranked: repair bill uses reason arena_repair")
	t.check(arena.pending.is_empty() and (arena.history() as Array).size() >= 1, "ranked: fight stored for replays")
	t.check(int(arena.state()["elo"]) != ArenaRivals.START_ELO or int(arena.state()["fights"]) >= 1, "ranked: rating stored in HubState.flags")
	t.check(HubState.flags.has("arena"), "ranked: state lives in HubState.flags[\"arena\"]")
	t.check(JSON.stringify(GameState.inventory) == inv_before, "ranked: owned parts are never lost")
	hub.close_panel()
	# force a known win to check the reason codes
	var s_win := -1
	for s in range(1, 60):
		var opp_i: int = arena.match_opponent()
		var r := ArenaSim.simulate(GameState.loadout, arena.pool[opp_i]["loadout"], s)
		if int(r["winner"]) == 0:
			s_win = s
			break
	if s_win > 0:
		var win_led := HubState.ledger_total("credits", "arena_win")
		var fame_led := HubState.ledger_total("fame", "fame_arena")
		arena.submit_ranked(s_win)
		arena.settle_ranked()
		t.check(HubState.ledger_total("credits", "arena_win") == win_led + arena.WIN_CREDITS and HubState.ledger_total("fame", "fame_arena") == fame_led + arena.WIN_FAME, "ranked: win paid with reasons arena_win and fame_arena")
	else:
		t.check(false, "ranked: found a winning seed for the starter build")


static func _test_betting(t: Node, hub: Hub, arena: Node3D) -> void:
	arena.open_betting()
	await t.frames(2)
	t.check(hub.is_panel_open(), "betting: betting window opens a panel")
	hub.close_panel()
	var card: Array = arena.card()
	t.check(card.size() == arena.CARD_SIZE, "betting: rolling card of %d fights" % card.size())
	var cf: Dictionary = card[0]
	t.check(String(cf["commit"]) == String(cf["seed_str"]).sha256_text() and String(cf["commit"]).length() == 64, "betting: seed committed as sha256 before betting")

	HubState.buy_chips(300)
	var chips0 := HubState.chips
	t.check(arena.place_bet(0, 0, 999999) != "", "betting: cannot bet more Chips than you have")
	t.check(HubState.chips == chips0, "betting: failed bet costs nothing")
	var pool_a0 := int(cf["pools"][0])
	var stake0 := HubState.ledger_total("chips", "bet_stake")
	t.check(arena.place_bet(0, 0, 100) == "", "betting: place 100 Chips")
	t.check(HubState.chips == chips0 - 100 and HubState.ledger_total("chips", "bet_stake") == stake0 - 100, "betting: stake taken with reason bet_stake")
	t.check(int(cf["pools"][0]) == pool_a0 + 100, "betting: stake added to the robot's pool")
	t.check(arena.place_bet(0, 1, 50) != "", "betting: cannot back both robots")
	t.check(arena.place_bet(0, 0, 10, int(cf["index"]) + 1).contains("moved on"), "betting: stale window cannot bet on a different fight")

	# own build in the fight: no betting
	var lo_before := GameState.loadout.duplicate()
	GameState.loadout = (arena.pool[int(card[1]["a"])]["loadout"] as Dictionary).duplicate()
	t.check(arena.place_bet(1, 0, 10).contains("own build"), "betting: cannot bet on a fight your own build is in")
	GameState.loadout = lo_before

	var pools: Array = (cf["pools"] as Array).duplicate()
	var idx := int(cf["index"])
	var payout_led := HubState.ledger_total("chips", "bet_payout")
	var chips1 := HubState.chips
	var summary: Dictionary = arena.start_card_fight("quick")
	await t.frames(2)
	t.check(not summary.is_empty() and hub.is_panel_open(), "betting: quick result shows the outcome")
	var winner := int((summary["result"] as Dictionary)["winner"])
	var expect := ArenaBetting.payout(100, 0, pools, winner)
	t.check(HubState.chips == chips1 + expect and HubState.ledger_total("chips", "bet_payout") == payout_led + expect, "betting: payout %d matches pool math (reason bet_payout)" % expect)
	t.check(int(arena.card()[0]["index"]) != idx and arena.card().size() == arena.CARD_SIZE, "betting: card rolls to the next fight")
	var results: Array = arena.state()["results"]
	t.check(results.size() > 0 and bool(results[results.size() - 1]["verified"]), "betting: seed revealed and verified after the fight")
	t.check(arena.place_bet(0, 0, 10) == "" or HubState.chips < 10, "betting: new fight is open for bets")
	hub.close_panel()
	# bets lock at fight start
	arena.start_card_fight("ambient")
	await t.frames(2)
	t.check(arena.is_live() and arena.place_bet(0, 1, 10).contains("locked"), "betting: bets lock when the fight starts")
	t.check(hub.pilot.camera.current and arena.playback.camera == null, "betting: ambient fight does not take the camera")
	arena.start_card_fight("quick")  # skip to the result
	await t.frames(2)
	t.check(not arena.is_live(), "betting: live exhibition can be skipped to the result")
	hub.close_panel()
	# Leaving the hub mid-exhibition: on reload the fight is settled, not reopened for bets.
	var stale: Dictionary = arena.card()[0]
	var stale_idx := int(stale["index"])
	var nres := (arena.state()["results"] as Array).size()
	stale["live"] = true
	arena._load_state()
	t.check(int(arena.card()[0]["index"]) != stale_idx, "betting: a fight live when the hub was left is not reopened")
	var res_after: Array = arena.state()["results"]
	t.check(res_after.size() >= mini(nres + 1, arena.RESULTS_MAX) and int(res_after[res_after.size() - 1]["index"]) == stale_idx, "betting: that fight is settled on reload")


static func _test_live(t: Node, hub: Hub, arena: Node3D) -> void:
	arena.submit_ranked(777)
	var pb: ArenaPlayback = arena.watch_ranked_live()
	await t.frames(20)
	t.check(pb != null and is_instance_valid(pb) and pb.camera != null and pb.camera.current, "live: arena camera takes over")
	t.check(not hub.pilot.controls_enabled, "live: pilot controls disabled while watching")
	t.check(pb.overlay != null and pb.overlay.get_parent() == hub.hud_root, "live: HUD overlay shown")
	t.check(pb.t > 0.0, "live: playback advances")
	pb.cycle_camera()
	pb.cycle_camera()
	t.check(pb.cam_mode == 2 and pb.camera_name().begins_with("POV"), "live: camera toggles to robot POV")
	pb.cycle_camera()
	t.check(pb.camera_name() == "Stands", "live: stands camera")
	var fights0 := int(HubState.stats.get("arena_fights", 0))
	pb.skip()
	await t.frames(3)
	t.check(hub.pilot.camera.current, "live: skip restores the pilot camera")
	t.check(hub.is_panel_open(), "live: result panel after the fight")
	t.check(int(HubState.stats.get("arena_fights", 0)) == fights0 + 1 and arena.pending.is_empty(), "live: fight settled when skipped")
	t.check(not is_instance_valid(pb) or pb.done, "live: playback finished")
	t.check(hub.hud_root.find_child("ArenaOverlay", true, false) == null, "live: overlay removed")
	hub.close_panel()
	t.check(hub.pilot.controls_enabled, "live: pilot controls back after closing the result")

	# replay booth
	arena.open_replays()
	await t.frames(2)
	t.check(hub.is_panel_open(), "replay: replay booth opens a panel")
	var h: Array = arena.history()
	t.check(h.size() >= 1 and h.size() <= arena.HISTORY_MAX, "replay: keeps the last %d fights (%d)" % [arena.HISTORY_MAX, h.size()])
	var rp: ArenaPlayback = arena.watch_replay(h.size() - 1)
	await t.frames(5)
	t.check(rp != null and rp.camera != null and rp.camera.current and not hub.is_panel_open(), "replay: re-watch plays in the ring")
	var e: Dictionary = h[h.size() - 1]
	t.check(int(rp.result["winner"]) == int(e["winner"]) and String(rp.result["method"]) == String(e["method"]), "replay: rebuilt fight matches the recorded result")
	rp.skip()
	await t.frames(3)
	t.check(hub.pilot.camera.current and hub.pilot.controls_enabled and not hub.is_panel_open(), "replay: skip restores the pilot camera")
	t.check(String(arena.screen_board.text).contains("TOP BUILDS"), "screen: leaderboard on the big screen")
	t.check((arena.leaderboard() as Array).size() == arena.pool.size() + 1, "screen: leaderboard ranks rivals and you")
	t.check(arena.crowd.size() >= 30 and arena.crowd.size() <= 60, "venue: %d spectators" % arena.crowd.size())
