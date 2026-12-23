extends "res://review/viewer.gd"
## Off-screen capture in a disposable editor project only.
## Advance animation and camera paths in seconds, independent of render speed.

const FRAMES := {"port": 144, "foundry": 144, "annex": 216, "relay": 144, "grid": 222, "pilot": 192, "route": 336}
const FPS := 24.0
var destination: String
var session: String
var focus: PackedStringArray
var samples: int
var start: Transform3D
var finish: Transform3D
var lens_start: float
var lens_finish: float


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
	if "--smaa" in OS.get_cmdline_user_args():
		display.choose(DisplayMenu.FILTER + 2)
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
	var viewport := get_viewport()
	print("CAPTURE ", location, " / ", PostFX.quality(), " / ", Settings.SCREEN_AA_LEVELS[Settings.get_value("screen_aa")],
		" / 3D pixels ", (Vector2(get_window().size) * viewport.scaling_3d_scale).round())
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
				_fail("Use the pilot or route location to inspect colours.")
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
			_prepare_motion()
			var total := int(FRAMES[location])
			var count := samples if session == "samples" else total
			for i in count:
				var u := float(i) / (count - 1)
				_sample_motion(u, (total - 1) * u / FPS)
				distances.apply(camera)
				await _save("%04d" % i)
		_:
			_fail("Use plates, effects, levels, ui, meter, stills, palettes, motion or samples.")
			return
	get_tree().quit()


func _prepare_motion() -> void:
	match location:
		"foundry":
			_key(KEY_X)
		"grid", "pilot":
			stage.set_view("walk" if location == "grid" else "medium")
			start = camera.transform
			lens_start = camera.fov
			stage.set_view("meter" if location == "grid" else "portrait")
			finish = camera.transform
			lens_finish = camera.fov
		"relay":
			stage.set_view("radio")
		"route":
			stage.set_view("follow")


func _aim(eye: Vector3, target: Vector3, fov: float) -> void:
	camera.position = stage.anchor + eye
	camera.look_at(stage.anchor + target)
	camera.fov = fov


func _sample_motion(t: float, time: float) -> void:
	var u := smoothstep(-0.2, 1.2, t)
	match location:
		"port":
			_aim(Vector3(-3.11 + 5.4 * u, 2.75 - 1.26 * u, -10.24 + 2.67 * u),
				Vector3(0.42 - 0.70 * u, 1.23 - 0.045 * u, -0.41 - 0.42 * u), 39.5 + 2.25 * u)
		"foundry":
			_aim(Vector3(2.28 - 4.72 * u, 1.87 + 1.02 * u, -9.67 + 1.44 * u),
				Vector3(-0.64 * u, 1.19, -0.20), 39.0)
			effects.sample(time)
		"annex":
			# Ease onto the middle of the clear aisle before entering. Pan
			# toward the pump as the camera passes the first wheel.
			var approach := smoothstep(-0.18, 0.56, t)
			var inside := smoothstep(0.49, 0.99, t)
			var through := smoothstep(-0.23, 1.04, t)
			var eye := Vector3(-6.4 + 6.24 * approach, 4.7 - 2.97 * approach, -17.68 + 19.90 * through)
			var yaw := lerpf(0.33, -0.045, approach) + 1.93 * inside
			var target := eye + Vector3(sin(yaw), lerpf(-0.105, -0.055, approach), cos(yaw))
			_aim(eye, target, 36.2 + approach * 28.0)
		"relay":
			stage.pose("Radio_Check", time)
		"grid", "pilot":
			var weight := smoothstep(0.80, 4.25, time) - smoothstep(5.52, 8.57, time)
			if location == "pilot":
				weight = smoothstep(0.0, 0.92, t)
			stage.pose("Grid_Rounds" if location == "grid" else "Preflight", time)
			camera.transform = start.interpolate_with(finish, weight)
			camera.fov = lerpf(lens_start, lens_finish, weight)
		"route":
			stage.seek_route(time, true)
