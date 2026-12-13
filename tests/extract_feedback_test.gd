extends Node
## C28 (improvements N4): extraction feedback. Holding an extract fills a
## ring around the reticle and on the beacon pad; stepping off flashes
## EXTRACTION INTERRUPTED (no more silent reset); a called Red Yard lift
## keeps a timer chip in the top-right stack while inbound and open.
## Run headless:  godot --headless --path . res://tests/extract_feedback_test.tscn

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


func _teleport(w: DeployWorld, pos: Vector3) -> void:
	w.player.global_position = pos + Vector3(0, 0.4, 0)
	w.player.velocity = Vector3.ZERO
	await _frames(3)
	await get_tree().process_frame
	await get_tree().process_frame


func _run() -> void:
	print("== Extract feedback test (C28) ==")
	GameState.save_path = "user://extract_feedback_test_save.json"
	GameState.new_game()
	GameState.deploying_junk = false
	GameState.extracts = 99
	GameState.deploy_map = "rustfield"
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(10)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	if w.events:
		w.events.process_mode = Node.PROCESS_MODE_DISABLED
	if w.raid_clock:
		w.raid_clock.running = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.hold_seconds = 3.0
	var fb := w.hud.get_node_or_null("ExtractFeedback") as ExtractFeedback
	check(fb != null, "feedback widget added to the HUD")
	if fb == null:
		_finish()
		return
	var outer: ExtractPoint = null
	var lift: ExtractPoint = null
	for p in w.extract_points:
		if p.zone != "red" and p.is_open() and outer == null:
			outer = p
		if p.mode == "call_in" and lift == null:
			lift = p
	check(outer != null and lift != null, "map has an open beacon and a call-in lift")
	check(outer.get_node_or_null("HoldRing") != null and outer.get_node_or_null("HoldTrack") != null, "beacon pad has a hold ring and its track")

	# Hold: ring fills on the HUD and on the pad.
	await _teleport(w, outer.global_position)
	await get_tree().create_timer(1.2).timeout
	check(w.extract_timer > 0.0 and fb.progress > 0.1 and fb.progress < 1.0, "holding fills the HUD ring (%.2f)" % fb.progress)
	check(outer.hold_progress > 0.1 and outer.get_node("HoldRing").visible, "the pad ring fills too (%.2f)" % outer.hold_progress)
	check(w.hud.center_text.begins_with("EXTRACTING"), "EXTRACTING countdown still in the centre")

	# Step off: interrupted, loudly.
	await _teleport(w, outer.global_position + Vector3(outer.radius + 6.0, 0, 0))
	await get_tree().process_frame
	check(w.extract_timer == 0.0, "hold resets off the pad")
	check(fb.interrupts == 1, "interruption counted")
	check(fb.interrupt_text.begins_with("EXTRACTION INTERRUPTED") and fb.interrupt_text.contains("back on the pad"), "warning says why (%s)" % fb.interrupt_text.replace("\n", " / "))
	check((fb.get_node("InterruptLabel") as Label).visible, "warning shown on screen")
	check(outer.hold_progress > 0.0 and outer._ring_col != ExtractFeedback.C_PAD_HOLD, "pad ring flashes the lost progress in red/amber")
	await get_tree().create_timer(ExtractFeedback.FLASH_TIME + 0.4).timeout
	check(not (fb.get_node("InterruptLabel") as Label).visible and outer.hold_progress == 0.0, "warning and pad ring clear after the flash")
	check(fb.interrupts == 1, "no repeat warnings while off the pad")

	# Lift chip: stays up while a called lift is inbound and open.
	check(fb.lift_text == "", "no lift chip before any call")
	lift.call_in(w.player)
	await get_tree().process_frame
	await get_tree().process_frame
	check(fb.lift_text.begins_with("LIFT INBOUND") and fb.lift_text.contains(lift.display_name), "lift chip while inbound (%s)" % fb.lift_text)
	var chip := w.hud.top_right_box.get_node_or_null("LiftChip") as Control
	check(chip != null and chip.visible, "chip sits in the top-right stack")
	await get_tree().create_timer(8.0).timeout  # longer than a log line lives
	check(chip.visible and fb.lift_text.begins_with("LIFT INBOUND"), "chip stays on screen")
	lift.tick(lift.call_seconds + 0.1)
	await get_tree().process_frame
	await get_tree().process_frame
	check(fb.lift_text.begins_with("LIFT OPEN"), "chip turns to LIFT OPEN (%s)" % fb.lift_text)
	lift.tick(lift.open_seconds + 0.1)
	await get_tree().process_frame
	await get_tree().process_frame
	check(fb.lift_text == "" and not chip.visible, "chip gone once the lift leaves")

	# Extraction completes: the widget steps aside (the debrief owns the end).
	await _teleport(w, outer.global_position)
	await get_tree().create_timer(w.hold_seconds + 1.0).timeout
	check(w.run_over, "extracted")
	await get_tree().process_frame
	check(fb.progress == 0.0 and not (fb.get_node("InterruptLabel") as Label).visible and fb.interrupts == 1, "no ring and no INTERRUPTED after the run ends")
	_finish()


func _finish() -> void:
	SafeSave.remove_all(GameState.save_path)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
