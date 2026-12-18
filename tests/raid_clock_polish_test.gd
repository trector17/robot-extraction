extends Node
## C121 raid clock UI polish (playtest 2 RAID-4, RAID-8, RAID-13; NEWBIE-6):
## pip labels (beacon + close time), close times on the full map, the time
## of day labelled apart from the RAID timer, a sting on the 60 s warnings,
## and "[Raid timer expired]" on LAST RUN and the XP debrief.
## Run headless:  godot --headless --path . res://tests/raid_clock_polish_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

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
		await get_tree().physics_frame
	await get_tree().process_frame
	await get_tree().process_frame


func _run() -> void:
	print("== Raid clock polish test (C121) ==")
	GameState.save_path = "user://raid_clock_polish_test_save.json"
	GameState.new_game()
	GameState.deploying_junk = false
	GameState.extracts = 99
	GameState.deploy_map = "rustfield"

	# Pure helpers.
	check(RaidClock.short_name("Rust Town Beacon") == "RUST" and RaidClock.short_name("Ingot Pier") == "INGOT", "short pip names")
	check(RaidClock.short_name("Superlongname Beacon") == "SUPERLO", "short names cap at 7 letters")
	check(DeployWorld.time_of_day_label(17.5) == "17:30 local" and DeployWorld.time_of_day_label(25.25) == "01:15 local", "time of day label")
	check(RaidClockWidget.pip_step(3) == 56.0 and RaidClockWidget.pip_step(6) >= 34.0, "pip spacing fits the widget")
	check(Sfx.buffers.is_empty() or Sfx.buffers.has("clock_sting"), "sting buffer (if built)")
	Sfx.ensure_buffers()
	check(Sfx.buffers.has("clock_sting") and (Sfx.buffers["clock_sting"] as AudioStreamWAV).data.size() > 20000, "procedural clock sting synthesised")

	var plain: Array = []
	for e in MapDB.extracts("rustfield"):
		if String(e.get("zone", "")) != "red" and not ExitPlan.is_special(e):
			plain.append(String(e["id"]))
	var w: DeployWorld = DeployWorldScript.new()
	w.set_meta("exits", plain)
	add_child(w)
	await _frames(10)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	if w.events:
		w.events.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	var rc := w.raid_clock
	check(rc != null and rc.schedule.size() >= 3, "raid clock with scheduled beacons")
	if rc == null:
		_finish()
		return

	# Objective lines never show a bare, unlabelled clock (the compact HUD
	# moved the time of day off the objective list, Tyler 12/16).
	var obj := w._objective_text()
	var bare := RegEx.create_from_string("(?m)^\\d{1,2}:\\d{2}$")
	check(bare.search(obj) == null, "objective lines show no bare clock ('%s')" % obj.split("\n")[0])

	# Pip labels: beacon name + "at 20:00".
	var e0: Dictionary = rc.schedule[0]
	var p0: ExtractPoint = e0["point"]
	var lab := RaidClockWidget.pip_label(e0)
	check(String(lab["name"]) == RaidClock.short_name(p0.display_name), "pip 1 names its beacon (%s)" % lab["name"])
	check(String(lab["when"]) == "at " + RaidClock.fmt(float(e0["at"])), "pip 1 shows its close time (%s)" % lab["when"])
	check(rc.close_at(p0) == float(e0["at"]) and rc.close_at(self) == -1.0, "close_at looks up the schedule")

	# Full map: every scheduled beacon shows when it goes dark.
	var exts: Array = w.minimap._extracts()
	var with_dark := exts.filter(func(x: Dictionary) -> bool: return float(x.get("dark_at", -1.0)) >= 0.0)
	check(with_dark.size() == rc.schedule.size(), "full map knows each beacon's close time (%d)" % with_dark.size())
	var row: Dictionary = with_dark[0]
	var dl := Minimap.dark_line(row, rc)
	check(dl.begins_with("dark at RAID ") and dl.contains("(in "), "EXTRACTS row sub-line: '%s'" % dl)
	var lifts := exts.filter(func(x: Dictionary) -> bool: return String(x.get("mode", "")) == "call_in")
	check(lifts.is_empty() or Minimap.dark_line(lifts[0], rc) == "", "Red Yard lifts get no close time")
	w.minimap.set_full_open(true)  # draws the full map once (headless draw is a no-op but runs the code)
	await _frames(2)
	w.minimap.set_full_open(false)

	# 60 s warning: sting plays once per warning.
	var before := w.clock_stings
	rc.advance(rc.remaining - float(e0["at"]) - 45.0)
	await _frames(2)
	check(w.clock_stings == before + 1, "warning sting played for the 60 s warning")
	lab = RaidClockWidget.pip_label(e0)
	check(String(lab["when"]).begins_with("0:4"), "closing pip shows the countdown (%s)" % lab["when"])
	rc.advance(1.0)
	await _frames(1)
	check(w.clock_stings == before + 1, "no repeat sting for the same warning")
	rc.advance(50.0)
	await _frames(1)
	check(String(RaidClockWidget.pip_label(e0)["when"]) == "DARK", "closed pip reads DARK")
	check(Minimap.dark_line({"dark_at": float(e0["at"]), "state": "closed"}, rc) == "", "dark beacon drops its close time")

	# Timeout: LAST RUN and the XP debrief say the raid timer expired.
	rc.advance(rc.remaining + 1.0)
	await _frames(3)
	check(w.run_over and w.timer_expired(), "run ended by the raid timer")
	check(GameState.last_report.begins_with("[Raid timer expired] "), "LAST RUN: '%s'" % GameState.last_report.left(60))
	check(String(Progression.last_debrief.get("reason", "")) == "Raid timer expired", "XP debrief carries the reason")
	w.queue_free()
	await _frames(5)
	_finish()


func _finish() -> void:
	SafeSave.remove_all(GameState.save_path)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
