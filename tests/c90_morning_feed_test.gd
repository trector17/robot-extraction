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
	_test_heavy_day()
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


## Everything printed on the sheet's face (ink, rules, photo frames) lies
## inside the sheet, and section ink stops above the footer rule.
func _check_on_sheet(paper: Node3D, what: String) -> void:
	var half: Vector2 = FeedModule.PAPER * 0.5
	var eps := 0.002
	var bad: Array[String] = []
	var lowest := 1.0
	for n in paper.get_children():
		if n is Label3D:
			var l := n as Label3D
			var sz := SignKit.text_size(l)
			var x0 := l.position.x if l.horizontal_alignment == HORIZONTAL_ALIGNMENT_LEFT else l.position.x - sz.x * 0.5
			var bottom := l.position.y - sz.y
			if x0 < -half.x - eps or x0 + sz.x > half.x + eps or l.position.y > half.y + eps or bottom < -half.y - eps:
				bad.append(l.name)
			if l.name.begins_with("Head_") or l.name.begins_with("Body_"):
				lowest = minf(lowest, bottom)
				if bottom < FeedModule.COL_BOTTOM - eps:
					bad.append("%s runs into the footer (%.3f)" % [l.name, bottom])
		elif n is MeshInstance3D and (n as MeshInstance3D).mesh is BoxMesh and n.position.z > 0.001:
			var b := ((n as MeshInstance3D).mesh as BoxMesh).size
			if absf(n.position.x) + b.x * 0.5 > half.x + eps or absf(n.position.y) + b.y * 0.5 > half.y + eps:
				bad.append("box at %s" % n.position)
		elif n.name == "Photo":
			if absf(n.position.x) > half.x or n.position.y < FeedModule.COL_BOTTOM:
				bad.append("photo at %s" % n.position)
	var foot := paper.get_node("Footer") as Label3D
	check(bad.is_empty() and lowest > foot.position.y, "%s: every section stays on the sheet, above the footer %s" % [what, bad])


func _test_heavy_day() -> void:
	print("-- a heavy day still fits the sheet")
	var feed: Node3D = FeedModule.new()
	add_child(feed)
	# Real data, as busy as it gets: every map open, a pile of fresh notes,
	# a gang of nemeses, Sarge restocked, the Ring on, the Fabricator built.
	GameState.extracts = 999
	HubState.fame = 99999
	HomeBase.debug_unlock_all()
	var offers: Array = JobBoard.offers()
	var saved_offers := offers.duplicate()
	for i in 3:
		offers.append_array(saved_offers)
	NemesisRoster.reset()
	for k in ["hunter", "ambusher", "hunter", "ambusher", "hunter"]:
		var p := NemesisRoster.new_pilot(k)
		p["grudge"] = 3
		p["rank"] = 3
		p["stolen"] = [{"id": "slug_cannon", "slot": "weapon_r"}]
	var ring := {}
	RingTitles.ensure(ring, 1000)
	var paper: Node3D = feed.build_paper(MorningFeed.sections(ring), "2028-03-06")
	feed.add_child(paper)
	_check_on_sheet(paper, "busy real day (%s)" % [feed.get("section_ids")])
	# Readable: the printed sheet is unlit and has no lamp next to it (a lit
	# sheet 0.4 m from the pilot blew out to white and hid the ink).
	var lamps := paper.find_children("*", "Light3D", true, false)
	check(lamps.is_empty(), "the sheet carries no lamp that can blow it out")
	var lit := 0
	for n in paper.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.get_parent() == paper and mi.material_override is StandardMaterial3D \
				and (mi.material_override as StandardMaterial3D).shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED:
			lit += 1
	check(lit == 0, "the paper and its rules are unlit (%d lit boxes)" % lit)
	paper.free()
	offers.clear()
	offers.append_array(saved_offers)
	NemesisRoster.reset()
	# An overstuffed edition: every section long enough to fill a column.
	var secs: Array = []
	for i in 7:
		var lines: Array[String] = []
		for j in 9:
			lines.append("Line %d of section %d, long enough to wrap across the narrow newspaper column twice." % [j, i])
		var sec := {"id": "s%d" % i, "title": "SECTION %d" % i, "lines": lines}
		if i == 1:
			sec["part"] = "slug_cannon"
			sec["tier"] = 3
		secs.append(sec)
	paper = feed.build_paper(secs, "2028-03-06")
	feed.add_child(paper)
	_check_on_sheet(paper, "overstuffed edition")
	var cut_body := false
	for n in paper.get_children():
		if n is Label3D and n.name.begins_with("Body_") and (n as Label3D).text.contains(" more"):
			cut_body = true
	check(cut_body, "a section that doesn't fit is cut with \"+N more\"")
	var cut: Array = feed.get("cut_titles")
	var ids: Array = feed.get("section_ids")
	check(ids.size() + cut.size() == secs.size(), "every section is printed or named as left out (%s printed, %s left out)" % [ids, cut])
	if not cut.is_empty():
		check((paper.get_node("Footer") as Label3D).text.contains(String(cut[0])), "left-out sections are named in the footer")
	feed.free()
