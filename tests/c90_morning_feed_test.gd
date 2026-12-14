extends Node
## C90 (improvements H34): the morning feed. On the first hub visit of a new
## day the Scrapline Wire comes up (once), lists what reset (Job Board,
## Gearhead's best piece, Quartermaster, Yard watch, Ring season, cage), and
## any key puts it down. A second visit the same day gets no paper; the next
## day does. A brand new pilot (no runs yet) never gets one.

const HubScript := preload("res://scripts/hub/hub.gd")
const FeedModule := preload("res://scripts/hub/modules/morning_feed.gd")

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
	print("== C90 morning feed ==")
	GameState.save_path = "user://c90_test_save.json"
	HubState.save_path = "user://c90_test_hub.json"
	LootVault.save_path = "user://c90_test_loot.json"
	HubState.new_game()
	LootVault.new_game()
	GameState.new_game()
	Progression.reset()
	MorningFeed.today_override = "2028-03-06"
	JobBoard.today_override = "2028-03-06"
	FeedModule.show_delay = 0.0
	FeedModule.only_in_main = false
	_test_rules()
	_test_sections()
	await _test_hub()
	MorningFeed.today_override = ""
	JobBoard.today_override = ""
	FeedModule.show_delay = 1.2
	FeedModule.only_in_main = true
	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_rules() -> void:
	print("-- once a day")
	HubState.profile["created"] = false
	check(not MorningFeed.due(), "no paper before the pilot has registered")
	HubState.profile["created"] = true
	GameState.runs = 0
	check(not MorningFeed.due(), "no paper for a brand new pilot (FIRST SHIFT board instead)")
	GameState.runs = 1
	HubState.flags.erase(MorningFeed.FLAG)
	check(MorningFeed.due(), "a pilot who has linked out gets the paper")
	MorningFeed.mark_seen()
	check(not MorningFeed.due() and String(HubState.flags[MorningFeed.FLAG]) == "2028-03-06", "read today: no second copy")
	MorningFeed.today_override = "2028-03-07"
	check(MorningFeed.due(), "next day: a new edition")
	MorningFeed.today_override = "2028-03-06"


func _test_sections() -> void:
	print("-- what it says")
	var ring := {}
	RingTitles.ensure(ring, 1000)   # the Ring counts days on the real clock
	var secs := MorningFeed.sections(ring)
	var by := {}
	for s in secs:
		by[String(s["id"])] = s
	check(by.has("jobs") and by.has("gearhead") and by.has("yard") and by.has("ring") and by.has("around"), "sections: jobs, gearhead, yard, ring, around (%s)" % [by.keys()])
	var jl: Array = by["jobs"]["lines"]
	var offers := JobBoard.offers()
	check(String(jl[0]).begins_with("%d fresh note" % offers.size()), "job count matches today's board (%s)" % jl[0])
	check(offers.size() > 0 and "\n".join(jl).contains(String(JobBoard.def(String(offers[0]))["text"])), "first job note is listed by name")
	var best_tier := 0
	for e in VendorLogic.daily_stock():
		best_tier = maxi(best_tier, int(PartDB.get_part(String(e["id"])).get("tier", 0)))
	var g: Dictionary = by["gearhead"]
	check(int(g["tier"]) == best_tier and PartDB.parts.has(String(g["part"])), "Gearhead's photo is today's top-tier piece (tier %d)" % best_tier)
	check(String(g["lines"][0]).contains(PartDB.part_name(String(g["part"]))), "and the headline names it")
	check(String(by["ring"]["lines"][0]).begins_with("Season 1: bout 0 of"), "Ring season line (%s)" % by["ring"]["lines"][0])
	check("\n".join(by["around"]["lines"]).contains("2,000 Chips"), "cage cap reset is listed")
	check(String(by["yard"]["lines"][0]).contains("No nemesis"), "no nemeses: quiet Yard line")
	var first := String(MapDB.map_ids()[0])
	var outer := String(MapDB.get_map(first).get("name", first)) if GameState.map_unlocked(first) else ""
	var cond := String(YardConditions.condition(first).get("name", ""))
	check("\n".join(by["yard"]["lines"]).contains(cond), "next drop's yard condition is forecast (%s)" % cond)
	if outer != "":
		check("\n".join(by["yard"]["lines"]).contains(outer + ":"), "open map listed by name (%s)" % outer)
	var p := NemesisRoster.new_pilot("hunter")
	p["grudge"] = 2
	var yl: Array = MorningFeed.sections()[2 if not by.has("quartermaster") else 3]["lines"]
	check("\n".join(yl).contains(String(p["callsign"])), "a nemesis with a grudge is SIGHTED by callsign")
	NemesisRoster.reset()
	check(not MorningFeed.sections().any(func(s: Dictionary) -> bool: return s["id"] == "ring"), "no arena save: no Ring section")


func _test_hub() -> void:
	print("-- in the hub")
	HubState.flags.erase(MorningFeed.FLAG)
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(12)
	var feed: Node = hub.modules["morning_feed"]
	check(feed.get("showing") and hub.is_focused() and hub.focus_owner == feed, "first visit of the day: the paper is up and the camera is on it")
	check(not hub.pilot.controls_enabled, "the pilot stands still while reading")
	var paper: Node3D = feed.get("paper")
	check(paper != null and paper.get_node_or_null("Masthead") != null and String((paper.get_node("Masthead") as Label3D).text) == "THE SCRAPLINE WIRE", "masthead printed on the sheet")
	check((paper.get_node("Dateline") as Label3D).text.contains("MONDAY, MARCH 6"), "dateline has today's date")
	var ids: Array = feed.get("section_ids")
	check(ids.has("jobs") and ids.has("gearhead") and ids.has("ring"), "sheet prints jobs, Gearhead's and the Ring (%s)" % [ids])
	check(paper.find_child("Photo", true, false) != null and paper.find_child("Photo", true, false).get_child_count() > 0, "Gearhead's piece stands in the photo")
	var to_cam := hub.focus_cam.global_position - paper.global_position
	check(to_cam.dot(paper.global_basis.z) > 0.0, "printed face looks at the camera")
	check(String(HubState.flags.get(MorningFeed.FLAG, "")) == "2028-03-06", "marked read as soon as it's shown")
	var ev := InputEventKey.new()
	ev.keycode = KEY_SPACE
	ev.pressed = true
	Input.parse_input_event(ev)
	await get_tree().create_timer(1.2).timeout   # the camera pans back (0.6 s)
	await _frames(2)
	check(not hub.is_focused() and hub.pilot.controls_enabled and not feed.get("showing"), "any key puts it down and gives back the pilot")
	check(feed.get("paper") == null, "sheet folds away")
	hub.queue_free()
	await _frames(3)
	var hub2: Hub = HubScript.new()
	add_child(hub2)
	await _frames(12)
	check(not hub2.is_focused() and not hub2.modules["morning_feed"].get("showing"), "second visit the same day: no paper")
	hub2.queue_free()
	await _frames(3)
	MorningFeed.today_override = "2028-03-07"
	FeedModule.only_in_main = true
	var hub3: Hub = HubScript.new()
	add_child(hub3)
	await _frames(12)
	check(not hub3.is_focused(), "a hub built outside the game (tests, shot scripts) never shows it")
	hub3.queue_free()
	await _frames(3)
	FeedModule.only_in_main = false
	var hub4: Hub = HubScript.new()
	add_child(hub4)
	await _frames(12)
	check(hub4.modules["morning_feed"].get("showing"), "next day: a new edition")
	hub4.queue_free()
	await _frames(3)
