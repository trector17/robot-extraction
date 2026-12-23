extends Node
## C99 (H43): pre-deploy briefing on the pod visor, shown before the C60
## drop-in. Tests and headless runs skip it; `DeployBriefing.force` shows it.
## Run headless:  godot --headless --path . res://tests/c99_briefing_test.tscn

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


func _press_key() -> void:
	var ev := InputEventKey.new()
	ev.keycode = KEY_SPACE
	ev.physical_keycode = KEY_SPACE
	ev.pressed = true
	Input.parse_input_event(ev)
	await _frames(1)
	var up := ev.duplicate() as InputEventKey
	up.pressed = false
	Input.parse_input_event(up)
	await _frames(2)


func _world(junk: bool = false) -> DeployWorld:
	GameState.deploying_junk = junk
	GameState.deploy_map = "rustfield"
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(3)
	return w


func _row(rows: Array, key: String) -> Dictionary:
	for r: Dictionary in rows:
		if String(r["key"]) == key:
			return r
	return {}


func _run() -> void:
	print("== C99 pre-deploy briefing test ==")
	GameState.save_path = "user://c99_briefing_test_save.json"
	GameState.new_game()
	GameState.extracts = 99
	NemesisRoster.reset()
	RunEndScreen.hold_in_headless = true
	JobBoard.today_override = "2026-12-14"
	JobBoard.starters_override = 0

	# 1. Tests / headless: no briefing, the yard runs at once.
	DeployBriefing.force = false
	LinkSequence.force = false
	check(not DeployBriefing.active(), "headless without force: briefing is off")
	var w0 := await _world()
	check(w0.get_node_or_null("DeployBriefing") == null, "instant path: no briefing node")
	check(w0.process_mode != Node.PROCESS_MODE_DISABLED and w0.player.controls_enabled, "instant path: yard live, controls on")
	check(w0.hud.visible, "instant path: HUD visible")

	# 2. The rows read this run's real state.
	var offers := JobBoard.offers()
	var took := ""
	for id in offers:
		if JobBoard.take(String(id)):
			took = String(id)
			break
	var rows := DeployBriefing.build_rows(w0)
	var keys: Array = rows.map(func(r: Dictionary) -> String: return String(r["key"]))
	for k in ["map", "condition", "weather", "exits", "clock", "jobs", "nemesis", "stake"]:
		check(keys.has(k), "row present: %s" % k)
	check(String(_row(rows, "map")["text"]).contains(String(MapDB.get_map("rustfield").get("name", ""))), "map row names the map: %s" % _row(rows, "map")["text"])
	check(String(_row(rows, "weather")["text"]).contains(w0.weather.display_name), "weather row: %s" % _row(rows, "weather")["text"])
	for ep in w0.extract_points:
		if ep.zone != "red":
			check(String(_row(rows, "exits")["text"]).contains(ep.display_name), "exits row lists live exit %s" % ep.display_name)
	if w0.raid_clock:
		check(String(_row(rows, "clock")["text"]) == RaidClock.fmt(w0.raid_clock.total), "clock row shows the raid length %s" % _row(rows, "clock")["text"])
	var cond_ok := String(_row(rows, "condition")["text"]) == ("Quiet yard" if YardConditions.is_quiet(w0.condition) else String(w0.condition.get("name", "")))
	check(cond_ok, "condition row matches the C61 roll: %s" % _row(rows, "condition")["text"])
	if took != "":
		check(String(_row(rows, "jobs")["text"]).contains(String(JobBoard.def(took).get("text", took))), "jobs row lists the tracked job: %s" % _row(rows, "jobs")["text"])
	check(String(_row(rows, "nemesis")["text"]) == "No grudges", "no grudge pilots: 'No grudges'")
	var p := NemesisRoster.new_pilot("hunter")
	p["grudge"] = 2
	rows = DeployBriefing.build_rows(w0)
	check(String(_row(rows, "nemesis")["text"]).contains(String(p["callsign"])) and String(_row(rows, "nemesis")["text"]).contains("may link in"), "a grudge pilot may link in: %s" % _row(rows, "nemesis")["text"])
	NemesisRun.of(w0).promised_id = String(p["id"])
	var nr := DeployBriefing.nemesis_row(w0)
	check(String(nr["text"]) == "%s is in this yard" % p["callsign"] and bool(nr.get("sure", false)), "promised nemesis: '%s'" % nr["text"])
	check(String(_row(rows, "stake")["text"]) != "", "stake row: %s" % _row(rows, "stake")["text"])
	w0.queue_free()
	await _frames(3)
	var wj := await _world(true)
	check(String(_row(DeployBriefing.build_rows(wj), "stake")["sub"]) == RunGuard.JUNK_RISK, "junk bot: stake row says junk parts are safe")
	wj.queue_free()
	await _frames(3)

	# 2b. The Settings toggle wins over everything, even a forced briefing.
	DeployBriefing.force = true
	check(Settings.get_value("pod_briefing") == true and DeployBriefing.active(), "pod_briefing defaults on: forced briefing is active")
	Settings.set_value("pod_briefing", false, false)
	check(not DeployBriefing.active(), "pod_briefing off: no briefing even when forced")
	Settings.set_value("pod_briefing", true, false)
	DeployBriefing.force = false

	# 3. Forced: the visor is up, the yard is frozen, keys reveal then drop.
	DeployBriefing.force = true
	LinkSequence.force = true
	var w := await _world()
	var b := w.get_node_or_null("DeployBriefing") as DeployBriefing
	check(b != null, "briefing node added to the world")
	check(w.get_node_or_null("LinkDropIn") == null, "drop-in waits for the briefing")
	check(w.process_mode == Node.PROCESS_MODE_DISABLED, "yard frozen while the visor is up")
	var rc0 := w.raid_clock.remaining if w.raid_clock else 0.0
	await _frames(10)
	check(w.raid_clock == null or w.raid_clock.remaining == rc0, "raid clock does not tick during the briefing")
	check(not w.hud.visible and not w.player.controls_enabled, "HUD off and no control during the briefing")
	check(b != null and b._row_nodes.size() == b.rows.size() and b.rows.size() >= 7, "one visor row per briefing line (%d)" % (b.rows.size() if b else 0))
	check(b != null and b._layer.get_node_or_null("Visor/Card") != null, "visor card built")
	check(b != null and b._marks != null, "map thumbnail with exit marks")
	if b:
		b.t = 0.0
		b.revealed = false
	await _press_key()
	check(is_instance_valid(b) and not b.done and b.revealed, "first key finishes the rows typing in, briefing stays up")
	await _press_key()
	check(not is_instance_valid(b) or b.done, "second key closes the briefing")
	check(w.process_mode != Node.PROCESS_MODE_DISABLED, "yard unfrozen")
	check(w.get_node_or_null("LinkDropIn") != null, "C60 drop-in starts after the briefing")
	var drop := w.get_node_or_null("LinkDropIn") as LinkSequence
	if drop:
		drop.skip()
	await _frames(2)
	check(w.player.controls_enabled and w.hud.visible, "after the drop: controls and HUD back")
	w.queue_free()
	await _frames(3)

	# 4. Auto-drop after `seconds`, without the C60 beat: HUD boots straight away.
	LinkSequence.force = false
	LinkSequence.cfg("briefing")["seconds"] = 0.4
	w = await _world()
	b = w.get_node_or_null("DeployBriefing") as DeployBriefing
	check(b != null, "briefing up again")
	await get_tree().create_timer(0.7).timeout
	await _frames(2)
	check(not is_instance_valid(b) or b.done, "briefing drops by itself after its timer")
	check(w.player.controls_enabled and w.hud.visible and w.hud.boot_t > 0.0, "no drop-in beat: controls on, HUD booting")
	w.queue_free()
	await _frames(3)

	# 5. Disabled in data: straight to the drop.
	LinkSequence.cfg("briefing")["enabled"] = false
	check(not DeployBriefing.active(), "briefing.enabled = false turns it off")
	LinkSequence.cfg("briefing")["enabled"] = true

	DeployBriefing.force = false
	RunEndScreen.hold_in_headless = false
	JobBoard.today_override = ""
	JobBoard.starters_override = -1
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
