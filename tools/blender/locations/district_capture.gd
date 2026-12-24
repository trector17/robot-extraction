extends "res://review/district_viewer.gd"
## Disposable editor stage only. The executable contains no frame recorder.

var destination := ""
var records := []


func _begin() -> void:
	busy = true
	if not OS.has_feature("editor") or DisplayServer.get_name() == "headless":
		return _fail("Use the district editor stage with an off-screen display.")
	var session := String(args.get("session", "stills"))
	if session not in ["stills", "plates", "palettes", "ui", "levels", "motion", "samples"]:
		return _fail("Choose stills, plates, palettes, ui, levels, motion or samples.")
	if session == "palettes" and (palette_ids.is_empty() or args.has("original")):
		return _fail("Palette comparisons need a Rustfield host with palettes and proposed artwork.")
	var sequence := session in ["motion", "samples"]
	var count := int(args.get("samples", 5)) if session == "samples" else FRAMES
	if count < 2 or count > FRAMES or (sequence and args.has("view")):
		return _fail("Tours use the first two cameras. Omit --view and choose 2–144 samples.")
	var time := float(args.get("seconds", 0.0))
	if not is_finite(time) or time < 0.0:
		return _fail("Use a finite nonnegative time in seconds.")
	destination = String(args.get("dest", "")).simplify_path()
	if not destination.is_absolute_path() or destination.contains("://") or ProjectSettings.localize_path(destination).begins_with("res://"):
		return _fail("Choose an absolute --dest directory outside the project.")
	if DirAccess.make_dir_recursive_absolute(destination) != OK or not DirAccess.get_files_at(destination).is_empty() \
			or not DirAccess.get_directories_at(destination).is_empty():
		return _fail("Choose a new or empty --dest directory.")
	hud.visible = session == "ui"
	var number := 0
	var selected := view
	var fixed := index
	_compare(not args.has("original"))
	for i in host.areas.size():
		if args.has("area") and fixed != i:
			continue
		index = i
		var area: Dictionary = host.areas[i]
		if sequence:
			view = 0
			_frame_lights()
			for j in count:
				_sample((FRAMES - 1) / float(FPS) * j / float(count - 1))
				if not await _save("%04d" % number, 3 if j == 0 else 1):
					return _fail("Could not save the district sequence.")
				number += 1
			continue
		_seek(time)
		for j in area.views.size():
			if args.has("view") and j != selected:
				continue
			_pose(j)
			var name_part := "%s-%02d" % [area.id, j + 1]
			if session == "plates":
				for mode in ["before", "art", "lit"]:
					lit = mode == "lit"
					_compare(mode != "before")
					if not await _save(name_part + "-" + mode, 3):
						return _fail("Could not save matched district plates.")
			elif session == "palettes":
				for id in palette_ids:
					if not _select_palette(id):
						return _fail("Could not apply Rustfield palette " + id)
					if not await _save(name_part + "-" + id, 3):
						return _fail("Could not save matched Rustfield palettes.")
			elif session == "levels":
				for tier in range(1, Assets.MODES.size()):
					assets.select(tier)
					if not await _save(name_part + "-" + Assets.MODES[tier], 3):
						return _fail("Could not save detail levels.")
			else:
				_refresh()
				if not await _save(name_part, 3):
					return _fail("Could not save district stills.")
	var file := FileAccess.open(destination.path_join("districts.json"), FileAccess.WRITE)
	if file == null:
		return _fail("Could not write the district report.")
	file.store_string(JSON.stringify({"site": site, "session": session, "quality": PostFX.quality(),
		"night": night, "missing": missing, "inventory": assets.areas, "frames": records}, "  "))
	file.close()
	print("DISTRICT_CAPTURE_OK ", records.size())
	get_tree().quit()


func _save(stem: String, settle: int) -> bool:
	for frame in settle:
		await RenderingServer.frame_post_draw
	var vp := get_viewport()
	var image := vp.get_texture().get_image()
	var path := destination.path_join(stem + ".png")
	if not image or not stem.is_valid_filename() or FileAccess.file_exists(path) or image.save_png(path) != OK:
		return false
	var data := {"file": stem + ".png", "area": host.areas[index].id, "seconds": clock,
		"art": proposed, "local_lights": lights.visible, "detail": Assets.MODES[assets.mode],
		"width": image.get_width(), "height": image.get_height()}
	if proposed and not palette.is_empty():
		data.palette = palette
	var pose := camera.global_transform
	data.camera = {"origin": _xyz(pose.origin), "forward": _xyz(-pose.basis.z), "up": _xyz(pose.basis.y), "fov": camera.fov}
	var calls := Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
	var draws := vp.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, calls)
	if draws > 0:
		data.scene_visible_draws = draws
		data.scene_shadow_draws = vp.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, calls)
	records.append(data)
	print("SAVED ", stem, " ", image.get_size())
	return true


func _xyz(v: Vector3) -> Array:
	return [v.x, v.y, v.z]
