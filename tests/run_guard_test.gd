extends Node
## Run integrity test (RunGuard, D7 / C4-C6):
##   - a run saves an in-run record; finishing it clears it
##   - quitting mid-run (pause menu confirm, window close) severs the link
##     under the zone's death rule and says so on LAST RUN
##   - a crash mid-run is settled on the next boot the same way
##   - stepping into a Red Yard gate mouth and backing out commits nothing
##     (no Red Yard XP bonus, no lock-in); once committed, Outer Yard beacons
##     refuse you and the gate can't be re-unsealed
##   - the gate warns about part loss before you commit
## Run headless:  godot --headless --path . res://tests/run_guard_test.tscn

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


func _new_world() -> DeployWorld:
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(10)
	_freeze(w)
	return w


func _freeze(w: DeployWorld) -> void:
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED


func _teleport(w: DeployWorld, pos: Vector3) -> void:
	w.player.global_position = pos + Vector3(0, 0.4, 0)
	w.player.velocity = Vector3.ZERO
	await _frames(3)
	await get_tree().process_frame
	await get_tree().process_frame


func _uids() -> Array:
	var out: Array = []
	for inst in GameState.inventory:
		out.append(String(inst["uid"]))
	out.sort()
	return out


func _fitted() -> int:
	var n := 0
	for slot in GameState.loadout:
		if String(GameState.loadout[slot]) != "":
			n += 1
	return n


func _saved_active_run() -> Dictionary:
	var f := FileAccess.open(GameState.save_path, FileAccess.READ)
	var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
	return (d as Dictionary).get("active_run", {}) if d is Dictionary else {}


func _sample_prompt(w: DeployWorld, needle: String) -> String:
	var txt := ""
	for _i in 20:
		await get_tree().physics_frame
		txt = w.player.prompt_text
		if txt.find(needle) >= 0:
			break
	return txt


func _run() -> void:
	print("== Run integrity test ==")
	GameState.save_path = "user://run_guard_test_save.json"
	var lv := get_node_or_null("/root/LootVault")
	if lv:
		lv.set("save_path", "user://run_guard_test_vault.json")
	GameState.new_game()
	GameState.deploying_junk = false
	if lv:
		lv.call("add_item", "recall_tag", -int(lv.call("item_count", "recall_tag")))  # zone tags only

	# 1. The run saves an in-run record
	var w := await _new_world()
	check(GameState.in_run() and String(GameState.active_run.get("map", "")) == w.map_id, "starting a run saves an in-run record")
	check(not _saved_active_run().is_empty(), "the record is on disk right away")
	check(PauseMenu.quit_warning().size() == 2 and String(PauseMenu.quit_warning()[0]) == RunGuard.QUIT_OUTER, "Outer Yard quit confirm: '%s' (RAID-12: wear in the title)" % RunGuard.QUIT_OUTER)

	# 2. C6: the gate warns about part loss before you commit
	var red_cfg := MapDB.zone(w.map_id, "red")
	var gate: Array = (red_cfg["gates"] as Array)[1]
	var gz := float(gate[1])
	var rg: RedGate = null
	for g in w.red_gates:
		if absf(g.gate_x - float(gate[0])) < 0.5:
			rg = g
	var tags := int(MapDB.death_rules(w.map_id, "red").get("recall_tags", 0))
	var risk := RunGuard.risk_line(w.map_id, "red")
	check(risk.begins_with("Death here: lose equipped parts") and (tags == 0 or risk.find("%d Recall Tag" % tags) >= 0), "risk line: '%s'" % risk)
	var sign_lbl: Label3D = null
	for c in rg.get_node("WarningSign").get_children():
		if c is Label3D:
			sign_lbl = c
	check(sign_lbl != null and sign_lbl.text.find("LOSE EQUIPPED PARTS") >= 0, "warning sign before the gate names the part loss")
	await _teleport(w, Vector3(float(gate[0]), 0, gz + 8))
	var p := await _sample_prompt(w, "Death here")
	check(p.find("ONE WAY") >= 0 and p.find("Death here: lose equipped parts") >= 0, "gate hold prompt names the part loss: '%s'" % p.replace("\n", " | "))

	# 3. C5: the gate mouth commits nothing; backing out is free
	rg.unseal()
	var tracker := RunTracker.find(w)
	await _teleport(w, Vector3(float(gate[0]), 0, gz - 1.5))
	check(w.zone_of(w.player.global_position) == "red", "(setup) the gate mouth is inside the Red Yard bounds")
	check(w.player_zone == "outer" and not w.committed_red, "standing in the gate mouth does not commit to the Red Yard")
	check(tracker == null or not tracker.visited_red, "no Red Yard XP bonus from the gate mouth")
	await _teleport(w, Vector3(float(gate[0]), 0, gz + 8))
	check(w.player_zone == "outer" and not w.committed_red and not bool(GameState.active_run.get("committed_red", false)), "backing out of the gate mouth leaves you uncommitted")
	rg.unseal()
	await _teleport(w, Vector3(float(gate[0]), 0, gz - 8))
	check(w.player_zone == "red" and w.committed_red, "fully past the shutter commits to the Red Yard")
	check(bool(GameState.active_run.get("committed_red", false)) and String(GameState.active_run.get("zone", "")) == "red", "the in-run record says Red Yard, committed")
	check(tracker == null or tracker.visited_red, "Red Yard XP bonus starts once committed")
	# Forced back over the line (glitch / tests): pushed back in, still red.
	await _teleport(w, Vector3(float(gate[0]), 0, gz + 6))
	check(w.player_zone == "red" and w.player.global_position.z < gz, "slipping back over the gate line puts you back in the Red Yard")
	# Outer Yard beacons refuse a committed pilot.
	var fixed: ExtractPoint = null
	for ep in w.extract_points:
		if ep.zone == "outer" and ep.mode == "fixed":
			fixed = ep
	w.one_way_red = false  # let the teleport stick so we can test the beacon guard alone
	w.player.global_position = fixed.global_position + Vector3(0, 0.4, 0)
	w.player_zone = "red"
	for _i in 3:
		w._update_extracts(MapDB.extract_hold_seconds())
	check(not w.run_over and w.extract_timer == 0.0, "a committed pilot can't extract from an Outer Yard beacon")
	w.one_way_red = true
	await _teleport(w, Vector3(float(gate[0]), 0, gz - 8))
	check(not rg.in_approach(w.player.global_position) and not rg.is_open, "the gate stays sealed for a committed pilot")

	# 4. D7: quit from the pause menu in the Red Yard = link severed
	var warn := PauseMenu.quit_warning()
	check(warn.size() == 2 and String(warn[0]) == "Quit = link severed: lose equipped parts", "Red Yard quit confirm: '%s'" % (warn[0] if warn.size() > 0 else ""))
	var stash := _uids()
	var fitted := _fitted()
	var runs_before := GameState.runs
	w.sever_on_quit()
	check(w.run_over and w.quit_severed, "quitting severs the link")
	check(stash.size() - _uids().size() == fitted - tags, "quit in the Red Yard lost %d of %d equipped parts (%d Recall Tag)" % [stash.size() - _uids().size(), fitted, tags])
	check(GameState.runs == runs_before + 1 and GameState.last_report.begins_with("[Quit mid-run] LINK SEVERED"), "LAST RUN says the pilot quit: '%s'" % GameState.last_report.left(70))
	check(not GameState.in_run() and _saved_active_run().is_empty(), "the in-run record is cleared")
	check(PauseMenu.quit_warning().is_empty(), "no quit confirm once the run is over")
	w.queue_free()
	await _frames(5)

	# 5. Window close (Alt-F4) mid-run in the Outer Yard = haul lost, parts kept
	GameState.new_game()
	stash = _uids()
	w = await _new_world()
	w.player.cargo_scrap = 40
	var scrap_before := GameState.scrap
	w.notification(NOTIFICATION_WM_CLOSE_REQUEST)
	check(w.run_over and w.quit_severed, "closing the window mid-run severs the link")
	check(_uids() == stash and GameState.scrap == scrap_before, "Outer Yard: equipped parts kept, haul not banked")
	check(GameState.last_report.find("[Game closed mid-run]") >= 0 and GameState.last_report.find("[Quit mid-run]") < 0, "LAST RUN says the game window was closed (playtest 2 RAID-10)")
	w.queue_free()
	await _frames(5)

	# 6. Crash in the Red Yard: settled on the next boot
	GameState.new_game()
	stash = _uids()
	fitted = _fitted()
	w = await _new_world()
	await _teleport(w, Vector3(float(gate[0]), 0, gz - 20))
	check(w.committed_red, "(setup) committed to the Red Yard")
	# "Crash": the world vanishes without ending the run.
	w.run_over = true
	w.queue_free()
	await _frames(5)
	check(bool(_saved_active_run().get("committed_red", false)), "the save still holds the unfinished Red Yard run")
	GameState.load_game()  # next boot
	check(GameState.in_run(), "boot finds the unfinished run")
	runs_before = GameState.runs
	check(GameState.settle_abandoned_run(), "boot settles it")
	check(stash.size() - _uids().size() == fitted - tags, "crash in the Red Yard lost %d of %d equipped parts" % [stash.size() - _uids().size(), fitted])
	check(GameState.runs == runs_before + 1 and GameState.last_report.begins_with("[Game closed mid-run] LINK SEVERED"), "LAST RUN explains: '%s'" % GameState.last_report.left(80))
	check(GameState.last_report.find("Red Yard") >= 0, "LAST RUN names the Red Yard rule")
	check(not GameState.in_run() and _saved_active_run().is_empty(), "settled once: record cleared")
	check(not GameState.settle_abandoned_run(), "a second boot settles nothing")

	# 7. Crash in the Outer Yard: parts kept (worn), belt lost
	GameState.new_game()
	stash = _uids()
	var belt_before := GadgetStock.belt_count()
	w = await _new_world()
	w.run_over = true
	w.queue_free()
	await _frames(5)
	GameState.load_game()
	check(GameState.settle_abandoned_run(), "Outer Yard crash settled on boot")
	check(_uids() == stash, "Outer Yard crash keeps equipped parts")
	check(GameState.last_report.find("lightly worn") >= 0, "Outer Yard crash: parts come home lightly worn: %s" % GameState.last_report)
	var crash_low := 1.0
	for ci in GameState.equipped_instances().values():
		if Workshop.is_upgradable(ci):
			crash_low = minf(crash_low, float(ci["condition"]))
	check(crash_low > 1.0 - GameState.WEAR_SEVERED + 0.01, "Outer Yard crash wears parts less than a combat death (lowest %.2f)" % crash_low)
	check(belt_before == 0 or GadgetStock.belt_count() == 0, "Outer Yard crash: gadget belt lost (%d before)" % belt_before)

	# 8. Junk run crash in the Red Yard costs nothing but the haul
	GameState.new_game()
	stash = _uids()
	GameState.deploying_junk = true
	w = await _new_world()
	await _teleport(w, Vector3(float(gate[0]), 0, gz - 20))
	w.run_over = true
	w.queue_free()
	await _frames(5)
	GameState.deploying_junk = false
	GameState.load_game()
	check(GameState.settle_abandoned_run() and _uids() == stash, "junkyard bot crash in the Red Yard keeps the stash")

	# 9. Gate mouth (inside Red Yard bounds, not yet committed): dying or
	# quitting there follows the Outer Yard rule, same as the HUD, the quit
	# confirm and the crash record say.
	for how in ["death", "quit"]:
		GameState.new_game()
		stash = _uids()
		w = await _new_world()
		var mrg: RedGate = null
		for g in w.red_gates:
			if absf(g.gate_x - float(gate[0])) < 0.5:
				mrg = g
		mrg.unseal()
		await _teleport(w, Vector3(float(gate[0]), 0, gz - 1.5))
		check(w.zone_of(w.player.global_position) == "red" and w.player_zone == "outer" and not w.committed_red, "(setup) %s test: in the gate mouth, uncommitted" % how)
		check(w.run_zone(w.player.global_position) == "outer", "run_zone calls the gate mouth the Outer Yard")
		if how == "quit":
			check(PauseMenu.quit_warning().size() == 2 and String(PauseMenu.quit_warning()[0]) == RunGuard.QUIT_OUTER, "gate mouth quit confirm: Outer Yard title")
			w.sever_on_quit()
		else:
			w.player.take_hit("core", 9999.0, "kinetic", null)
			await _frames(3)
		check(w.run_over and _uids() == stash, "%s in the gate mouth keeps equipped parts (Outer Yard rule)" % how)
		check(GameState.last_report.find("badly worn") >= 0, "%s in the gate mouth: LAST RUN says parts came home worn" % how)
		w.queue_free()
		await _frames(5)

	# 10. After EXTRACTED the bot is out of the fight (playtest 2 NEWBIE-2:
	# it kept taking hits and showed "CHASSIS DESTROYED" under EXTRACTED).
	GameState.new_game()
	w = await _new_world()
	var beacon: ExtractPoint = null
	for ep in w.extract_points:
		if ep.zone == "outer" and ep.mode == "fixed" and ep.is_open():
			beacon = ep
	await _teleport(w, beacon.global_position)
	await _secs(w.hold_seconds + 0.6)
	check(w.run_over and GameState.last_report.begins_with("EXTRACTED"), "(setup) extracted from %s" % beacon.display_name)
	check(w.player.linked_out, "the extracted bot is linked out")
	var hp_before := float(w.player.parts["chassis"]["hp"])
	var shooter: Robot = null
	for e in get_tree().get_nodes_in_group("enemies"):
		shooter = e
		break
	w.player.take_hit("chassis", 1e6, "kinetic", shooter)
	w.player.take_hit("core", 1e6, "energy", shooter)
	await _frames(3)
	check(not w.player.dead and float(w.player.parts["chassis"]["hp"]) == hp_before, "hits after EXTRACTED do nothing (no CHASSIS DESTROYED)")
	var hit_layers := 0
	for a in w.player.hitboxes:
		hit_layers |= a.collision_layer
	check(hit_layers == 0 and w.player.collision_layer == 0, "the extracted bot has no hitboxes and blocks no shots")
	await _secs(0.5)
	check(not w.player.visible, "the lift beam takes the bot out of the yard")
	w.queue_free()
	await _frames(5)

	# 11. Gate-mouth limbo (playtest 2 RAID-3/RAID-5): the gate never seals
	# an uncommitted pilot in, and the map agrees with the run rules.
	GameState.new_game()
	w = await _new_world()
	var lrg: RedGate = null
	for g in w.red_gates:
		if absf(g.gate_x - float(gate[0])) < 0.5:
			lrg = g
	lrg.unseal()
	await _teleport(w, Vector3(float(gate[0]), 0, gz - 2.5))
	check(w.player_zone == "outer" and not w.committed_red, "(setup) in the gate mouth, uncommitted")
	lrg.open_timer = 0.05  # the gate's timer runs out while we wait here
	await _secs(1.0)
	check(lrg.is_open and not lrg.is_solid(), "the gate stays open while an uncommitted pilot is in its mouth")
	var lp := await _sample_prompt(w, "Gate held open")
	check(lp.find("Gate held open") >= 0, "the prompt says the gate is held open: '%s'" % lp)
	var pp := Vector2(w.player.global_position.x, w.player.global_position.z)
	check(w.minimap._player_zone(pp) == "outer", "minimap and full map call the gate mouth the Outer Yard")
	await _teleport(w, Vector3(float(gate[0]), 0, gz + 8))
	lrg.open_timer = 0.05
	await _secs(0.6)
	check(not lrg.is_open and w.player_zone == "outer" and not w.committed_red, "backing out: the gate seals in front of you, still uncommitted")
	lrg.unseal()
	await _teleport(w, Vector3(float(gate[0]), 0, gz - 8))
	pp = Vector2(w.player.global_position.x, w.player.global_position.z)
	check(w.committed_red and w.minimap._player_zone(pp) == "red", "once committed, the map says Red Yard")
	w.queue_free()
	await _frames(5)

	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
