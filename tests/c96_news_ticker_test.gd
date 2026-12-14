extends Node
## C96: the hub news ticker is built from real events (NewsWire): run log
## (extract / sever / boss), nemesis kills and sightings, Ring results and
## belt changes, casino wins, Gearhead's stock and yard conditions; the
## facade LED ticker scrolls it in the headline's colour and Wire shouts it.
##
## Run headless:  godot --headless --path . res://tests/c96_news_ticker_test.tscn

const HubScript := preload("res://scripts/hub/hub.gd")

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


func _texts(kind: String = "") -> Array:
	var out: Array = []
	for h in NewsWire.headlines():
		if kind == "" or String(h["kind"]) == kind:
			out.append(String(h["text"]))
	return out


func _any(arr: Array, needle: String) -> bool:
	for s in arr:
		if needle in String(s):
			return true
	return false


func _run() -> void:
	GameState.save_path = "user://c96_test_save.json"
	HubState.save_path = "user://c96_test_hub.json"
	LootVault.save_path = "user://c96_test_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	NemesisRoster.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	_test_fresh()
	_test_runs()
	_test_best_find()
	_test_nemesis()
	_test_ring()
	_test_casino()
	_test_daily()
	_test_ticker_text()
	await _test_hub()
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(p)
	print("\n%d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_fresh() -> void:
	check(_any(_texts("extract"), "first drop pending"), "a brand new pilot gets a sign-on headline")
	check(_texts("filler").size() == int(NewsWire.num("filler", 3)), "filler lines come from data (%d)" % _texts("filler").size())


func _test_runs() -> void:
	var best := ""
	for id in PartDB.parts:
		if not PartDB.is_junk(String(id)) and int(PartDB.get_part(String(id)).get("tier", 0)) >= 2:
			best = String(id)
			break
	NewsWire.note_run({"ok": true, "value": 1240, "map": "rustfield", "boss": 1, "rivals": 2, "junk": false, "best": best})
	GameState.runs += 1
	var t := _texts()
	check(not _any(t, "first drop pending"), "sign-on line goes once a run is logged")
	check(_any(_texts("extract"), "SPARKS extracts from %s with ~1,240 Cr" % MapDB.get_map("rustfield").get("name", "")), "extract headline names the pilot, map and haul value")
	check(_any(_texts("extract"), PartDB.part_name(best)), "extract headline names the best find")
	check(_any(_texts("boss"), "BOSS DOWN"), "boss kill makes a headline")
	check(_any(_texts("boss"), "downs 2 rival pilots"), "rival kills make a headline")
	NewsWire.note_run({"ok": false, "value": 800, "map": "rustfield", "boss": 0, "rivals": 0, "junk": false, "best": ""})
	GameState.runs += 1
	var lost := _texts("lost")
	check(_any(lost, "LATEST: LINK SEVERED") and _any(lost, "~800 Cr"), "a sever leads the ticker as LATEST with the lost haul")
	check(String(NewsWire.headlines()[0]["kind"]) == "lost", "newest run is the first headline")
	NewsWire.note_run({"ok": false, "value": 0, "map": "rustfield", "junk": true})
	check(_any(_texts("lost"), "Junkyard bot scrapped"), "junk-bot runs read as free")
	for i in 10:
		NewsWire.note_run({"ok": true, "value": i, "map": "rustfield"})
	check(NewsWire.log_entries().size() == int(NewsWire.num("log_max", 6)), "run log is capped by log_max")
	check(HubState.flags.has(NewsWire.LOG_FLAG), "run log lives in HubState.flags (saved)")
	check(_texts("extract").size() <= int(NewsWire.num("max_runs", 3)), "only the last max_runs runs are shown")


## Best find: field-owned parts in the bag (your own, swapped off) are not
## finds; found parts worn after a swap are.
func _test_best_find() -> void:
	var ids: Array = []
	for id in PartDB.parts:
		var d: Dictionary = PartDB.get_part(String(id))
		if not PartDB.is_junk(String(id)) and String(d.get("slot", "")) == "core" and int(d.get("tier", 0)) >= 1:
			ids.append(String(id))
	ids.sort_custom(func(x: String, y: String) -> bool: return int(PartDB.get_part(x).get("tier", 0)) < int(PartDB.get_part(y).get("tier", 0)))
	var lo := String(ids[0])
	var hi := String(ids[ids.size() - 1])
	check(int(PartDB.get_part(hi).get("tier", 0)) > int(PartDB.get_part(lo).get("tier", 0)), "test setup: two core tiers (%s < %s)" % [lo, hi])
	var own_uid := GameState.add_part(hi)
	var p := PlayerRobot.new()
	var own := GameState.get_instance(own_uid).duplicate(true)
	p.field_owned[own_uid] = true
	p.cargo_parts = [hi]
	p.cargo_instances = [own]
	var worn := GameState.make_instance(lo)
	worn["uid"] = "found_c96"
	p.loadout = {"core": lo}
	p.part_instances = {"core": worn}
	check(NewsWire.best_find(p) == lo, "a field-swapped own part in the bag is not a find; the worn loot is (%s)" % NewsWire.best_find(p))
	p.field_owned.clear()
	p.cargo_parts = []
	p.cargo_instances = []
	p.part_instances = {"core": GameState.get_instance(own_uid)}
	check(NewsWire.best_find(p) == "", "your own worn part is not a find")
	p.free()
	GameState.remove_part(own_uid, false)


func _test_nemesis() -> void:
	check(_texts("nemesis").is_empty(), "no nemesis, no nemesis news")
	var a := NemesisRoster.new_pilot()
	var b := NemesisRoster.new_pilot()
	var c := NemesisRoster.new_pilot()
	# The real run-end order: RunTracker logs the run, GameState.finish_run
	# counts it, then NemesisRun.after_finish commits the kill.
	NewsWire.note_run({"ok": false, "value": 0, "map": "rustfield"})
	GameState.runs += 1
	NemesisRoster.on_killed_player(a, {"id": "", "slot": ""}, GameState.runs)
	NewsWire.note_nemesis_kill(a)
	check(String((NewsWire.log_entries().back() as Dictionary).get("nemesis", "")) == String(a["id"]), "the nemesis kill is stamped on the run it happened in")
	# An older killer whose last_run happens to read runs - 1 (or who was
	# only met on a spawn) is not the latest kill.
	NemesisRoster.on_killed_player(c, {"id": "", "slot": ""}, GameState.runs - 1)
	b["grudge"] = 1
	var n := _texts("nemesis")
	check(_any(n, "NEMESIS: %s claims SPARKS's bot" % String(a["callsign"])), "last run's killer gets a NEMESIS headline")
	check(not _any(n, "NEMESIS: %s" % String(c["callsign"])), "an earlier killer does not lead the nemesis news")
	check(_any(n, "SIGHTED: %s" % String(b["callsign"])), "other grudges are SIGHTED with their bounty")
	check(not _any(n, "SIGHTED: %s" % String(a["callsign"])), "the killer is not listed twice")
	NewsWire.note_run({"ok": true, "value": 10, "map": "rustfield"})
	GameState.runs += 1
	check(not _any(_texts("nemesis"), "NEMESIS: "), "a kill is news only for the run it happened in")


func _test_ring() -> void:
	check(_texts("ring").is_empty(), "no Ring save, no Ring news")
	var s := {"history": [
		{"kind": "ranked", "names": ["Sparks", "LADY VOLT"], "winner": 0, "method": "KO"},
		{"kind": "exhibition", "names": ["A", "B"], "winner": 1, "method": "decision"}],
		"belt": {"div": "Rookie League", "season": 1, "defenses": 2, "since": 0},
		"belts": [], "season": {"n": 2, "bouts": 5, "wins": 4, "losses": 1}}
	HubState.flags["arena"] = s
	var r := _texts("ring")
	check(_any(r, "RING: SPARKS beats LADY VOLT by KO"), "last ranked bout is reported (exhibitions skipped)")
	check(_any(r, "holds the Rookie League belt (2 defenses)"), "belt holder headline")
	check(_any(r, "season 2: SPARKS is 4-1 after 5 bouts"), "season record headline")
	s["belt"] = {}
	s["belts"] = [{"div": "Rookie League", "season": 1, "defenses": 2, "lost": true}]
	(s["history"] as Array).append({"kind": "ranked", "names": ["Sparks", "RUST BARON"], "winner": 1, "method": "decision"})
	r = _texts("ring")
	check(_any(r, "TITLE CHANGE: SPARKS drops the Rookie League belt"), "losing the belt is a title change")
	check(_any(r, "falls to RUST BARON"), "a loss reads as a loss")


func _test_casino() -> void:
	check(_texts("casino").is_empty(), "no casino win, no casino news")
	HubState.change("chips", 50, "casino_slots_win")
	check(_texts("casino").is_empty(), "small wins under casino_min_chips stay quiet")
	HubState.change("chips", 600, "roulette_win")
	check(_any(_texts("casino"), "cashes 600 Chips at the wheel"), "a big chip payout makes the ticker")
	HubState.ledger.back()["t"] = 1000
	check(_texts("casino").is_empty(), "old wins drop off after casino_hours")


func _test_daily() -> void:
	check(_any(_texts("shop"), "GEARHEAD'S: "), "Gearhead's best piece today is advertised")
	var y := _texts("yard")
	check(not y.is_empty() and _any(y, "YARD WATCH %s" % MapDB.get_map("rustfield").get("name", "")), "yard conditions for reachable maps")
	var locked := 0
	for row in YardConditions.board():
		if not GameState.map_unlocked(String(row["map"])):
			locked += 1
	check(y.size() == YardConditions.board().size() - locked, "locked maps are not reported")


func _test_ticker_text() -> void:
	var t := NewsWire.ticker()
	var text := String(t["text"])
	var spans: Array = t["spans"]
	check(spans.size() == NewsWire.headlines().size() and text.length() == int((spans.back() as Dictionary)["end"]), "ticker spans cover the scroll")
	var first: Dictionary = spans[0]
	check(NewsWire.kind_at(spans, int(first["start"])) == String(first["kind"]), "kind_at finds the headline under a character")
	check(NewsWire.color("ring") != NewsWire.color("lost"), "headline kinds get their own LED colour")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var real := _texts().filter(func(s: String) -> bool: return not PlazaDecor.NEWS.has(s))
	check(real.has(NewsWire.shout_line(rng)), "Wire shouts a real headline when there is one")


func _test_hub() -> void:
	HubState.flags.erase("arena")  # the hand-made Ring save above lacks replay data
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(10)
	var decor: PlazaDecor = hub.find_children("*", "PlazaDecor", true, false)[0]
	check(decor.ticker_text.begins_with(String(NewsWire.headlines()[0]["text"])), "facade ticker starts with the latest real headline")
	check(decor.ticker_live != null and decor.ticker_live.text == "LIVE", "ticker board has a LIVE tag")
	decor.ticker_pos = decor.ticker_text.length() - 0.5
	await _frames(3)
	check(decor.ticker_pos < 5.0, "a full pass refreshes the scroll from fresh news")
	NewsWire.note_run({"ok": true, "value": 77777, "map": "rustfield"})
	decor.refresh_ticker()
	check("77,777" in decor.ticker_text, "a new run shows up on the next refresh")
	check(decor.ticker.modulate == NewsWire.color(decor.ticker_kind), "LEDs take the colour of the headline in the middle")
	hub.queue_free()
	await _frames(2)
