extends Node
## C56: build stamp + F8 bug-report bundle.
##   - BuildInfo reads data/build_info.json (CI), else .git/HEAD (dev
##     checkout, worktree, packed refs), else "dev"
##   - the stamp names version, commit, date and economy profile; the pause
##     menu draws it in a corner
##   - F8 writes user://bug_reports/<timestamp>/ with screenshot, report,
##     log lines, recent errors, run log, settings and save copies, and shows
##     a toast with the path
##   - "Show build stamp" toggles the faint in-game stamp
## Run headless:  godot --headless --path . res://tests/bug_report_test.tscn
## Uses throwaway user://bug_report_test* files.

const DIR := "user://bug_report_test/"

var failures: int = 0
var checks: int = 0

# Read by BugReport.collect() as if this node were a world.
var map_id := "rustfield"
var player_zone := "outer"
var player: Node3D
var hud: Object   # FakeHud, then a real Hud (C18 log_history)


class FakeHud extends RefCounted:
	var log_history: Array = [{"text": "Picked up Rusty Claw", "cat": "loot", "t": 1500}]


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _rm_tree(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		_rm_tree(path.path_join(sub))
	DirAccess.remove_absolute(path)


func _run() -> void:
	print("== Bug report test ==")
	_rm_tree(DIR)
	_test_build_info()
	await _test_bundle()
	_rm_tree(DIR)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_build_info() -> void:
	var real_info := BuildInfo.info_path
	var real_git := BuildInfo.git_dir
	check(BuildInfo.version() == "0.1.0", "version comes from project.godot (%s)" % BuildInfo.version())

	# CI file wins.
	BuildInfo.info_path = DIR + "build_info.json"
	BuildInfo.git_dir = DIR + "nogit"
	_write(BuildInfo.info_path, JSON.stringify({"commit": "0123456789abcdef", "date": "2026-12-14", "branch": "main", "run": 77}))
	BuildInfo.reset_cache()
	var i := BuildInfo.info()
	check(i["source"] == "ci" and i["commit"] == "0123456" and i["date"] == "2026-12-14" and i["branch"] == "main",
		"CI build_info.json: short commit, date, branch (%s)" % str(i))
	var s := BuildInfo.stamp()
	check(s.begins_with("v0.1.0 · 0123456 · 2026-12-14 · "), "stamp: version · commit · date · profile (%s)" % s)
	check(s.ends_with(BuildInfo.profile_label()), "stamp ends with the economy profile")

	# No file, no git: "dev".
	DirAccess.remove_absolute(BuildInfo.info_path)
	BuildInfo.reset_cache()
	check(BuildInfo.info()["commit"] == "dev" and BuildInfo.info()["source"] == "dev", "no build file and no .git: commit reads dev")

	# Dev checkout: .git/HEAD -> refs/heads/<branch>.
	BuildInfo.git_dir = DIR + "repo/.git"
	_write(BuildInfo.git_dir + "/HEAD", "ref: refs/heads/feature/x\n")
	_write(BuildInfo.git_dir + "/refs/heads/feature/x", "abcdef1234567890\n")
	BuildInfo.reset_cache()
	i = BuildInfo.info()
	check(i["source"] == "git" and i["commit"] == "abcdef1" and i["branch"] == "feature/x", ".git/HEAD fallback (%s)" % str(i))

	# Packed refs.
	_write(BuildInfo.git_dir + "/HEAD", "ref: refs/heads/packed\n")
	_write(BuildInfo.git_dir + "/packed-refs", "# pack-refs\nfedcba9876543210 refs/heads/packed\n")
	BuildInfo.reset_cache()
	check(BuildInfo.info()["commit"] == "fedcba9", "packed-refs fallback")

	# Worktree: .git is a file pointing at gitdir, refs live in the common dir.
	var wt_git := DIR + "wt/.git"
	var gitdir := ProjectSettings.globalize_path(BuildInfo.git_dir + "/worktrees/wt")
	_write(wt_git, "gitdir: %s\n" % gitdir)
	_write(gitdir + "/HEAD", "ref: refs/heads/feature/x\n")
	_write(gitdir + "/commondir", "../..\n")
	BuildInfo.git_dir = wt_git
	BuildInfo.reset_cache()
	i = BuildInfo.info()
	check(i["commit"] == "abcdef1" and i["branch"] == "feature/x", "worktree .git file follows gitdir + commondir (%s)" % str(i))

	# Detached HEAD.
	BuildInfo.git_dir = DIR + "repo/.git"
	_write(BuildInfo.git_dir + "/HEAD", "1111111222222233333\n")
	BuildInfo.reset_cache()
	check(BuildInfo.info()["commit"] == "1111111", "detached HEAD")

	BuildInfo.info_path = real_info
	BuildInfo.git_dir = real_git
	BuildInfo.reset_cache()
	var live := BuildInfo.info()
	check(String(live["commit"]).length() == 7 or live["commit"] == "dev", "this checkout stamps a short commit (%s, %s)" % [live["commit"], live["source"]])
	PauseMenu.call("_refresh_profile")
	var pl: Label = PauseMenu.get("_build_stamp")
	check(pl != null and pl.text.begins_with(BuildInfo.stamp()) and pl.text.contains("F8"), "pause menu corner shows the stamp and the F8 hint (%s)" % (pl.text if pl else "none"))


func _test_bundle() -> void:
	var br: BugReport = PauseMenu.get("bug_report")
	check(br != null and br.is_inside_tree(), "PauseMenu hosts the BugReport node")
	if br == null:
		return
	BugReport.root_dir = DIR + "reports/"
	# Throwaway saves so the copy has something to copy.
	GameState.save_path = DIR + "gs_save.json"
	GameState.new_game()
	GameState.save_game()
	GameState.save_game()  # second write leaves a .bak
	player = Node3D.new()
	add_child(player)
	player.global_position = Vector3(12.5, 0.0, -3.25)
	hud = FakeHud.new()

	print("C56 marker line")
	push_warning("C56 marker warning")
	var img := Image.create(64, 36, false, Image.FORMAT_RGB8)
	img.fill(Color(0.2, 0.6, 0.9))
	var dir := br.write_report(img)
	check(dir != "" and DirAccess.dir_exists_absolute(dir), "bundle folder written (%s)" % dir)
	check(dir.begins_with(BugReport.root_dir) and dir.get_file().length() >= 19, "folder named by timestamp")
	for f in ["screenshot.png", "report.txt", "report.json", "log.txt", "errors.txt", "run_log.txt", "settings.json", "saves/gs_save.json", "saves/gs_save.json.bak"]:
		check(FileAccess.file_exists(dir.path_join(f)), "bundle has " + f)
	var log := FileAccess.get_file_as_string(dir.path_join("log.txt"))
	check(log.contains("C56 marker line"), "log.txt holds recent printed lines")
	check(log.split("\n").size() <= BugReport.LOG_LINES + 1, "log.txt keeps at most 200 lines")
	check(FileAccess.get_file_as_string(dir.path_join("errors.txt")).contains("C56 marker warning"), "errors.txt holds recent warnings/errors")
	check(FileAccess.get_file_as_string(dir.path_join("run_log.txt")).contains("Picked up Rusty Claw"), "run_log.txt holds the HUD run log history")
	var rep: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("report.json")))
	check(rep is Dictionary, "report.json parses")
	if rep is Dictionary:
		check(String(rep["build"]["stamp"]) == BuildInfo.stamp(), "report.json carries the build stamp")
		check(rep.get("map_id") == "rustfield" and rep.get("player_zone") == "outer", "report names map and zone")
		check(rep.get("player_pos") == [12.5, 0.0, -3.25], "report has the player position (%s)" % str(rep.get("player_pos")))
		check(String(rep.get("profile", "")) == SaveProfile.active(), "report names the economy profile")
	if rep is Dictionary:
		var g: Variant = rep.get("graphics")
		check(g is Dictionary and String(g.get("preset", "")) == Settings.GFX_PRESETS[int(Settings.get_value("gfx_preset"))]
			and g.has("postfx") and g.has("vfx") and g.has("draw_distance"), "report.json names the graphics preset and quality levels (%s)" % str(g))
	var sj: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("settings.json")))
	check(sj is Dictionary and sj.has("gfx_preset") and sj.has("postfx") and sj.has("draw_distance"), "settings.json includes the graphics settings")
	var txt := FileAccess.get_file_as_string(dir.path_join("report.txt"))
	check(txt.contains("Graphics: preset ") and txt.contains("Display: "), "report.txt summarises graphics and display settings")
	check(txt.contains(BuildInfo.stamp()) and txt.contains("Zone: outer") and txt.contains("C56 marker warning"), "report.txt summary: stamp, zone, errors")

	# The real raid HUD's run log (C18 hold-L history) lands in run_log.txt with its category.
	var real_hud := Hud.new()
	add_child(real_hud)
	real_hud.log_box = VBoxContainer.new()  # the log column, without binding a whole robot
	real_hud.add_child(real_hud.log_box)
	real_hud.log_msg("Red Yard gate: one way in. C56 real hud line")
	real_hud.log_msg("+ 12 Scrap salvaged from C56 Scrapper")
	hud = real_hud
	var dir2 := br.write_report(null)
	var rl2 := FileAccess.get_file_as_string(dir2.path_join("run_log.txt"))
	check(rl2.contains("[warn] Red Yard gate: one way in. C56 real hud line") and rl2.contains("[loot] + 12 Scrap salvaged from C56 Scrapper"),
		"run_log.txt carries the real HUD's categorised run log history (%s)" % rl2.strip_edges())
	hud = null
	real_hud.queue_free()

	# Hotkey: F8 writes another bundle and shows the toast with the path.
	var ev := InputEventKey.new()
	ev.keycode = KEY_F8
	ev.physical_keycode = KEY_F8
	ev.pressed = true
	Input.parse_input_event(ev)
	await get_tree().process_frame
	await get_tree().process_frame
	check(br.last_dir != "" and br.last_dir != dir and FileAccess.file_exists(br.last_dir.path_join("report.txt")), "F8 writes a new bundle (%s)" % br.last_dir)
	var toast: Label = br.find_child("BugReportToast", true, false)
	check(toast != null and toast.visible and toast.text.begins_with("Bug report saved: ") and toast.text.contains(ProjectSettings.globalize_path(br.last_dir)),
		"toast shows Bug report saved: <path>")
	check(toast != null and toast.text.contains("Shift+F8"), "toast hints how to open the folder")

	# In-game stamp toggle.
	var st: Label = br.find_child("InGameBuildStamp", true, false)
	var was: Variant = Settings.get_value("show_build_stamp")
	check(st != null and not st.visible, "in-game stamp hidden by default")
	Settings.set_value("show_build_stamp", true, false)
	check(st != null and st.visible and st.text == BuildInfo.stamp(), "Show build stamp turns the faint in-game stamp on")
	# Switching the economy profile (pause menu -> SaveProfile.switch_to) must
	# refresh the in-game stamp, which names the profile.
	var cp := SaveProfile.choice_path
	var pd := SaveProfile.playtest_dir
	var rd := SaveProfile.real_dir
	var saves := {}
	for n in [GameState, HubState, LootVault]:
		saves[n] = n.get("save_path")
	SaveProfile.choice_path = DIR + "profile_choice.json"
	SaveProfile.playtest_dir = DIR + "play_"
	SaveProfile.real_dir = DIR + "real/"
	SaveProfile.reset_cache()
	var other := SaveProfile.PLAYTEST if SaveProfile.is_real() else SaveProfile.REAL
	var before := st.text if st else ""
	check(SaveProfile.switch_to(other), "switch_to(%s) changes the profile" % other)
	check(st != null and st.text == BuildInfo.stamp() and st.text != before and st.text.ends_with(BuildInfo.profile_label()),
		"in-game stamp follows the switched profile (%s)" % (st.text if st else "none"))
	var back := SaveProfile.PLAYTEST if other == SaveProfile.REAL else SaveProfile.REAL
	SaveProfile.switch_to(back)
	check(st != null and st.text == BuildInfo.stamp(), "in-game stamp follows the switch back")
	for f in ["scrapline_save.json", "scrapline_hub.json", "scrapline_loot.json"]:
		for p in [SaveProfile.playtest_dir + f, SaveProfile.real_dir + f]:
			SafeSave.remove_all(p)
	SafeSave.remove_all(SaveProfile.choice_path)
	DirAccess.remove_absolute(SaveProfile.real_dir)
	SaveProfile.choice_path = cp
	SaveProfile.playtest_dir = pd
	SaveProfile.real_dir = rd
	SaveProfile.reset_cache()
	for n in saves:
		n.set("save_path", saves[n])
	Settings.set_value("show_build_stamp", was, false)

	SafeSave.remove_all(GameState.save_path)
	BugReport.root_dir = BugReport.ROOT_DIR
