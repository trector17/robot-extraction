extends Node
## C27: one debrief screen at the end of a run (RunEndScreen).
##   - death: names the killer (bot + weapon) and where it happened, lists
##     the haul and the gadget belt lost, says the equipped parts come home
##     worn; LAST RUN names the killer too
##   - your own bot's death never logs "Wreck can be stripped"
##   - the screen holds until a key press (the first skips the reveal, the
##     second goes to the mech bay) and carries the XP tally, so the mech bay
##     doesn't show a second debrief
##   - extract: the haul tiles and a Credit value that counts up
##   - a Red Yard loss lists the lost parts and the Recall Tag save
## Run headless:  godot --headless --path . res://tests/run_end_screen_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var failures: int = 0
var checks: int = 0
var logs: Array[String] = []
var scenes: Array[String] = []


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


## Spy in the "yard" group: robots log through call_group("yard", ...).
func log_msg(t: String) -> void:
	logs.append(t)


func spawn_part_pickup(_id: String, _pos: Vector3, _inst: Dictionary = {}) -> void:
	pass


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _new_world() -> DeployWorld:
	GameState.deploying_junk = false
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(10)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	return w


func _screen(w: Node) -> RunEndScreen:
	var found := w.find_children("RunEndScreen", "", true, false)
	return found[0] as RunEndScreen if found.size() > 0 else null


func _key() -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = KEY_SPACE
	ev.pressed = true
	return ev


func _run() -> void:
	print("== C27 run-end debrief test ==")
	GameState.save_path = "user://run_end_test_save.json"
	var lv := get_node_or_null("/root/LootVault")
	if lv:
		lv.set("save_path", "user://run_end_test_vault.json")
	GameState.new_game()
	RunEndScreen.hold_in_headless = true
	GameState.scene_change_requested.connect(func(n: String) -> void: scenes.append(n))

	# 1. Death in the Outer Yard to a rogue bot.
	var w := await _new_world()
	add_to_group("yard")  # after the world, so get_first_node_in_group("yard") is still the world
	GadgetStock.add("patch_nanites", 2)
	GadgetStock.load_slot(0, "patch_nanites", 2)
	var belt_n := GadgetStock.belt_count()
	w.player.add_cargo("ion_laser")
	w.player.cargo_scrap = 12
	var crate := LockedCrate.create(2)  # dying with a crate on the back: it is part of the haul lost
	w.add_child(crate)
	crate.attach_to(w.player, w.player.chest_height + 1.0)
	w.player.carried_crate = crate
	var crate_name := crate.display_name
	var killer: EnemyRobot = null
	for e in get_tree().get_nodes_in_group("enemies"):
		if e is EnemyRobot and not (e is RivalRobot) and not e.has_meta("boss") and (e as Robot).parts.has("weapon_r"):
			killer = e
			break
	check(killer != null, "found a rogue bot to do the killing")
	killer.last_fired_slot = "weapon_r"
	var wname := PartDB.part_name(String(killer.parts["weapon_r"]["id"]))
	w.player.take_hit("chassis", 5.0, "kinetic", killer)
	w.player.take_hit("core", 99999.0, "kinetic", killer)
	check(w.run_over, "the run ends on death")
	check(not logs.any(func(t: String) -> bool: return t.begins_with("Your bot") and t.contains("Wreck can be stripped")), "own bot's death never says 'Wreck can be stripped'")
	check(logs.has("Your bot is down."), "own bot's death logs 'Your bot is down.'")
	remove_from_group("yard")
	check(GameState.last_report.contains("Killed by %s" % killer.display_name) and GameState.last_report.contains(wname), "LAST RUN names the killer and weapon: %s" % GameState.last_report.right(90))
	await _secs(RunEndScreen.OPEN_DELAY + 0.3)
	var s := _screen(w)
	check(s != null, "the debrief screen opens over the yard")
	if s == null:
		_finish()
		return
	var k: Dictionary = s.info.get("killer", {})
	check(String(k.get("line", "")) == killer.display_name, "killer named: %s" % String(k.get("line", "")))
	check(String(k.get("sub", "")).contains(wname) and String(k.get("sub", "")).contains("Right arm"), "killer's weapon named: %s" % String(k.get("sub", "")))
	check(String(s.info.get("place", "")) != "" and String(s.info.get("zone_name", "")) != "", "where it happened: %s, %s" % [s.info.get("place", ""), s.info.get("zone_name", "")])
	check((s.info["parts"] as Array).size() == 1 and int(s.info["scrap"]) == 12, "haul lost listed (1 part, 12 Scrap)")
	check((s.info["crates"] as Array).has(crate_name), "carried crate listed in Haul lost: %s" % str(s.info["crates"]))
	check(s.tiles.size() == 2, "haul lost shows the part and the carried crate (%d tiles)" % s.tiles.size())
	var belt_sum := 0
	for b in s.info["belt"]:
		belt_sum += int(String(b).get_slice("x", 0))
	check(belt_n > 0 and belt_sum == belt_n and str(s.info["belt"]).contains("Patch Nanites"), "gadget belt lost listed: %s" % str(s.info["belt"]))
	check(int(s.info.get("wear_pct", 0)) > 0, "Outer Yard: equipped parts come home worn (-%d%%)" % int(s.info.get("wear_pct", 0)))
	check(s._map != null, "death map with the spot marked")
	check(s.xp != null and bool(Progression.last_debrief.get("seen", false)), "XP tally is on this screen and the mech bay won't repeat it")
	check(RunDebrief.show_if_pending(self) == null, "mech bay shows no second debrief")
	s._input(_key())
	check(not s.revealed and not scenes.has("garage"), "a key held from the fight is ignored for the first moment")
	await _secs(RunEndScreen.MIN_HOLD)
	s._input(_key())
	check(s.revealed and s.xp.done and s.hint.text.contains("mech bay"), "first key finishes the reveal and the XP tally")
	check(not scenes.has("garage"), "... and does not leave yet")
	await _secs(4.0)
	check(is_instance_valid(s) and not scenes.has("garage"), "screen holds past the old 3.5 s cut")
	s._input(_key())
	check(scenes.has("garage"), "second key goes to the mech bay")
	w.queue_free()
	await _frames(3)

	# 2. Extract: haul reveal and value count-up.
	scenes.clear()
	w = await _new_world()
	w.player.add_cargo("ion_laser")
	w.player.add_cargo("scrap_rifle")
	w.player.cargo_scrap = 30
	var expect := VendorLogic.sell_price("ion_laser") + VendorLogic.sell_price("scrap_rifle")
	w.end_run(true)
	await _secs(RunEndScreen.OPEN_DELAY + 0.3)
	s = _screen(w)
	check(s != null and bool(s.info["extracted"]) and not s.info.has("killer"), "extract opens the debrief (no killer block)")
	check(s.tiles.size() == 2, "two haul tiles")
	check(int(s.info["value"]) > 0 and absi(int(s.info["value"]) - expect) <= expect, "haul value %d Cr (list %d)" % [int(s.info["value"]), expect])
	var early := s.value_label.text
	s.finish_now()
	check(s.value_label.text == "%s Cr" % PilotScreen._num(int(s.info["value"])) and s.scrap_label.text == "30 Scrap", "value counts up to the total (%s -> %s)" % [early, s.value_label.text])
	w.queue_free()
	await _frames(3)

	# 2b. Junk run death: the embedded XP tally keeps the junkyard bot row.
	scenes.clear()
	GameState.deploying_junk = true
	var wj: DeployWorld = DeployWorldScript.new()
	add_child(wj)
	await _frames(10)
	wj.director.process_mode = Node.PROCESS_MODE_DISABLED
	check(wj.junk_run, "junk run deployed")
	wj.end_run(false)
	await _secs(RunEndScreen.OPEN_DELAY + 0.3)
	s = _screen(wj)
	check(s != null and s.xp != null, "junk death: debrief with the XP tally")
	if s and s.xp:
		var junk_row := s.xp.find_children("*", "Label", true, false).any(func(l: Node) -> bool: return (l as Label).text.begins_with("Junkyard bot"))
		check(junk_row, "embedded XP tally shows the junkyard bot row")
	GameState.deploying_junk = false
	wj.queue_free()
	await _frames(3)

	# 3. Red Yard loss: lost parts and the Recall Tag save.
	w = await _new_world()
	w.run_over = true  # collect only, no end_run
	var lost := [{"slot": "weapon_l", "id": String(w.player.loadout.get("weapon_l", ""))}]
	var d := RunEndScreen.collect(w, false, [], 0, lost, "red", "Red Yard")
	check((d["lost"] as Array).size() == 1 and String(d["lost"][0]).contains("Left arm"), "lost equipped parts listed: %s" % str(d["lost"]))
	check((d["saved"] as Array).size() > 0, "Recall Tag save named: %s" % str(d["saved"]))
	check(RunEndScreen.killer_of(w.player, true, "").get("line") == "Pilot disconnected", "quit mid-run reads 'Pilot disconnected'")
	check(String(RunEndScreen.killer_of(w.player, false, " · RAID TIMER EXPIRED").get("line")) == "Raid timer expired", "raid clock sever reads 'Raid timer expired'")
	w.player.set_meta(RunEndScreen.CAUSE_META, "Lightning strike")
	w.player.take_hit("chassis", 1.0, "energy", null)
	check(String(RunEndScreen.killer_of(w.player, false, "").get("line")) == "Lightning strike", "hazard kill names the hazard")
	w.queue_free()
	await _frames(3)
	_finish()


func _finish() -> void:
	RunEndScreen.hold_in_headless = false
	for p in ["user://run_end_test_save.json", "user://run_end_test_vault.json"]:
		SafeSave.remove_all(p)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
