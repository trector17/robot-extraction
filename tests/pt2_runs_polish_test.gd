extends Node
## Playtest 2 LOW polish for raid / newbie / ring runs:
##   RAID-9   zone names that carry "The" don't get a second article
##   RAID-11  standing on a dark beacon prompts where to go instead
##   RAID-12  the Outer Yard quit confirm title says parts come home worn
##   NEWBIE-11 the death banner lists the valuables you lost
##   RING-16  the terminal's rival build lists head, AI chip, stars, condition
## (RAID-10, window close = "[Game closed mid-run]", is in run_guard_test.)
## Run headless:  godot --headless --path . res://tests/pt2_runs_polish_test.tscn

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
	w.set_meta("seed", 4242)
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


func _first_of_slot(slot: String) -> String:
	for id in PartDB.parts:
		var pd: Dictionary = PartDB.parts[id]
		if String(pd.get("slot", "")) == slot and not bool(pd.get("junk", false)) and int(pd.get("tier", 0)) >= 1:
			return String(id)
	return ""


func _run() -> void:
	print("== Playtest 2 runs polish test ==")
	GameState.save_path = "user://pt2_runs_test_save.json"
	HubState.save_path = "user://pt2_runs_test_hub.json"
	LootVault.save_path = "user://pt2_runs_test_vault.json"
	GameState.new_game()
	GameState.deploying_junk = false

	# RAID-9: "the The Crucible"
	check(MapDB.zone_phrase("The Crucible") == "the Crucible", "zone_phrase never doubles a name's own article")
	check(MapDB.zone_phrase("Red Yard") == "the Red Yard", "zone_phrase adds 'the' otherwise")

	# RAID-12: quit confirm titles.
	var w := await _new_world()
	var warn: Array = PauseMenu.quit_warning()
	check(String(warn[0]) == RunGuard.QUIT_OUTER and String(warn[0]).contains("worn"), "Outer Yard quit title names the wear: '%s'" % String(warn[0]))
	check(RunGuard.quit_warning(w.map_id, "outer", true) == "Quit = haul lost", "junk quit title stays haul only")
	check(RunGuard.quit_warning(w.map_id, "red", false).contains("equipped"), "Red Yard quit title still says equipped parts")
	var zname := String(MapDB.zone(w.map_id, String(w.player_zone)).get("name", ""))
	check(String(warn[1]).contains("mid-run in " + MapDB.zone_phrase(zname) + ".") and not String(warn[1]).contains("the The "), "quit body: 'mid-run in %s'" % MapDB.zone_phrase(zname))

	# RAID-11: a dark beacon says so.
	var beacon: ExtractPoint = null
	for p in w.extract_points:
		if p.zone != "red" and p.kind == "" and p.mode != "call_in":
			beacon = p
			break
	check(beacon != null, "(setup) found an Outer Yard beacon")
	if beacon:
		beacon.close_for_good()
		await _teleport(w, beacon.global_position)
		var prompt := ""
		for _i in 20:  # the player clears its prompt each physics frame; the world sets it in _process
			await get_tree().process_frame
			prompt = w.player.prompt_text
			if prompt.contains("dark"):
				break
		check(prompt.contains(beacon.display_name) and prompt.contains("dark for this raid"), "dark beacon prompt: '%s'" % prompt)
		var open_outer := 0
		for q in w.extract_points:
			if q.zone != "red" and not q.is_closed() and q.kind != "crate":
				open_outer += 1
		check(prompt.contains("%d Outer Yard exit" % open_outer) if open_outer > 0 else prompt.contains("Red Yard lifts"), "dark beacon prompt points at what still flies (%d open)" % open_outer)
		check(not w.run_over and w.extract_timer <= 0.0, "standing on a dark beacon doesn't extract")
		# Every Outer Yard beacon dark: only the Red Yard lifts are left.
		for e in w.raid_clock.schedule:
			e["done"] = true
			(e["point"] as ExtractPoint).close_for_good()
		check(w.dark_beacon_prompt(beacon).ends_with("only Red Yard lifts fly now"), "all dark: '%s'" % w.dark_beacon_prompt(beacon))

	# NEWBIE-11: valuables are on the death banner.
	LootVault.run_reset()
	LootVault.run_add_item("old_battery")
	LootVault.run_add_item("brass_fittings", 2)
	w.player.cargo_scrap = 6
	w.end_run(false)
	var banner := String(w.hud.center_text)
	check(banner.contains("Haul lost: ") and banner.contains("1x Old Battery") and banner.contains("2x Brass Fittings"), "death banner lists lost valuables: '%s'" % banner.get_slice("\n", 1))
	check(LootVault.run_items.is_empty(), "the run haul is cleared after the banner")
	w.queue_free()
	await _frames(5)
	LootVault.run_reset()
	for id in ["old_battery", "brass_fittings", "copper_coil", "spark_plugs", "servo_motor"]:
		LootVault.run_add_item(id)
	var many := DeployWorld.lost_extras_text()
	check(many.contains("+2 more") and many.count("1x ") == DeployWorld.EXTRAS_SHOWN, "long hauls are cut to %d names: '%s'" % [DeployWorld.EXTRAS_SHOWN, many])
	LootVault.run_reset()
	check(DeployWorld.lost_extras_text() == "", "nothing extra carried: no extra text")

	# RING-16: the rival build on the terminal.
	var lo := {"chassis": _first_of_slot("chassis"), "head": _first_of_slot("head"), "legs": _first_of_slot("legs"),
		"weapon_l": _first_of_slot("weapon"), "weapon_r": "", "core": _first_of_slot("core"), "chip": _first_of_slot("chip")}
	var insts := ArenaRivals.rival_instances(lo, null, {"condition": 0.7, "stars": 2, "refine": 1})
	var txt := ArenaTerminal.rival_lines({"loadout": lo, "insts": insts})
	check(lo["head"] != "" and txt.contains(PartDB.part_name(lo["head"]).left(ArenaTerminal.NAME_MAX - 1)), "rival build lists the head")
	check(lo["chip"] != "" and txt.contains(PartDB.part_name(lo["chip"]).left(ArenaTerminal.NAME_MAX - 1)), "rival build lists the AI chip")
	check(txt.contains("**") and txt.contains("+1") and txt.contains("CONDITION LOWEST 70%"), "rival build shows stars, refine and condition:\n%s" % txt)
	var rows := txt.split("\n")
	var widest := 0
	for row in rows:
		widest = maxi(widest, row.length())
	check(rows.size() <= 8 and widest <= 34, "rival build fits the column like YOUR BUILD (%d rows, %d chars)" % [rows.size(), widest])

	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
