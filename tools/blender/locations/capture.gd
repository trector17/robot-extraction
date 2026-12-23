extends "res://review/viewer.gd"
## Off-screen capture in a disposable editor project only.
## Advance animation and camera paths in seconds, independent of render speed.

var destination: String
var session: String
var focus: PackedStringArray
var samples: int


func _fail(reason: String) -> void:
	# An interactive alert on a virtual display would block the capture.
	push_error(reason)
	get_tree().quit(1)


func _ready() -> void:
	if not OS.has_feature("editor") or DisplayServer.get_name() == "headless":
		_fail("Capture needs a separate editor project and off-screen rendering.")
		return
	super._ready()
	if not camera:
		return
	measuring = true
	var args := {}
	for arg in OS.get_cmdline_user_args():
		if arg.contains("="):
			args[arg.get_slice("=", 0)] = arg.substr(arg.find("=") + 1)
	destination = String(args.get("--dest", "")).simplify_path()
	session = args.get("--session", "plates")
	focus = String(args.get("--focus", "")).split(",", false)
	samples = int(args.get("--samples", 12))
	if "--departure" in args:
		var start := String(args["--departure"])
		if location != "departure" or focus or not start.is_valid_float() or not is_finite(float(start)):
			_fail("Use --departure only with the Departure study, without --focus.")
			return
		var choice := -1
		if float(start) >= 0.0 and float(start) <= stage.CROSSING:
			choice = DEPARTURES.find(roundi(float(start) * stage.HZ))
		if choice < 0:
			_fail("Choose a departure at 0, 6.483333333, 6.50, 10 or 14 seconds.")
			return
		focus = PackedStringArray([views[choice]])
	if "--smaa" in OS.get_cmdline_user_args():
		display.choose(DisplayMenu.FILTER + 2)
	if "--original-walkers" in OS.get_cmdline_user_args():
		if location not in CROWDS:
			_fail("The walker comparison requires Bay traffic or Departure.")
			return
		stage.set_crowd(false)
	for view in focus:
		if view not in views:
			_fail("Unknown camera. Use " + ", ".join(views))
			return
	if not destination.is_absolute_path() or ProjectSettings.localize_path(destination).begins_with("res://"):
		_fail("Supply --dest with an external absolute directory.")
		return
	if DirAccess.make_dir_recursive_absolute(destination) != OK or not DirAccess.get_files_at(destination).is_empty() or not DirAccess.get_directories_at(destination).is_empty():
		_fail("Choose a new or empty output directory.")
		return
	overlay.hide()
	_capture.call_deferred()


func _save(label: String, settle: int = 1) -> void:
	var path := destination.path_join(label + ".png")
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK or FileAccess.file_exists(path):
		_fail("Check capture destination.")
		return
	for i in settle:
		await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image.save_png(path) != OK:
		_fail("Could not write capture.")
		return
	print("SAVED ", label, " ", image.get_size())


func _freeze() -> void:
	match location:
		"relay": stage.pose("Radio_Check", 2.25)
		"grid": stage.pose("Grid_Rounds", 4.25)
		"pilot": stage.pose("Preflight", 1.5)
		"route": stage.seek_route(stage.cue(views[index]))
		"departure": stage.seek_route(5.0)
		"traffic": stage.seek_route(2.75 if index == 0 else stage.cue(views[index]))
		"drive": stage.seek_route(3.2 if index < 2 else stage.cue(views[index]))
		"lift": stage.pose("Pallet_Lift", 1.10 if views[index] == "forks" else 4.75)
		"pod":
			var cue := {"aisle": 0.0, "hero": 2.65, "visor": 1.75, "controls": 1.5, "hinge": 4.5}
			stage.pose("Pod_Link", cue[views[index]])
	distances.apply(camera)


func _plates(period: String) -> void:
	if period == "evening":
		_key(KEY_T)
	for i in views.size():
		var view := views[i]
		if focus and view not in focus:
			continue
		_select(i)
		_freeze()
		var name_part := period + "/" + view + "-"
		_key(KEY_SPACE)
		await _save(name_part + "before", 2)
		_key(KEY_SPACE)
		_key(KEY_V)
		await _save(name_part + "art", 2)
		_key(KEY_V)
		await _save(name_part + "lit", 2)
		if bay:
			_key(KEY_T)
			await _save(name_part + "house", 2)
			_key(KEY_T)
		if buttons.has(KEY_G) and view != "scrap":
			_key(KEY_G)
			await _save(name_part + "bare", 2)
			_key(KEY_G)
		if effects:
			_key(KEY_X)
			effects.sample(2.22)
			await _save(name_part + "effects", 2)
			_key(KEY_X)


func _capture() -> void:
	for i in 2:
		await RenderingServer.frame_post_draw
	print("CAPTURE ", location, " / ", PostFX.quality(), " / ", Settings.SCREEN_AA_LEVELS[Settings.get_value("screen_aa")],
		" / 3D pixels ", Vector2(Settings.world_pixels(get_window())))
	match session:
		"plates":
			for period in (["bay"] if bay else ["day", "evening"]):
				await _plates(period)
		"effects":
			if not effects:
				_fail("Effects are only available in the foundry study.")
				return
			_key(KEY_X)
			effects.sample(2.22)
			for period in ["day", "evening"]:
				if period == "evening":
					_key(KEY_T)
				for i in views.size():
					_select(i)
					await _save(period + "/" + views[i] + "-effects", 2)
		"levels":
			for i in views.size():
				if (focus and views[i] not in focus) or (not focus and i >= 2):
					continue
				_select(i)
				_freeze()
				for level in [0, 2, 3]:
					distances.mode = level
					distances.apply(camera)
					if not distances.check():
						_fail("Invalid model level")
						return
					await _save(views[i] + "-" + Distances.LABELS[level].to_lower(), 2)
		"ui", "meter":
			overlay.show()
			for i in views.size():
				if (focus and views[i] not in focus) or (session == "meter" and not focus and i > 0):
					continue
				_select(i)
				_freeze()
				if session == "meter":
					_key(KEY_M)
					while meter.summary().is_empty():
						await RenderingServer.frame_post_draw
					print("REPORT ", views[i], " ", meter.summary())
				await _save(views[i], 2)
				if session == "meter":
					_key(KEY_M)
		"stills", "palettes":
			if session == "palettes" and not appearance:
				_fail("Use the pilot, route or pod location to inspect colours.")
				return
			for i in views.size():
				if focus and views[i] not in focus:
					continue
				_select(i)
				_freeze()
				if session == "palettes":
					for j in range(1, appearance.LOOKS.size()):
						if not _set_look(j):
							return
						await _save(views[i] + "-" + appearance.LOOKS[j], 2)
					if not _set_look(0):
						return
				else:
					await _save(views[i] + "-lit", 3)
		"motion", "samples":
			if samples < 2 or samples > 120:
				_fail("Choose 2–120 samples.")
				return
			if (location in CROWDS or location == "drive") and focus.size() > 1:
				_fail("Use one camera or departure for a motion sequence.")
				return
			if location == "departure" and focus:
				_select(views.find(focus[0]))
			var shot := CameraTake.new(stage, location, effects)
			if location in ["drive", "traffic"] and focus:
				stage.set_view(focus[0])
			var total := int(CameraTake.FRAMES[location])
			var count := samples if session == "samples" else total
			for i in count:
				var u := float(i) / (count - 1)
				shot.sample((total - 1) * u / CameraTake.fps(location))
				if location == "drive" and stage.invalid:
					_fail("Invalid drive recording.")
					return
				distances.apply(camera)
				await _save("%04d" % i)
		_:
			_fail("Use plates, effects, levels, ui, meter, stills, palettes, motion or samples.")
			return
	get_tree().quit()
