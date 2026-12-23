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
	await _check_chip_fits(w, chip, "inbound")
	await get_tree().create_timer(8.0).timeout  # longer than a log line lives
	check(chip.visible and fb.lift_text.begins_with("LIFT INBOUND"), "chip stays on screen")
	lift.tick(lift.call_seconds + 0.1)
	await get_tree().process_frame
	await get_tree().process_frame
	check(fb.lift_text.begins_with("LIFT OPEN"), "chip turns to LIFT OPEN (%s)" % fb.lift_text)
	await _check_chip_fits(w, chip, "open")
	lift.tick(lift.open_seconds + 0.1)
	await get_tree().process_frame
	await get_tree().process_frame
	check(fb.lift_text == "" and not chip.visible, "chip gone once the lift leaves")

	# Hack chip: hack progress shows at the edge, not only as world text.
	var hp := ExtractPoint.new()
	hp.setup({"id": "test_hack", "name": "Test Gate", "zone": "outer", "mode": "fixed", "kind": "hack", "hack_seconds": 10, "pos": [900, 0, 900]}, 6.0)
	w.add_child(hp)
	w.extract_points.append(hp)
	await get_tree().process_frame
	check(fb.hack_text == "", "no hack chip before hacking")
	hp.hack_progress = 4.1
	hp.hack_tick_msec = Time.get_ticks_msec() + 5000  # as if hack_tick ran just now
	await get_tree().process_frame
	await get_tree().process_frame
	var hchip := w.hud.top_right_box.get_node_or_null("HackChip") as Control
	check(fb.hack_text == "HACKING Test Gate  41%", "hack chip text (%s)" % fb.hack_text)
	check(hchip != null and hchip.visible, "hack chip sits in the top-right stack")
	hp.hack_tick_msec = -100000  # released the key: progress is kept but nothing is being hacked
	await get_tree().process_frame
	await get_tree().process_frame
	check(hp.hack_progress > 0.0 and fb.hack_text == "" and not hchip.visible, "hack chip clears when the hack stops, though progress is kept")
	w.extract_points.erase(hp)
	hp.queue_free()

	# Extraction completes: the widget steps aside (the debrief owns the end).
	await _teleport(w, outer.global_position)
	await get_tree().create_timer(w.hold_seconds + 1.0).timeout
	check(w.run_over, "extracted")
	await get_tree().process_frame
	check(fb.progress == 0.0 and not (fb.get_node("InterruptLabel") as Label).visible and fb.interrupts == 1, "no ring and no INTERRUPTED after the run ends")
	_finish()


## Codex P2: a normal lift line is wider than the 414 px top-right box. The
## chip must wrap inside the box, not widen it and shove the objective and
## cargo lines off the right edge. Checked at 1280x720 (no stretch).
func _check_chip_fits(w: DeployWorld, chip: Control, what: String) -> void:
	var root := get_tree().root
	var old_mode := root.content_scale_mode
	var old_size := root.size
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.size = Vector2i(1280, 720)
	w.player.cargo_scrap = 999
	for i in 4:
		await get_tree().process_frame
	var box: Control = w.hud.top_right_box
	var vp: Rect2 = box.get_viewport_rect()
	check(vp.size.x <= 1281.0, "%s: viewport is 1280 wide (%.0f)" % [what, vp.size.x])
	check(chip.size.x <= box.custom_minimum_size.x + 0.5 and box.size.x <= box.custom_minimum_size.x + 0.5,
		"%s: chip %.0f px fits the %.0f px box (box %.0f)" % [what, chip.size.x, box.custom_minimum_size.x, box.size.x])
	var parts := {"objective": w.hud.objective_label, "cargo": w.hud.cargo_label, "lift chip": chip}
	for key: String in parts:
		var r: Rect2 = (parts[key] as Control).get_global_rect()
		check(r.position.x >= -0.5 and r.end.x <= vp.size.x + 0.5,
			"%s: %s on screen (%.0f..%.0f of %.0f)" % [what, key, r.position.x, r.end.x, vp.size.x])
	root.size = old_size
	root.content_scale_mode = old_mode
	await get_tree().process_frame


func _finish() -> void:
	SafeSave.remove_all(GameState.save_path)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
