extends Node
## Tyler 12/16: a crate-only exit lifts ONLY the crate to base storage. The
## pilot stays in the raid with the rest of the cargo still at risk, and the
## lifted crate stays safe if the pilot dies afterwards.
## Run headless:  godot --headless --path . res://tests/crate_lift_test.tscn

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


func _run() -> void:
	print("== Crate lift test ==")
	GameState.save_path = "user://crate_lift_test_save.json"
	LootVault.save_path = "user://crate_lift_test_loot.json"
	GameState.new_game()
	GameState.deploying_junk = false
	GameState.extracts = 99
	LootVault.vault.clear()
	LootVault.overflow.clear()
	LootVault.run_reset()
	LootVault.save_game()

	# Tyler 12/16 (2): every raid on every map has an Outer Yard crate lift.
	for map_id in ["rustfield", "smelter_row"]:
		var every := true
		for runs in 20:
			var ids := ExitPlan.active_ids(map_id, runs)
			var has := false
			for e in MapDB.extracts(map_id):
				if ExitPlan.is_crate_lift(e) and String(e.get("zone", "outer")) != "red" and ids.has(String(e["id"])):
					has = true
			if not has:
				every = false
		check(every, "%s: 20 of 20 raids roll an Outer Yard crate lift" % map_id)
		var cl := ExitPlan.crate_line(map_id)
		check(cl.begins_with("Crate lift: ") and cl.contains(" m from the drop") and cl.contains("Red Yard: "), "%s briefing: %s" % [map_id, cl])
		check(ExitPlan.briefing_line(map_id).contains("Crate lift: "), "%s map card / Intel Table line names the crate lift" % map_id)

	var w: DeployWorld = DeployWorldScript.new()
	w.set_meta("exits", ["town_beacon", "cargo_chute"])
	add_child(w)
	await _frames(10)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	if w.events:
		w.events.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.safe_timer = 0.0
	var chute: ExtractPoint = null
	for p in w.extract_points:
		if p.kind == "crate" and p.zone != "red":
			chute = p
	check(chute != null and chute.is_locked(), "a crate-only chute is built and starts locked")
	var red_lift := false
	for p in w.extract_points:
		if p.kind == "crate" and p.zone == "red" and p.mode == "fixed":
			red_lift = true
	check(red_lift, "the Red Yard has a fixed crate lift too")
	if chute != null:
		check(chute._label.text.contains("CRATE LIFT") and chute._label.text.contains("BRING A LOCKED CRATE"), "beacon sign reads CRATE LIFT even without a crate (%s)" % chute._label.text.replace("\n", " / "))
		check(chute._beam.visible, "the beacon beam is up without a crate")
		var on_map := w.minimap._extracts().filter(func(e: Dictionary) -> bool: return String(e.get("kind", "")) == "crate")
		check(on_map.size() >= 2, "crate lifts are on the minimap / tactical map with kind 'crate' (%d)" % on_map.size())
		check(not w.raid_clock.schedule.any(func(e: Dictionary) -> bool: return e["point"] == chute), "the raid clock never closes the crate lift")
	if chute == null:
		_finish()
		return

	# Cargo: one part and some scrap, plus a carried locked crate.
	w.player.cargo_parts.append("scrap_rifle")  # bare ids are padded to instances
	w.player.cargo_scrap = 37
	var lc := LockedCrate.create(2)
	w.add_child(lc)
	lc.attach_to(w.player, 1.5)
	w.player.carried_crate = lc
	var clock0: float = w.raid_clock.remaining

	# Walk onto the pad: the chute opens and the crate hold starts, not the pilot's.
	w.player.global_position = chute.global_position + Vector3(0, 0.4, 0)
	w.player.velocity = Vector3.ZERO
	await _frames(12)
	check(chute.is_open() and chute.crate_hold > 0.0 and w.extract_timer == 0.0, "on the pad with a crate: crate lift runs, pilot extract hold does not (crate %.2fs, pilot %.2fs)" % [chute.crate_hold, w.extract_timer])
	check(w.player.prompt_text.contains("stay in the raid"), "the pad says you stay in the raid (%s)" % w.player.prompt_text)

	# Finish the hold.
	ExitPlan.on_pad(w, chute, w.hold_seconds + 0.1)
	await _frames(3)
	check(not w.run_over, "a crate-only lift keeps the run going (run_over false)")
	check(is_instance_valid(w.player) and w.player.is_inside_tree() and w.player.controls_enabled, "the pilot is still in the yard with controls")
	check(w.player.carried_crate == null and w.crates_lifted == 1, "the crate is no longer carried")
	check(LootVault.vault.size() == 1 and int(LootVault.vault[0]["tier"]) == 2, "the crate is in base storage (vault %s)" % str(LootVault.vault))
	check(LootVault.run_crates.is_empty(), "it is banked now, not left on the run haul")
	check(w.player.cargo_parts.size() == 1 and w.player.cargo_scrap == 37, "other cargo stays in cargo (still at risk)")
	check(w.raid_clock.running and not w.raid_clock.is_expired and w.raid_clock.remaining <= clock0, "the raid clock keeps running")
	check(chute.is_locked() and chute.crate_hold == 0.0, "the chute seals again, ready for the next crate")
	await _frames(10)
	check(w.extract_timer == 0.0 and not w.run_over, "standing on the sealed chute without a crate doesn't extract you")
	check(lc.get_parent() == w and not lc.is_in_group(LockedCrate.GROUP), "the crate rides the beam up and can't be picked up again")

	# Saved right away.
	LootVault.vault.clear()
	LootVault.load_game()
	check(LootVault.vault.size() == 1, "the lifted crate is in the saved vault file")

	# Drop a crate ([G]) next to the pad and walk off: it lifts on its own.
	var lc2 := LockedCrate.create(3)
	w.add_child(lc2)
	lc2.drop_at(w, chute.global_position + Vector3(chute.radius + 2.5, 0, 0))
	w.player.global_position = chute.global_position + Vector3(40, 0.4, 0)
	var hold0 := w.hold_seconds
	w.hold_seconds = 0.3
	await _frames(45)
	w.hold_seconds = hold0
	check(not w.run_over and LootVault.vault.size() == 2 and not lc2.is_in_group(LockedCrate.GROUP), "a crate dropped on the pad lifts by itself (vault %d)" % LootVault.vault.size())
	check(w.crates_lifted == 2 and w.player.cargo_scrap == 37, "still in the raid, cargo untouched")

	# Death afterwards: the crate stays safe, the cargo is lost.
	w.end_run(false)
	await _frames(3)
	check(w.run_over, "the pilot dies later")
	# Debrief: the lift shows on both death and extract debriefs, and on LAST RUN.
	var dd := RunEndScreen.collect(w, false, [], 0, [], "outer", "Outer Yard")
	var de := RunEndScreen.collect(w, true, [], 0, [], "outer", "Outer Yard")
	var want := "Crates lifted to base mid-raid: 2 (%s, %s)" % [lc.display_name, lc2.display_name]
	check(RunEndScreen.lifted_line(dd) == want, "death debrief lists the lifted crate (%s)" % RunEndScreen.lifted_line(dd))
	check(RunEndScreen.lifted_line(de) == want, "extract debrief lists the lifted crate")
	check(not (dd["crates"] as Array).has(lc.display_name), "the lifted crate isn't counted in the haul lost")
	check(GameState.last_report.contains(want), "LAST RUN report mentions it (%s)" % GameState.last_report)
	await get_tree().create_timer(RunEndScreen.OPEN_DELAY + 0.3).timeout
	var scr := w.find_child("RunEndScreen", true, false)
	var shown := false
	if scr:
		for l in scr.find_children("*", "Label", true, false):
			if (l as Label).text.contains(want):
				shown = true
	check(shown, "the debrief screen shows the line")
	check(LootVault.vault.size() == 2 and int(LootVault.vault[0]["tier"]) == 2, "the lifted crates are still in storage after the death")
	LootVault.vault.clear()
	LootVault.load_game()
	check(LootVault.vault.size() == 2, "and still in the saved vault file")
	_finish()


func _finish() -> void:
	SafeSave.remove_all(GameState.save_path)
	SafeSave.remove_all(LootVault.save_path)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
