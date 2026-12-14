extends Node
## C108 visual regression snapshots: the pixel diff behind
## tests/visual/snapshot.sh (threshold, tolerance, changed area, diff image,
## size mismatch) and the case list it renders.
## Run headless:  godot --headless --path . res://tests/snapshot_diff_test.tscn

const Diff := preload("res://tests/visual/snapshot_diff.gd")

var checks := 0
var failed := 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failed += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_identical()
	_test_small_change()
	_test_tolerance()
	_test_size_mismatch()
	_test_cli_report()
	_test_script_guards()
	_test_cases_file()
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)


func _img(w: int, h: int, c: Color) -> Image:
	var i := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	i.fill(c)
	return i


func _test_identical() -> void:
	print("-- identical images")
	var a := _img(100, 50, Color(0.4, 0.5, 0.6))
	var r := Diff.compare(a, a.duplicate(), 16)
	check(r["ok"] and r["changed"] == 0 and r["max_delta"] == 0, "no changed pixels, max delta 0")
	check(not (r["bbox"] as Rect2i).has_area(), "no changed area")
	check(Diff.passes(r, 0.0), "passes even at a 0% threshold")
	var d: Image = r["diff"]
	check(d.get_width() == 100 * 3 + 12 and d.get_height() == 50, "diff image is baseline | current | heat map (%s)" % d.get_size())


func _test_small_change() -> void:
	print("-- a changed block")
	var a := _img(100, 100, Color(0.2, 0.2, 0.2))
	var b := a.duplicate() as Image
	b.fill_rect(Rect2i(10, 20, 5, 4), Color(1, 1, 1))   # 20 px = 0.2%
	var r := Diff.compare(a, b, 16)
	check(r["changed"] == 20, "20 changed pixels (%d)" % r["changed"])
	check(is_equal_approx(float(r["changed_pct"]), 0.2), "0.2%% changed (%.3f)" % r["changed_pct"])
	check(r["bbox"] == Rect2i(10, 20, 5, 4), "changed area is the block (%s)" % r["bbox"])
	check(int(r["max_delta"]) >= 203, "max delta is the full jump (%d)" % r["max_delta"])
	check(Diff.passes(r, 0.5) and not Diff.passes(r, 0.1), "passes at 0.5%, fails at 0.1%")
	var d: Image = r["diff"]
	var heat_x := 100 * 2 + 12   # third panel
	var hot := d.get_pixel(heat_x + 12, 22)
	var cold := d.get_pixel(heat_x + 60, 70)
	check(hot.r > 0.95 and hot.b < 0.05, "changed pixel is painted hot in the heat map (%s)" % hot)
	check(cold.r < 0.2 and is_equal_approx(cold.r, cold.g), "unchanged pixel is dim grey (%s)" % cold)
	var edge := d.get_pixel(10 - 3, 22)
	check(edge.is_equal_approx(Diff.BOX), "changed area is boxed on the baseline panel (%s)" % edge)


func _test_tolerance() -> void:
	print("-- per-pixel tolerance")
	var a := _img(40, 40, Color8(100, 100, 100))
	var b := _img(40, 40, Color8(110, 100, 100))   # +10 on red everywhere
	var r := Diff.compare(a, b, 16)
	check(r["changed"] == 0 and r["max_delta"] == 10, "a 10/255 shift is under tolerance 16")
	check(is_equal_approx(float(r["mean_delta"]), 10.0), "mean delta still reports it (%.2f)" % r["mean_delta"])
	var r2 := Diff.compare(a, b, 5)
	check(is_equal_approx(float(r2["changed_pct"]), 100.0) and not Diff.passes(r2, 0.5), "tolerance 5 counts every pixel and fails")


func _test_size_mismatch() -> void:
	print("-- size mismatch")
	var r := Diff.compare(_img(80, 40, Color.BLACK), _img(64, 40, Color.BLACK), 16)
	check(not r["ok"] and not Diff.passes(r, 100.0), "different sizes always fail")
	check((r["diff"] as Image).get_width() == 80 + 64 + 6, "mismatch image shows both")


func _test_cli_report() -> void:
	print("-- report CLI on two folders")
	var root := OS.get_cache_dir().path_join("c108_snapshot_test_%d" % OS.get_process_id())
	for sub in ["base", "cur", "out"]:
		DirAccess.make_dir_recursive_absolute(root.path_join(sub))
	var a := _img(64, 36, Color(0.3, 0.3, 0.35))
	var b := a.duplicate() as Image
	b.fill_rect(Rect2i(0, 0, 16, 16), Color(0.9, 0.1, 0.1))   # 11% changed
	a.save_png(root.path_join("base/same.png"))
	a.save_png(root.path_join("cur/same.png"))
	a.save_png(root.path_join("base/moved.png"))
	b.save_png(root.path_join("cur/moved.png"))
	b.save_png(root.path_join("cur/fresh.png"))
	var out := []
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://tests/visual/snapshot_compare.gd", "--", "--baseline=" + root.path_join("base"),
		"--current=" + root.path_join("cur"), "--out=" + root.path_join("out"), "--threshold=0.5"], out, true)
	check(code == 1, "exit code 1 when a case fails (%d)" % code)
	var rep: Variant = JSON.parse_string(FileAccess.get_file_as_string(root.path_join("out/report.json")))
	var by := {}
	if rep is Dictionary:
		for c in rep["cases"]:
			by[c["name"]] = c
	check(by.get("same", {}).get("status") == "PASS", "unchanged case PASSes")
	check(by.get("moved", {}).get("status") == "FAIL", "changed case FAILs")
	check(by.get("fresh", {}).get("status") == "NEW", "case with no baseline is NEW")
	check(FileAccess.file_exists(root.path_join("out/diff/moved.png")), "diff image written")
	var html := FileAccess.get_file_as_string(root.path_join("out/report.html"))
	check(html.contains("moved") and html.contains("FAIL") and html.contains("diff/moved.png"), "HTML report lists the failure and its diff")
	check(FileAccess.file_exists(root.path_join("out/report.md")), "Markdown report written")
	_rm(root)


func _rm(dir: String) -> void:
	for sub in DirAccess.get_directories_at(dir):
		_rm(dir.path_join(sub))
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)


## snapshot.sh itself, with a fake Godot that records what it was given:
## unknown case names stop the script (no render, non-zero exit), and every
## render gets its own freshly wiped XDG_DATA_HOME, not the developer's saves.
func _test_script_guards() -> void:
	print("-- snapshot.sh guards")
	var root := OS.get_cache_dir().path_join("c108_snapshot_sh_%d" % OS.get_process_id())
	var shots := root.path_join("shots")
	DirAccess.make_dir_recursive_absolute(shots.path_join(".xdg-data/godot"))
	FileAccess.open(shots.path_join(".xdg-data/godot/stale_save.json"), FileAccess.WRITE).store_string("{}")
	var fake := root.path_join("fake_godot.sh")
	var rec := root.path_join("calls.txt")
	var f := FileAccess.open(fake, FileAccess.WRITE)
	f.store_string("#!/usr/bin/env bash\n" +
		"for a in \"$@\"; do case \"$a\" in --out=*) o=\"${a#--out=}\";; esac; done\n" +
		"echo \"xdg=$XDG_DATA_HOME files=$(ls -A \"$XDG_DATA_HOME\" | tr '\\n' ' ')\" >> '%s'\n" % rec +
		"[ -n \"${o:-}\" ] && : > \"$o\"\nexit 0\n")
	f.close()
	OS.execute("chmod", ["+x", fake])
	var sh := ProjectSettings.globalize_path("res://tests/visual/snapshot.sh")
	var env := ["GODOT=" + fake, "DISPLAY=:fake", "SNAP_OUT=" + root.path_join("snap")]
	var out := []
	var code := OS.execute("env", env + ["bash", sh, "shoot", shots, "robots", "no_such_case"], out, true)
	check(code == 2, "shoot with a mistyped case exits 2 (%d)" % code)
	check(str(out).contains("unknown case: no_such_case"), "and names the bad case (%s)" % str(out).strip_edges())
	check(not FileAccess.file_exists(rec), "nothing is rendered when a case name is wrong")
	out.clear()
	code = OS.execute("env", env + ["bash", sh, "compare", "no_such_case"], out, true)
	check(code == 2 and not FileAccess.file_exists(root.path_join("snap/report.json")), "compare with a mistyped case exits 2 without comparing (%d)" % code)
	out.clear()
	code = OS.execute("env", env + ["bash", sh, "shoot", shots, "robots"], out, true)
	check(code == 0 and FileAccess.file_exists(shots.path_join("robots.png")), "a valid case renders (%d)" % code)
	var log := FileAccess.get_file_as_string(rec).strip_edges()
	var xdg := shots.path_join(".xdg-data")
	check(log.begins_with("xdg=" + xdg + " "), "render runs with its own XDG_DATA_HOME (%s)" % log)
	check(not log.contains("stale_save"), "the render's user data starts empty (%s)" % log)
	check(not DirAccess.dir_exists_absolute(xdg), "the scratch user data is removed afterwards")
	_rm(root)


func _test_cases_file() -> void:
	print("-- case list")
	var text := FileAccess.get_file_as_string("res://tests/visual/snapshots.cfg")
	var names := []
	var ok_scene := true
	for line in text.split("\n"):
		var l := line.strip_edges()
		if l == "" or l.begins_with("#"):
			continue
		var parts := l.split(" ", false)
		names.append(parts[0])
		if not l.contains("--scene="):
			ok_scene = false
	check(names.size() >= 10, "at least 10 snapshot cases (%d)" % names.size())
	check(ok_scene, "every case names a showcase scene")
	var unique := {}
	for n in names:
		unique[n] = true
	check(unique.size() == names.size(), "case names are unique")
	var missing := names.filter(func(n): return not FileAccess.file_exists("res://tests/visual/baseline/%s.png" % n))
	check(missing.is_empty(), "every case has a committed baseline (missing: %s)" % [missing])
