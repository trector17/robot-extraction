extends SceneTree
## C108: compares a folder of fresh snapshots with the baseline folder and
## writes a report. Normally run through tests/visual/snapshot.sh; directly:
##   godot --headless --path . --script res://tests/visual/snapshot_compare.gd -- \
##     --baseline=/abs/baseline --current=/abs/current --out=/abs/out \
##     [--threshold=0.5] [--tolerance=16] [--only=robots,hub]
## Writes <out>/diff/<case>.png (baseline | current | heat map), <out>/report.md,
## <out>/report.html and <out>/report.json. Exit code 1 when any case FAILs
## or is MISSING; NEW (no baseline yet) only warns.

const Diff := preload("res://tests/visual/snapshot_diff.gd")


func _init() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv := a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1]
	var base_dir := String(args.get("baseline", ""))
	var cur_dir := String(args.get("current", ""))
	var out_dir := String(args.get("out", "/tmp/scrapline-snapshots"))
	var threshold := float(args.get("threshold", "0.5"))
	var tolerance := int(args.get("tolerance", "16"))
	var only: PackedStringArray = String(args.get("only", "")).split(",", false)
	if base_dir == "" or cur_dir == "":
		printerr("need --baseline=<dir> and --current=<dir>")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(out_dir.path_join("diff"))
	var names := {}
	for d in [base_dir, cur_dir]:
		for f in DirAccess.get_files_at(d):
			if f.get_extension().to_lower() == "png":
				names[f.get_basename()] = true
	var keys: Array = names.keys()
	if not only.is_empty():
		keys = keys.filter(func(k): return only.has(k))
		for k in only:   # asked for but rendered nowhere: still report it
			if not keys.has(k):
				keys.append(k)
	keys.sort()
	var rows: Array = []
	var bad := 0
	for k in keys:
		var row := _compare_one(k, base_dir, cur_dir, out_dir, threshold, tolerance)
		rows.append(row)
		if row["status"] in ["FAIL", "MISSING"]:
			bad += 1
		print("  %-7s %-12s %s" % [row["status"], k, row["note"]])
	_write_reports(rows, out_dir, base_dir, cur_dir, threshold, tolerance)
	print("%d cases, %d failed. Report: %s" % [rows.size(), bad, out_dir.path_join("report.html")])
	quit(1 if bad > 0 else 0)


func _compare_one(k: String, base_dir: String, cur_dir: String, out_dir: String, threshold: float, tolerance: int) -> Dictionary:
	var bp := base_dir.path_join(k + ".png")
	var cp := cur_dir.path_join(k + ".png")
	var row := {"name": k, "baseline": bp, "current": cp, "diff": "", "changed_pct": 0.0,
		"mean_delta": 0.0, "max_delta": 0, "bbox": "", "status": "PASS", "note": ""}
	if not FileAccess.file_exists(cp):
		row["status"] = "MISSING"
		row["note"] = "no current render (did it crash? see its .log)"
		return row
	if not FileAccess.file_exists(bp):
		row["status"] = "NEW"
		row["note"] = "no baseline yet: run snapshot.sh accept %s" % k
		return row
	var a := Image.load_from_file(bp)
	var b := Image.load_from_file(cp)
	var r := Diff.compare(a, b, tolerance)
	var diff_path := out_dir.path_join("diff").path_join(k + ".png")
	(r["diff"] as Image).save_png(diff_path)
	row["diff"] = diff_path
	row["changed_pct"] = r["changed_pct"]
	row["mean_delta"] = r["mean_delta"]
	row["max_delta"] = r["max_delta"]
	var bb: Rect2i = r["bbox"]
	row["bbox"] = "" if not bb.has_area() else "%d,%d %dx%d" % [bb.position.x, bb.position.y, bb.size.x, bb.size.y]
	if not r["ok"]:
		row["status"] = "FAIL"
		row["note"] = "size changed: baseline %s, current %s" % [r["base_size"], r["size"]]
	else:
		row["status"] = "PASS" if Diff.passes(r, threshold) else "FAIL"
		row["note"] = "%.3f%% changed  mean %.2f  max %d" % [r["changed_pct"], r["mean_delta"], r["max_delta"]]
	return row


func _write_reports(rows: Array, out_dir: String, base_dir: String, cur_dir: String, threshold: float, tolerance: int) -> void:
	var stamp := Time.get_datetime_string_from_system(false, true)
	var head := "Threshold: FAIL when more than %.2f%% of pixels change by more than %d/255 on any channel." % [threshold, tolerance]
	# Markdown
	var md := "# Visual snapshot report\n\n%s  \n%s  \nBaseline: `%s`  \nCurrent: `%s`\n\n" % [stamp, head, base_dir, cur_dir]
	md += "| Case | Status | Changed px | Mean delta | Max delta | Changed area (x,y wxh) | Diff |\n|---|---|---|---|---|---|---|\n"
	for r in rows:
		md += "| %s | %s | %.3f%% | %.2f | %d | %s | %s |\n" % [r["name"], r["status"], r["changed_pct"], r["mean_delta"], r["max_delta"], r["bbox"], r["diff"]]
	_write(out_dir.path_join("report.md"), md)
	# JSON for scripts
	_write(out_dir.path_join("report.json"), JSON.stringify({"threshold_pct": threshold, "tolerance": tolerance, "cases": rows}, "  "))
	# HTML for eyes
	var colors := {"PASS": "#2e7d32", "FAIL": "#c62828", "NEW": "#f9a825", "MISSING": "#c62828"}
	var html := "<!DOCTYPE html><html><head><meta charset='utf-8'><title>Visual snapshot report</title><style>"
	html += "body{font:14px system-ui,sans-serif;background:#16171a;color:#ddd;margin:24px}h1{margin:0 0 4px}"
	html += "table{border-collapse:collapse;margin:12px 0 24px}td,th{padding:5px 12px;border-bottom:1px solid #333;text-align:left}"
	html += ".s{font-weight:700;padding:2px 8px;border-radius:4px;color:#fff}.card{margin:0 0 28px}.card img{max-width:100%;border:1px solid #333}"
	html += "small{color:#999}</style></head><body><h1>Visual snapshot report</h1>"
	var fails := rows.filter(func(r): return r["status"] in ["FAIL", "MISSING"]).size()
	html += "<p><small>%s</small><br>%s<br><b>%d cases, %d failed</b></p>" % [stamp, head, rows.size(), fails]
	html += "<table><tr><th>Case</th><th>Status</th><th>Changed px</th><th>Mean delta</th><th>Max delta</th><th>Changed area</th></tr>"
	for r in rows:
		html += "<tr><td><a href='#%s' style='color:#9cf'>%s</a></td><td><span class='s' style='background:%s'>%s</span></td><td>%.3f%%</td><td>%.2f</td><td>%d</td><td>%s</td></tr>" % [
			r["name"], r["name"], colors[r["status"]], r["status"], r["changed_pct"], r["mean_delta"], r["max_delta"], r["bbox"]]
	html += "</table>"
	# Failing cases first, then the rest.
	var ordered := rows.filter(func(r): return r["status"] != "PASS") + rows.filter(func(r): return r["status"] == "PASS")
	for r in ordered:
		html += "<div class='card' id='%s'><h3>%s <span class='s' style='background:%s'>%s</span> <small>%s</small></h3>" % [
			r["name"], r["name"], colors[r["status"]], r["status"], r["note"]]
		if r["diff"] != "":
			html += "<small>baseline | current | changed pixels (red small, yellow big; box = changed area)</small><br><img src='diff/%s.png'>" % r["name"]
		html += "</div>"
	html += "</body></html>"
	_write(out_dir.path_join("report.html"), html)


func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(text)
