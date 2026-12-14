extends Node
## C122 (playtest 2 ECON ideas): Fame progress bar ("REGULAR 32/75") on the
## hub wallet, the Neural Link terminal screen and the Pilot screen; the Job
## Board always pins a Fame-paying note; Real economy pilots get one-off
## starter jobs (already tracked, free slot, paid once, one at a time).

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


func _run() -> void:
	print("== C122 Fame bar + Fame jobs + starter jobs ==")
	GameState.save_path = "user://c122_test_save.json"
	HubState.save_path = "user://c122_test_hub.json"
	LootVault.save_path = "user://c122_test_loot.json"
	HubState.new_game()
	LootVault.new_game()
	GameState.new_game()
	Progression.reset()
	_test_bar_math()
	_test_fame_guarantee()
	_test_starters()
	await _test_screens()
	JobBoard.today_override = ""
	JobBoard.starters_override = -1
	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_bar_math() -> void:
	print("-- Fame bar text and ratio")
	check(FameRank.bar_text(32) == "REGULAR 32/75", "32 Fame reads REGULAR 32/75 (%s)" % FameRank.bar_text(32))
	check(FameRank.bar_text(0) == "NEWCOMER 0/25", "fresh pilot: NEWCOMER 0/25 (%s)" % FameRank.bar_text(0))
	check(FameRank.bar_text(75) == "CONTENDER 75/175", "exactly on a threshold starts the next band (%s)" % FameRank.bar_text(75))
	check(FameRank.bar_text(412) == "LEGEND 412 (TOP)", "top rank has no next (%s)" % FameRank.bar_text(412))
	var b := FameRank.bar(50)
	check(is_equal_approx(float(b["ratio"]), 0.5) and int(b["next"]) == 75, "bar fills through the rank's band (25..75 at 50 = half)")
	check(is_equal_approx(float(FameRank.bar(0)["ratio"]), 0.0) and is_equal_approx(float(FameRank.bar(999)["ratio"]), 1.0), "empty at 0, full at the top")


func _test_fame_guarantee() -> void:
	print("-- the daily board always pays Fame")
	var only_rust := func(m: String) -> bool: return m == "rustfield"
	var all_maps := func(_m: String) -> bool: return true
	var no_fame_days := 0
	var bad_shape := 0
	var swaps_seen := false
	for i in 90:
		var day := "2028-01-%02d-%d" % [(i % 28) + 1, i]
		var lv := 1 if i < 45 else 12
		var r := JobBoard.roll(day, lv, only_rust if i < 45 else all_maps)
		var fame := 0
		var hub := 0
		for id in r:
			if int(JobBoard.def(String(id)).get("fame", 0)) > 0:
				fame += 1
			if String(JobBoard.def(String(id)).get("kind", "")) == "hub":
				hub += 1
			if lv == 1 and int(JobBoard.def(String(id)).get("min_level", 1)) > 1:
				bad_shape += 1
		if fame == 0:
			no_fame_days += 1
		if r.size() != 4 or hub != 1:
			bad_shape += 1
		if fame == 1:
			swaps_seen = true
	check(no_fame_days == 0, "every rolled board has at least one Fame note (90 days, Lv1 and Lv12)")
	check(bad_shape == 0, "still 3 run + 1 hub notes, all within the pilot's level")
	check(swaps_seen, "boards often hold exactly one (the guarantee, not a Fame flood)")
	check(JobBoard.roll("2028-02-03", 1, only_rust) == JobBoard.roll("2028-02-03", 1, only_rust), "same day, same notes")
	# A carried-over Fame job already covers the day: no swap needed.
	var r2 := JobBoard.roll("2028-02-04", 1, only_rust, ["arena_win"])
	check(r2.size() == 3 and not r2.has("arena_win"), "a pinned Fame note counts toward the guarantee (%s)" % str(r2))
	# Live board.
	JobBoard.starters_override = 0
	HubState.flags.erase("jobs")
	JobBoard.today_override = "2028-03-01"
	check(JobBoard.offers().size() == 4 and JobBoard.fame_offers().size() >= 1, "today's board pins a Fame note (%s)" % str(JobBoard.offers()))


func _test_starters() -> void:
	print("-- Real economy starter jobs")
	HubState.flags.erase("jobs")
	JobBoard.starters_override = 0
	JobBoard.today_override = "2028-04-01"
	check(JobBoard.current_starter() == "" and JobBoard.offers().size() == 4, "playtest profile: no starter notes")
	HubState.flags.erase("jobs")
	JobBoard.starters_override = 1
	var order: Array = JobBoard.starter_order()
	check(order.size() >= 3, "a short chain of starter jobs (%d)" % order.size())
	var offers := JobBoard.offers()
	check(offers.size() == 5 and String(offers[0]) == String(order[0]), "Real economy: the first starter is pinned first, beside 4 daily notes (%s)" % str(offers))
	var s0 := String(order[0])
	check(JobBoard.status(s0) == "active" and JobBoard.tracked_count() == 0, "starter is already tracked and uses no tracking slot")
	var daily: Array = offers.slice(1)
	check(JobBoard.take(String(daily[0])) and JobBoard.take(String(daily[1])), "two daily jobs can still be tracked")
	check(JobBoard.tracked().size() == 3 and JobBoard.hud_lines().size() == 3, "HUD lists the starter too")
	check(not JobBoard.drop(s0), "a starter can't be dropped")
	GameState.extracts += JobBoard.target(s0)
	check(JobBoard.status(s0) == "ready", "extracting finishes it")
	var cr := HubState.credits
	var fm := HubState.fame
	var d := JobBoard.def(s0)
	check(JobBoard.claim(s0) and HubState.credits == cr + int(d["credits"]) and HubState.fame == fm + int(d["fame"]), "claim pays %s" % JobBoard.reward_text(d))
	check(int(d["fame"]) > 0 and int(d["credits"]) >= 200, "starter pay is a real boost (Cr and Fame)")
	var s1 := JobBoard.current_starter()
	check(s1 == String(order[1]) and JobBoard.offers()[0] == s1, "the next starter is pinned right away (%s)" % s1)
	check(JobBoard.progress(s1) == 0, "it counts from when it was pinned")
	# New day: the starter stays, the paid one never comes back.
	JobBoard.today_override = "2028-04-02"
	check(JobBoard.current_starter() == s1 and not JobBoard.offers().has(s0), "a new day keeps the current starter; the paid one is gone")
	HubState.save_game()
	HubState.flags = {}
	HubState.load_game()
	check(JobBoard.current_starter() == s1 and (JobBoard.state()["starters_done"] as Array).has(s0), "starter progress survives save/load")
	# Finish the rest of the chain.
	for id in order.slice(1):
		var sid := String(id)
		check(JobBoard.current_starter() == sid, "starter %s up" % sid)
		var e: Dictionary = (JobBoard.state()["taken"] as Dictionary)[sid]
		e["base"] = -JobBoard.target(sid) * 10  # finish it
		check(JobBoard.claim(sid), "%s paid" % sid)
	check(JobBoard.current_starter() == "", "after the chain no more starters")
	JobBoard.today_override = "2028-04-03"
	check(JobBoard.current_starter() == "" and JobBoard.offers().size() == 4, "and never again on later days")
	# A veteran Real save gets none.
	HubState.flags.erase("jobs")
	var xp0 := Progression.xp
	Progression.xp = Progression.xp_for_level(int(JobBoard.data()["starters"]["max_level"]))
	check(JobBoard.current_starter() == "", "a pilot at max_level or above gets no starter notes")
	Progression.xp = xp0
	HubState.flags.erase("jobs")


func _test_screens() -> void:
	print("-- the bar on screen")
	JobBoard.starters_override = 1
	JobBoard.today_override = "2028-05-01"
	HubState.fame = 32
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Tester"
	var hub: Node = load("res://scripts/hub/hub.gd").new()
	add_child(hub)
	await _frames(6)
	var w: RichTextLabel = hub.get("wallet_label")
	var txt := w.get_parsed_text()
	check(txt.contains("REGULAR") and txt.contains("32/75 FAME"), "hub wallet shows REGULAR [bar] 32/75 FAME (%s)" % txt.replace("\n", " | "))
	var term: Node = null
	for n in hub.find_children("*", "Node3D", true, false):
		if n.get_script() and String(n.get_script().resource_path).ends_with("pilot_terminal.gd"):
			term = n
	check(term != null, "Neural Link terminal found")
	if term:
		var fl: Label3D = term.get("fame_label")
		check(fl.text == "FAME  REGULAR 32/75", "terminal screen reads FAME  REGULAR 32/75 (%s)" % fl.text)
		var fill: MeshInstance3D = term.get("fame_fill")
		check(fill.visible and is_equal_approx(fill.scale.x, 0.14), "terminal bar fill at 7/50 of the band (%.3f)" % fill.scale.x)
		HubState.change("fame", 18, "test")
		await _frames(2)
		check(fl.text == "FAME  REGULAR 50/75" and is_equal_approx(fill.scale.x, 0.5), "terminal updates when Fame changes (%s)" % fl.text)
		check(hub.get("wallet_label").get_parsed_text().contains("50/75"), "wallet updates too")
		var ps: PilotScreen = term.call("open_screen")
		await _frames(3)
		check(ps.fame_label.text == "REGULAR 50/75", "Pilot screen header shows the Fame bar (%s)" % ps.fame_label.text)
	# Job board: starter note first, Fame tab on Fame notes.
	var wall: Node3D = null
	for n in hub.find_children("*", "Node3D", true, false):
		if n.get_script() and String(n.get_script().resource_path).ends_with("contract_wall.gd"):
			wall = n
	check(wall != null, "Job Board found")
	if wall:
		wall.call("rebuild")
		var notes: Array = wall.get("notes")
		check(notes.size() == 5 and String(notes[0]["cid"]).begins_with("starter_"), "the cork shows the starter plus 4 daily notes on one page")
		var tabs := 0
		for nd in notes:
			if (nd["tilt"] as Node3D).get_node_or_null("FameTab") != null:
				tabs += 1
		check(tabs >= 2, "Fame notes (starter + daily Fame job) wear the violet FAME tab (%d)" % tabs)
		check(String((notes[0]["text"] as Label3D).text).begins_with("STARTER"), "starter note is labelled")
	hub.queue_free()
	await _frames(2)
