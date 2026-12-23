extends Node
## Off-line preview and resource census. See docs/art-review.md.
const Pool := preload("res://tests/visual/review_resources.gd")
const Distance := preload("res://tests/visual/review_distance.gd")
const SWITCHES := [[0.0, 0], [12.0, 1], [32.0, 2], [31.0, 1], [11.0, 0]]

var report := {"assets":{}, "glb_bytes":0}


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var folder := ""
	var output := ""
	var mips := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--dir="):
			folder = arg.trim_prefix("--dir=")
		elif arg.begins_with("--out="):
			output = arg.trim_prefix("--out=")
		elif arg == "--mips":
			mips = true
	if not folder.is_absolute_path() or ProjectSettings.localize_path(folder).begins_with("res://"):
		_fail("Provide --dir=/absolute/path outside the project with close, _lod1 and _lod2 GLBs.")
		return
	if output and (not output.is_absolute_path() or ProjectSettings.localize_path(output).begins_with("res://") or output.get_extension() != "json"):
		_fail("Use --out=/absolute/path.json outside the project.")
		return
	var models := []
	var selected := [[], [], []]
	var assets: Array[Distance] = []
	for file in DirAccess.get_files_at(folder):
		if file.get_extension() != "glb" or file.ends_with("_lod1.glb") or file.ends_with("_lod2.glb"):
			continue
		var asset := Distance.new()
		add_child(asset)
		var stem := file.get_basename()
		var issue := asset.load_set(folder.path_join(stem))
		if issue:
			_fail(stem + " " + issue)
			return
		assets.append(asset)
		var detail := []
		var last := 0
		for i in 3:
			var stats := Pool.measure([asset.levels[i]])
			if stats.triangles <= 0 or (i > 0 and stats.triangles >= last):
				_fail(stem + " needs decreasing, nonzero triangle counts.")
				return
			last = stats.triangles
			detail.append(stats)
			models.append(asset.levels[i])
			selected[i].append(asset.levels[i])
		var clips := asset.players[0].get_animation_list() if asset.players[0] else PackedStringArray()
		report.assets[stem] = {"levels":detail, "glb_bytes":asset.file_bytes, "clips":clips, "bones":asset.pose().size()}
		report.glb_bytes += asset.file_bytes
	if models.is_empty():
		_fail("No GLB sets in " + folder)
		return
	report.before = Pool.measure(models)
	var pool := Pool.new()
	for model in models:
		pool.share(model)
	report.shared = Pool.measure(models)
	for key in ["surfaces", "triangles", "vertices"]:
		if report.before[key] != report.shared[key]:
			_fail("Sharing changed " + key)
			return
	report.visible_levels = []
	for group in selected:
		report.visible_levels.append(Pool.measure(group))
	if mips:
		var error := pool.build_mipmaps()
		if error != OK:
			_fail("Mip generation failed: " + error_string(error))
			return
		report.shared_with_mips = Pool.measure(models)
	# Exercise the shared instances themselves, including generated mipmaps.
	for asset in assets:
		var error := _check_switches(asset)
		if error:
			_fail(str(asset.levels[0].name) + " " + error)
			return
	report.validated_switches = SWITCHES
	report.godot = Engine.get_version_info().string
	if output:
		var out := FileAccess.open(output, FileAccess.WRITE)
		if not out:
			_fail("Cannot write " + output)
			return
		out.store_string(JSON.stringify(report, "  ") + "\n")
		out.close()
	print("LOD_REVIEW ", JSON.stringify(report))
	get_tree().quit()


func _fail(message: String) -> void:
	printerr("LOD review: ", message)
	get_tree().quit(1)


func _check_switches(asset: Distance) -> String:
	var clips := asset.players[0].get_animation_list() if asset.players[0] else PackedStringArray([""])
	for clip in clips:
		if clip:
			var player := asset.players[0]
			player.play(clip)
			player.seek(player.current_animation_length * 0.38, true)
			player.pause()
		var baseline := asset.pose()
		for step: Array in SWITCHES:
			var error := asset.show_distance(step[0])
			if error:
				return error
			for i in 3:
				if asset.levels[i].visible != (i == step[1]) or asset.levels[i].can_process() != (i == step[1]):
					return "Unexpected visible or processing level at %s m" % step[0]
			var current := asset.pose()
			if current.size() != baseline.size():
				return "Bone count changed during " + clip
			for bone in baseline:
				if not current.has(bone) or not baseline[bone].is_equal_approx(current[bone]):
					return "Pose mismatch for %s during %s" % [bone, clip]
	return ""
