extends Node
## C91 (H35): post-Lv30 Link Sync ranks. XP keeps counting past the cap,
## ranks give capped perk points, titles and sync-locked paint finishes, a
## toast and the Sync badge / bar on the Pilot screen. No paid track.
## Uses separate save files.
##
## Run headless:  godot --headless --path . res://tests/c91_link_sync_test.tscn

const Paint := preload("res://scripts/custom/robot_paint.gd")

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
	print("== C91 Link Sync test ==")
	GameState.save_path = "user://c91_test_save.json"
	HubState.save_path = "user://c91_test_hub.json"
	LootVault.save_path = "user://c91_test_loot.json"
	HubState.new_game()
	LootVault.new_game()
	GameState.new_game()
	Progression.reset()

	_test_ranks()
	_test_points_titles()
	_test_paint()
	await _test_award_toast()
	_test_save_load()
	await _test_pilot_screen()

	Progression.reset()
	for p in ["user://c91_test_save.json", "user://c91_test_hub.json", "user://c91_test_loot.json"]:
		SafeSave.remove_all(p)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_ranks() -> void:
	print("-- ranks from XP past Lv30")
	var s := LinkSync.start_xp()
	var per := LinkSync.xp_per_rank()
	check(s == Progression.xp_for_level(Progression.max_level()) and per > 0, "Sync starts at the Lv30 threshold (%d), %d XP a rank" % [s, per])
	check(LinkSync.rank_for_xp(s - 1) == 0 and LinkSync.rank_for_xp(s) == 0 and LinkSync.rank_for_xp(s + per - 1) == 0, "rank 0 until a full rank past Lv30")
	check(LinkSync.rank_for_xp(s + per) == 1 and LinkSync.rank_for_xp(s + per * 7 + 10) == 7, "ranks count every %d XP" % per)
	check(LinkSync.rank_for_xp(s + per * 100000) == LinkSync.max_rank(), "ranks cap at max_rank %d" % LinkSync.max_rank())
	var sp := LinkSync.progress(s + per * 3 + 250)
	check(int(sp["rank"]) == 3 and int(sp["into"]) == 250 and int(sp["need"]) == per, "progress shows XP into the next rank: %s" % str(sp))
	check(not LinkSync.active(s - 1) and LinkSync.active(s), "the Sync track is live from Lv30")
	check(LinkSync.season_id() == "", "seasons are a data hook only (no season id)")
	check(int(LinkSync.tier(0)["index"]) == -1 and String(LinkSync.tier(1)["name"]) == "Copper" and String(LinkSync.tier(12)["name"]) == "Gold", "badge tier follows the rank")
	check(int(LinkSync.tier(25)["pips"]) > int(LinkSync.tier(1)["pips"]), "higher tiers get more pips (shape, not just colour)")


func _test_points_titles() -> void:
	print("-- perk points and titles")
	var s := LinkSync.start_xp()
	var per := LinkSync.xp_per_rank()
	Progression.xp = s
	var base := Progression.points_total()
	check(base == 29 + LevelRewards.bonus_points(30), "Lv30 Sync 0: no Sync points yet (%d)" % base)
	check(Progression.title() == "Scrapline Ace", "Lv30 Sync 0 keeps the level title")
	Progression.xp = s + per * 3
	check(Progression.points_total() == base + 1, "Sync 3 gives one extra perk point")
	Progression.xp = s + per * 5
	check(Progression.title() == "Deep Link" and LinkSync.title() == "Deep Link", "Sync 5 title replaces the level title (%s)" % Progression.title())
	Progression.xp = s + per * 60
	check(Progression.points_total() == base + LinkSync.max_perk_points(), "Sync perk points cap at %d" % LinkSync.max_perk_points())
	check(Progression.level() == 30, "level stays 30")
	var pts := 0
	for r in range(1, 61):
		pts += LinkSync.points_at(r)
	check(pts == LinkSync.max_perk_points(), "points_at adds up to the cap")
	check(LinkSync.at(1).any(func(x: Dictionary) -> bool: return String(x["kind"]) == "title"), "Sync 1 gives a title")
	var up := LinkSync.upcoming(0, 3)
	check(up.size() == 3 and int(up[0]["sync"]) == 1, "upcoming starts at Sync 1: %s" % str(up.map(func(x: Dictionary) -> String: return LinkSync.line(x))))
	Progression.xp = 0


func _test_paint() -> void:
	print("-- sync-locked paint finishes")
	var s := LinkSync.start_xp()
	var per := LinkSync.xp_per_rank()
	var req: Dictionary = Paint.FINISHES["sync_pearl"]["unlock"]
	Progression.xp = s + per
	check(not Paint.unlocked(req), "Sync pearl is locked at Sync 1")
	Progression.xp = s + per * 2
	check(Paint.unlocked(req) and not Paint.unlocked(Paint.FINISHES["ghost_weave"]["unlock"]), "Sync 2 unlocks Sync pearl, not Ghost weave")
	check(Paint.unlock_text(req).begins_with("Unlocks at Link Sync rank 2"), "locked finish says the Sync rank: %s" % Paint.unlock_text(req))
	check(LinkSync.at(2).any(func(x: Dictionary) -> bool: return String(x["kind"]) == "finish"), "Sync 2 lists the finish as a reward")
	check(LevelRewards.all().all(func(r: Dictionary) -> bool: return int(r["level"]) <= 30), "level track doesn't pick up the sync finishes")
	Progression.xp = 0


func _test_award_toast() -> void:
	print("-- XP keeps counting, sync toast")
	Progression.reset()
	Progression.xp = LinkSync.start_xp() - 100
	var got: Array = []
	var cb := func(r: int) -> void: got.append(r)
	Progression.events.sync_ranked.connect(cb)
	var lvls := Progression.award_xp(100 + LinkSync.xp_per_rank() * 2 + 5)
	Progression.events.sync_ranked.disconnect(cb)
	check(lvls == 1 and Progression.level() == 30, "award crosses into Lv30")
	check(got == [1, 2] and LinkSync.rank() == 2, "XP past the cap keeps counting: ranks 1, 2 emitted (%s)" % str(got))
	var before := Progression.xp
	Progression.award_xp(500)
	check(Progression.xp == before + 500, "XP still banks at Lv30 (%d)" % Progression.xp)
	await frames(3)
	var sync_toast: Node = null
	for t in get_tree().get_nodes_in_group(LevelToast.GROUP):
		if int(t.get("sync_rank")) > 0:
			sync_toast = t
	check(sync_toast != null and int(sync_toast.get("sync_rank")) == 2, "one Sync toast for the award, at rank 2")
	if sync_toast:
		var lbl := sync_toast.find_child("SyncRank", true, false) as Label
		check(lbl != null and lbl.text == "SYNC RANK 2", "toast reads SYNC RANK 2")
		var ul := sync_toast.find_child("Unlocked", true, false) as Label
		check(ul != null and ul.text.contains("Synced") and ul.text.contains("Sync pearl"), "toast lists what ranks 1-2 opened")
	for t in get_tree().get_nodes_in_group(LevelToast.GROUP):
		t.queue_free()
	await frames(2)


func _test_save_load() -> void:
	print("-- save / load")
	Progression.reset()
	Progression.xp = LinkSync.start_xp() + LinkSync.xp_per_rank() * 9
	var pts := Progression.points_total()
	# Spend every point, including the Sync ones.
	Progression.perks = {}
	var n := 0
	for d in Progression.perk_defs():
		for i in int(d.get("ranks", 1)):
			if Progression.can_buy(String(d["id"])) == "":
				Progression.perks[String(d["id"])] = Progression.rank(String(d["id"])) + 1
				n += 1
	check(n == pts and Progression.points_available() == 0, "Sync points are spendable (%d spent)" % n)
	var d := Progression.to_dict()
	Progression.reset()
	Progression.from_dict(d)
	check(LinkSync.rank() == 9 and Progression.points_spent() == pts, "save round trip keeps Sync 9 and its spent points")
	Progression.reset()


func _test_pilot_screen() -> void:
	print("-- Pilot screen")
	Progression.toasts_enabled = false
	Progression.xp = Progression.xp_for_level(20)
	var s := PilotScreen.new()
	add_child(s)
	await frames(3)
	check(not s.sync_badge.visible, "below Lv30 there is no Sync badge")
	s.queue_free()
	Progression.xp = LinkSync.start_xp() + LinkSync.xp_per_rank() * 6 + 1200
	s = PilotScreen.new()
	add_child(s)
	await frames(3)
	check(s.sync_badge.visible and s.sync_badge.rank == 6, "Lv30 shows the Sync badge at rank 6")
	check(s.xp_label.text.begins_with("LINK SYNC 6") and s.xp_label.text.contains("to Sync 7"), "XP bar counts toward the next rank: %s" % s.xp_label.text)
	var rows: Array[String] = []
	for row in s.unlock_box.get_children():
		rows.append((row.get_child(0) as Label).text)
	check(not rows.is_empty() and rows.all(func(t: String) -> bool: return t.begins_with("Sync")), "Next unlocks lists Sync rewards: %s" % str(rows))
	check(s.stats_label.text.contains("Link Sync 6"), "service record shows the Sync rank")
	check(PilotScreen.button_text().contains("S6"), "PILOT button shows the Sync rank: %s" % PilotScreen.button_text())
	check(s.callsign_label.text.contains("Deep Link"), "callsign line shows the Sync title")
	s.queue_free()
	await frames(2)
	Progression.toasts_enabled = true
