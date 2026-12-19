extends Node
## C105 compass strip + off-screen chevrons test: heading / bearing maths,
## the strip in a real run (live exits, your lost wreck, survey-pinged loot,
## tracked objectives), chevrons only for off-screen priority targets, the
## boss bar / HOT ZONE stacking offset, hiding under the inventory window and
## the two Settings toggles.
##
## Run headless:  godot --headless --path . res://tests/compass_test.tscn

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
		await get_tree().process_frame


static func _kinds(ms: Array, kind: String) -> Array:
	return ms.filter(func(m: Dictionary) -> bool: return String(m["kind"]) == kind)


func _run() -> void:
	print("== COMPASS test ==")
	_maths()
	await _in_run()
	print("== %d checks, %d failures ==" % [checks, failures])
	Settings.set_value("show_compass", true, false)
	Settings.set_value("edge_chevrons", true, false)
	get_tree().quit(1 if failures > 0 else 0)


func _maths() -> void:
	print("-- maths")
	check(is_equal_approx(CompassStrip.heading_from_yaw(0.0), 0.0), "yaw 0 faces north (-Z)")
	check(is_equal_approx(CompassStrip.heading_from_yaw(-PI * 0.5), 90.0), "yaw -90deg faces east")
	check(is_equal_approx(CompassStrip.bearing_of(Vector2(0, -10)), 0.0), "-Z is bearing 0")
	check(is_equal_approx(CompassStrip.bearing_of(Vector2(10, 0)), 90.0), "+X is bearing 90")
	check(is_equal_approx(CompassStrip.bearing_of(Vector2(0, 10)), 180.0), "+Z is bearing 180")
	check(is_equal_approx(CompassStrip.bearing_of(Vector2(-10, 0)), 270.0), "-X is bearing 270")
	# Forward for yaw y is (-sin y, -cos y): its bearing is the heading.
	var y := 0.7
	check(absf(CompassStrip.bearing_of(Vector2(-sin(y), -cos(y))) - CompassStrip.heading_from_yaw(y)) < 0.01, "heading matches the forward vector's bearing")
	check(is_equal_approx(CompassStrip.rel_angle(10.0, 350.0), 20.0), "rel angle wraps past north (+20)")
	check(is_equal_approx(CompassStrip.rel_angle(340.0, 10.0), -30.0), "rel angle wraps past north (-30)")
	check(is_equal_approx(CompassStrip.strip_x(0.0, 520.0, 180.0), 260.0), "dead ahead is the strip centre")
	check(is_equal_approx(CompassStrip.strip_x(90.0, 520.0, 180.0), 520.0), "90deg right is the strip's right edge")
	var c := Vector2(800, 450)
	check(CompassStrip.chevron_pos(0.0, c, Vector2(500, 300)).distance_to(Vector2(800, 150)) < 0.01, "chevron for ahead sits at the top of the ellipse")
	check(CompassStrip.chevron_pos(90.0, c, Vector2(500, 300)).distance_to(Vector2(1300, 450)) < 0.01, "chevron for right sits at the right")
	check(CompassStrip.chevron_pos(180.0, c, Vector2(500, 300)).distance_to(Vector2(800, 750)) < 0.01, "chevron for behind sits at the bottom")
	check(not CompassStrip.off_screen(20.0, 40.0) and CompassStrip.off_screen(60.0, 40.0) and CompassStrip.off_screen(-170.0, 40.0), "off_screen uses the half FOV")
	# Chevron picking: only priority markers, off screen, wreck first, capped.
	var ms := [
		{"pos": Vector2(0, -50), "kind": "exit", "prio": true, "dist": 50.0, "from": Vector2.ZERO},      # ahead
		{"pos": Vector2(0, 80), "kind": "wreck", "prio": true, "dist": 80.0, "from": Vector2.ZERO},      # behind
		{"pos": Vector2(60, 0), "kind": "objective", "prio": true, "dist": 60.0, "from": Vector2.ZERO},  # right
		{"pos": Vector2(-30, 0), "kind": "loot", "prio": false, "dist": 30.0, "from": Vector2.ZERO},    # left, not priority
	]
	var ch := CompassStrip.pick_chevrons(ms, 0.0, 40.0)
	check(ch.size() == 2, "two off-screen priority targets get chevrons (got %d)" % ch.size())
	check(not ch.is_empty() and String(ch[0]["marker"]["kind"]) == "wreck", "your wreck's chevron comes first")
	check(ch.size() > 1 and absf(float(ch[1]["rel"]) - 90.0) < 0.01, "objective chevron points right (+90)")
	var many: Array = []
	for i in 9:
		many.append({"pos": Vector2(0, 10 + i), "kind": "objective", "prio": true, "dist": 10.0 + i, "from": Vector2.ZERO})
	check(CompassStrip.pick_chevrons(many, 0.0, 40.0).size() == int(CompassStrip.num("chevron_max")), "chevrons capped at chevron_max")


func _in_run() -> void:
	print("-- in a run")
	GameState.save_path = "user://compass_test_save.json"
	GameState.new_game()
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	Settings.set_value("show_compass", true, false)
	Settings.set_value("edge_chevrons", true, false)
	# A lost wreck from "last run", right behind the drop zone.
	var spawn := MapDB.v3(MapDB.get_map("rustfield").get("spawn", [0, 72]))
	var lost: Array = []
	for sl in ["chassis", "weapon_l"]:
		lost.append({"slot": sl, "instance": GameState.get_instance(String(GameState.equipped[sl]))})
	var wc := WreckRecovery.cfg()
	wc["equipped_keep_chance"] = 1.0
	wc["haul_keep_chance"] = 1.0
	var rec := WreckRecovery.build_record("rustfield", "outer", "Outer Yard", spawn + Vector3(0, 0, 40), 0.6,
		GameState.loadout, lost, [], 60)
	GameState.lost_wrecks = [rec]
	GameState.runs = int(rec["left_run"])

	var w: DeployWorld = DeployWorldScript.new()
	w.set_meta("seed", 105)
	add_child(w)
	await _frames(10)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	if w.events:
		w.events.auto_schedule = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	var cs := w.hud.get_node_or_null("CompassStrip") as CompassStrip
	check(cs != null, "the run HUD has a CompassStrip")
	if cs == null:
		return
	w.player.global_position = spawn + Vector3(0, 0.4, 0)
	w.player.velocity = Vector3.ZERO
	await _frames(4)
	cs.refresh()
	var ms := cs.markers()
	var exits := _kinds(ms, "exit")
	check(not exits.is_empty(), "live exits are on the strip (%d)" % exits.size())
	check(exits.filter(func(m: Dictionary) -> bool: return bool(m["prio"])).size() == 1, "exactly one exit is the priority (nearest) target")
	var wrecks := _kinds(ms, "wreck")
	check(wrecks.size() == 1 and bool(wrecks[0]["prio"]), "your lost wreck is a priority marker")
	check(cs.visible, "strip visible in a run")
	# Heading follows the camera.
	var cam := get_viewport().get_camera_3d()
	if cam:
		var f := -cam.global_transform.basis.z
		check(absf(CompassStrip.rel_angle(CompassStrip.bearing_of(Vector2(f.x, f.z)), cs.heading())) < 0.5, "heading is the camera's forward bearing")
	# Wreck is due south (+Z) of the player: facing north puts it behind -> chevron.
	var ch := CompassStrip.pick_chevrons(ms, 0.0, 40.0)
	check(ch.any(func(c: Dictionary) -> bool: return String(c["marker"]["kind"]) == "wreck" and absf(absf(float(c["rel"])) - 180.0) < 5.0), "facing away, the wreck gets a chevron pointing behind")
	ch = CompassStrip.pick_chevrons(ms, 180.0, 40.0)
	check(not ch.any(func(c: Dictionary) -> bool: return String(c["marker"]["kind"]) == "wreck"), "facing the wreck, no chevron for it")
	# Survey-pinged loot and a tracked objective from raid events.
	w.events.revealed.append({"pos": w.player.global_position + Vector3(20, 0, 0), "until": 1e9, "crate": true})
	var bounty := w.events.start_event("bounty_mark", "outer") if w.events.has_method("start_event") else null
	await _frames(2)
	cs.refresh()
	ms = cs.markers()
	check(_kinds(ms, "loot").any(func(m: Dictionary) -> bool: return String(m["label"]) == "PINGED"), "survey-pinged loot shows on the strip")
	# Regression: a revealed rival (group "rivals" only, not "enemies") shows.
	var rs := GDScript.new()
	rs.source_code = "extends Node3D\nvar revealed := true\nvar dead := false\n"
	rs.reload()
	var rival := Node3D.new()
	rival.set_script(rs)
	rival.add_to_group("rivals")
	w.add_child(rival)
	rival.global_position = w.player.global_position + Vector3(0, 0, -25)
	cs.refresh()
	var threats := _kinds(cs.markers(), "threat")
	check(threats.any(func(m: Dictionary) -> bool: return String(m["label"]) == "RIVAL"), "a revealed rival (rivals group only) shows on the strip")
	rival.queue_free()
	if bounty != null:
		check(_kinds(ms, "objective").size() >= 1, "a pinned raid event shows as a tracked objective")
	else:
		print("  (no bounty event on this map; objective check skipped)")
	# Stacking: boss bar / HOT ZONE move under the strip while it shows.
	await _frames(2)
	check(is_equal_approx(CompassStrip.stack_top(w.hud), cs.strip_rect().end.y + CompassStrip.GAP), "boss bar / HOT ZONE stack under the strip")
	var clock := w.hud.get_node_or_null("RaidClockWidget") as RaidClockWidget
	check(clock != null, "the run has a raid clock panel")
	if clock:
		clock.reveal()
		await _frames(2)
		check(clock.offset_top >= cs.strip_rect().end.y, "raid clock panel sits below the strip")
		check(CompassStrip.stack_top(w.hud) >= clock.offset_bottom, "boss bar / HOT ZONE stack under the panel while it shows")
		clock.tick(60.0)
	# Hidden under the inventory window.
	check(w.hud.open_inventory(), "inventory opens")
	await _frames(2)
	check(not cs.visible, "compass hides under the Tab inventory")
	w.hud.close_inventory()
	await _frames(2)
	check(cs.visible, "compass back after closing the inventory")
	# Settings toggles.
	Settings.set_value("show_compass", false, false)
	await _frames(2)
	check(cs.visible and CompassStrip.stack_top(w.hud) == CompassStrip.TOP, "strip off: chevrons stay, the stack starts in the top slot")
	Settings.set_value("edge_chevrons", false, false)
	await _frames(2)
	check(not cs.visible, "both off: compass hidden")
	check(cs.chevrons().is_empty(), "both off: no chevrons")
	Settings.set_value("show_compass", true, false)
	Settings.set_value("edge_chevrons", true, false)
	w.queue_free()
	await _frames(5)
