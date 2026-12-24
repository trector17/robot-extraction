extends Node
## C47 (improvements N11): real exit choice. Each run rolls which Outer
## Yard exits are live (same roll on the Intel Table, map card and in the
## yard); special exits stay locked until hacked, paid or a crate is on the
## pad; the raid clock schedules only live exits and still leaves only the
## Red Yard lifts at ~10:00.
## Run headless:  godot --headless --path . res://tests/exit_choice_test.tscn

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


# PlayerRobot clears the prompt during physics. DeployWorld fills it in
# from _process. A slow frame can run several physics ticks in between.
# An idle timer expires after the world updates, before the next tick.
func _after_exit_update() -> void:
	await get_tree().create_timer(0.0).timeout


func _new_world(exits: Variant = null) -> DeployWorld:
	var w: DeployWorld = DeployWorldScript.new()
	if exits is Array:
		w.set_meta("exits", exits)
	add_child(w)
	await _frames(10)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	if w.events:
		w.events.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	return w


func _teleport(w: DeployWorld, pos: Vector3) -> void:
	w.player.global_position = pos + Vector3(0, 0.4, 0)
	w.player.velocity = Vector3.ZERO
	await _frames(3)
	await get_tree().process_frame


func _point(w: DeployWorld, id: String) -> ExtractPoint:
	for p in w.extract_points:
		if p.id == id:
			return p
	return null


func _run() -> void:
	print("== Exit choice test (C47) ==")
	GameState.save_path = "user://exit_choice_test_save.json"
	GameState.new_game()
	GameState.deploying_junk = false
	GameState.extracts = 99

	# 1. The roll: always a plain exit and a special one, varies run to run.
	for map_id in ["rustfield", "smelter_row"]:
		var seen := {}
		var kinds := {}
		var ok := true
		for runs in 40:
			var ids := ExitPlan.active_ids(map_id, runs)
			if ids != ExitPlan.active_ids(map_id, runs):
				ok = false
			var plain := 0
			var special := 0
			for e in MapDB.extracts(map_id):
				if ids.has(String(e["id"])):
					if ExitPlan.is_special(e):
						special += 1
						kinds[String(e["kind"])] = true
					else:
						plain += 1
			if plain < 1 or special < 1 or ids.size() < 2:
				ok = false
			seen[str(ids)] = true
		check(ok, "%s: every roll is repeatable and has >= 1 plain and >= 1 special exit" % map_id)
		check(seen.size() >= 6, "%s: the live set changes between runs (%d different sets in 40 runs)" % [map_id, seen.size()])
		check(kinds.has("hack") and kinds.has("toll") and kinds.has("crate"), "%s: hack, toll and crate exits all come up" % map_id)
		var live := ExitPlan.live_extracts(map_id)
		var reds := MapDB.extracts(map_id).filter(func(e: Dictionary) -> bool: return String(e["zone"]) == "red")
		check(live.filter(func(e: Dictionary) -> bool: return String(e["zone"]) == "red").size() == reds.size(), "%s: every Red Yard lift is always live" % map_id)

	# 2. Briefing: map card and Intel line name the same live exits.
	GameState.deploy_map = "rustfield"
	var brief := ExitPlan.briefing_line("rustfield")
	check(MapCard.info_text("rustfield").contains(brief), "mech bay map card lists this run's exits (%s)" % brief)

	# 3. The yard builds the rolled set.
	var w := await _new_world()
	var want := ExitPlan.active_ids("rustfield")
	var got: Array = []
	for p in w.extract_points:
		if p.zone != "red":
			got.append(p.id)
	got.sort()
	want = want.duplicate()
	want.sort()
	check(got == want, "the yard builds the rolled exits %s (got %s)" % [str(want), str(got)])
	var want_exits := want.filter(func(id: String) -> bool: return _point(w, id) != null and _point(w, id).kind != "crate")  # crate lifts aren't on the clock
	check(w.raid_clock.schedule.size() == want_exits.size() and absf(w.raid_clock.outer_offline_at() - 600.0) < 1.0, "raid clock schedules only live exits; the last still closes at 10:00")
	check(want.any(func(id: String) -> bool: return _point(w, id) != null and _point(w, id).kind == "crate"), "every raid has a crate lift (%s)" % str(want))
	w.queue_free()
	await _frames(5)

	# 4. All three special exits live, plus one plain beacon.
	w = await _new_world(["town_beacon", "signal_relay", "toll_gantry", "cargo_chute"])
	var hack := _point(w, "signal_relay")
	var toll := _point(w, "toll_gantry")
	var crate := _point(w, "cargo_chute")
	check(_point(w, "port_beacon") == null and _point(w, "foundry_beacon") == null, "unrolled beacons are not built")
	check(hack != null and toll != null and crate != null, "special exits built")
	check(hack.is_locked() and toll.is_locked() and crate.is_locked() and _point(w, "town_beacon").is_open(), "special exits start locked, the plain beacon is open")
	check(hack.get_node_or_null("KindProp") != null and toll.get_node_or_null("KindProp") != null and crate.get_node_or_null("KindProp") != null, "each special exit has its terminal / toll meter / crate cradle")
	check(hack._label.text.contains("HACK") and toll._label.text.contains("TOLL 120") and crate._label.text.contains("CRATE LIFT"), "beacon labels say what each exit needs")
	var mm: Array = w.minimap._extracts().filter(func(e: Dictionary) -> bool: return e["state"] == "locked")
	var mm_exits := mm.filter(func(e: Dictionary) -> bool: return String(e.get("kind", "")) != "crate")
	check(mm_exits.size() == 2 and String(mm_exits[0]["lock"]) != "", "map lists the locked exits with what they need")
	check(mm.any(func(e: Dictionary) -> bool: return String(e.get("kind", "")) == "crate"), "map lists the crate lift with its own kind")
	var rc := w.raid_clock
	var ats: Array = rc.schedule.map(func(e: Dictionary) -> float: return float(e["at"]))
	check(rc.schedule.size() == 3 and absf(rc.outer_offline_at() - 600.0) < 1.0, "3 live exits on the clock (crate lift is not), Outer Yard dark at 10:00 (%s)" % str(ats))

	# Hack: standing on the pad does nothing until the terminal is hacked.
	await _teleport(w, hack.global_position)
	await _frames(20)
	await _after_exit_update()
	check(w.extract_timer == 0.0 and hack.is_locked(), "a locked hack exit doesn't extract")
	check(w.player.prompt_text.contains("hack"), "the pad tells you to hold E and hack (%s)" % w.player.prompt_text)
	var alert0: float = w.director.alert
	for i in 20:
		ExitPlan.hack_tick(w, hack, 0.5)
	check(hack.is_open() and w.director.alert > alert0, "the hack opens the beacon and raises alert (%.0f -> %.0f)" % [alert0, w.director.alert])
	await _frames(15)
	check(w.extract_timer > 0.0 and not w.run_over, "a hacked exit runs the extract hold")
	await _teleport(w, hack.global_position + Vector3(20, 0, 0))

	# Toll: can't pay, stays shut; with Credits it opens.
	GameState.scrap = 0
	w.player.cargo_scrap = 0
	var cr := LootVault.balance("credits")
	if cr > 0:
		LootVault.change("credits", -cr, "test")
	check(ExitPlan.pay_toll(w, toll) == "" and toll.is_locked(), "no Credits or Scrap: the toll stays shut")
	w.player.cargo_scrap = 45
	check(ExitPlan.pay_toll(w, toll) == "cargo" and toll.is_open() and w.player.cargo_scrap == 15, "the toll can take Scrap from your cargo")
	toll.state = "locked"
	LootVault.change("credits", 500, "test")
	check(ExitPlan.pay_toll(w, toll) == "credits" and LootVault.balance("credits") == 380 and toll.is_open(), "paying 120 Credits lifts the boom")

	# Crate-only: shut without a crate, opens while you carry one.
	await _teleport(w, crate.global_position)
	await _frames(10)
	await _after_exit_update()
	check(crate.is_locked() and w.extract_timer == 0.0 and w.player.prompt_text.contains("crate"), "crate-only exit stays shut without a crate")
	var lc := LockedCrate.create(2)
	w.add_child(lc)
	w.player.carried_crate = lc
	await _frames(10)
	check(crate.is_open() and crate.crate_hold > 0.0 and w.extract_timer == 0.0, "carrying a locked crate opens the chute and starts the crate lift (not the pilot's extract)")
	w.player.carried_crate = null
	await _frames(5)
	check(crate.is_locked() and w.extract_timer == 0.0, "drop the crate and the chute seals again")

	# The raid clock still closes special exits for good.
	rc.advance(rc.remaining - 590.0)
	await _frames(2)
	check(hack.is_closed() and toll.is_closed() and not crate.is_closed() and rc.outer_open_count() == 0, "by 10:00 every Outer Yard exit is dark, special ones too; the crate lift stays up")
	w.player.carried_crate = lc
	await _frames(5)
	check(crate.is_open() and crate.crate_hold > 0.0 and w.extract_timer == 0.0, "after 10:00 the crate lift still lifts crates (never the pilot)")
	w.player.carried_crate = null
	w.queue_free()
	await _frames(5)

	SafeSave.remove_all(GameState.save_path)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
