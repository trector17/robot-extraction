extends Node
## C63 late-run raid events test: the late schedule (data, determinism,
## windows, gaps, Last Lift only late), the Last Lift event in a real
## DeployWorld (spot by the Red Yard wall, inbound -> open -> gone for good,
## alert and guards on landing, boarding and extracting), the late Scrap
## Hauler's Wreck Lift, and raid-clock gating of event exits.
## Run headless:  godot --headless --path . res://tests/late_events_test.tscn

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
	await get_tree().process_frame
	await get_tree().process_frame


func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _run() -> void:
	print("== Late-run raid events test (C63) ==")
	GameState.save_path = "user://late_events_test_save.json"
	GameState.new_game()
	GameState.deploying_junk = false
	HubState.save_path = "user://late_events_test_hub.json"
	HubState.new_game()
	LootVault.save_path = "user://late_events_test_loot.json"
	LootVault.new_game()

	_test_schedule()
	await _test_world()

	print("== %d checks, %d failed ==" % [checks, failures])
	RaidEvents.force_seed = 0
	get_tree().quit(1 if failures > 0 else 0)


# ------------------------------------------------------------ schedule
func _test_schedule() -> void:
	print("-- late schedule")
	var lc: Dictionary = RaidEventDB.data()["schedule"].get("late", {})
	check(not lc.is_empty(), "events.json has a schedule.late block")
	var ll := RaidEventDB.event_cfg("last_lift")
	check(bool(ll.get("late_only", false)) and ll.has("late_start"), "last_lift is a late-only event")
	check(RaidEvents.EVENT_SCRIPTS.has("last_lift"), "last_lift has an event script")
	check(RaidEventDB.event_cfg("hauler_convoy").has("bonus_exit"), "the hauler has a bonus_exit block")
	var early_ok := true
	for s in range(1, 200):
		for e in RaidEventDB.schedule(s, "rustfield"):
			if String(e["id"]) == "last_lift":
				early_ok = false
	check(early_ok, "the early schedule never contains the Last Lift (199 seeds)")
	var e0 := RaidEventDB.schedule(1234, "rustfield")
	check(RaidEventDB.late_schedule(1234, "rustfield", e0) == RaidEventDB.late_schedule(1234, "rustfield", e0), "same seed gives the same late schedule")
	var cnt := RaidEventDB.range2(lc.get("count", [1, 2]), Vector2(1, 2))
	var ok_count := true
	var ok_window := true
	var ok_gap := true
	var ok_dupe := true
	var ok_cool := true
	var ok_index := true
	var seen: Dictionary = {}
	var lifts := 0
	var latest_early := 0.0
	var earliest_late := INF
	for s in range(1, 200):
		var early := RaidEventDB.schedule(s, "rustfield")
		for e in early:
			latest_early = maxf(latest_early, float(e["start"]))
		var late := RaidEventDB.late_schedule(s, "rustfield", early)
		if late.size() < 1 or late.size() > int(cnt.y):
			ok_count = false
		var ids: Dictionary = {}
		for i in late.size():
			var e: Dictionary = late[i]
			var id := String(e["id"])
			seen[id] = true
			if id == "last_lift":
				lifts += 1
			if ids.has(id):
				ok_dupe = false
			ids[id] = true
			earliest_late = minf(earliest_late, float(e["start"]))
			var win: Array = RaidEventDB.event_cfg(id)["late_start"]
			if float(e["start"]) < float(win[0]) - 0.01 or float(e["start"]) > float(win[1]) + 0.01:
				ok_window = false
			if i > 0 and float(e["start"]) - float(late[i - 1]["start"]) < float(lc.get("min_gap", 150)) - 0.2:
				ok_gap = false
			if int(e["index"]) != early.size() + i or not bool(e.get("late", false)):
				ok_index = false
			for x in early:
				if String(x["id"]) == id and float(e["start"]) < float(x["start"]) + float(RaidEventDB.event_cfg(id).get("cooldown", 0)) - 0.01:
					ok_cool = false
	check(ok_count, "every run gets 1-%d late events (199 seeds)" % int(cnt.y))
	check(ok_window, "every late start lies in its event's late_start window")
	check(ok_gap and ok_dupe, "late events are min_gap apart and never repeat an id")
	check(ok_cool, "a late event keeps its cooldown after the same event early")
	check(ok_index, "late slots are flagged late and indexed after the early schedule")
	check(earliest_late >= 600.0, "late events start in the late run (earliest %.0f s after link-in)" % earliest_late)
	check(lifts >= 60, "the Last Lift is common in the late run (%d of 199 runs)" % lifts)
	check(seen.size() >= 4, "several event kinds reach the late run (%s)" % ", ".join(seen.keys()))


# ------------------------------------------------------------ world
func _new_world(seed: int) -> DeployWorld:
	RaidEvents.force_seed = seed
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(10)
	w.events.auto_schedule = false
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for i in w.director.wave_armed.size():
		w.director.wave_armed[i] = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	for slot in w.player.parts:
		w.player.parts[slot]["hp"] = 1e6
		w.player.parts[slot]["max_hp"] = 1e6
	return w


func _teleport(w: DeployWorld, pos: Vector3) -> void:
	if w.zone_of(pos) != "red":
		w.committed_red = false
	w.player.global_position = pos + Vector3(0, 0.4, 0)
	w.player.velocity = Vector3.ZERO
	await _frames(3)


func _freeze_list(a: Array) -> void:
	for r in a:
		if is_instance_valid(r):
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED


func _test_world() -> void:
	var w := await _new_world(6363)
	var ev := w.events
	var expect := RaidEventDB.late_schedule(6363, w.map_id, RaidEventDB.schedule(6363, w.map_id))
	var got := ev.late_schedule.map(func(e: Dictionary) -> Dictionary:
		var d := e.duplicate()
		d.erase("started")
		return d)
	check(got == expect and not got.is_empty(), "the run carries its seeded late schedule (%d slots)" % got.size())

	print("-- late slot starts a late event")
	ev.late_schedule = [{"id": "supply_drop", "zone": "outer", "start": 5.0, "index": 50, "late": true, "started": false}]
	ev.elapsed = 4.0
	ev._tick_late_schedule()
	check(ev.find_event("supply_drop") == null, "a late slot waits for its start time")
	ev.elapsed = 6.0
	ev._tick_late_schedule()
	var drop := ev.find_event("supply_drop")
	check(drop != null and drop.late_run, "a due late slot starts its event, flagged late_run")
	ev.late_schedule = []

	print("-- Last Lift")
	var exits0 := w.extract_points.size()
	var alert0 := w.director.alert
	var ll := ev.start_event("last_lift", "outer", -1, true) as LastLiftEvent
	check(ll != null and ll.pad != null, "the Last Lift starts and opens an event exit")
	if ll == null:
		w.queue_free()
		return
	var wall_z := float((MapDB.zone(w.map_id, "red")["bounds"]["z"] as Array)[1])
	check(w.zone_of(ll.site) == "outer" and ll.site.z >= wall_z and ll.site.z <= wall_z + 90.0, "it lands in the Outer Yard by the Red Yard wall (%.0f m south of it)" % (ll.site.z - wall_z))
	check(w.extract_points.size() == exits0 + 1 and w.extract_points.has(ll.pad), "the lift is one of the run's exits")
	check(ll.pad.state == "calling" and ll.pad.zone == "outer", "it is inbound first (%s)" % ll.pad.status_text())
	check(ll.lander != null and ll.lander.position.y > 20.0, "the lander is still high up while inbound")
	check(ll.markers().size() == 1 and bool(ll.markers()[0]["pin"]), "pinned on the map")
	check(ll.objective().begins_with("LAST LIFT"), "objective line: %s" % ll.objective())
	ll.pad.timer = 0.05
	await _frames(4)
	_freeze_list(ll.guards)
	check(ll.pad.is_open() and ll.landed, "it lands and opens")
	check(ll.lander.position.y < 0.5, "the lander sits on the pad")
	check(w.director.alert >= alert0 + float(ll.cfg["alert_on_land"]) - 0.5, "landing is loud (alert %.0f -> %.0f)" % [alert0, w.director.alert])
	check(ll.guards.size() == int(ll.cfg["guards"]), "%d raiders drop on the pad" % ll.guards.size())
	ll.pad.timer = 0.05
	await _frames(4)
	check(ll.pad.is_closed() and ll.state == "failed", "it leaves for good when the time is up (%s)" % ll.result_text)
	await _teleport(w, ll.pad.global_position)
	await _frames(4)
	check(ll.pad.is_closed(), "a spent Last Lift can't be called again")

	print("-- late Scrap Hauler opens a Wreck Lift")
	var early_h := ev.start_event("hauler_convoy", "outer") as HaulerConvoyEvent
	if early_h:
		_freeze_list(early_h.escorts)
		check(not early_h.has_bonus_exit(), "an early hauler has no transponder")
		early_h.hauler.take_hit("core", 1e7, "kinetic", w.player)
		await _frames(3)
		check(early_h.wreck_exit == null, "killing an early hauler opens no exit")
	var late_h := ev.start_event("hauler_convoy", "outer", -1, true) as HaulerConvoyEvent
	check(late_h != null and late_h.has_bonus_exit(), "a late hauler carries a transponder")
	if late_h:
		_freeze_list(late_h.escorts)
		check(late_h.objective().contains("lift"), "its objective says so: %s" % late_h.objective())
		var n0 := w.extract_points.size()
		late_h.hauler.take_hit("core", 1e7, "kinetic", w.player)
		await _frames(3)
		var wx := late_h.wreck_exit
		check(wx != null and w.extract_points.size() == n0 + 1, "killing it calls a Wreck Lift")
		if wx:
			check(wx.state == "calling" and absf(wx.call_seconds - float(late_h.cfg["bonus_exit"]["inbound_seconds"])) < 0.01, "the Wreck Lift is inbound (%s)" % wx.status_text())
			check(wx.global_position.distance_to(late_h.site) < 12.0, "it lands by the wreck (%.1f m)" % wx.global_position.distance_to(late_h.site))

	print("-- raid clock gating")
	check(w.raid_clock != null, "the world has a raid clock")
	var keep := w.raid_clock.remaining
	w.raid_clock.remaining = 20.0
	check(not ev.exit_fits(30.0), "an exit that can't land and be held before 0:00 doesn't fit")
	check(ev.open_event_exit(w.player.global_position, "x", "X", 30.0, 60.0) == null, "so no event exit opens")
	check(ev.start_event("last_lift", "outer", -1, true) == null, "and the Last Lift is skipped")
	w.raid_clock.remaining = keep

	print("-- board the Last Lift and extract")
	var ll2 := ev.start_event("last_lift", "outer", -1, true) as LastLiftEvent
	check(ll2 != null, "a second Last Lift starts")
	if ll2:
		ll2.pad.timer = 0.05
		await _frames(4)
		_freeze_list(ll2.guards)
		await _teleport(w, ll2.pad.global_position)
		await _secs(minf(0.5, w.hold_seconds * 0.4))
		check(w.extract_timer > 0.0 and ll2.state == "active" and not ll2.boarded, "stepping onto the pad doesn't complete it yet (%s)" % ll2.state)
		await _teleport(w, ll2.pad.global_position + Vector3(ll2.pad.radius + 25.0, 0, 0))
		await _frames(3)
		check(ll2.state == "active" and not ll2.boarded and not w.run_over, "leaving before the hold finishes doesn't complete it (%s)" % ll2.state)
		await _teleport(w, ll2.pad.global_position)
		await _secs(w.hold_seconds + 0.8)
		check(ll2.state == "completed" and ll2.boarded, "boarding completes the event (%s)" % ll2.result_text)
		check(w.run_over, "extracted through the Last Lift")
		check(GameState.last_report.contains("Last Lift"), "LAST RUN lists it: %s" % GameState.last_report)
	w.queue_free()
	await _frames(5)
