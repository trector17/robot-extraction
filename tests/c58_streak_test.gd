extends Node
## C58 extract streak: each extract in a row adds +xp_step / +scrap_step to
## the next extract (capped at max_steps), a severed link or a crash resets
## it, junkyard bot runs never touch it. Checks the pure rules, real
## DeployWorld extracts and deaths (XP row, banked Scrap, run-end screen line,
## LAST RUN board), the crash settle, save/load and the mech bay pill.
## Uses separate save files, so your real saves are untouched.
##
## Run headless:  godot --headless --path . res://tests/c58_streak_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const GarageScript := preload("res://scripts/garage/garage.gd")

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


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _run() -> void:
	print("== C58 extract streak test ==")
	GameState.save_path = "user://c58_test_save.json"
	HubState.save_path = "user://c58_test_hub.json"
	LootVault.save_path = "user://c58_test_loot.json"
	HubState.new_game()
	LootVault.new_game()
	GameState.new_game()
	Progression.toasts_enabled = false

	_test_rules()
	await _test_live_runs()
	_test_crash_and_save()
	await _test_garage_pill()

	for p in ["user://c58_test_save.json", "user://c58_test_hub.json", "user://c58_test_loot.json"]:
		SafeSave.remove_all(p)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_rules() -> void:
	print("-- rules")
	var cfg := ExtractStreak.cfg()
	check(not cfg.is_empty() and cfg.has("xp_step") and cfg.has("max_steps"), "tuning lives in data/progression.json extract_streak")
	Progression.lifetime["extract_streak"] = 0
	var r := ExtractStreak.settle(true, false)
	check(int(r["after"]) == 1 and is_zero_approx(float(r["xp_bonus"])), "first extract starts the streak, pays nothing yet")
	r = ExtractStreak.settle(true, false)
	check(int(r["after"]) == 2 and is_equal_approx(float(r["xp_bonus"]), float(cfg["xp_step"])), "second extract pays one step (+%d%%)" % int(float(r["xp_bonus"]) * 100))
	for i in 10:
		r = ExtractStreak.settle(true, false)
	var cap := float(cfg["xp_step"]) * int(cfg["max_steps"])
	check(is_equal_approx(float(r["xp_bonus"]), cap) and is_equal_approx(float(r["scrap_bonus"]), float(cfg["scrap_step"]) * int(cfg["max_steps"])), "bonus caps at max_steps (+%d%%)" % int(round(cap * 100)))
	check(ExtractStreak.best() == 12, "best streak recorded (%d)" % ExtractStreak.best())
	r = ExtractStreak.settle(true, true)
	check(bool(r["junk"]) and int(r["after"]) == 12 and is_zero_approx(float(r["xp_bonus"])), "junk extract neither builds nor pays the streak")
	r = ExtractStreak.settle(false, true)
	check(int(r["after"]) == 12 and int(r["lost"]) == 0, "junk death doesn't reset it")
	r = ExtractStreak.settle(false, false)
	check(int(r["after"]) == 0 and int(r["lost"]) == 12 and ExtractStreak.current() == 0, "a severed link resets it")
	check(ExtractStreak.result_line(r).contains("lost (was 12)"), "loss line: %s" % ExtractStreak.result_line(r))
	check(ExtractStreak.scrap_extra(200, {"scrap_bonus": 0.15}) == 30, "Scrap extra rounds the share of the haul")


func _world(junk: bool) -> DeployWorld:
	GameState.deploying_junk = junk
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await frames(10)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for rb in get_tree().get_nodes_in_group("robots"):
		if rb != w.player:
			(rb as Node).process_mode = Node.PROCESS_MODE_DISABLED
	return w


func _free(w: DeployWorld) -> void:
	for n in get_tree().root.find_children("RunEndScreen", "", true, false):
		n.queue_free()
	w.queue_free()
	GameState.deploying_junk = false
	await frames(3)


func _test_live_runs() -> void:
	print("-- live runs")
	Progression.lifetime["extract_streak"] = 3
	var w := await _world(false)
	RunTracker.find(w).elapsed = 60.0
	w.player.cargo_scrap = 200
	var scrap0 := GameState.scrap
	w.end_run(true)
	var d := Progression.last_debrief
	var st: Dictionary = d.get("streak", {})
	var want := int(round(int(d["run_xp"]) - int(d.get("streak_bonus", 0))) * 0.15)
	check(int(st.get("before", -1)) == 3 and int(st.get("after", -1)) == 4, "extract on streak 3 -> 4")
	check(int(d.get("streak_bonus", 0)) > 0 and abs(int(d["streak_bonus"]) - want) <= 1, "XP debrief adds +15%% (%d XP)" % int(d.get("streak_bonus", 0)))
	check(GameState.scrap - scrap0 == 230, "banked Scrap gets +15%% (200 -> %d)" % (GameState.scrap - scrap0))
	check(GameState.last_report.contains("Extract streak 4"), "LAST RUN names the streak: %s" % GameState.last_report)
	await get_tree().create_timer(RunEndScreen.OPEN_DELAY + 0.2).timeout
	var sl := get_tree().root.find_child("StreakLine", true, false) as Label
	check(sl != null and sl.text.contains("+30 Scrap"), "run-end screen shows the streak line (%s)" % (sl.text if sl else "-"))
	var deb := get_tree().root.find_children("*", "RunDebrief", true, false)
	var row_ok := false
	if not deb.is_empty():
		for r in (deb[0] as RunDebrief).rows:
			if int(r["xp"]) == int(d.get("streak_bonus", -1)):
				row_ok = true
	check(row_ok, "XP column has an Extract streak row")
	await _free(w)

	print("-- junk run keeps the streak, no bonus")
	w = await _world(true)
	w.player.cargo_scrap = 100
	scrap0 = GameState.scrap
	w.end_run(true)
	d = Progression.last_debrief
	check(ExtractStreak.current() == 4 and int(d.get("streak_bonus", 0)) == 0 and GameState.scrap - scrap0 == 100, "junk extract: streak stays 4, no XP or Scrap bonus")
	await _free(w)

	print("-- a death resets it")
	w = await _world(false)
	w.end_run(false)
	check(ExtractStreak.current() == 0 and GameState.last_report.contains("streak lost (was 4)"), "death resets the streak (%s)" % GameState.last_report)
	await _free(w)


func _test_crash_and_save() -> void:
	print("-- crash settle and save")
	Progression.lifetime["extract_streak"] = 2
	GameState.begin_run({"map": MapDB.default_map(), "junk": false})
	check(GameState.settle_abandoned_run() and ExtractStreak.current() == 0, "a crash mid-run resets the streak")
	Progression.lifetime["extract_streak"] = 5
	GameState.save_game()
	Progression.lifetime["extract_streak"] = 0
	GameState.load_game()
	check(ExtractStreak.current() == 5, "streak survives save/load")


func _test_garage_pill() -> void:
	print("-- mech bay pill")
	Progression.last_debrief = {}
	Progression.lifetime["extract_streak"] = 2
	var g: Node = GarageScript.new()
	add_child(g)
	await frames(4)
	var pill := g.find_child("StreakPill", true, false) as Label
	check(pill != null and pill.text.contains("STREAK 2") and pill.text.contains("+10%"), "streak pill: '%s'" % (pill.text if pill else "-"))
	check(pill != null and pill.tooltip_text.contains("Junkyard"), "pill tooltip explains the rules")
	# Review fix: 13 px floor, and the pill sits on the reason line, not the
	# pre-deploy strip, so the strip still fits the centre column (C125).
	check(pill != null and pill.get_theme_font_size("font_size") >= UiFont.MIN_SIZE, "pill uses the %d px text floor" % UiFont.MIN_SIZE)
	check(pill != null and pill.get_parent() != g.check_row and pill.tooltip_text.contains("next extract"), "pill is off the pre-deploy strip; full status in its tooltip")
	check((g.check_row as Control).get_combined_minimum_size().x <= 800.0, "pre-deploy strip still fits the centre column (min %d)" % int(g.check_row.get_combined_minimum_size().x))
	g.queue_free()
	await frames(2)
