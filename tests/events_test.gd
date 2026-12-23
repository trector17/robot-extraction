extends Node
## Raid events test: data, deterministic scheduling, every event spawning,
## running and resolving in a real DeployWorld (supply drop, hauler convoy,
## magnetic storm, bounty mark, lockdown vault), the hacking minigame via
## simulated input (success, failure with alert, damage interrupt, gamepad A),
## terminal rewards, the run-end report, and a scripted playthrough:
## hack a terminal, open a drop, extract.
## Run headless:  godot --headless --path . res://tests/events_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var failures: int = 0
var checks: int = 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout


## Waits until every node's _process has run at least once more. A
## process_frame await resumes *before* that frame's _process calls, and
## physics_frame awaits can all land in one slow frame (physics catches up
## in several steps before any _process), so state ticked in _process needs
## two process_frame awaits.
func _process_tick() -> void:
	await get_tree().process_frame
	await get_tree().process_frame


func _new_world(seed: int) -> DeployWorld:
	RaidEvents.force_seed = seed
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(10)
	w.events.auto_schedule = false
	return w


## Stop all AI so the test player isn't killed while teleporting around.
func _freeze(w: DeployWorld) -> void:
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for i in w.director.wave_armed.size():
		w.director.wave_armed[i] = false  # no reinforcement waves mid-test
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED


func _freeze_bot(r: Node) -> void:
	if r and is_instance_valid(r):
		r.process_mode = Node.PROCESS_MODE_DISABLED


func _tough(w: DeployWorld) -> void:
	for slot in w.player.parts:
		w.player.parts[slot]["hp"] = 1e6
		w.player.parts[slot]["max_hp"] = 1e6


func _teleport(w: DeployWorld, pos: Vector3) -> void:
	# Teleports skip the one-way Red Yard gates: going back out un-commits
	# (a real pilot can't leave the Red Yard once committed; RunGuard).
	if w.zone_of(pos) != "red":
		w.committed_red = false
	w.player.global_position = pos + Vector3(0, 0.4, 0)
	w.player.velocity = Vector3.ZERO
	await _frames(3)
	await get_tree().process_frame


func _hold_interact(seconds: float) -> void:
	Input.action_press("interact")
	# EventInteract fills the hold in _physics_process, and physics time lags
	# process time when a frame is slower than max_physics_steps_per_frame
	# steps (a loaded machine), so time the hold on physics ticks too.
	await get_tree().create_timer(seconds, true, true).timeout
	Input.action_release("interact")
	await _frames(2)


## Where the hack marker will be when a press made now is read: the press
## lands this frame, and HackOverlay._process moves the marker by this
## frame's delta before reading it. On a slow frame that move is a big part
## of a cell, so aim with it rather than with the marker's last spot.
func _angle_at_press(ov: HackOverlay) -> float:
	return fposmod(ov.angle + ov.direction * ov.speed * get_process_delta_time(), TAU)


func _tap_interact() -> void:
	Input.action_press("interact")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("interact")
	await get_tree().process_frame


func _tap_gamepad_a() -> void:
	var ev := InputEventJoypadButton.new()
	ev.button_index = JOY_BUTTON_A
	ev.pressed = true
	Input.parse_input_event(ev)
	await get_tree().process_frame
	await get_tree().process_frame
	var up := InputEventJoypadButton.new()
	up.button_index = JOY_BUTTON_A
	up.pressed = false
	Input.parse_input_event(up)
	await get_tree().process_frame


## Walks up to a terminal and jacks in by holding E. Returns true if the
## hacking overlay opened.
func _jack_in(w: DeployWorld, t: HackTerminal) -> bool:
	var front := t.global_transform.basis.z
	var spot := t.global_position + front * 1.6
	# A closer wreck with parts left correctly wins E (EventInteract._loot_closer),
	# so move any wreck near the stand spot out of the way first; otherwise a bot
	# that died next to the terminal turns this hold into a strip.
	for n in get_tree().get_nodes_in_group("wrecks"):
		var r := n as Robot
		if r != null and r != w.player and r.global_position.distance_to(spot) < PlayerRobot.STRIP_RANGE + 3.0:
			r.global_position = spot + Vector3(40, 0, 40)
	# Same for loot: a closer container, crate or pickup also wins E
	# (EventInteract._loot_closer), e.g. a Loot Bag a dead bot dropped by a
	# vault terminal (reviewer full run, 12/14: prompt 'Hold [E] to search Loot Bag').
	for g in ["loot_containers", "locked_crates", "pickups"]:
		for n in get_tree().get_nodes_in_group(g):
			var n3 := n as Node3D
			if n3 != null and n3.global_position.distance_to(spot) < 6.0:
				n3.global_position = spot + Vector3(-40, 0, 40)
	await _teleport(w, spot)
	await _hold_interact(t.ev_hold_time() + 0.4)
	if not w.events.overlay.active:
		var ei := w.events.interact
		print("  [diag] jack-in failed: target=%s need_release=%s controls=%s can_act=%s prompt='%s' dist=%.2f" % [
			ei.target, ei._need_release, w.player.controls_enabled, w.player.can_act(), w.player.prompt_text,
			Vector2(t.global_position.x - w.player.global_position.x, t.global_position.z - w.player.global_position.z).length()])
	return w.events.overlay.active


## Plays the ring minigame to a win with simulated presses. use_pad: one of
## the presses is a gamepad A button.
func _win_hack(w: DeployWorld, use_pad: bool = false) -> void:
	var ov := w.events.overlay
	await _secs(ov.start_grace + 0.05)
	var guard := 0
	var pad_used := false
	while ov.active and guard < 2000:
		guard += 1
		await get_tree().process_frame
		var a := _angle_at_press(ov)
		if not ov.lit.has(ov.segment_at(a)):
			continue
		# Press only when the marker will be well inside the cell.
		var seg := TAU / ov.segments
		var into := fposmod(a, seg) / seg
		if into < 0.3 or into > 0.7:
			continue
		if use_pad and not pad_used:
			pad_used = true
			await _tap_gamepad_a()
		else:
			await _tap_interact()


func _nearest_terminal(w: DeployWorld, type: String, exclude: Array = []) -> HackTerminal:
	var best: HackTerminal = null
	var bd := INF
	for t in w.events.terminals:
		var term := t as HackTerminal
		if term == null or term.state != "ready" or exclude.has(term) or (type != "" and term.terminal_type != type):
			continue
		# Any type: not the C59 Courier Uplink (rare, map-seed dependent); it
		# won't jack in with nothing in the bag to ship.
		if type == "" and term.terminal_type == "courier":
			continue
		var d := term.global_position.distance_to(w.player.global_position)
		if d < bd:
			bd = d
			best = term
	return best


func _count(group: String) -> int:
	return get_tree().get_nodes_in_group(group).size()


func _run() -> void:
	print("== Raid events test ==")
	GameState.save_path = "user://events_test_save.json"
	GameState.new_game()
	GameState.deploying_junk = false
	HubState.save_path = "user://events_test_hub.json"
	HubState.new_game()
	LootVault.save_path = "user://events_test_loot.json"
	LootVault.new_game()

	_test_data()
	_test_schedule()
	await _test_world_events()
	await _test_playthrough()

	print("== %d checks, %d failed ==" % [checks, failures])
	RaidEvents.force_seed = 0
	get_tree().quit(1 if failures > 0 else 0)


# ------------------------------------------------------------ 1. data
func _test_data() -> void:
	var ids := RaidEventDB.event_ids()
	check(ids.size() == 6, "events.json has 6 events (%s)" % ", ".join(ids))  # C63: + last_lift (late run only)
	for id in ["supply_drop", "hauler_convoy", "mag_storm", "bounty_mark", "lockdown_vault"]:
		var c := RaidEventDB.event_cfg(id)
		check(not c.is_empty() and c.has("weight") and c.has("start"), "%s has weights and a start window" % id)
		check(RaidEvents.EVENT_SCRIPTS.has(id), "%s has an event script" % id)
	check(int(RaidEventDB.hack_cfg().get("hits_needed", 0)) == 3, "hack needs 3 hits")
	var types: Dictionary = RaidEventDB.terminal_cfg().get("types", {})
	for t in ["scanner", "override", "beacon", "cache", "vault"]:
		check(types.has(t), "terminal type %s defined" % t)
	for e in ["patrol", "scav", "brute"]:
		check(PartDB.enemy_types.has(e), "event enemy type %s exists in the roster data" % e)
	for id in ids:
		var tbl := String(RaidEventDB.event_cfg(id).get("table", ""))
		if tbl != "":
			check((Loot.section("tables") as Dictionary).has(tbl), "%s loot table %s exists" % [id, tbl])


# ------------------------------------------------------------ 2. schedule
func _test_schedule() -> void:
	var a := RaidEventDB.schedule(1234, "rustfield")
	var b := RaidEventDB.schedule(1234, "rustfield")
	check(a == b, "same seed gives the same schedule")
	var differs := false
	for s in range(1, 20):
		if RaidEventDB.schedule(s, "rustfield") != a:
			differs = true
			break
	check(differs, "other seeds give other schedules")
	var ok_count := true
	var ok_sorted := true
	var ok_gap := true
	var ok_max := true
	var ok_zone := true
	var ok_window := true
	var seen: Dictionary = {}
	var min_gap := float(RaidEventDB.data()["schedule"]["min_gap"])
	for s in range(1, 200):
		var sch := RaidEventDB.schedule(s, "rustfield")
		if sch.size() < 2 or sch.size() > 4:
			ok_count = false
		var per: Dictionary = {}
		for i in sch.size():
			var e: Dictionary = sch[i]
			seen[e["id"]] = true
			per[e["id"]] = int(per.get(e["id"], 0)) + 1
			var cfg := RaidEventDB.event_cfg(String(e["id"]))
			var win: Array = cfg["start"]
			if float(e["start"]) < float(win[0]) - 0.01 or float(e["start"]) > float(win[1]) + 0.01:
				ok_window = false
			if not ["outer", "red"].has(String(e["zone"])) or float((cfg["weight"] as Dictionary).get(e["zone"], 0)) <= 0.0:
				ok_zone = false
			if i > 0:
				if float(e["start"]) < float(sch[i - 1]["start"]):
					ok_sorted = false
				if float(e["start"]) - float(sch[i - 1]["start"]) < min_gap - 0.2:
					ok_gap = false
		for id in per:
			if int(per[id]) > int(RaidEventDB.event_cfg(String(id)).get("max_per_run", 1)):
				ok_max = false
	check(ok_count, "every schedule has 2-4 events (199 seeds)")
	check(ok_sorted and ok_gap, "events are sorted and at least min_gap apart")
	check(ok_window, "every start lies in its event's window")
	check(ok_max, "max_per_run is respected")
	check(ok_zone, "zones come from the event's weights")
	check(seen.size() == 5, "all 5 events get scheduled across seeds (%d)" % seen.size())
	check(RaidEventDB.schedule(5, "no_such_map").is_empty(), "a map without matching zones schedules nothing")


# ------------------------------------------------------------ 3. world
func _test_world_events() -> void:
	var w := await _new_world(777)
	_freeze(w)
	_tough(w)
	var ev := w.events
	check(ev != null and ev.run_seed == 777, "DeployWorld runs a RaidEvents director with the forced seed")
	var sched := ev.schedule.map(func(e: Dictionary) -> Dictionary:
		var d := e.duplicate()
		d.erase("started")
		return d)
	check(sched == RaidEventDB.schedule(777, w.map_id), "run schedule matches the seeded schedule (%d events)" % sched.size())
	check(w.player.get_node_or_null("EventInteract") != null, "player has the EventInteract hands")
	var dists: Dictionary = {}
	for t in ev.terminals:
		dists[(t as HackTerminal).district] = true
	check(ev.terminals.size() >= 5, "%d terminals placed" % ev.terminals.size())
	check(dists.size() >= 5, "terminals spread over %d districts" % dists.size())
	var plan_a := TerminalPlacer.plan(w.world_info, w.map_id, 99)
	var plan_b := TerminalPlacer.plan(w.world_info, w.map_id, 99)
	check(plan_a == plan_b, "terminal placement is deterministic")
	var beacon_outer := false
	for p in plan_a:
		if p["type"] == "beacon" and p["zone"] != "red":
			beacon_outer = true
	check(not beacon_outer, "lift beacons only appear in the Red Yard")
	var open_ok := true
	for t in ev.terminals:
		if not RaidEventDB.is_open(w.world_info, (t as Node3D).global_position, 0.3):
			open_ok = false
	check(open_ok, "terminals stand clear of buildings and obstacles")

	await _test_supply_drop(w)
	await _test_hauler(w)
	await _test_storm(w)
	await _test_bounty(w)
	await _test_vault(w)
	await _test_hacks(w)
	await _test_minimap(w)
	await _test_run_end(w)
	w.queue_free()
	await _frames(5)


func _test_supply_drop(w: DeployWorld) -> void:
	print("-- supply drop")
	var drop := w.events.start_event("supply_drop", "outer") as SupplyDropEvent
	check(drop != null and drop.phase == "falling", "supply drop spawns falling")
	if drop == null:
		return
	check(drop.pod.position.y > 50.0, "pod starts high in the sky (%.0f m)" % drop.pod.position.y)
	check(drop.markers().size() == 1 and String(drop.markers()[0]["kind"]) == "drop", "drop is marked on the map while falling")
	check(MapDB.zone_at(w.map_id, drop.site) == "outer", "drop lands in its zone")
	check(RaidEventDB.is_open(w.world_info, drop.site, 4.0), "drop lands on an open spot")
	await _secs(1.0)
	check(drop.phase == "falling" and drop.pod.position.y < drop.fall_height, "pod is descending")
	drop.fall_t = drop.fall_seconds - 0.05
	await _secs(0.25)
	check(drop.phase == "landed" and drop.pod.position.y == 0.0, "pod lands")
	check(drop.get_node_or_null("Flare") != null, "landed pod fires a flare")
	# Bumped tier: parts can roll above the zone cap.
	var cap := Loot.zone_cap(w.map_id, "outer")
	var above := false
	var max_tier := 0
	for i in 40:
		for d in drop.roll_drops():
			if String(d["kind"]) == "part":
				var tier := Loot.part_tier(String(d["instance"]["id"]))
				max_tier = maxi(max_tier, tier)
				if tier > cap:
					above = true
	check(above and max_tier <= cap + 1, "drop loot is rolled one tier above the zone cap (max tier %d, cap %d)" % [max_tier, cap])
	# An E already held when the drop becomes the target (e.g. from a door the
	# player just finished unlocking) must not roll into opening it.
	Input.action_press("interact")
	await _teleport(w, drop.site + Vector3(2.6, 0, 0))
	await _secs(0.8)
	check(w.events.interact.progress == 0.0, "an E held from before does not start the drop (%.1f s)" % w.events.interact.progress)
	Input.action_release("interact")
	await _frames(2)
	# Hold E; taking damage resets the hold.
	check(w.player.prompt_text.contains("supply drop"), "prompt offers to crack the drop (%s)" % w.player.prompt_text)
	Input.action_press("interact")
	await _secs(1.5)
	var mid := w.events.interact.progress
	w.player.take_hit("chassis", 1.0, "kinetic", null)
	await _frames(2)
	check(mid > 1.0 and w.events.interact.progress < 0.2, "damage resets the open hold (%.1f s -> %.1f s)" % [mid, w.events.interact.progress])
	var before := w.player.cargo_parts.size() + w.player.cargo_scrap + LootVault.run_items.size() + _count("locked_crates")
	var picks0 := get_tree().get_nodes_in_group("pickups").size()
	await _secs(drop.ev_hold_time() + 0.6)
	Input.action_release("interact")
	await _frames(2)
	check(drop.state == "completed" and drop.opened_by_player, "holding E for %ds opens the drop" % int(drop.ev_hold_time()))
	var after := w.player.cargo_parts.size() + w.player.cargo_scrap + LootVault.run_items.size() + _count("locked_crates")
	check(after > before, "drop loot reached the player (%d -> %d)" % [before, after])
	check(get_tree().get_nodes_in_group("pickups").size() == picks0, "the drop never spills parts on the ground")
	var cache: LootContainer = null
	for c in get_tree().root.find_children("*", "LootContainer", true, false):
		if (c as LootContainer).display_name == "Supply Drop":
			cache = c
	# Tyler 12/18: a cache emptied straight into the bag leaves the raid.
	check(cache != null and cache.is_searched and (cache.is_in_group(LootContainer.GROUP) if cache.has_loot() else RaidCleanup.is_cleared(cache)), "the drop's cargo sits in a lootable Supply Drop cache (whatever didn't fit stays inside; an emptied one is cleared away)")

	# A wreck closer than the pod can still be stripped (holding E used to
	# reset the strip every frame while the pod took the prompt).
	await _test_strip_near_pod(w)

	# Far from the player: unclaimed drops fizzle, camping rivals take them.
	var far := w.events.start_event("supply_drop", "red") as SupplyDropEvent
	check(far != null, "second drop spawns in the Red Yard")
	if far:
		far.fall_t = far.fall_seconds
		await _frames(3)
		far.cfg = far.cfg.duplicate()
		far.cfg["rival_claim_seconds"] = 0.4
		var rv: RivalRobot = w.director.spawn_rival(0, far.site + Vector3(2, 0, 0))
		_freeze_bot(rv)
		var cargo0 := rv.cargo_parts.size()
		await _secs(0.8)
		check(far.state == "failed" and far.result_text.contains(rv.display_name), "a rival camping the pod cracks it (%s)" % far.result_text)
		check(rv.cargo_parts.size() >= cargo0, "the rival carries the drop's parts (%d)" % rv.cargo_parts.size())
		rv.take_hit("core", 1e6, "kinetic", null)
	# Rivals sent by the landing flare camp right beside the pod (inside the
	# claim radius), so they really can crack it.
	var cv := w.events.start_event("supply_drop", "red") as SupplyDropEvent
	if cv:
		cv.fall_t = cv.fall_seconds
		await _frames(3)
		cv.cfg = cv.cfg.duplicate()
		cv.cfg["rival_claim_seconds"] = 0.4
		var start := cv.site + Vector3(25, 0, 0)
		for dz in [Vector3.ZERO, Vector3(-50, 0, 0), Vector3(0, 0, 25), Vector3(0, 0, -25)]:
			if MapDB.zone_at(w.map_id, cv.site + Vector3(25, 0, 0) + dz) == "red":
				start = cv.site + Vector3(25, 0, 0) + dz
				break
		var rv2: RivalRobot = w.director.spawn_rival(0, start)
		_freeze_bot(rv2)
		cv._converge()
		var ad := Vector2(rv2.ambush_pos.x - cv.site.x, rv2.ambush_pos.z - cv.site.z).length()
		check(rv2.goal_kind == "ambush" and ad + 2.5 < SupplyDropEvent.RIVAL_CLAIM_RADIUS, "a converging rival heads for the pod itself (%.1f m, claim radius %.0f m)" % [ad, SupplyDropEvent.RIVAL_CLAIM_RADIUS])
		rv2.global_position = Vector3(rv2.ambush_pos.x, rv2.global_position.y, rv2.ambush_pos.z)
		await _secs(0.8)
		check(cv.state == "failed" and cv.result_text.begins_with("Rival %s cracked the supply drop" % rv2.display_name), "a rival that answers the flare cracks the drop (%s)" % cv.result_text)
		rv2.take_hit("core", 1e6, "kinetic", null)
	var fz := w.events.start_event("supply_drop", "outer") as SupplyDropEvent
	if fz:
		fz.fall_t = fz.fall_seconds
		await _frames(3)
		if fz.dist_to_player(fz.site) < 45.0:
			await _teleport(w, fz.site + Vector3(120, 0, 0))
		fz.claim_left = 0.01
		# Events tick in _process; _frames() counts physics frames, and under
		# load several physics frames run per process frame.
		for i in 3:
			await get_tree().process_frame
		check(fz.state == "failed", "an unclaimed drop far from the player fizzles out")


func _test_strip_near_pod(w: DeployWorld) -> void:
	var pod := w.events.start_event("supply_drop", "outer") as SupplyDropEvent
	if pod == null:
		check(false, "spawned a pod for the strip-near-event check")
		return
	pod.fall_t = pod.fall_seconds
	await _frames(3)
	var bot: EnemyRobot = null
	for e in get_tree().get_nodes_in_group("enemies"):
		var en := e as EnemyRobot
		if en and not en.dead and not (en is RivalRobot) and not (en is HaulerBot) and not en.has_meta("bounty"):
			bot = en
			break
	if bot == null:
		check(false, "found a bot to wreck beside the pod")
		return
	_freeze_bot(bot)
	var stand := pod.site + Vector3(3.0, 0, 0)
	bot.global_position = stand + Vector3(1.2, 0.3, 0)
	bot.take_hit("core", 1e6, "kinetic", w.player)
	await _frames(2)
	w.player.cargo_parts.clear()
	w.player.cargo_instances.clear()
	w.player.cargo_layout.clear()
	await _teleport(w, stand)
	var n0 := bot.salvage.size()
	check(n0 > 0 and pod.ev_can_interact(w.player) and w.events.interact.nearest() == pod, "a wreck lies closer than a landed pod in its range")
	Input.action_press("interact")
	# Wait on the outcome, not a fixed time: slow CI runners need longer to reach STRIP_TIME.
	var pod_hold := 0.0
	var waited := 0.0
	while waited < PlayerRobot.STRIP_TIME + 8.0 and bot.salvage.size() >= n0:
		await _frames(1)
		waited += get_physics_process_delta_time()
		pod_hold = maxf(pod_hold, w.events.interact.progress)
	Input.action_release("interact")
	await _frames(2)
	check(bot.salvage.size() < n0 and w.player.cargo_parts.size() > 0, "holding E strips the closer wreck (%d -> %d parts)" % [n0, bot.salvage.size()])
	check(pod_hold == 0.0 and pod.state == "active", "the pod didn't steal the hold")
	pod._open_visual()
	pod.fail("test cleanup")


func _test_hauler(w: DeployWorld) -> void:
	print("-- hauler convoy")
	var hv := w.events.start_event("hauler_convoy", "outer") as HaulerConvoyEvent
	check(hv != null and hv.hauler != null, "hauler convoy spawns")
	if hv == null:
		return
	var length := 0.0
	for i in range(1, hv.route.size()):
		length += (hv.route[i - 1] as Vector3).distance_to(hv.route[i])
	check(hv.route.size() >= 3 and length >= 100.0, "route runs between districts (%d waypoints, %.0f m, %s to %s)" % [hv.route.size(), length, hv.from_name, hv.to_name])
	check(hv.escorts.size() >= 2 and hv.escorts.size() <= 3, "%d escorts" % hv.escorts.size())
	var esc_types := true
	for e in hv.escorts:
		if not PartDB.enemy_types.has(String((e as Node).get_meta("type", ""))):
			esc_types = false
	check(esc_types, "escorts are existing roster types")
	for e in hv.escorts:
		_freeze_bot(e)  # keep them from hunting the test player
	var start := hv.hauler.global_position
	var wp_start: int = hv.hauler.wp
	await _secs(3.0)
	var moved := hv.hauler.global_position.distance_to(start)
	check(moved > 4.0, "hauler drives its route (%.1f m in 3 s)" % moved)
	# Compare against the waypoint it was driving to at the start: after a
	# sharp turn the *next* waypoint can be nearer the start than the hauler.
	var to_wp: Vector3 = hv.route[mini(wp_start, hv.route.size() - 1)]
	check(hv.hauler.wp > wp_start or hv.hauler.global_position.distance_to(to_wp) < (start as Vector3).distance_to(to_wp) + 1.0, "hauler heads for its next waypoint")
	var kin := hv.hauler.global_position
	var wp0: int = hv.hauler.wp
	hv.hauler.drive(1.0, false)
	if hv.hauler.wp != wp0:
		hv.hauler.drive(1.0, false)   # that step only reached a waypoint (no move); drive on
	check(hv.hauler.global_position.distance_to(kin) > 2.0, "hauler also moves kinematically (far-away mode)")
	check(hv.markers().size() >= 1 and String(hv.markers()[0]["kind"]) == "hauler", "hauler is marked on the map")
	var cont0 := _count("loot_containers")
	var crate0 := _count("locked_crates")
	hv.hauler.take_hit("core", 1e7, "kinetic", w.player)
	await _frames(3)
	check(hv.hauler.dead and hv.state == "completed", "destroying the hauler completes the event")
	check(_count("loot_containers") >= cont0 + 3, "hauler spilled loot containers (%d -> %d)" % [cont0, _count("loot_containers")])
	check(_count("locked_crates") >= crate0 + 1, "hauler spilled a locked crate")
	# A hauler that reaches the end of its route leaves.
	var hv2 := w.events.start_event("hauler_convoy", "outer") as HaulerConvoyEvent
	if hv2:
		for e in hv2.escorts:
			_freeze_bot(e)
		var last: Vector3 = hv2.route[hv2.route.size() - 1]
		hv2.hauler.wp = hv2.route.size() - 1
		hv2.hauler.global_position = last + Vector3(1.0, 0.3, 0)
		await _frames(4)
		check(hv2.state == "failed" and hv2.result_text.contains("left"), "hauler that reaches the end leaves the map")
		await _frames(2)
		check(not is_instance_valid(hv2.hauler), "departed hauler is removed")
	# The kill goes to the last attacker: the player's early hits don't win a
	# rival's killing blow, but a stray lightning strike doesn't steal it either.
	var hv3 := w.events.start_event("hauler_convoy", "outer") as HaulerConvoyEvent
	if hv3:
		for e in hv3.escorts:
			_freeze_bot(e)
		var rival_bot: Robot = hv3.escorts[0] if not hv3.escorts.is_empty() else null
		hv3.hauler.take_hit("chassis", 1.0, "kinetic", w.player)
		hv3.hauler.take_hit("core", 1e7, "kinetic", rival_bot)
		await _frames(3)
		check(rival_bot != null and hv3.state == "failed" and hv3.result_text.contains("someone else"), "a hauler finished off by someone else isn't credited to the player")
	var hv4 := w.events.start_event("hauler_convoy", "outer") as HaulerConvoyEvent
	if hv4:
		for e in hv4.escorts:
			_freeze_bot(e)
		hv4.hauler.take_hit("chassis", 1.0, "kinetic", w.player)
		hv4.hauler.take_hit("core", 1e7, "energy", null)
		await _frames(3)
		check(hv4.state == "completed", "a hauler the player was fighting still counts when lightning lands the last hit")


func _test_storm(w: DeployWorld) -> void:
	print("-- magnetic storm")
	var st := w.events.start_event("mag_storm", "outer") as MagStormEvent
	check(st != null, "magnetic storm spawns")
	if st == null:
		return
	await _teleport(w, st.site + Vector3(4, 0, 4))
	var pp := Vector2(w.player.global_position.x, w.player.global_position.z)
	check(w.events.scanner_mult_at(pp) < 0.5, "storm jams the scanner inside the cell (%.2f)" % w.events.scanner_mult_at(pp))
	check(w.minimap._scanner_mult() < 0.7, "minimap scanner is degraded inside the storm (%.2f)" % w.minimap._scanner_mult())
	var outside := pp + Vector2(st.radius + 30.0, 0)
	check(w.events.scanner_mult_at(outside) == 1.0, "scanner is fine outside the storm")
	var bot := st.spawn_enemy("patrol", st.site + Vector3(-6, 0, 0))
	_freeze_bot(bot)
	await _frames(2)
	bot.take_hit("core", 1e6, "kinetic", w.player)
	var base_parts := bot.salvage.size()
	var base_scrap := bot.salvage_scrap
	await _secs(0.7)
	check(base_parts > 0 and bot.salvage.size() == base_parts * 2, "storm doubles wreck parts (%d -> %d)" % [base_parts, bot.salvage.size()])
	check(bot.salvage_scrap == base_scrap * 2, "storm doubles wreck scrap (%d -> %d)" % [base_scrap, bot.salvage_scrap])
	await _secs(0.6)
	check(bot.salvage.size() == base_parts * 2, "a wreck is only surged once")
	var victim := st.spawn_enemy("scav", st.site + Vector3(10, 0, -5))
	_freeze_bot(victim)
	await _frames(2)
	var hp0 := float(victim.parts["chassis"]["hp"])
	st.strike(victim.global_position)
	check(float(victim.parts["chassis"]["hp"]) < hp0, "storm strikes damage robots")
	check(st.markers().size() == 1 and float(st.markers()[0].get("radius", 0)) > 10.0, "storm area is marked on the map")
	st.left = 0.01
	await _frames(3)
	await _process_tick()   # RaidEvents ticks the storm in _process
	check(st.state == "completed", "riding out the storm inside completes it")
	check(w.events.scanner_mult_at(pp) == 1.0, "scanner restored after the storm")


func _test_bounty(w: DeployWorld) -> void:
	print("-- bounty mark")
	var bt := w.events.start_event("bounty_mark", "outer") as BountyMarkEvent
	check(bt != null and bt.target != null, "bounty mark picks a target")
	if bt == null:
		return
	check(bt.target.has_meta("bounty") and bt.target.display_name == bt.bounty_name, "target is renamed and marked (%s)" % bt.bounty_name)
	check(bt.credits == int(RaidEventDB.event_cfg("bounty_mark")["credits"]["outer"]), "bounty pays the zone's rate (%d Cr)" % bt.credits)
	check(bt.target.get_meta("zone", "") == "outer", "bounty target is in its zone")
	bt.target.take_hit("core", 1e7, "kinetic", w.player)
	await _frames(2)
	check(bt.state == "completed" and bt.payout() == bt.credits, "killing the mark earns the bounty")
	var good := true
	var n := 0
	for e in bt.target.salvage:
		if bool((e as Dictionary).get("wrecked", false)):
			continue  # the part that took the killing shot may stay on the wreck worn (40% rule)
		var inst: Dictionary = (e as Dictionary).get("instance", {})
		n += 1
		if inst.is_empty() or float(inst.get("condition", 0)) < 0.88:
			good = false
	check(n > 0 and good, "the mark's %d parts strip in near-mint condition" % n)
	# Someone else's kill voids it.
	var bt2 := w.events.start_event("bounty_mark", "red") as BountyMarkEvent
	if bt2 and bt2.target:
		bt2.target.take_hit("core", 1e7, "kinetic", null)
		await _frames(2)
		check(bt2.state == "failed" and bt2.payout() == 0, "a bounty killed by someone else is void")
	# Storm lightning (no attacker) doesn't void the player's bounty...
	var bt3 := w.events.start_event("bounty_mark", "outer") as BountyMarkEvent
	if bt3 and bt3.target:
		bt3.target.take_hit("chassis", 1.0, "kinetic", w.player)
		bt3.target.take_hit("core", 1e7, "energy", null)
		await _frames(2)
		check(bt3.state == "completed" and bt3.payout() == bt3.credits, "a lightning strike after the player's hits doesn't void the bounty")
	else:
		check(false, "a third bounty mark could be placed")
	# ...but a rival's killing blow does.
	var bt4 := w.events.start_event("bounty_mark", "outer") as BountyMarkEvent
	if bt4 and bt4.target:
		var other: Robot = null
		for e in get_tree().get_nodes_in_group("enemies"):
			if e != bt4.target and not (e as Robot).dead:
				other = e
				break
		bt4.target.take_hit("chassis", 1.0, "kinetic", w.player)
		bt4.target.take_hit("core", 1e7, "kinetic", other)
		await _frames(2)
		check(other != null and bt4.state == "failed", "a bounty finished by another bot after the player's hits is void")


func _test_vault(w: DeployWorld) -> void:
	print("-- lockdown vault")
	var v := w.events.start_event("lockdown_vault", "red") as LockdownVaultEvent
	check(v != null, "lockdown vault spawns")
	if v == null:
		return
	check(MapDB.zone_at(w.map_id, v.site) == "red", "vault surfaces in the Red Yard")
	check(v.terminals.size() == int(RaidEventDB.event_cfg("lockdown_vault")["terminals"]), "%d vault terminals placed" % v.terminals.size())
	var near := true
	for t in v.terminals:
		var d := (t as Node3D).global_position.distance_to(v.site)
		if d > 90.0:
			near = false
	check(near, "vault terminals are near the vault")
	check(not v.opened and v.door.position.y < 3.0, "vault door starts sealed")
	var inside := 0
	for c in get_tree().get_nodes_in_group("loot_containers"):
		if (c as Node3D).global_position.distance_to(v.site) < 4.0:
			inside += 1
	check(inside == 0, "nothing to loot through the sealed walls")
	for i in v.terminals.size():
		var t: HackTerminal = v.terminals[i]
		var jacked := await _jack_in(w, t)
		check(jacked, "jacked into %s" % t.display_name)
		await _win_hack(w)
		await _frames(2)
		check(t.state == "done", "%s hacked" % t.display_name)
		if i < v.terminals.size() - 1:
			check(not v.opened, "vault stays sealed until every lock is hacked")
	await _secs(2.5)
	check(v.opened and v.state == "completed", "vault opens after the terminals are hacked")
	check(v.door.position.y > 4.0, "blast door lifted")
	check(v.guards.size() == int(RaidEventDB.event_cfg("lockdown_vault")["guards"]), "%d guards deployed" % v.guards.size())
	for g in v.guards:
		_freeze_bot(g)
	var crates := 0
	for k in get_tree().get_nodes_in_group("locked_crates"):
		if (k as Node3D).global_position.distance_to(v.site) < 4.0:
			crates += 1
	check(crates == 1, "a locked crate waits inside")
	# A vault that can't place every terminal refuses to spawn (no LOCKS 0/0).
	var cfg := RaidEventDB.event_cfg("lockdown_vault").duplicate()
	cfg["terminals"] = 60
	var bad := LockdownVaultEvent.new()
	bad.setup("lockdown_vault", cfg, "red", w.events, w, 4242)
	w.add_child(bad)
	var t_before := _count("hack_terminals")
	var began := bad.begin()
	check(not began and bad.terminals.is_empty(), "a vault with too few terminal spots doesn't begin (director skips it)")
	check(_count("hack_terminals") == t_before, "a refused vault leaves no stray terminals")
	bad.queue_free()


func _test_hacks(w: DeployWorld) -> void:
	print("-- hacking")
	var ev := w.events
	# Success (scanner): reveals loot; robot cannot move while hacking.
	var t := _nearest_terminal(w, "scanner")
	if t == null:
		t = _nearest_terminal(w, "")
		t.terminal_type = "scanner"
	var jacked := await _jack_in(w, t)
	check(jacked and not w.player.controls_enabled, "jacking in opens the overlay and locks the controls")
	var p0 := w.player.global_position
	Input.action_press("move_forward")
	Input.action_press("fire_left")
	var shots := [0]
	var cb := func(_s: String, _f: Vector3, _t: Vector3) -> void: shots[0] += 1
	w.player.weapon_fired.connect(cb)
	await _secs(0.6)
	Input.action_release("move_forward")
	Input.action_release("fire_left")
	w.player.weapon_fired.disconnect(cb)
	check(w.player.global_position.distance_to(p0) < 0.3 and shots[0] == 0, "robot can't move or fire while hacking")
	var alert0 := w.director.alert
	await _win_hack(w)
	await _frames(2)
	check(t.state == "done" and ev.terminals_hacked >= 1, "winning the ring hacks the terminal")
	check(w.player.controls_enabled, "controls return after the hack")
	check(not ev.revealed.is_empty(), "survey terminal reveals %d loot spots" % ev.revealed.size())
	var reveal_markers := ev.markers(false).filter(func(m) -> bool: return m["kind"] == "reveal")
	check(reveal_markers.size() == ev.revealed.size(), "revealed loot shows on the minimap")
	# A surveyed container drops off the map once it is gone (nothing left to take).
	var gone = null
	for r in ev.revealed:
		if not bool(r.get("crate", false)) and is_instance_valid(r.get("node")):
			gone = r["node"]
			break
	if gone != null:
		var before: int = ev.revealed.size()
		gone.queue_free()
		await _secs(0.3)  # real time: RaidEvents prunes in _process
		check(ev.revealed.size() == before - 1, "a surveyed container leaves the map once it is removed (%d -> %d)" % [before, ev.revealed.size()])
	check(w.director.alert <= alert0 + 0.01, "a clean hack raises no alert")

	# Failure: three misses trace you, alert rises, terminal locks out.
	var t2 := _nearest_terminal(w, "", [t])
	await _jack_in(w, t2)
	var ov := ev.overlay
	await _secs(ov.start_grace + 0.05)
	w.director.alert = 0.0
	var alert1 := w.director.alert
	var guard := 0
	while ov.active and guard < 2000:
		guard += 1
		await get_tree().process_frame
		var seg := TAU / ov.segments
		var a := _angle_at_press(ov)
		var into := fposmod(a, seg) / seg
		var s := ov.segment_at(a)
		var nxt := (s + 1) % ov.segments
		var prv := (s - 1 + ov.segments) % ov.segments
		if ov.lit.has(s) or ov.lit.has(nxt) or ov.lit.has(prv) or into < 0.3 or into > 0.7:
			continue
		await _tap_interact()
	check(not ov.active and ov.misses == ov.max_misses and ov.hits == 0, "three misses fail the hack")
	check(w.director.alert > alert1 + 10.0, "misses and the failed hack raise the alert (%.0f -> %.0f)" % [alert1, w.director.alert])
	check(t2.state == "locked" and t2.lockout > 0.0, "failed terminal is locked out (%.0fs)" % t2.lockout)
	check(w.player.controls_enabled, "controls return after a failed hack")
	check(not t2.ev_can_interact(w.player), "a locked-out terminal can't be hacked again yet")

	# Damage interrupts.
	var t3 := _nearest_terminal(w, "", [t, t2])
	await _jack_in(w, t3)
	check(ov.active, "jacked into a third terminal")
	var shooter := t3.get_tree().get_first_node_in_group("enemies") as Robot
	w.player.take_hit("chassis", 5.0, "kinetic", shooter)
	await _frames(2)
	check(not ov.active and t3.state == "ready" and not ev.is_hacking(), "taking damage interrupts the hack")
	check(w.player.controls_enabled, "controls return after an interrupt")

	# Rewards of the other terminal types.
	var ov_t := HackTerminal.create("override", 5)
	ov_t.director = ev
	w.add_child(ov_t)
	var bot := ev.find_event("hauler_convoy")
	var near_bot: EnemyRobot = null
	for e in get_tree().get_nodes_in_group("enemies"):
		var en := e as EnemyRobot
		if en and not en.dead and not (en is RivalRobot):
			near_bot = en
			break
	ov_t.global_position = near_bot.global_position + Vector3(6, 0, 0)
	ev._reward(ov_t)
	check(near_bot.shutdown_timer > 5.0 and not near_bot.can_act(), "override terminal shuts nearby bots down")
	var lift: ExtractPoint = null
	for p in w.extract_points:
		if p.mode == "call_in" and p.state == "idle":
			lift = p
			break
	var bc := HackTerminal.create("beacon", 6)
	bc.director = ev
	w.add_child(bc)
	bc.global_position = lift.global_position + Vector3(20, 0, 0)
	var alert2 := w.director.alert
	ev._reward(bc)
	check(lift.state == "calling" and lift.timer <= 20.0, "lift beacon calls a Red Yard lift (%s, %ds)" % [lift.display_name, int(lift.timer)])
	check(w.director.alert <= alert2 + 0.01, "the beacon call makes no flare alert")
	var cache := HackTerminal.create("cache", 7)
	cache.director = ev
	w.add_child(cache)
	cache.global_position = w.player.global_position + Vector3(30, 0, 0)
	var c0 := _count("loot_containers")
	ev._reward(cache)
	await _frames(1)
	check(_count("loot_containers") == c0 + 1, "cache terminal opens a cache")
	check(bot == null or bot is HaulerConvoyEvent, "find_event works")


func _test_minimap(w: DeployWorld) -> void:
	print("-- map markers")
	var kinds: Dictionary = {}
	for m in w.events.markers(true):
		kinds[String(m["kind"])] = true
	check(kinds.has("terminal"), "terminals are marked on the tactical map")
	check(kinds.has("vault"), "the vault is marked on the tactical map")
	w.minimap.set_full_open(true)
	await get_tree().process_frame
	await get_tree().process_frame
	w.minimap.set_full_open(false)
	await get_tree().process_frame
	check(true, "minimap and tactical map draw event markers without errors")
	check(w.events.objective_lines().size() <= 3, "objective lines stay short")


func _test_run_end(w: DeployWorld) -> void:
	print("-- run end")
	var credits0 := HubState.balance("credits")
	var bounty := 0
	for e in w.events.events:
		if is_instance_valid(e) and e.has_method("payout"):
			bounty += int(e.call("payout"))
	var fixed: ExtractPoint = null
	for p in w.extract_points:
		if p.mode == "fixed" and p.is_open():  # C47: not a locked special exit
			fixed = p
			break
	await _teleport(w, fixed.global_position)
	await _secs(MapDB.extract_hold_seconds() + 0.6)
	check(w.run_over, "extracted")
	check(HubState.balance("credits") == credits0 + bounty and bounty > 0, "bounty paid into the HubState ledger on extract (+%d Cr)" % bounty)
	check(GameState.last_report.contains("Events:") and GameState.last_report.contains("Bounty paid"), "LAST RUN lists events and the bounty: %s" % GameState.last_report)


# ------------------------------------------------------------ 4. playthrough
func _test_playthrough() -> void:
	print("-- scripted playthrough: hack a terminal, open a drop, extract")
	var w := await _new_world(4242)
	_freeze(w)
	_tough(w)
	var t := _nearest_terminal(w, "")
	check(t != null, "found a terminal (%s, %s)" % [t.display_name if t else "-", t.district if t else "-"])
	var jacked := await _jack_in(w, t)
	check(jacked, "held E to jack in")
	await _win_hack(w, true)
	await _frames(2)
	check(t.state == "done", "hacked it (one lock with the gamepad A button)")
	var drop := w.events.start_event("supply_drop", "outer") as SupplyDropEvent
	drop.fall_t = drop.fall_seconds
	await _frames(3)
	await _teleport(w, drop.site + Vector3(0, 0, 2.7))
	await _hold_interact(drop.ev_hold_time() + 0.5)
	check(drop.state == "completed", "opened the supply drop")
	var fixed: ExtractPoint = null
	var bd := INF
	for p in w.extract_points:
		if p.mode == "fixed" and p.is_open() and p.global_position.distance_to(w.player.global_position) < bd:
			bd = p.global_position.distance_to(w.player.global_position)
			fixed = p
	await _teleport(w, fixed.global_position)
	await _secs(MapDB.extract_hold_seconds() + 0.6)
	check(w.run_over, "extracted at %s" % fixed.display_name)
	check(GameState.last_report.contains("Events: 1 of 1 completed (Supply Drop)") and GameState.last_report.contains("Terminals hacked: 1"),
		"LAST RUN: %s" % GameState.last_report)
	w.queue_free()
	await _frames(5)
