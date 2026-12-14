extends Node
## C89 milestones and titles: data shape (15 tracks x 4 tiers), tiers awarded
## from every source kind (Progression.lifetime, HubState.stats via
## bump_stat, HubState Fame, GameState.scrap_banked) on save, burst toasts,
## run tracker kill-by-type / search counters, titles (auto-wear the first,
## equip only earned ones, Progression.title() shows it), save + load, old
## saves catching up, and the Milestones page opening from the Pilot screen.
## Uses separate save files.
##
## Run headless:  godot --headless --path . res://tests/c89_milestones_test.tscn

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


func _toasts() -> Array:
	return get_tree().root.get_children().filter(func(n: Node) -> bool: return n is MilestoneToast)


func _run() -> void:
	GameState.save_path = "user://c89_test_save.json"
	HubState.save_path = "user://c89_test_hub.json"
	LootVault.save_path = "user://c89_test_loot.json"
	HubState.new_game()
	LootVault.new_game()
	GameState.new_game()
	Progression.toasts_enabled = false

	print("-- data")
	var defs := Milestones.defs()
	check(defs.size() == 15 and Milestones.total_count() == 60, "15 tracks, 60 tiered goals (%d)" % Milestones.total_count())
	var titles := {}
	var ok := true
	for d in defs:
		var g: Array = d.get("goals", [])
		var t: Array = d.get("titles", [])
		if g.size() != 4 or t.size() != 4 or not Milestones.categories().has(String(d.get("cat", ""))):
			ok = false
		for i in range(1, g.size()):
			if int(g[i]) <= int(g[i - 1]):
				ok = false
		for x in t:
			if titles.has(x):
				ok = false
			titles[x] = true
		if not ["lifetime", "stat", "hub", "game", "level"].has(String(d.get("source", "")).get_slice(":", 0)):
			ok = false
	check(ok, "every track: 4 rising goals, 4 unique titles, a known category and source")

	print("-- awards")
	check(Milestones.earned_count() == 0 and Milestones.check().is_empty(), "a new pilot has no milestones")
	Progression.lifetime["extracts"] = 5
	var got := Milestones.check()
	check(got.size() == 1 and String(got[0]["id"]) == "extracts" and int(got[0]["tier"]) == 1 and String(got[0]["title"]) == "Lift Rider", "5 extracts -> Lift Rider I")
	check(Milestones.check().is_empty(), "an earned tier is not awarded twice")
	check(Progression.title() == "Lift Rider", "first title is worn straight away before any level title (%s)" % Progression.title())
	HubState.bump_stat("boss_kills")
	check(Milestones.tier("bosses") == 1, "a boss kill (HubState stat) awards Boss Slayer I on save")
	HubState.change("fame", 200, "test_fame")
	check(Milestones.tier("fame") == 2, "200 Fame reaches Known Name II (%d)" % Milestones.tier("fame"))
	GameState.scrap_banked = 10000
	GameState.save_game()
	check(Milestones.tier("scrap") == 3, "10,000 Scrap banked jumps to Scrap Baron III in one check")
	check(Milestones.earned_count() == 7, "7 tiers so far (%d)" % Milestones.earned_count())
	var pr := Milestones.progress("scrap")
	check(int(pr["goal"]) == 40000 and int(pr["value"]) == 10000 and not bool(pr["maxed"]), "progress shows the next goal (%s)" % str(pr))

	print("-- toasts")
	Progression.toasts_enabled = true
	HubState.stats["arena_wins"] = 1
	Milestones.check()
	await frames(2)
	var ts := _toasts()
	check(ts.size() == 1 and ((ts[0] as MilestoneToast).find_child("Title", true, false) as Label).text.contains("Ring Rookie"), "a single award shows a toast with its new title")
	for t in ts:
		t.queue_free()
	HubState.stats["casino_hands"] = 600
	Milestones.check()
	await frames(2)
	ts = _toasts()
	check(ts.size() == 1 and ((ts[0] as MilestoneToast).find_child("Big", true, false) as Label).text.begins_with("3 new"), "a burst of tiers shows one combined toast")
	for t in ts:
		t.queue_free()
	Progression.toasts_enabled = false
	await frames(1)

	print("-- run tracker counters")
	var rt := RunTracker.new()
	add_child(rt)
	rt.kills = {"normal": 4, "elite": 10, "rival": 1, "boss": 0}
	rt.searches = {"box": 20, "locker": 5}
	rt.finish(false)
	check(int(Progression.lifetime.get("kills_elite", 0)) == 10 and int(Progression.lifetime.get("searches", 0)) == 25, "a finished run adds kills by type and searches to the lifetime record")
	GameState.save_game()
	check(Milestones.tier("elites") == 1 and Milestones.tier("searches") == 1, "elite kills and searches reach their first tier")
	rt.queue_free()

	print("-- titles")
	check(not Milestones.equip("Titan Breaker"), "an unearned title can't be worn")
	check(Milestones.equip("Giant Killer") and Progression.title() == "Giant Killer", "an earned milestone title is worn")
	Progression.xp = Progression.xp_for_level(13)
	check(Milestones.has_title("Yard Regular") and Milestones.equip("Yard Regular") and Progression.title() == "Yard Regular", "level titles (C43) are in the same list")
	check(Milestones.equip("") and Progression.title() == "Yard Regular", "wearing none falls back to the level title")
	Milestones.equip("Scrap Baron")

	print("-- save / load")
	var before := Milestones.earned.duplicate()
	GameState.save_game()
	Progression.reset()
	check(Milestones.earned_count() == 0, "reset clears milestones")
	GameState.load_game()
	check(Milestones.earned == before and Progression.title() == "Scrap Baron", "save + load keeps tiers and the worn title")
	var d := Progression.to_dict()
	d.erase("milestones")
	Progression.from_dict(d)
	check(Milestones.earned_count() == 0, "a save from before C89 loads with no tiers")
	GameState.save_game()
	check(Milestones.earned == before, "and catches up on the next save (%d tiers)" % Milestones.earned_count())

	print("-- page")
	var ps := PilotScreen.new()
	add_child(ps)
	await frames(2)
	check(ps.milestones_button != null and ps.milestones_button.text.begins_with("MILESTONES  %d/60" % Milestones.earned_count()), "Pilot screen has the MILESTONES button (%s)" % ps.milestones_button.text)
	ps.milestones_button.pressed.emit()
	await frames(2)
	var page := ps.milestones_page
	check(page != null and page.cards.size() == 15, "the button opens the Milestones page with a card per track")
	check(Milestones.unseen.is_empty(), "opening the page marks new tiers seen")
	var tb := page.find_child("Title_Lift_Rider", true, false) as Button
	check(tb != null, "earned titles are listed")
	if tb:
		tb.pressed.emit()
	await frames(2)
	check(Progression.title() == "Lift Rider" and ps.callsign_label.text.contains("Lift Rider"), "picking a title wears it and the Neural Link shows it (%s)" % ps.callsign_label.text)
	page.close()
	await frames(2)
	check(not is_instance_valid(ps.milestones_page) or ps.milestones_page.is_queued_for_deletion(), "BACK returns to the Neural Link")
	ps.queue_free()
	await frames(1)

	print("-- garage reset")
	# The Garage resets GameState before HubState: the old pilot's hub stats
	# and Fame must not award milestones to the fresh pilot in between.
	HubState.stats["boss_kills"] = 5
	HubState.fame = 600
	HubState.save_game()
	check(Milestones.tier("bosses") >= 1 and Milestones.tier("fame") >= 1, "old pilot has hub milestones before the reset")
	GameState.new_game()
	check(Milestones.earned_count() == 0, "GameState.new_game doesn't award the old pilot's hub stats (%d tiers)" % Milestones.earned_count())
	HubState.new_game()
	LootVault.new_game()
	check(Milestones.earned_count() == 0 and Progression.title() == "", "after a full reset the new pilot has no milestones or title (%d)" % Milestones.earned_count())
	GameState.load_game()
	check(Milestones.earned_count() == 0, "the reset save holds no milestones")

	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(p)
	print("c89 milestones: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
