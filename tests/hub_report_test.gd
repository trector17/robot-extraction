extends Node
## Hub arrival toast after a raid (Tyler 12/18: "we don't need all this at
## the end of a raid"). GameState.hub_report() is one short line with no
## item names; the full LAST RUN text stays in GameState.last_report.
##
## Run headless:  godot --headless --path . res://tests/hub_report_test.tscn
## Uses separate save files, so your real saves are untouched.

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


func _big_haul() -> Array:
	var haul: Array = []
	var ids: Array[String] = []
	for id in PartDB.parts:
		if not PartDB.is_junk(String(id)):
			ids.append(String(id))
	for i in 14:
		haul.append(LootInteract.plain_instance(ids[i % ids.size()]))
	var hull := LootInteract.plain_instance("brawler_hull")
	Holds.put(hull, {"kind": "part", "id": "scrap_rifle", "ref": LootInteract.plain_instance("scrap_rifle"), "size": InvItems.part_size("scrap_rifle")})
	Holds.put(hull, {"kind": "item", "id": "copper_coil", "count": 2, "size": Vector2i.ONE})
	haul.append(hull)
	return haul


func _no_names(msg: String, haul: Array) -> bool:
	for p in haul:
		if msg.contains(PartDB.part_name(String(p["id"]))):
			return false
	return not msg.contains("[holding") and not msg.contains("Copper Coil")


func _run() -> void:
	print("== Hub report test ==")
	GameState.save_path = "user://hub_report_test_save.json"
	LootVault.save_path = "user://hub_report_test_loot.json"
	GameState.new_game()
	LootVault.new_game()
	var src := FileAccess.get_file_as_string("res://scripts/hub/hub.gd")
	check(src.contains("toast(GameState.hub_report()") and not src.contains("\"Last run: \" + GameState.last_report"), "hub arrival toast uses the short hub_report()")

	# Big extract with every extra line the deployment appends
	var haul := _big_haul()
	GameState.finish_run(true, haul, 1374, false)
	GameState.last_report += " Events: 1 of 2 completed (Supply Drop). Nemesis: Rustjaw destroyed (rank 1, 150 Cr); bounty paid: 150 Cr."
	GameState.last_report += " +29 Fame (extract 20, bots 9). FAME RANK UP: CONTENDER. Extract streak 5: next extract +25% XP & Scrap (+229 Scrap)."
	var full := GameState.last_report
	var msg := GameState.hub_report()
	print("  hub: ", msg, " (", msg.length(), " chars; full report ", full.length(), ")")
	check(full.contains("[holding") and full.contains("FAME RANK UP"), "full LAST RUN report keeps every detail")
	check(msg.length() <= 140, "extract toast is short: %d chars" % msg.length())
	check(_no_names(msg, haul), "extract toast lists no item names")
	check(msg.begins_with("Extracted: 17 items banked, +1374 Scrap, +29 Fame"), "extract toast counts items (incl. chassis contents), Scrap and Fame")
	check(msg.contains("Rank up: CONTENDER") and not msg.contains("Rustjaw"), "one highlight only: the rank up")

	# Nemesis highlight when there is no rank up
	GameState.finish_run(true, haul.slice(0, 3), 40, false)
	GameState.last_report += " Nemesis: Rust Jaw destroyed (rank 2, 300 Cr); bounty paid: 300 Cr."
	msg = GameState.hub_report()
	print("  hub: ", msg)
	check(msg == "Extracted: 3 items banked, +40 Scrap. Nemesis Rust Jaw destroyed.", "nemesis destroyed is the highlight")

	# Death: short, names the killer
	GameState.finish_run(false, _big_haul(), 512, false)
	GameState.last_report += " Killed by Scrap Hound (Ion Laser) in the Smelter."
	full = GameState.last_report
	msg = GameState.hub_report()
	print("  hub: ", msg)
	check(msg.length() <= 140 and _no_names(msg, haul), "death toast is short with no item names (%d chars)" % msg.length())
	check(msg.begins_with("Lost in raid: 17 items and 512 Scrap. Killed by Scrap Hound"), "death toast: what was lost + killer")
	check(full.contains("LINK SEVERED"), "full report still says LINK SEVERED")

	# Timer expired / junk tags
	GameState.finish_run(false, [], 0, true)
	GameState.last_report = "[Raid timer expired] " + GameState.last_report
	msg = GameState.hub_report()
	check(msg.begins_with("[Junkyard bot] Lost in raid (timer expired): 0 items"), "junk + timer tags stay short: %s" % msg)

	# Survives save/load; old saves without the brief fall back to a short line
	GameState.finish_run(true, haul, 99, false)
	GameState.save_game()
	GameState.load_game()
	check(GameState.hub_report().begins_with("Extracted: 17 items banked, +99 Scrap"), "brief survives save and load")
	GameState.last_run_brief = {}
	msg = GameState.hub_report()
	check(msg.length() <= 140 and not msg.contains("[holding"), "old save fallback is short: %s" % msg)
	GameState.last_report = ""
	check(GameState.hub_report() == "", "no report, no toast text")

	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
