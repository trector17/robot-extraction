extends Node
## Level-up screen after the run-end debrief (feedback 12/18 #6).
##   - extract or death with levels gained: no toast over the debrief, one
##     LevelUpScreen after it, then the mech bay
##   - several levels in one run share one screen (points, unlocks, next)
##   - the press that closes the debrief can't also close the level-up screen
##   - no level gained: straight to the mech bay as before
##   - milestone cards wait for the mech bay; level-ups outside raids still toast
## Run headless:  godot --headless --path . res://tests/level_up_screen_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var failures: int = 0
var checks: int = 0
var scenes: Array[String] = []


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


func _key() -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = KEY_SPACE
	ev.pressed = true
	return ev


func _toasts() -> Array:
	return get_tree().get_nodes_in_group(LevelToast.GROUP)


func _find(w: Node, n: String) -> Node:
	var f := w.find_children(n, "", true, false)
	return f[0] if f.size() > 0 else null


func _texts(n: Node) -> String:
	return "\n".join(n.find_children("*", "Label", true, false).map(func(l: Node) -> String: return (l as Label).text))


func _world() -> DeployWorld:
	scenes.clear()
	GameState.deploying_junk = false
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(10)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	return w


## Makes the run's own XP worth at least `xp` (through the real counters).
func _earn(w: Node, kills: int) -> void:
	var tr := RunTracker.find(w)
	tr.kills["normal"] = kills


func _run() -> void:
	print("== Level-up screen test ==")
	GameState.save_path = "user://level_up_test_save.json"
	HubState.save_path = "user://level_up_test_hub.json"
	LootVault.save_path = "user://level_up_test_vault.json"
	HubState.new_game()
	LootVault.new_game()
	GameState.new_game()
	RunEndScreen.hold_in_headless = true
	GameState.scene_change_requested.connect(func(n: String) -> void: scenes.append(n))

	print("-- extract, several levels")
	var w := await _world()
	Progression.xp = Progression.xp_for_level(5)
	_earn(w, 200)
	MilestoneToast.show_awards([{"id": "x", "tier": 1, "title": "T", "name": "Before"}])
	await _frames(2)
	check(_toasts().size() >= 1, "a milestone card is up when the run ends")
	w.end_run(true)
	var lv := Progression.level()
	check(lv >= 8, "the run crossed several levels (5 -> %d)" % lv)
	await _frames(3)
	check(_toasts().is_empty(), "no toast once the run is over (%d)" % _toasts().size())
	await _secs(RunEndScreen.OPEN_DELAY + RunEndScreen.MIN_HOLD + 0.4)
	var s := _find(w, "RunEndScreen") as RunEndScreen
	check(s != null and _toasts().is_empty() and _find(w, "LevelUpScreen") == null, "debrief is up alone")
	get_viewport().push_input(_key())
	check(s.revealed and scenes.is_empty(), "first key finishes the reveal")
	get_viewport().push_input(_key())
	var up := _find(w, "LevelUpScreen") as LevelUpScreen
	check(up != null and not s.visible and scenes.is_empty(), "second key opens the level-up screen, not the mech bay")
	if up == null:
		_finish()
		return
	get_viewport().push_input(_key())
	var held := _key()
	held.echo = true
	await _secs(LevelUpScreen.MIN_HOLD + 0.1)
	get_viewport().push_input(held)
	check(scenes.is_empty(), "the same press (bounce or key held down) doesn't skip it")
	var txt := _texts(up)
	check(txt.contains("PILOT LEVEL  5  →  %d" % lv), "old and new level shown")
	var pts := 0
	var missing: Array = []
	for l in range(6, lv + 1):
		pts += LevelRewards.points_at(l)
		for r in LevelRewards.at(l):
			if String(r["kind"]) != "perk_point" and not txt.contains(String(r["name"])):
				missing.append(r["name"])
	check(txt.contains("+%d perk points" % pts), "total perk points (+%d)" % pts)
	check(missing.is_empty() and up.find_child("Unlocks", true, false).get_child_count() > 1, "every unlock of every level listed (missing %s)" % str(missing))
	check(txt.contains("NEXT  " + LevelRewards.line(LevelRewards.upcoming(lv, 1)[0])), "next unlock shown")
	get_viewport().push_input(_key())
	check(scenes == ["garage"], "a fresh key goes on to the mech bay, once (%s)" % str(scenes))
	check(_toasts().is_empty(), "still no toast while the yard is up")
	w.queue_free()
	await _frames(4)
	check(_toasts().size() >= 1 and _toasts().all(func(t: Node) -> bool: return t is MilestoneToast), "held milestone cards play in the mech bay, no level card (%d)" % _toasts().size())
	for t in _toasts():
		t.queue_free()
	await _frames(2)

	print("-- level-up outside a raid")
	Progression.award_xp(Progression.xp_to_next(Progression.level()))
	await _frames(3)
	check(_toasts().any(func(t: Node) -> bool: return t is LevelToast), "still a toast")
	for t in _toasts():
		t.queue_free()
	await _frames(2)

	print("-- death with one level gained")
	w = await _world()
	Progression.xp = Progression.xp_for_level(8) - 1
	_earn(w, 4)
	w.end_run(false)
	check(Progression.level() == 8, "death XP crosses into Lv 8")
	await _secs(RunEndScreen.OPEN_DELAY + 0.2)
	s = _find(w, "RunEndScreen") as RunEndScreen
	s.finish_now()
	s.press()
	up = _find(w, "LevelUpScreen") as LevelUpScreen
	check(up != null and _texts(up).contains("7  →  8") and _texts(up).contains("+1 perk point  "), "level-up screen after LINK SEVERED")
	await _secs(LevelUpScreen.MIN_HOLD + 0.1)
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_A
	pad.pressed = true
	get_viewport().push_input(pad)
	check(scenes == ["garage"], "a pad button continues")
	w.queue_free()
	await _frames(3)

	print("-- no level gained")
	w = await _world()
	Progression.xp = Progression.xp_for_level(20)
	w.end_run(false)
	await _secs(RunEndScreen.OPEN_DELAY + 0.2)
	s = _find(w, "RunEndScreen") as RunEndScreen
	s.finish_now()
	s.press()
	check(_find(w, "LevelUpScreen") == null and scenes == ["garage"], "straight to the mech bay")
	w.queue_free()
	await _frames(3)
	check(not ToastGate.is_held(), "toasts are released")

	print("-- fits 1600x900")
	for span in [[7, 8], [1, 10], [1, 30]]:
		var u := LevelUpScreen.open_if_leveled(self, {"level_before": span[0], "level_after": span[1]})
		await _frames(3)
		check(u.panel.size.x <= 1600 and u.panel.size.y <= 900, "Lv %d -> %d: %s" % [span[0], span[1], u.panel.size])
		u.queue_free()
	_finish()


func _finish() -> void:
	RunEndScreen.hold_in_headless = false
	for p in ["user://level_up_test_save.json", "user://level_up_test_hub.json", "user://level_up_test_vault.json"]:
		SafeSave.remove_all(p)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
