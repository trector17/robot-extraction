extends Node
## C62 HOT ZONE test: high alert flips the yard hot (with hysteresis), hot
## Scrap pays scrap_mult through LootInteract.give_drops, kills and searches
## made while hot add a "HOT ZONE bonus" debrief XP line, and the HUD tag,
## banner and log line appear.
##
## Run headless:  godot --headless --path . res://tests/hot_zone_test.tscn

var failures: int = 0
var checks: int = 0


class FakeWorld:
	extends Node3D
	var player: PlayerRobot
	var director: EnemyDirector
	var hud: Node
	var map_id: String = "rustfield"
	var logs: Array = []
	var banners: Array = []

	func _ready() -> void:
		add_to_group("yard")

	func log_msg(text: String, _cat: String = "") -> void:
		logs.append(text)
		print("      [log] ", text)

	func _banner(text: String, _seconds: float, _priority: int = 1) -> bool:
		banners.append(text)
		return true

	func spawn_part_pickup(_id: String, _pos: Vector3, _inst: Dictionary = {}) -> void:
		pass

	func on_item_found(_id: String) -> void:
		pass

	func has_log(sub: String) -> bool:
		for l in logs:
			if String(l).contains(sub):
				return true
		return false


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


func _run() -> void:
	print("== HOT ZONE test ==")
	GameState.save_path = "user://hot_zone_test_save.json"
	GameState.new_game()
	GameState.deploying_junk = false

	var w := FakeWorld.new()
	add_child(w)
	var pl := PlayerRobot.new()
	pl.name = "Player"
	pl.setup(GameState.active_loadout(), "player", false)
	pl.position = Vector3(0, 0.3, 80)
	w.add_child(pl)
	pl.controls_enabled = false
	w.player = pl
	await _frames(2)

	# 1. No director in the tree: everything pays 1x.
	check(EnemyDirector.hot_mult(pl, "scrap_mult") == 1.0, "no director: scrap mult 1.0")

	var d := EnemyDirector.new()
	d.world = w
	d.map_id = w.map_id
	d.alert_cfg = EnemyDirector.DEFAULT_ALERT.duplicate(true)
	d.alert_cfg["waves"] = []  # no reinforcement waves in this test
	d.rng = RandomNumberGenerator.new()
	d.process_mode = Node.PROCESS_MODE_DISABLED
	w.add_child(d)
	w.director = d
	var hud := Control.new()
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	w.add_child(hud)
	w.hud = hud
	var hz := HotZone.attach(w)
	check(hz != null and hz.badge != null and hz.badge.get_parent() == hud, "HotZone.attach puts the tag on the HUD")
	var flips: Array = []
	d.hot_zone_changed.connect(func(on: bool) -> void: flips.append(on))

	# 2. Data
	var cfg := d.hot_cfg()
	check(float(cfg["enter_pct"]) == 55.0 and float(cfg["exit_pct"]) == 35.0, "hot_zone thresholds from data/maps.json (55 / 35)")
	check(is_equal_approx(float(cfg["scrap_mult"]), 1.25) and is_equal_approx(float(cfg["xp_mult"]), 1.2), "hot_zone payouts from data (Scrap x1.25, XP x1.2)")
	check(HotZone.payout_text(cfg) == "Scrap x1.25 · XP x1.2", "payout text '%s'" % HotZone.payout_text(cfg))

	# 3. Cold: badge hidden at low alert, scrap pays 1x.
	await _frames(2)
	check(not d.hot_zone and not hz.badge.visible, "cold yard at 0% alert, tag hidden")
	var s0 := pl.cargo_scrap
	LootInteract.give_drops(pl, [{"kind": "scrap", "amount": 20}], null)
	check(pl.cargo_scrap - s0 == 20, "cold scrap pays 20 for 20 (%d)" % (pl.cargo_scrap - s0))
	d.add_alert(30.0, "test")
	await _frames(2)
	check(not d.hot_zone and hz.badge.visible, "30% alert: still cold, the alert meter shows")

	# 4. Hot at 55%+
	d.add_alert(30.0, "test")
	await _frames(2)
	check(d.hot_zone and flips == [true], "60% alert turns the yard hot (one signal)")
	check(EnemyDirector.hot_mult(pl, "scrap_mult") == 1.25 and EnemyDirector.hot_mult(pl, "xp_mult") == 1.2, "hot multipliers live")
	check(hz.badge.visible, "HOT ZONE tag visible")
	check(w.has_log("HOT ZONE") and not w.banners.is_empty() and String(w.banners[0]).begins_with("HOT ZONE"), "HOT ZONE banner and log line")
	s0 = pl.cargo_scrap
	LootInteract.give_drops(pl, [{"kind": "scrap", "amount": 20}], null)
	check(pl.cargo_scrap - s0 == 25, "hot scrap pays 25 for 20 (%d)" % (pl.cargo_scrap - s0))
	check(w.has_log("HOT ZONE +5"), "scrap log names the hot bonus")

	# 5. XP: a tracker counts kills/searches made while hot.
	var rt := RunTracker.new()
	w.add_child(rt)
	rt.note_kill("normal")
	rt.note("search", "box")
	# 6. Hysteresis: 45% stays hot, below 35% cools.
	d._set_alert(45.0)
	check(d.hot_zone, "45% alert stays hot (hysteresis)")
	d._set_alert(30.0)
	await _frames(2)
	check(not d.hot_zone and flips == [true, false], "30% alert cools the yard")
	check(w.has_log("cooled off"), "cool-off log line")
	check(EnemyDirector.hot_mult(pl, "scrap_mult") == 1.0, "cold again: scrap 1x")
	rt.note_kill("normal")
	check(int(rt.hot_kills.get("normal", 0)) == 1 and int(rt.kills.get("normal", 0)) == 2, "only the hot kill counts as hot (1 of 2)")
	check(int(rt.hot_searches.get("box", 0)) == 1, "hot search counted")
	var c := rt.counts(true)
	var b := RunTracker.compute_breakdown(c, true)
	var xcfg := Progression.xp_cfg()
	var kxp := int((xcfg.get("kill", {}) as Dictionary).get("normal", 25))
	var cxp: Dictionary = xcfg.get("container", {})
	var sxp := int(cxp.get("box", cxp.get("default", 12)))
	var want := int(round((kxp + sxp) * 0.2))
	var got := -1
	for l in b["lines"]:
		if String(l["label"]) == "HOT ZONE bonus":
			got = int(l["xp"])
	check(got == want and want > 0, "debrief HOT ZONE bonus line: %d XP (want %d)" % [got, want])
	var c_cold := c.duplicate(true)
	c_cold["hot_kills"] = {}
	c_cold["hot_searches"] = {}
	var b_cold := RunTracker.compute_breakdown(c_cold, true)
	check(int(b["run_xp"]) > int(b_cold["run_xp"]), "hot run pays more XP (%d > %d)" % [int(b["run_xp"]), int(b_cold["run_xp"])])
	rt.finished = true

	print("== %d/%d checks passed ==" % [checks - failures, checks])
	get_tree().quit(1 if failures > 0 else 0)
