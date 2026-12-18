extends Node
## Raid clock test (Tyler, 2026-12-13, decision D3). On both maps:
## the clock starts at total_seconds, Outer Yard extracts close one by one
## (warning first, then dark: can't be used, closed state everywhere),
## after the last one about 10 minutes remain and the Red Yard lifts still
## work, and at 0:00 the link is severed with the zone's death rule.
## Run headless:  godot --headless --path . res://tests/raid_clock_test.tscn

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


func _new_world(exits: Variant = null) -> DeployWorld:
	var w: DeployWorld = DeployWorldScript.new()
	if exits is Array:
		w.set_meta("exits", exits)  # C47: pin the live Outer Yard exits
	add_child(w)
	await _frames(10)
	return w


func _freeze(w: DeployWorld) -> void:
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	if w.events:
		w.events.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED


func _teleport(w: DeployWorld, pos: Vector3) -> void:
	w.player.global_position = pos + Vector3(0, 0.4, 0)
	w.player.velocity = Vector3.ZERO
	await _frames(3)
	await get_tree().process_frame
	await get_tree().process_frame


func _run() -> void:
	print("== Raid clock test ==")
	GameState.save_path = "user://raid_clock_test_save.json"
	GameState.new_game()
	GameState.deploying_junk = false

	check(RaidClock.fmt(1234.2) == "20:35" and RaidClock.fmt(45.0) == "0:45" and RaidClock.fmt(-3.0) == "0:00", "time format")

	for map_id in ["rustfield", "smelter_row"]:
		await _map_pass(map_id)

	# Maps without a raid_clock block run with no clock.
	var m := MapDB.get_map(MapDB.default_map())
	var saved: Variant = m["raid_clock"]
	m.erase("raid_clock")
	GameState.deploy_map = ""
	var w2 := await _new_world()
	check(w2.raid_clock == null and w2.hud.get_node_or_null("RaidClockWidget") == null, "no raid_clock config: no clock, no widget")
	m["raid_clock"] = saved
	w2.queue_free()
	await _frames(5)

	SafeSave.remove_all(GameState.save_path)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _map_pass(map_id: String) -> void:
	print("-- %s" % map_id)
	GameState.extracts = 99  # unlock every map
	GameState.deploy_map = map_id
	# C47: this pass walks the clock with plain beacons only (all of them);
	# exit_choice_test covers the rolled subsets and special exits.
	var plain: Array = []
	for e in MapDB.extracts(map_id):
		if String(e.get("zone", "")) != "red" and not ExitPlan.is_special(e):
			plain.append(String(e["id"]))
	var w := await _new_world(plain)
	_freeze(w)
	check(w.map_id == map_id, "%s: deployed" % map_id)
	var rc := w.raid_clock
	var cfg := MapDB.raid_clock(map_id)
	check(rc != null, "%s: raid clock built" % map_id)
	if rc == null:
		w.queue_free()
		await _frames(5)
		return
	check(w.hud.get_node_or_null("RaidClockWidget") != null, "%s: HUD timer widget added" % map_id)
	check(absf(rc.remaining - float(cfg["total_seconds"])) < 2.0, "%s: clock starts at %s" % [map_id, RaidClock.fmt(rc.remaining)])
	var outer: Array = []
	var red: Array = []
	for p in w.extract_points:
		if p.kind == "crate":
			continue  # crate lifts aren't pilot exits: never on the clock (Tyler 12/16)
		(red if p.zone == "red" else outer).append(p)
	check(rc.schedule.size() == outer.size() and outer.size() >= 2, "%s: every Outer Yard extract scheduled (%d)" % [map_id, rc.schedule.size()])
	check(red.size() >= 1, "%s: Red Yard has lifts" % map_id)
	for e in rc.schedule:
		check((e["point"] as ExtractPoint).zone != "red", "%s: %s is an Outer Yard extract" % [map_id, (e["point"] as ExtractPoint).display_name])
	var ats: Array = rc.schedule.map(func(e: Dictionary) -> float: return float(e["at"]))
	check(ats[0] > ats[ats.size() - 1], "%s: closures are staggered (%s)" % [map_id, str(ats)])
	check(absf(rc.outer_offline_at() - 600.0) < 1.0, "%s: Outer Yard goes dark with 10:00 left" % map_id)

	var warned: Array = []
	var closed: Array = []
	var offline := [false]
	var expired := [false]
	rc.warning.connect(func(p: ExtractPoint, _s: float) -> void: warned.append(p))
	rc.extract_closed.connect(func(p: ExtractPoint, _n: int) -> void: closed.append(p))
	rc.outer_offline.connect(func() -> void: offline[0] = true)
	rc.expired.connect(func() -> void: expired[0] = true)

	# Wait next to the first beacon to close.
	var first: ExtractPoint = rc.schedule[0]["point"]
	await _teleport(w, first.global_position + Vector3(9, 0, 0))
	check(first.is_open() and first.closes_in < 0.0, "%s: %s open, no close warning yet" % [map_id, first.display_name])

	# Skip to 30 s before the first closure: warning raised.
	rc.advance(rc.remaining - float(rc.schedule[0]["at"]) - 30.0)
	await get_tree().process_frame
	check(warned.has(first), "%s: warning raised before %s closes" % [map_id, first.display_name])
	check(first.closes_in > 0.0 and first.closes_in <= 30.5 and first.is_open(), "%s: beacon still open while closing (%.1f s)" % [map_id, first.closes_in])
	check(first.status_text().contains("closes in"), "%s: status text shows the countdown" % map_id)
	check(w._objective_text().contains("closes in"), "%s: objective panel shows the closing countdown" % map_id)

	# Playtest 2, RAID-2: an extraction already under way when the beacon
	# closes is allowed to finish (the close waits for it).
	await _teleport(w, first.global_position)
	await get_tree().create_timer(0.8).timeout
	check(w.extract_timer > 0.0, "%s: extraction started on the closing beacon" % map_id)
	rc.advance(rc.remaining - float(rc.schedule[0]["at"]) + 0.2)
	await _frames(2)
	check(first.is_open() and not first.is_closed() and closed.is_empty(), "%s: close waits for the extraction under way" % map_id)
	# Raid-clock news that lands mid-extract is not lost (RAID-2): its
	# headline rides under the countdown, and the full banner shows once the
	# hold is broken.
	var other: ExtractPoint = rc.schedule[1]["point"]
	w._on_extract_closed(other, 2)
	await _frames(2)
	check(w.hud.center_text.begins_with("EXTRACTING") and w.hud.center_text.contains("%s CLOSED" % other.display_name.to_upper()), "%s: CLOSED shown under the extract countdown (%s)" % [map_id, w.hud.center_text.replace("\n", " / ")])
	w._last_closed = ""
	# Step off: the hold resets, and the beacon goes dark.
	await _teleport(w, first.global_position + Vector3(9, 0, 0))
	rc.advance(0.1)
	await _frames(2)
	await _teleport(w, first.global_position)
	check(w.hud.center_text.contains("CLOSED") and not w.hud.center_text.begins_with("EXTRACTING"), "%s: broken hold shows the CLOSED banner (%s)" % [map_id, w.hud.center_text.replace("\n", " / ")])
	check(w._held_banner.is_empty(), "%s: held banner shown once" % map_id)
	check(first.is_closed() and not first.is_open(), "%s: %s CLOSED" % [map_id, first.display_name])
	check(closed.size() == 1 and closed[0] == first, "%s: exactly one closure so far" % map_id)
	check(not first._beam.visible and first._label.text.contains("CLOSED"), "%s: beam off, label says CLOSED" % map_id)
	check(rc.outer_open_count() == outer.size() - 1, "%s: %d Outer Yard exits left" % [map_id, rc.outer_open_count()])
	await get_tree().create_timer(MapDB.extract_hold_seconds() * 1.3).timeout
	check(not w.run_over and w.extract_timer == 0.0, "%s: standing on a dark beacon does not extract" % map_id)
	first.call_in(w.player)
	check(first.is_closed(), "%s: call_in can't reopen a dark beacon" % map_id)
	var mm_states: Array = w.minimap._extracts().map(func(e: Dictionary) -> String: return String(e["state"]))
	check(mm_states.has("closed"), "%s: map shows the dark beacon (%s)" % [map_id, str(mm_states)])
	check(not w._objective_text().contains(first.display_name), "%s: nearest exit skips the dark beacon" % map_id)

	# Next one warns on the map, then everything closes in order.
	var second: ExtractPoint = rc.schedule[1]["point"]
	rc.advance(rc.remaining - float(rc.schedule[1]["at"]) - 20.0)
	await get_tree().process_frame
	mm_states = w.minimap._extracts().map(func(e: Dictionary) -> String: return String(e["state"]))
	check(mm_states.has("closing"), "%s: map marks %s as closing" % [map_id, second.display_name])
	rc.advance(rc.remaining - rc.outer_offline_at() + 0.5)
	await _frames(2)
	check(offline[0] and rc.outer_open_count() == 0, "%s: all Outer Yard extracts dark" % map_id)
	var last_out: ExtractPoint = rc.schedule[rc.schedule.size() - 1]["point"]
	check(w.hud.center_text.begins_with("OUTER YARD EXITS OFFLINE\n%s closed" % last_out.display_name), "%s: offline banner names the last beacon (%s)" % [map_id, w.hud.center_text.replace("\n", " / ")])
	check(closed.size() == outer.size(), "%s: closed one by one (%d signals)" % [map_id, closed.size()])
	var order_ok := true
	for i in closed.size():
		order_ok = order_ok and closed[i] == rc.schedule[i]["point"]
	check(order_ok, "%s: closure order follows the schedule" % map_id)
	check(rc.remaining > 590.0 and rc.remaining < 601.0, "%s: about 10 minutes left (%s)" % [map_id, RaidClock.fmt(rc.remaining)])
	for p in outer:
		check((p as ExtractPoint).is_closed(), "%s: %s dark" % [map_id, (p as ExtractPoint).display_name])
	for p in red:
		check(not (p as ExtractPoint).is_closed() and (p as ExtractPoint).state == "idle", "%s: %s still callable" % [map_id, (p as ExtractPoint).display_name])
	await _teleport(w, first.global_position + Vector3(10, 0, 0))
	check(w._objective_text().contains("Red Yard gate"), "%s: objective points the player to the Red Yard" % map_id)

	# A Red Yard lift still works after the Outer Yard goes dark.
	var lift: ExtractPoint = red[0]
	lift.call_in(w.player)
	check(lift.state == "calling", "%s: Red Yard lift can still be called" % map_id)
	check(w.hud.center_text.contains("link fails in"), "%s: lift call banner shows the link deadline (%s)" % [map_id, w.hud.center_text.replace("\n", " / ")])
	lift.tick(lift.call_seconds + 0.1)
	check(lift.is_open(), "%s: Red Yard lift opens" % map_id)

	# Playtest 2, RAID-1: a lift that can't arrive and be held before 0:00
	# can't be called, and the player is warned before and at the cutoff.
	var late: ExtractPoint = red[1]
	for p in red:  # the fastest lift sets the last call
		if p != lift and (p as ExtractPoint).call_seconds < late.call_seconds:
			late = p
	var last_call := [false]
	var grounded := [false]
	rc.last_call_warning.connect(func(_s: float) -> void: last_call[0] = true)
	rc.lifts_grounded.connect(func() -> void: grounded[0] = true)
	check(absf(rc.lift_need() - (late.call_seconds + w.hold_seconds + RaidClock.LIFT_MARGIN)) < 0.01, "%s: a lift needs %s from call to extract" % [map_id, RaidClock.fmt(rc.lift_need())])
	rc.advance(rc.remaining - rc.lift_need() - 20.0)
	await get_tree().process_frame
	check(last_call[0] and not grounded[0], "%s: last-call warning before the cutoff" % map_id)
	check(not late.too_late() and late.status_text().contains("call in"), "%s: lift still callable 20 s before the cutoff" % map_id)
	check(w.hud.get_node("RaidClockWidget") != null, "%s: widget present for last call" % map_id)
	rc.advance(25.0)
	await get_tree().process_frame
	check(grounded[0], "%s: lifts grounded at the cutoff (%s left)" % [map_id, RaidClock.fmt(rc.remaining)])
	check(late.too_late(), "%s: %s is too late to call" % [map_id, late.display_name])
	late.call_in(w.player)
	check(late.state == "idle", "%s: a late call is refused" % map_id)
	check(late._label.text.contains("TOO LATE") and late.status_text().contains("too late"), "%s: lift label and status say too late" % map_id)
	await _teleport(w, late.global_position)
	await _frames(3)
	# Multiple physics steps can clear the interaction text between rendered
	# frames. Read the prompt after DeployWorld._process, when the HUD does.
	await get_tree().process_frame
	await get_tree().process_frame
	check(late.state == "idle" and w.player.prompt_text.begins_with("Too late to call a lift"), "%s: standing on the pad explains why (%s)" % [map_id, w.player.prompt_text])
	var lates: Array = w.minimap._extracts().filter(func(e: Dictionary) -> bool: return e.get("late", false))
	check(lates.size() >= 1, "%s: map lists late lifts as TOO LATE" % map_id)
	check(lift.is_open() and not lift.too_late(), "%s: a lift already open still works" % map_id)
	await _teleport(w, first.global_position + Vector3(10, 0, 0))

	# Final warning and expiry: the link is severed (not extracted).
	if rc.remaining > 90.0:
		rc.advance(rc.remaining - 90.0)
	await get_tree().process_frame
	check(rc._final_warned, "%s: final warning fired" % map_id)
	var runs_before := GameState.runs
	await _teleport(w, first.global_position + Vector3(10, 0, 0))
	rc.advance(rc.remaining + 1.0)
	await _frames(2)
	check(expired[0] and rc.is_expired, "%s: clock expired" % map_id)
	check(w.run_over, "%s: run ended at 0:00" % map_id)
	check(GameState.runs == runs_before + 1 and GameState.last_report.begins_with("[Raid timer expired] LINK SEVERED"), "%s: counted as a sever, not an extract (LAST RUN says the timer expired)" % map_id)
	check(w.hud.center_text.begins_with("LINK SEVERED · RAID TIMER EXPIRED"), "%s: banner says the raid timer expired" % map_id)
	w.queue_free()
	await _frames(5)
