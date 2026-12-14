extends Node
## C44 Job Board: one pool for the old challenges and contracts, rolled for
## the pilot's level and unlocked maps, run-shaped targets, max 2 tracked,
## HUD lines, day rollover keeps tracked jobs, and old saves migrate
## (accepted contracts keep their baseline, unpaid finished challenges pay).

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


func _run() -> void:
	print("== Job Board test (C44) ==")
	GameState.save_path = "user://job_board_test_save.json"
	HubState.save_path = "user://job_board_test_hub.json"
	LootVault.save_path = "user://job_board_test_loot.json"
	HubState.new_game()
	LootVault.new_game()
	GameState.new_game()
	JobBoard.starters_override = 0   # Real economy starters: tests/c122_econ_test.gd
	_test_pool()
	_test_roll_filters()
	_test_tracking()
	_test_rollover()
	_test_migration()
	_test_claim_saves_both()
	await _test_wall_pages()
	JobBoard.today_override = ""
	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_pool() -> void:
	print("-- one pool")
	var ids := {}
	var kinds := {}
	var overlap_types := {}
	for j in JobBoard.pool():
		ids[String(j["id"])] = true
		check(j.has("stat") != j.has("type"), "%s tracks a stat or an event, not both" % j["id"])
		if bool(j.get("retired", false)) or String(j.get("kind", "")) == "starter":
			continue
		kinds[String(j.get("kind", ""))] = true
		var key := String(j.get("stat", j.get("type", "")))
		check(not overlap_types.has(key) or String(j.get("stat", "")) in ["extracts", "scrap"], "no two live jobs count the same thing differently (%s)" % key)
		overlap_types[key] = true
	check(ids.size() == JobBoard.pool().size(), "job ids are unique")
	check(kinds.has("run") and kinds.has("hub"), "pool has run jobs and hub jobs")
	for old in ["scrapper", "rummager", "warden", "rival_hunter", "speed_run", "sell_3", "kill_10", "boss_1", "runs_3", "extract_2"]:
		check(ids.has(old), "old challenge/contract id '%s' still known (saves)" % old)
	# Run-shaped: kill / search / strip targets fit one or two runs.
	for id in ["scrapper", "rummager", "stripper", "safecracker", "extract_2", "runs_2"]:
		check(JobBoard.target(id) <= 10, "%s target %d fits one or two runs" % [id, JobBoard.target(id)])


func _test_roll_filters() -> void:
	print("-- rolls by level and map")
	var only_rust := func(m: String) -> bool: return m == "rustfield"
	var all_maps := func(_m: String) -> bool: return true
	var red_lv1 := false
	var smelter_locked := false
	var seen_lv1 := {}
	for i in 60:
		var day := "2027-02-%02d" % ((i % 28) + 1) + ("" if i < 28 else "-%d" % i)
		var r := JobBoard.roll(day, 1, only_rust)
		check(r.size() == 4 or i > 0, "4 notes a day (3 run + 1 hub)")
		var hub := 0
		for id in r:
			var j := JobBoard.def(String(id))
			seen_lv1[id] = true
			if int(j.get("min_level", 1)) > 1:
				red_lv1 = true
			if (j.get("maps", []) as Array).has("smelter_row"):
				smelter_locked = true
			if String(j.get("kind", "")) == "hub":
				hub += 1
		if hub != 1:
			check(false, "one hub job per day (%s)" % str(r))
	check(not red_lv1, "a Lv1 pilot never rolls a job above their level (no Red Yard boss)")
	check(not seen_lv1.has("warden") and not seen_lv1.has("outer_boss") and not seen_lv1.has("red_extract"), "no boss or Red Yard jobs for Lv1")
	check(not smelter_locked, "Smelter Row jobs need Smelter Row unlocked")
	check(JobBoard.roll("2027-03-01", 1, only_rust) == JobBoard.roll("2027-03-01", 1, only_rust), "same day, same notes")
	var seen_hi := {}
	for i in 40:
		for id in JobBoard.roll("2027-04-%02d-%d" % [(i % 28) + 1, i], 12, all_maps):
			seen_hi[id] = true
	check(seen_hi.has("warden") or seen_hi.has("outer_boss") or seen_hi.has("red_extract"), "a veteran can roll the big raid jobs")
	check(seen_hi.has("smelter_extract") or seen_hi.has("smelter_scrapper"), "Smelter Row jobs roll once it's unlocked")
	for id in seen_hi:
		check(not bool(JobBoard.def(String(id)).get("retired", false)), "retired job %s never rolls" % id)


func _test_tracking() -> void:
	print("-- track up to 2, HUD lines")
	JobBoard.today_override = "2027-05-01"
	HubState.flags["jobs"] = {"date": "2027-05-01", "offers": ["scrapper", "rummager", "sell_3", "untouched"], "taken": {}, "claimed": []}
	check(JobBoard.hud_lines().is_empty(), "nothing tracked, no HUD lines")
	check(JobBoard.take("scrapper") and JobBoard.take("rummager"), "track two jobs")
	check(not JobBoard.take("sell_3") and JobBoard.take_block("sell_3").contains("2"), "a third is refused with a reason")
	JobBoard.bump("kills", 4)
	JobBoard.bump("searches", 3, true)
	JobBoard.bump("searches", 2, true)
	check(JobBoard.progress("scrapper") == 4 and JobBoard.progress("rummager") == 3, "kills add up, one-run searches keep the best run")
	var lines := JobBoard.hud_lines()
	check(lines.size() == 2 and lines[0].contains("4/%d" % JobBoard.target("scrapper")) and lines[1].contains("this run"), "HUD shows both jobs with progress (%s)" % str(lines))
	JobBoard.bump("kills", 50)
	check(JobBoard.status("scrapper") == "ready" and JobBoard.progress("scrapper") == JobBoard.target("scrapper"), "job caps at its target and is ready")
	var done := JobBoard.newly_done()
	check(done.size() == 1 and String(done[0]["id"]) == "scrapper" and JobBoard.newly_done().is_empty(), "a finished job is announced once")
	check(JobBoard.hud_lines()[0].begins_with("JOB DONE"), "HUD says where to collect")
	check(JobBoard.drop("rummager") and JobBoard.status("rummager") == "offered" and JobBoard.take("sell_3"), "dropping a job frees a slot")
	check(not JobBoard.drop("scrapper"), "a finished job can't be dropped (tear it off)")
	var xp0 := Progression.xp
	var cr0 := HubState.credits
	check(JobBoard.claim("scrapper") and Progression.xp == xp0 + int(JobBoard.def("scrapper")["xp"]) and HubState.credits == cr0 + int(JobBoard.def("scrapper")["credits"]), "claim pays XP and Credits")
	check(HubState.ledger_total("credits", "job") > 0, "job pay goes through the ledger")


func _test_rollover() -> void:
	print("-- a new day keeps tracked jobs")
	JobBoard.today_override = "2027-05-02"
	var offers := JobBoard.offers()
	check(offers.has("sell_3"), "tracked job stays pinned on the new day (%s)" % str(offers))
	check(JobBoard.status("sell_3") == "active" and (JobBoard.state()["claimed"] as Array).is_empty(), "tracked job still active; yesterday's paid notes are gone")
	check(offers.size() == 4, "board still holds 4 notes (%d)" % offers.size())
	HubState.save_game()
	HubState.flags = {}
	HubState.load_game()
	check(JobBoard.status("sell_3") == "active", "board survives save/load")


func _test_migration() -> void:
	print("-- old saves migrate")
	HubState.flags.erase("jobs")
	HubState.bump_stat("parts_sold", 10)
	var sold := int(HubState.stats["parts_sold"])
	HubState.flags["contracts"] = {"date": "2026-01-01", "offers": ["sell_3", "kill_25", "casino_5"], "active": {"sell_3": sold - 1, "casino_5": 0}, "claimed": ["casino_5"]}
	Progression.from_dict({"xp": 0, "challenges": {"day": "2026-01-01", "list": [
		{"id": "warden", "progress": 1, "done": true, "paid": false},
		{"id": "rummager", "progress": 6, "done": false, "paid": false},
		{"id": "stripper", "progress": 2, "done": true, "paid": true}],
		"carry": [{"id": "gone_id", "progress": 1, "done": true, "paid": false}]}})
	JobBoard.today_override = "2027-06-01"
	var tr := JobBoard.tracked()
	check(tr.has("sell_3") and JobBoard.progress("sell_3") == 1, "accepted contract keeps its baseline (1/3)")
	check(not tr.has("casino_5"), "claimed contract not carried")
	check(tr.has("warden") and JobBoard.status("warden") == "ready", "finished, unpaid challenge becomes a ready job (still pays)")
	check(not tr.has("stripper") and not tr.has("gone_id"), "paid or unknown challenges dropped")
	check(not HubState.flags.has("contracts") and Progression.challenges.is_empty(), "old keys cleared after migration")
	check(Progression.to_dict()["challenges"].is_empty(), "progression save no longer carries challenges")
	var offers := JobBoard.offers()
	for id in tr:
		check(offers.has(id), "migrated job %s pinned on the board" % id)
	var cr := HubState.credits
	check(JobBoard.claim("warden") and HubState.credits == cr + int(JobBoard.def("warden")["credits"]), "migrated finished challenge pays at the board")
	# A fresh save (no old keys) just rolls.
	HubState.flags.erase("jobs")
	Progression.challenges = {}
	check(JobBoard.offers().size() == 4 and JobBoard.tracked().is_empty(), "fresh pilot: 4 notes, nothing tracked")


static func _read(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
	return d if d is Dictionary else {}


func _test_claim_saves_both() -> void:
	print("-- a claim writes both saves (XP is in the GameState save)")
	JobBoard.today_override = "2027-07-01"
	HubState.flags["jobs"] = {"date": "2027-07-01", "offers": ["scrapper"], "taken": {"scrapper": {"progress": 999, "told": true}}, "claimed": []}
	GameState.save_game()
	HubState.save_game()
	var xp_before := int((_read(GameState.save_path).get("progression", {}) as Dictionary).get("xp", -1))
	check(JobBoard.claim("scrapper"), "ready job claimed")
	var gs_xp := int((_read(GameState.save_path).get("progression", {}) as Dictionary).get("xp", -1))
	var hub_jobs: Dictionary = (_read(HubState.save_path).get("flags", {}) as Dictionary).get("jobs", {})
	check(gs_xp == Progression.xp and gs_xp == xp_before + int(JobBoard.def("scrapper")["xp"]), "GameState save on disk has the job XP (%d -> %d)" % [xp_before, gs_xp])
	check((hub_jobs.get("claimed", []) as Array).has("scrapper") and not (hub_jobs.get("taken", {}) as Dictionary).has("scrapper"), "HubState save on disk has the note torn off")


## A migrated save can pin 6 notes (2 accepted contracts + 4 unpaid
## challenges): the cork shows a page of notes at a time with a flip tab for
## the rest, and a torn-off note frees its spot.
func _wall_ids(wall: Node3D) -> Array:
	var out: Array = []
	for n in wall.get("notes"):
		out.append(String(n["cid"]))
	return out


func _first_ready(wall: Node3D) -> String:
	for id in _wall_ids(wall):
		if JobBoard.status(String(id)) == "ready":
			return String(id)
	return ""


func _tear(wall: Node3D, id: String) -> void:
	wall.call("press", id)
	await get_tree().create_timer(1.3).timeout


func _test_wall_pages() -> void:
	print("-- the board shows every note (6-offer migrated save)")
	HubState.flags.erase("jobs")
	var sold := int(HubState.stats.get("parts_sold", 0))
	HubState.flags["contracts"] = {"date": "2026-01-01", "offers": ["sell_3", "casino_5"], "active": {"sell_3": sold, "casino_5": int(HubState.stats.get("casino_wins", 0))}, "claimed": []}
	Progression.from_dict({"xp": Progression.xp, "challenges": {"day": "2026-01-01", "list": [
		{"id": "warden", "progress": 1, "done": true, "paid": false},
		{"id": "stripper", "progress": 1, "done": true, "paid": false},
		{"id": "scrapper", "progress": 1, "done": true, "paid": false},
		{"id": "rummager", "progress": 1, "done": true, "paid": false}]}})
	JobBoard.today_override = "2027-08-01"
	var offers := JobBoard.offers().duplicate()
	check(offers.size() == 6, "migrated save pins 6 notes (%s)" % str(offers))
	var wall: Node3D = load("res://scripts/hub/vendors/contract_wall.gd").new()
	add_child(wall)
	wall.call("build")
	var per := int(wall.get("MAX_NOTES"))
	var p1 := _wall_ids(wall)
	check(p1.size() == per and int(wall.call("page_count")) == 2, "cork shows a full page (%d notes), 2 pages" % p1.size())
	check(not (wall.get("page_tab") as Dictionary).is_empty(), "a flip tab is pinned when notes overflow")
	check(wall.call("handle_key", KEY_TAB), "[Tab] flips the board")
	var p2 := _wall_ids(wall)
	check(p2.size() == 6 - per and int(wall.get("page")) == 1, "page 2 holds the rest (%s)" % str(p2))
	var seen := {}
	for id in p1 + p2:
		seen[id] = true
	check(seen.size() == 6, "every offer is on some page (%s)" % str(seen.keys()))
	wall.call("flip_page")
	check(int(wall.get("page")) == 0, "flipping wraps to page 1")
	# Tear a glowing note off: it frees its spot and a page-2 note moves up.
	var first := _first_ready(wall)
	check(first != "", "a finished (glowing) note is on page 1")
	await _tear(wall, first)
	var after := _wall_ids(wall)
	check(JobBoard.status(first) == "claimed" and not after.has(first), "torn-off note leaves the cork")
	check(after.size() == per and after.has(String(p2[0])), "its spot is filled by the next note (%s)" % str(after))
	while int(wall.call("page_count")) > 1 and _first_ready(wall) != "":
		await _tear(wall, _first_ready(wall))
	check(int(wall.call("page_count")) == 1 and (wall.get("page_tab") as Dictionary).is_empty() and _wall_ids(wall).size() == JobBoard.offers().size() - (JobBoard.state()["claimed"] as Array).size(), "once they fit on one page the flip tab goes (%s)" % str(_wall_ids(wall)))
	wall.queue_free()
