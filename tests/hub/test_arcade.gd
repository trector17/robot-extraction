extends RefCounted
## Neon Nook Arcade tests: game logic stepped deterministically, tickets,
## high scores, Credits per play, and the in-world cabinets (3D screen,
## coin slot, forwarded keys, ticket strip), prize shelf, claw and jukebox.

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
	await _test_in_world(t, hub, m)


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
	HubState.flags.erase("arcade_fame")
	var famt := int(ArcadeLogic.prize("fame")["amount"])
	var r2 := ArcadeLogic.redeem("fame")
	t.check(bool(r2["ok"]) and HubState.fame == fame + famt and ArcadeLogic.tickets() == 10, "prizes: 150 tickets -> %d Fame" % famt)
	HubState.flags["arcade_tickets"] = 160
	var r2b := ArcadeLogic.redeem("fame")
	t.check(not bool(r2b["ok"]) and HubState.fame == fame + famt and ArcadeLogic.tickets() == 160, "prizes: Fame poster capped at one a day")
	HubState.flags["arcade_fame"] = {"date": "2000-01-01", "n": 5}
	t.check(FameRank.arcade_fame_left() == 1, "prizes: the poster cap resets the next day")
	HubState.flags["arcade_tickets"] = 10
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


static func _key(code: int, pressed: bool) -> InputEventKey:
	var k := InputEventKey.new()
	k.keycode = code
	k.pressed = pressed
	return k


static func _test_in_world(t: Node, hub: Hub, m: Node3D) -> void:
	var cabs: Dictionary = m.get("cabinets")
	var nodes: Dictionary = m.get("cabinet_nodes")
	t.check(cabs.size() == 3 and nodes.size() == 3, "arcade has 3 playable cabinets")
	HubState.change("credits", 500, "test")
	for gid in ArcadeLogic.GAME_ORDER:
		var it: HubInteractable = cabs.get(gid)
		var cab: Node3D = nodes.get(gid)
		t.check(it != null and it.is_in_group("hub_interactable"), "cabinet interactable: %s" % gid)
		if it == null or cab == null:
			continue
		var zr: Rect2 = Hub.ZONES["arcade"]
		t.check(zr.has_point(Vector2(it.global_position.x, it.global_position.z)), "%s cabinet is inside the arcade zone" % gid)
		var vp: SubViewport = cab.get("viewport")
		var scr_mesh := cab.get_node_or_null("Screen") as MeshInstance3D
		t.check(vp != null and vp.size == Vector2i(640, 480) and scr_mesh != null and scr_mesh.material_override is ShaderMaterial, "%s: game renders on the cabinet's 3D screen (640x480 viewport)" % gid)
		it.trigger()
		await t.frames(2)
		t.check(hub.is_focused() and hub.focus_owner == m and not hub.is_panel_open(), "%s: walking up focuses the camera on the cabinet (no panel)" % gid)
		var scr: Control = cab.get("screen")
		t.check(String(scr.get("state")) == "attract", "%s: screen idles in attract mode" % gid)
		# Space alone does not start a paid game: the coin slot does.
		m.call("handle_key", _key(KEY_SPACE, true))
		t.check(String(scr.get("state")) == "attract", "%s: Space without a coin does not start" % gid)
		var cr := HubState.credits
		var coin: HubClickable = cab.get("coin_click")
		coin.click()
		t.check(String(scr.get("state")) == "play" and HubState.credits == cr - ArcadeLogic.PLAY_COST, "%s: clicking the coin slot pays %d Cr and starts" % [gid, ArcadeLogic.PLAY_COST])
		t.check(int(cab.get("coins_inserted")) == 1, "%s: a coin drops into the slot" % gid)
		coin.click()
		t.check(HubState.credits == cr - ArcadeLogic.PLAY_COST, "%s: no double charge while a game runs" % gid)
		# Keys forwarded from the module move the game and the stick.
		var used := bool(m.call("handle_key", _key(KEY_RIGHT, true)))
		t.check(used and (scr.call("move_input") as Vector2).x > 0.5, "%s: arrow key forwarded to the game" % gid)
		for i in 10:
			cab.call("step", 1.0 / 30.0)
		var stick: Node3D = cab.get("stick")
		t.check(absf(stick.rotation.z) > 0.1, "%s: the joystick tilts with the key" % gid)
		m.call("handle_key", _key(KEY_RIGHT, false))
		t.check((scr.call("move_input") as Vector2).x == 0.0, "%s: key release forwarded" % gid)
		if gid == "rivet":
			var g: RefCounted = scr.get("game")
			g.set("drones", [])
			var x0 := float((g.get("player") as Vector2).x)
			m.call("handle_key", _key(KEY_D, true))
			scr.call("tick", 0.2)
			m.call("handle_key", _key(KEY_D, false))
			t.check(float((g.get("player") as Vector2).x) > x0 + 5.0, "rivet: WASD steers the bot on the cabinet screen")
		else:
			var s0 := int(scr.call("score"))
			var g2: RefCounted = scr.get("game")
			if gid == "core":
				g2.set("angle", float(g2.get("zone_center")))
			else:
				var top: Vector2 = g2.call("top")
				g2.set("cur_x", top.x)
			m.call("handle_key", _key(KEY_SPACE, true))
			m.call("handle_key", _key(KEY_SPACE, false))
			cab.call("step", 1.0 / 60.0)
			t.check(int(scr.call("score")) > s0, "%s: Space forwarded and scores" % gid)
			var btns: Array = cab.get("buttons")
			t.check((btns[0] as Node3D).position.y < float((btns[0] as Node3D).get_meta("base_y")), "%s: the button presses down" % gid)
		# Play it out.
		var tk := ArcadeLogic.tickets()
		var guard := 0
		while String(scr.get("state")) == "play" and guard < 20000:
			if gid == "rivet":
				scr.set("hold_move", Vector2(1, 0.3) if (guard / 120) % 2 == 0 else Vector2(-1, -0.3))
			elif guard % 23 == 0:
				scr.call("action_pressed")
			scr.call("tick", 1.0 / 30.0)
			guard += 1
		scr.set("hold_move", Vector2.ZERO)
		t.check(String(scr.get("state")) == "over", "%s: game ends" % gid)
		var awarded := ArcadeLogic.tickets_for(gid, int(scr.get("last_score")))
		t.check(ArcadeLogic.tickets() == tk + awarded, "%s: tickets banked for score %d" % [gid, int(scr.get("last_score"))])
		# Ticket strip prints out of the slot and the LED counts it.
		var max_segs := 0
		var g3 := 0
		while String(cab.get("ticket_phase")) != "" and g3 < 2000:
			cab.call("step", 1.0 / 30.0)
			var strip: Node3D = cab.get("strip")
			max_segs = maxi(max_segs, strip.get_child_count())
			g3 += 1
		if awarded > 0:
			t.check(max_segs > 0, "%s: ticket strip printed (%d segments)" % [gid, max_segs])
			t.check(int(cab.get("tickets_counted")) == awarded and String((cab.get("ticket_led") as Label3D).text) == "%04d" % mini(awarded, 9999), "%s: ticket counter reads %d" % [gid, awarded])
		t.check(String(cab.get("ticket_phase")) == "", "%s: ticket printout finishes" % gid)
		var board: Label3D = (m.get("score_labels") as Dictionary).get(gid)
		t.check(board != null and board.text == String(m.call("scores_text", gid)), "%s: high-score board shows the table" % gid)
		hub.end_focus(0.0)
		await t.frames(1)
		t.check(not hub.is_focused() and not bool(cab.get("focused")), "%s: Esc / end_focus leaves the cabinet" % gid)

	# Walking away mid-game books the game as it stands.
	var cab2: Node3D = m.call("open_cabinet", "core")
	var scr2: Control = cab2.get("screen")
	cab2.call("insert_coin")
	t.check(String(scr2.get("state")) == "play", "core: second game started")
	hub.end_focus(0.0)
	await t.frames(1)
	t.check(String(scr2.get("state")) == "over", "leaving mid-game ends and books it")
	for i in 120:
		cab2.call("step", 1.0 / 30.0)

	# Broke player at a cabinet: the coin slot refuses.
	var keep := HubState.credits
	HubState.change("credits", -keep, "test")
	var cab3: Node3D = m.call("open_cabinet", "stacker")
	cab3.call("step", 1.0)
	var scr3: Control = cab3.get("screen")
	scr3.call("to_attract")
	m.call("handle_key", _key(KEY_ENTER, true))
	t.check(String(scr3.get("state")) == "attract" and HubState.credits == 0, "coin slot refuses when broke (Enter)")
	(cab3.get("coin_click") as HubClickable).click()
	t.check(String(scr3.get("state")) == "attract" and HubState.credits == 0, "coin slot refuses when broke (click)")
	HubState.change("credits", keep, "test")
	m.call("handle_key", _key(KEY_ENTER, true))
	t.check(String(scr3.get("state")) == "play" and HubState.credits == keep - ArcadeLogic.PLAY_COST, "Enter inserts a coin")
	hub.end_focus(0.0)
	await t.frames(1)

	# Prize counter: shelf of 3D prizes, click to redeem.
	var pit: HubInteractable = m.get("prize_it")
	t.check(pit != null, "prize counter interactable exists")
	pit.trigger()
	await t.frames(2)
	t.check(hub.is_focused() and not hub.is_panel_open(), "prize counter focuses the camera on the shelf")
	var prizes: Node3D = m.get("prizes")
	var pcl: Dictionary = prizes.get("clickables")
	t.check(pcl.size() == ArcadeLogic.PRIZES.size(), "every prize stands on the shelf (%d)" % pcl.size())
	HubState.flags["arcade_tickets"] = 30
	var items_before := ArcadeLogic.owned_items().size()
	(pcl["duck"] as HubClickable).click()
	t.check(ArcadeLogic.tickets() == 30 and ArcadeLogic.owned_items().size() == items_before, "prize click refused without enough tickets")
	HubState.flags["arcade_tickets"] = 140
	(pcl["duck"] as HubClickable).click()
	t.check(ArcadeLogic.tickets() == 100 and ArcadeLogic.owned_items().has("Rubber Rivet Duck"), "clicking the duck redeems 40 tickets")
	var clerk: Node3D = prizes.get("clerk")
	t.check(clerk.get_node_or_null("SpeechBubble") != null, "the clerk says something")
	var cr2 := HubState.credits
	(pcl["credits"] as HubClickable).click()
	t.check(HubState.credits == cr2 + 10 and ArcadeLogic.tickets() == 0, "clicking the coin stack redeems 10 Credits")
	var sign: Label3D = prizes.get("eater_led")
	t.check(sign.text.contains("0"), "the ticket machine's counter updates")
	hub.end_focus(0.0)
	await t.frames(1)

	# Claw machine end to end with seeded odds.
	var claw: Node3D = m.get("claw")
	var cit: HubInteractable = m.get("claw_it")
	t.check(cit != null and claw != null, "claw machine exists")
	cit.trigger()
	await t.frames(2)
	t.check(hub.is_focused() and hub.focus_owner == m and not hub.is_panel_open(), "claw focuses the camera on the glass box")
	var keep2 := HubState.credits
	HubState.change("credits", -keep2, "test")
	(claw.get("coin_click") as HubClickable).click()
	t.check(String(claw.get("state")) == "idle" and HubState.credits == 0, "claw coin slot refuses when broke")
	HubState.change("credits", keep2, "test")
	var won_any := false
	var lost_any := false
	var plush_won := ""
	# Pick one seed whose first roll wins and one that loses.
	var seeds: Array[int] = []
	var want_win := true
	for sv in range(1, 400):
		var pr := RandomNumberGenerator.new()
		pr.seed = sv
		if (pr.randf() < ArcadeLogic.CLAW_WIN_CHANCE) == want_win:
			seeds.append(sv)
			if not want_win:
				break
			want_win = false
	for seed_value in seeds:
		if won_any and lost_any:
			break
		# Predict the outcome from the same seed.
		var probe := RandomNumberGenerator.new()
		probe.seed = seed_value
		var expect_win := probe.randf() < ArcadeLogic.CLAW_WIN_CHANCE
		(claw.get("rng") as RandomNumberGenerator).seed = seed_value
		var c0 := HubState.credits
		(claw.get("coin_click") as HubClickable).click()
		t.check(String(claw.get("state")) == "ready" and HubState.credits == c0 - ArcadeLogic.CLAW_COST, "claw: coin pays %d Cr" % ArcadeLogic.CLAW_COST)
		var start_pos: Vector3 = claw.get("claw_pos")
		m.call("handle_key", _key(KEY_RIGHT, true))
		m.call("handle_key", _key(KEY_UP, true))
		for i in 20:
			claw.call("step", 1.0 / 30.0)
		m.call("handle_key", _key(KEY_RIGHT, false))
		m.call("handle_key", _key(KEY_UP, false))
		var moved: Vector3 = claw.get("claw_pos")
		t.check(moved.x > start_pos.x + 0.1 and moved.z < start_pos.z - 0.1, "claw: arrows steer the claw")
		m.call("handle_key", _key(KEY_SPACE, true))
		t.check(String(claw.get("state")) == "drop", "claw: Space drops")
		var g4 := 0
		var min_y := 9.0
		while String(claw.get("state")) != "idle" and g4 < 3000:
			claw.call("step", 1.0 / 30.0)
			min_y = minf(min_y, (claw.get("claw_pos") as Vector3).y)
			g4 += 1
		var log: Array = claw.get("phase_log")
		t.check(min_y < 1.5, "claw: descends into the pile (%.2f)" % min_y)
		var won := bool(claw.get("last_won"))
		t.check(won == expect_win, "claw: outcome follows the seeded odds (seed %d)" % seed_value)
		if won:
			won_any = true
			plush_won = String(claw.get("last_plush"))
			t.check(log.has("close") and log.has("carry") and log.has("release") and HubState.credits == c0 - ArcadeLogic.CLAW_COST + ArcadeLogic.CLAW_PAYOUT, "claw win: closes, carries to the chute, pays %d Cr" % ArcadeLogic.CLAW_PAYOUT)
			t.check(ArcadeLogic.owned_items().has(plush_won), "claw win: plush goes on your shelf (%s)" % plush_won)
		else:
			lost_any = true
			t.check(log.has("close") and log.has("lift") and log.has("return") and not log.has("carry") and HubState.credits == c0 - ArcadeLogic.CLAW_COST, "claw loss: closes, lifts, slips, no payout")
	t.check(won_any and lost_any, "claw: saw both a win and a slip")
	hub.end_focus(0.0)
	await t.frames(1)

	# Jukebox: click a song title.
	var jit: HubInteractable = m.get("jukebox_it")
	t.check(jit != null, "jukebox interactable exists")
	jit.trigger()
	await t.frames(2)
	t.check(hub.is_focused() and not hub.is_panel_open(), "jukebox focuses on its song list")
	var songs: Array = m.get("song_clicks")
	t.check(songs.size() == m.SONGS.size(), "jukebox lists every song")
	(songs[3] as HubClickable).click()
	t.check(int(m.get("juke_song")) == 3, "clicking a title plays it")
	var light: OmniLight3D = m.get("_juke_light")
	var col_a := light.light_color
	m.call("handle_key", _key(KEY_6, true))
	t.check(int(m.get("juke_song")) == 5 and not light.light_color.is_equal_approx(col_a), "number key picks a song and the lights change")
	hub.end_focus(0.0)
	await t.frames(1)
	t.check(not hub.is_focused() and not hub.is_panel_open(), "arcade tests leave no focus or panel open")
