extends Node
## C57 persistent wreck recovery test (scripts/deploy/wreck_recovery.gd):
##   - a Red Yard death leaves a wreck record in that map with the lost
##     equipped parts and some of the haul; the Recall-tagged part is not in it
##   - LAST RUN and the mech bay map card name it
##   - the next run in that map spawns it as a strippable wreck with a beacon,
##     marked on the map; the tagged slot is missing from the body
##   - what you strip and extract is banked; what's left stays, minus
##     scavengers, until it expires
##   - junkyard bot runs leave no wreck
##   - a crash (D7) leaves a wreck with the lost parts only
##   - a nemesis-stolen part is not in it; the records survive save/load
## Run headless:  godot --headless --path . res://tests/wreck_recovery_test.tscn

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


func _new_world() -> DeployWorld:
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(10)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	return w


func _teleport(w: DeployWorld, pos: Vector3) -> void:
	w.player.global_position = pos + Vector3(0, 0.4, 0)
	w.player.velocity = Vector3.ZERO
	await _frames(3)
	await get_tree().process_frame
	await get_tree().process_frame


func _enter_red(w: DeployWorld) -> void:
	var gate: Array = (MapDB.zone(w.map_id, "red")["gates"] as Array)[1]
	for g in w.red_gates:
		if absf(g.gate_x - float(gate[0])) < 0.5:
			g.unseal()
	await _teleport(w, Vector3(float(gate[0]), 0, float(gate[1]) - 20.0))


func _end(w: DeployWorld) -> void:
	w.queue_free()
	await _frames(5)


func _slots_in(rec: Dictionary) -> Array:
	return (rec.get("parts", []) as Array).map(func(e: Dictionary) -> String: return String(e.get("slot", "")))


func _run() -> void:
	print("== Wreck recovery test (C57) ==")
	GameState.save_path = "user://wreck_recovery_test_save.json"
	var lv := get_node_or_null("/root/LootVault")
	if lv:
		lv.set("save_path", "user://wreck_recovery_test_vault.json")
		lv.call("add_item", "recall_tag", -int(lv.call("item_count", "recall_tag")))  # zone tags only
	# Deterministic: keep everything that can go in the wreck.
	var cfg := WreckRecovery.cfg()
	cfg["equipped_keep_chance"] = 1.0
	cfg["haul_keep_chance"] = 1.0
	check(int(cfg["expires_after_runs"]) >= 1 and float(cfg["scrap_keep"]) > 0.0, "tuning loads from data/mechanics/wreck_recovery.json")
	GameState.new_game()
	GameState.deploying_junk = false
	check(GameState.lost_wrecks.is_empty(), "a new pilot has no wrecks")

	# 1. Red Yard death with a Recall Tag on the right arm and a haul
	check(GameState.toggle_recall("weapon_r") == "", "(setup) Recall Tag clipped to the right arm")
	var tagged_id := String(GameState.loadout["weapon_r"])
	var w := await _new_world()
	check(w.lost_wreck == null, "no wreck in a map you never lost a bot in")
	await _enter_red(w)
	check(w.committed_red, "(setup) committed to the Red Yard")
	var haul_id := String(PartDB.starter_loadout["weapon_l"])
	check(w.player.add_cargo(haul_id), "(setup) one part in the haul")
	w.player.cargo_scrap = 40
	var death_pos := w.player.global_position
	w.end_run(false)
	var rec := WreckRecovery.for_map(w.map_id)
	check(not rec.is_empty(), "a Red Yard death leaves a wreck record in %s" % w.map_id)
	var slots := _slots_in(rec)
	check(not slots.has("weapon_r"), "the Recall-tagged part (%s) is not in the wreck" % PartDB.part_name(tagged_id))
	check(slots.has("chassis") and slots.has("core"), "lost equipped parts are in the wreck: %s" % str(slots))
	check(slots.has("pocket"), "the lost haul part is in the wreck")
	check(int(rec["scrap"]) == 20, "half the lost Scrap is in the wreck (%d)" % int(rec["scrap"]))
	check(WreckRecovery.pos_of(rec).distance_to(Vector3(death_pos.x, WreckRecovery.pos_of(rec).y, death_pos.z)) < 0.5, "the wreck lies where the bot fell")
	check(WreckRecovery.runs_left(rec) == int(cfg["expires_after_runs"]), "it lasts %d runs" % WreckRecovery.runs_left(rec))
	check(GameState.last_report.find("WRECK LEFT") >= 0, "LAST RUN names the wreck: %s" % GameState.last_report.right(140))
	check(w.hud.center_text.find("Wreck marked") >= 0, "the LINK SEVERED banner says the wreck is marked")
	for e in rec["parts"]:
		check(float((e["instance"] as Dictionary).get("condition", 1.0)) <= float(cfg["condition_mult"]) + 0.001, "wreck part %s comes back damaged" % PartDB.part_name(String(e["id"])))
		break
	check(MapCard.info_text(w.map_id).find("Your wreck") >= 0, "the mech bay map card shows the wreck")
	var n_parts := (rec["parts"] as Array).size()
	await _end(w)

	# 2. Save / load keeps it
	GameState.save_game()
	GameState.load_game()
	check(WreckRecovery.for_map(MapDB.default_map()).size() > 0 and (WreckRecovery.for_map(MapDB.default_map())["parts"] as Array).size() == n_parts, "wreck survives save and load")

	# Refit the slots the death took so the next bot can deploy.
	GameState._fill_empty_required_slots()

	# 3. Next run in the same map: the wreck is there, strippable and marked
	w = await _new_world()
	var wr := w.lost_wreck
	check(wr != null and wr.is_in_group("wrecks") and wr.is_in_group(WreckRecovery.GROUP), "the wreck spawns in the next run")
	var said := PlayerRobot.wreck_prompt(wr)
	check(said.contains("your lost bot (%d part" % wr.salvage.size()) and said.contains("left to recover it"), "the [E] prompt says it's yours and how many runs it lasts (%s)" % said)
	check(wr != null and wr.salvage.size() == n_parts and wr.salvage_scrap == 20, "with everything that was left (%d parts, 20 Scrap)" % n_parts)
	check(wr != null and wr.pivots.has("weapon_r") and not (wr.pivots["weapon_r"] as Node3D).visible, "the tagged arm is missing from the wreck's body")
	check(wr != null and not wr.is_in_group(Robot.GROUP), "the wreck is out of combat queries")
	check(WreckRecovery.arrival_line(w.map_id).find("Marked on your map") >= 0, "the run log says your lost bot is out here")
	var beacon := w.get_node_or_null("WreckBeacon")
	check(beacon != null and beacon.find_children("*", "Label3D", true, false).is_empty(), "a recovery beacon stands by it, with no text on it")
	var blips: Array = w.minimap._blips(false)
	check(blips.any(func(b: Dictionary) -> bool: return String(b["kind"]) == "my_wreck"), "marked on the scanner even from the drop zone")
	# Only scavenger rivals go for your lost bot mid-run; others leave it alone.
	var rv := w.director.spawn_rival(0, wr.global_position + Vector3(3, 0, 0))
	rv.process_mode = Node.PROCESS_MODE_DISABLED
	rv.personality = "hunter"
	rv._pick_goal()
	check(rv.goal_node != wr, "a hunter or looter rival never picks your lost bot as a wreck to strip")
	rv.goal_kind = "wreck"
	rv.goal_node = wr
	var cargo_before := rv.cargo_parts.size()  # may spawn with a jackpot part
	rv._act(rv.strip_time + 0.1)
	check(wr.salvage.size() == n_parts and wr.salvage_scrap == 20 and rv.cargo_parts.size() == cargo_before, "a hunter already on it strips nothing")
	check(WreckRecovery.rival_line(get_tree(), w.map_id) == "", "no rival line when nobody touched it")
	rv.personality = "scavenger"
	rv.display_name = "Rustbucket"
	rv.goal_kind = "wreck"
	rv.goal_node = wr
	rv._act(rv.strip_time + 0.1)
	check(wr.salvage.size() == n_parts - 1 and wr.salvage_scrap == 0, "a scavenger rival strips a part and the loose Scrap off it")
	check(String(wr.get_meta("rival_name", "")) == "Rustbucket", "the wreck remembers who took from it")
	var rline := WreckRecovery.rival_line(get_tree(), w.map_id)
	check(rline.contains("Rustbucket stripped 1 part and 20 Scrap off your wreck"), "rival line for LAST RUN: %s" % rline)
	n_parts -= 1
	rv.queue_free()
	# Strip one part the way the loot window does, then extract.
	var first: Dictionary = wr.salvage[0]
	await _teleport(w, wr.global_position + Vector3(1.5, 0, 0))
	check(w.player._nearest_wreck_with_salvage() == wr, "E targets your wreck when you stand by it")
	var entry := wr.strip_next_entry()
	w.player.add_cargo(String(entry["id"]), entry.get("instance", {}))
	var owned_before := GameState.owned(String(first["id"]))
	w.end_run(true)
	check(GameState.owned(String(first["id"])) == owned_before + 1, "the recovered %s is banked on extract" % PartDB.part_name(String(first["id"])))
	check(GameState.last_report.contains("Rustbucket stripped 1 part and 20 Scrap off your wreck"), "LAST RUN says which rival got to your wreck")
	rec = WreckRecovery.for_map(w.map_id)
	check(not rec.is_empty() and (rec["parts"] as Array).size() == n_parts - 1 - int(cfg["scavenged_per_run"]), "what's left stays, minus scavengers (%d left)" % (rec.get("parts", []) as Array).size())
	check(not rec.is_empty() and WreckRecovery.runs_left(rec) == int(cfg["expires_after_runs"]) - 1, "one run closer to expiring")
	await _end(w)

	# 4. Junkyard bot: no wreck of its own; the old one runs out
	GameState.deploying_junk = true
	w = await _new_world()
	w.player.cargo_scrap = 30
	w.end_run(false)
	GameState.deploying_junk = false
	check(WreckRecovery.for_map(w.map_id).is_empty(), "a junkyard bot death leaves no wreck, and the old wreck expired")
	check(GameState.last_report.find("scavengers") >= 0, "LAST RUN says the old wreck is gone")
	await _end(w)

	# 5. Crash in the Red Yard (D7): the wreck holds the lost parts only
	GameState.new_game()
	w = await _new_world()
	await _enter_red(w)
	w.player.add_cargo(haul_id)
	w.run_over = true
	w.queue_free()
	await _frames(5)
	GameState.load_game()
	check(GameState.settle_abandoned_run(), "(setup) crash settled on boot")
	rec = WreckRecovery.for_map(MapDB.default_map())
	check(not rec.is_empty() and not _slots_in(rec).has("pocket") and _slots_in(rec).size() >= 3, "a crash wreck holds the lost parts, no haul: %s" % str(_slots_in(rec)))
	check(not rec.is_empty() and WreckRecovery.pos_of(rec).z < 0.0, "at the last known spot (the Red Yard)")

	# 6. A nemesis-stolen part is in their hands, not the wreck
	GameState.new_game()
	var lost := [{"slot": "core", "id": String(GameState.loadout["core"])}, {"slot": "chassis", "id": String(GameState.loadout["chassis"])}]
	var core_uid := String(GameState.equipped["core"])
	var insts := WreckRecovery.lost_instances(lost, {}, core_uid)
	check(insts.size() == 1 and String(insts[0]["slot"]) == "chassis", "the stolen core is left out of the wreck")
	var junk_rec := WreckRecovery.build_record("rustfield", "red", "Red Yard", Vector3.ZERO, 0.0, PartDB.junkyard_loadout, [], [], 0)
	check(junk_rec.is_empty(), "nothing worth recovering = no wreck")

	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
