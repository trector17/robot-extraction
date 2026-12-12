extends RefCounted
## Neon Nook Arcade tests: game logic stepped deterministically, tickets,
## high scores, Credits per play, and the cabinet / prize / claw panels.

const ArcadeLogic := preload("res://scripts/hub/arcade/arcade_logic.gd")
const StackerLogic := preload("res://scripts/hub/arcade/arcade_stacker.gd")
const RivetLogic := preload("res://scripts/hub/arcade/arcade_rivet.gd")
const CoreLogic := preload("res://scripts/hub/arcade/arcade_core.gd")


static func run(t: Node, hub: Hub) -> void:
	var m: Node3D = hub.module("arcade")
	t.check(m != null, "arcade module loaded")
	if m == null:
		return
	_test_stacker(t)
	_test_rivet(t)
	_test_core(t)
	_test_scores_and_tickets(t)
	await _test_panels(t, hub, m)


static func _test_stacker(t: Node) -> void:
	var s := StackerLogic.new()
	s.reset(0)
	var base: Vector2 = s.top()
	# Line up perfectly -> no cut.
	s.cur_x = base.x
	t.check(s.drop() and s.score == 1 and is_equal_approx(s.top().y, StackerLogic.START_W), "stacker: perfect drop keeps full width")
	# Offset by 2 -> 2 units cut.
	var prev: Vector2 = s.top()
	var sp := s.speed
	s.cur_x = prev.x + 2.0
	t.check(s.drop(), "stacker: overlapping drop lands")
	t.check(is_equal_approx(s.top().y, prev.y - 2.0) and is_equal_approx(s.top().x, prev.x + 2.0), "stacker: overhang is cut (width %.2f)" % s.top().y)
	t.check(is_equal_approx(s.cur_w, prev.y - 2.0) and s.speed > sp, "stacker: next bar is the cut width and faster")
	t.check(s.debris.size() == 1, "stacker: cut piece becomes debris")
	# Sliding stays inside the field.
	var inside := true
	for i in 300:
		s.step(1.0 / 60.0)
		if s.cur_x < -0.001 or s.cur_x + s.cur_w > StackerLogic.FIELD_W + 0.001:
			inside = false
	t.check(inside, "stacker: bar bounces inside the field")
	# Complete miss -> game over, score is height.
	s.cur_x = 0.0 if s.top().x > s.cur_w + 0.5 else StackerLogic.FIELD_W - s.cur_w
	var hgt := s.score
	var landed := s.drop()
	t.check(not landed and s.over and s.score == hgt and hgt == 2, "stacker: missing the stack ends the game (score %d)" % s.score)
	t.check(not s.drop(), "stacker: no drops after game over")


static func _test_rivet(t: Node) -> void:
	var r := RivetLogic.new()
	r.reset(5)
	t.check(r.rivets.size() == RivetLogic.RIVETS_ON_FIELD and r.drones.size() == RivetLogic.START_DRONES, "rivet: field starts with rivets and drones")
	# Clear the drones so we can test movement and pickup safely.
	r.drones = []
	var start: Vector2 = r.player
	r.step(0.5, Vector2.RIGHT)
	t.check(is_equal_approx(r.player.x, start.x + RivetLogic.PLAYER_SPEED * 0.5), "rivet: robot steers")
	r.rivets[0] = r.player + Vector2(RivetLogic.PLAYER_SPEED * 0.1, 0)
	r.step(0.1, Vector2.RIGHT)
	t.check(r.score == 1 and r.rivets.size() == RivetLogic.RIVETS_ON_FIELD, "rivet: collecting a rivet scores and respawns it")
	t.check((r.rivets[0] as Vector2).distance_to(r.player) > 30.0, "rivet: new rivet spawns away from the robot")
	# Walls clamp.
	r.step(10.0, Vector2.RIGHT)
	t.check(r.player.x <= RivetLogic.ARENA.x - RivetLogic.PLAYER_R + 0.001, "rivet: robot stays in the arena")
	# Drones speed up with time.
	t.check(r.speed_mult() > 1.0, "rivet: drones speed up over time")
	# Drone collision ends the run.
	r.drones = [{"pos": r.player + Vector2(-5, 0), "vel": Vector2.ZERO}]
	r.step(0.016)
	t.check(r.over and r.hit and r.score == 1, "rivet: drone collision ends the run")
	# Timer.
	var r2 := RivetLogic.new()
	r2.reset(9)
	r2.drones = []
	var steps := 0
	var spawned := false
	while not r2.over and steps < 5000:
		r2.step(0.1)
		if r2.drones.size() > 0:
			spawned = true
			r2.drones = []
		steps += 1
	t.check(r2.over and not r2.hit and r2.time_left == 0.0 and absf(r2.elapsed - RivetLogic.DURATION) < 0.11, "rivet: 45-second timer ends the run")
	t.check(spawned, "rivet: new drones join over time")


static func _test_core(t: Node) -> void:
	var c := CoreLogic.new()
	c.reset(3)
	c.angle = c.zone_center
	var half := c.zone_half
	var spd := c.speed
	t.check(c.press() and c.score == 1 and c.combo == 1, "core: press in zone hits (score 1)")
	t.check(c.zone_half < half and c.speed > spd, "core: zone shrinks and needle speeds up")
	c.angle = c.zone_center + c.zone_half * 0.5
	c.press()
	c.angle = c.zone_center
	c.press()
	t.check(c.combo == 3 and c.score == 1 + 2 + 3, "core: combo multiplier adds up (score %d)" % c.score)
	c.angle = wrapf(c.zone_center + PI, 0.0, TAU)
	t.check(not c.press() and c.lives == 2 and c.combo == 0 and c.score == 6, "core: miss costs a life and resets combo")
	c.angle = c.zone_center
	c.press()
	t.check(c.score == 7, "core: combo restarts at x1 after a miss")
	# Letting the needle run a full lap past the zone also counts as a miss.
	var lives := c.lives
	var guard := 0
	while c.lives == lives and guard < 2000:
		c.step(1.0 / 60.0)
		guard += 1
	t.check(c.lives == lives - 1, "core: ignoring the zone for a full lap costs a life")
	c.angle = wrapf(c.zone_center + PI, 0.0, TAU)
	c.press()
	t.check(c.over and c.lives == 0, "core: 3 lives then game over")
	t.check(not c.press(), "core: no presses after game over")
	# Combo cap.
	var c2 := CoreLogic.new()
	c2.reset(4)
	for i in 12:
		c2.angle = c2.zone_center
		c2.press()
	t.check(c2.multiplier() == CoreLogic.MAX_MULT, "core: multiplier caps at x%d" % CoreLogic.MAX_MULT)


static func _test_scores_and_tickets(t: Node) -> void:
	# Tables
	var tbl: Array = [{"name": "A", "score": 50}, {"name": "B", "score": 40}, {"name": "C", "score": 30}]
	t.check(ArcadeLogic.insert_score(tbl, "X", 45) == 1 and String(tbl[1]["name"]) == "X", "scores: insert keeps best-first order")
	ArcadeLogic.insert_score(tbl, "Y", 10)
	t.check(ArcadeLogic.insert_score(tbl, "Z", 60) == 0 and tbl.size() == 5, "scores: new top score goes first")
	t.check(ArcadeLogic.insert_score(tbl, "W", 5) == -1 and tbl.size() == 5, "scores: table capped at 5")
	t.check(ArcadeLogic.insert_score(tbl, "V", 40) == 4 and tbl.size() == 5 and String(tbl[3]["name"]) == "B" and String(tbl[4]["name"]) == "V", "scores: ties keep the older entry ahead")
	var sorted := true
	for i in tbl.size() - 1:
		if int(tbl[i]["score"]) < int(tbl[i + 1]["score"]):
			sorted = false
	t.check(sorted, "scores: table stays sorted")
	var def := ArcadeLogic.default_table("core")
	t.check(def.size() == 5 and ArcadeLogic.default_table("core") == def, "scores: seeded NPC table is deterministic")

	# Tickets
	t.check(ArcadeLogic.tickets_for("stacker", 10) == 30 and ArcadeLogic.tickets_for("rivet", 10) == 20 and ArcadeLogic.tickets_for("core", 10) == 10, "tickets: per-game rate")
	HubState.flags.erase("arcade_scores")
	HubState.flags["arcade_tickets"] = 0
	HubState.stats.erase("arcade_best")
	var res := ArcadeLogic.record_result("stacker", 999)
	t.check(int(res["tickets"]) == 2997 and ArcadeLogic.tickets() == 2997, "tickets: awarded on game end")
	t.check(int(res["rank"]) == 0 and String(ArcadeLogic.table("stacker")[0]["name"]) == String(HubState.profile["callsign"]), "scores: player's callsign enters the table")
	t.check(int(HubState.stats.get("arcade_best", 0)) == 999, "stats: arcade_best records best score")
	ArcadeLogic.record_result("stacker", 3)
	t.check(int(HubState.stats.get("arcade_best", 0)) == 999, "stats: arcade_best only rises")

	# Prize counter
	HubState.flags["arcade_tickets"] = 260
	var cr := HubState.credits
	var fame := HubState.fame
	var r1 := ArcadeLogic.redeem("credits")
	t.check(bool(r1["ok"]) and HubState.credits == cr + 10 and ArcadeLogic.tickets() == 160, "prizes: 100 tickets -> 10 Credits")
	var r2 := ArcadeLogic.redeem("fame")
	t.check(bool(r2["ok"]) and HubState.fame == fame + 5 and ArcadeLogic.tickets() == 10, "prizes: 150 tickets -> 5 Fame")
	var r3 := ArcadeLogic.redeem("duck")
	t.check(not bool(r3["ok"]) and ArcadeLogic.tickets() == 10, "prizes: refused without enough tickets")
	HubState.flags["arcade_tickets"] = 40
	var r4 := ArcadeLogic.redeem("duck")
	t.check(bool(r4["ok"]) and ArcadeLogic.owned_items().has("Rubber Rivet Duck") and ArcadeLogic.tickets() == 0, "prizes: novelty item goes on your shelf")

	# Credits per play
	HubState.change("credits", 100, "test")
	var before := HubState.credits
	t.check(ArcadeLogic.charge_play() and HubState.credits == before - ArcadeLogic.PLAY_COST, "credits: a play costs %d" % ArcadeLogic.PLAY_COST)
	t.check(HubState.ledger_total("credits", "arcade_play") <= -ArcadeLogic.PLAY_COST, "credits: ledger reason arcade_play")
	var keep := HubState.credits
	HubState.change("credits", -keep, "test")
	t.check(not ArcadeLogic.charge_play() and HubState.credits == 0, "credits: play refused when broke")
	# Claw: refused when broke, then deterministic outcomes with a seeded rng.
	var rng := RandomNumberGenerator.new()
	t.check(ArcadeLogic.claw_play(rng) == -1 and HubState.credits == 0, "claw: refused when broke")
	HubState.change("credits", 1000, "test")
	var wins := 0
	var start_cr := HubState.credits
	rng.seed = 1234
	for i in 40:
		if ArcadeLogic.claw_play(rng) == 1:
			wins += 1
	t.check(HubState.credits == start_cr - 40 * ArcadeLogic.CLAW_COST + wins * ArcadeLogic.CLAW_PAYOUT and wins > 0 and wins < 40, "claw: pays exactly per stated odds (%d/40 wins)" % wins)
	HubState.change("credits", keep - HubState.credits, "test")


static func _test_panels(t: Node, hub: Hub, m: Node3D) -> void:
	var cabs: Dictionary = m.get("cabinets")
	t.check(cabs.size() == 3, "arcade has 3 playable cabinets")
	for gid in ArcadeLogic.GAME_ORDER:
		var it: HubInteractable = cabs.get(gid)
		t.check(it != null and it.is_in_group("hub_interactable"), "cabinet interactable: %s" % gid)
		if it == null:
			continue
		var zr: Rect2 = Hub.ZONES["arcade"]
		t.check(zr.has_point(Vector2(it.global_position.x, it.global_position.z)), "%s cabinet is inside the arcade zone" % gid)
		hub.close_panel()
		it.trigger()
		await t.frames(2)
		t.check(hub.is_panel_open(), "%s cabinet opens a panel" % gid)
		var scr: Control = m.get("current_screen")
		t.check(scr != null and scr.get("state") == "attract", "%s screen starts in attract mode" % gid)
		# Simulated play through the screen.
		var cr := HubState.credits
		scr.call("action_pressed")
		t.check(scr.get("state") == "play" and HubState.credits == cr - ArcadeLogic.PLAY_COST, "%s: Space pays and starts a game" % gid)
		var tk := ArcadeLogic.tickets()
		var guard := 0
		while scr.get("state") == "play" and guard < 20000:
			if gid == "rivet":
				scr.set("hold_move", Vector2(1, 0.3) if (guard / 120) % 2 == 0 else Vector2(-1, -0.3))
			elif guard % 23 == 0:
				scr.call("action_pressed")
			scr.call("tick", 1.0 / 30.0)
			guard += 1
		t.check(scr.get("state") == "over", "%s: game ends" % gid)
		t.check(ArcadeLogic.tickets() == tk + ArcadeLogic.tickets_for(gid, int(scr.get("last_score"))), "%s: tickets banked for score %d" % [gid, int(scr.get("last_score"))])
		hub.close_panel()
		await t.frames(1)

	# Broke player at a cabinet.
	var keep := HubState.credits
	HubState.change("credits", -keep, "test")
	var scr2: Control = m.call("open_cabinet", "core")
	scr2.call("action_pressed")
	t.check(scr2.get("state") == "attract" and HubState.credits == 0, "cabinet refuses to start when broke")
	HubState.change("credits", keep, "test")
	hub.close_panel()
	await t.frames(1)

	var pit: HubInteractable = m.get("prize_it")
	t.check(pit != null, "prize counter interactable exists")
	pit.trigger()
	await t.frames(2)
	t.check(hub.is_panel_open(), "prize counter opens a panel")
	hub.close_panel()
	await t.frames(1)
	var cit: HubInteractable = m.get("claw_it")
	t.check(cit != null, "claw machine interactable exists")
	cit.trigger()
	await t.frames(2)
	t.check(hub.is_panel_open(), "claw machine opens a panel")
	hub.close_panel()
	var jit: HubInteractable = m.get("jukebox_it")
	t.check(jit != null, "jukebox interactable exists")
	jit.trigger()
	await t.frames(1)
	t.check(not hub.is_panel_open(), "panels closed after arcade tests")
