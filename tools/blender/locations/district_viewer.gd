extends Node
## Temporary project only. A single loaded district host owns the map,
## the pilot clocks and the art. Camera changes never rebuild the world.

const Assets := preload("res://tests/visual/district_assets.gd")
const Lighting := preload("res://tests/visual/district_lighting.gd")
const DistrictHud := preload("res://review/district_hud.gd")
const SITES := {"rustfield": 8, "hub": 11}
const FPS := 24
const FRAMES := 144
const SPAN := FRAMES / float(FPS)
var site := ""
var args := {}
var models: String
var missing := PackedStringArray()
var palette_ids := PackedStringArray()
var palette := ""
var host: Variant
var camera: Camera3D
var assets: Assets
var lights: Lighting
var hud: DistrictHud
var index := 0
var view := 0
var clock := 0.0
var night := false
var proposed := true
var lit := false
var touring := false
var paused := false
var free_camera := false
var busy := true
var _cover: CanvasLayer


func _ready() -> void:
	GameState.save_path = "user://district_review_unused.json"
	for layer in [DevTools, PauseMenu]:
		layer.process_mode = Node.PROCESS_MODE_DISABLED
		layer.set_process_input(false)
		layer.set_process_unhandled_input(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for key in SITES:
		if ResourceLoader.exists(_scene(key)):
			if not site.is_empty():
				return _fail("Stage just one district host.")
			site = key
	if site.is_empty() or not OS.get_user_data_dir().get_file().begins_with("Scrapline Review - "):
		return _fail("Launch the isolated district review.")
	for arg in OS.get_cmdline_user_args():
		var pair := arg.trim_prefix("--").split("=", true, 1)
		args[pair[0]] = pair[1] if pair.size() == 2 else ""
	models = OS.get_executable_path().get_base_dir().path_join("Models").path_join(site)
	if OS.has_feature("editor") and args.has("models"):
		models = String(args.models)
		if DirAccess.dir_exists_absolute(models.path_join(site)):
			models = models.path_join(site)
	if not models.is_absolute_path() or not DirAccess.dir_exists_absolute(models):
		return _fail("Missing Models/%s. Extract the whole review package." % site)
	var quality := Settings.POSTFX_IDS.find(args.get("gfx", "high"))
	var time: String = args.get("time", "night" if site == "hub" else "day")
	if quality < 0 or time not in ["night", "day"] or args.get("detail", "auto") not in Assets.MODES:
		return _fail("Use a valid graphics preset, --time=day|night and --detail=auto|full|middle|far.")
	night = time == "night"
	lit = Lighting.starts_enabled(site == "hub", args)
	proposed = not args.has("original")
	Settings.apply_preset(quality, false)
	if args.has("smaa"):
		Settings.set_value("screen_aa", 2, false)
	_load.call_deferred()


func _scene(key: String) -> String:
	return "res://tests/visual/%s_district_review.tscn" % key


func _fail(message: String) -> void:
	busy = true
	push_error(message)
	if DisplayServer.get_name() != "headless" and not OS.has_feature("editor"):
		OS.alert(message, "Scrapline Districts")
	get_tree().quit(1)


func _loading() -> void:
	_cover = CanvasLayer.new()
	_cover.layer = 80
	add_child(_cover)
	var panel := ColorRect.new()
	panel.color = DistrictHud.INK
	_cover.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var text := Label.new()
	text.text = "LOADING     /     " + site.to_upper()
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	text.add_theme_font_override("font", DistrictHud.HEAVY)
	text.add_theme_font_size_override("font_size", 45)
	text.add_theme_color_override("font_color", DistrictHud.AMBER)
	panel.add_child(text)
	text.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _load() -> void:
	busy = true
	var initial: bool = not is_instance_valid(host)
	var detail := Assets.MODES.find(args.get("detail", "auto"))
	var previous := Transform3D.IDENTITY
	var fov := 0.0
	if DisplayServer.get_name() != "headless":
		_loading()
		await RenderingServer.frame_post_draw
	if not initial:
		detail = assets.mode
		previous = camera.global_transform
		fov = camera.fov
		assets = null
		lights.free()
		host.free()
	host = load(_scene(site)).instantiate()
	add_child(host)
	var expected: Array = host.get_script().asset_stems() if site == "hub" else host.ASSETS
	missing.clear()
	for stem in expected:
		for suffix in [".glb", "_lod1.glb", "_lod2.glb"]:
			var file: String = stem + suffix
			if not FileAccess.file_exists(models.path_join(file)):
				missing.append(file)
	if not missing.is_empty():
		print("DISTRICT_MISSING ", ", ".join(missing))
		if not OS.has_feature("editor") or not args.has("allow-partial") or site == "rustfield":
			return _fail("Missing %d models or levels, starting with %s. Check Models/%s." % [missing.size(), missing[0], site])
	var result: Error = host.setup(models)
	if result != OK:
		return _fail("Could not load %s (%s). Check all three model levels and Textures." % [site, error_string(result)])
	camera = host.camera
	if not camera or host.areas.size() != SITES[site]:
		return _fail("The host has an incomplete district list or no camera.")
	if site == "rustfield" and host.has_method("palette_ids") and host.has_method("set_palette"):
		palette_ids = host.palette_ids()
		var chosen := String(args.get("rustfield-palette", "district")) if initial else palette
		if not _select_palette(chosen):
			return _fail("Choose --rustfield-palette from " + ", ".join(palette_ids) + ".")
	elif args.has("rustfield-palette") or args.has("rustfield-palette-file"):
		return _fail("This host does not support Rustfield palettes.")
	camera.make_current()
	assets = Assets.new()
	var pool: bool = site == "hub" and not (host.has_method("shares_textures") and host.shares_textures())
	if assets.attach(host.find_child("DistrictAssets", true, false), host.areas, pool) != OK:
		return _fail("Expected district placements with three tagged distance levels.")
	if missing.is_empty():
		var used := {}
		for counts in assets.areas.values():
			used.merge(counts.models)
		for stem in expected:
			if not used.has(stem):
				return _fail("No placement loaded for %s. Check its levels and textures." % stem)
	assets.select(detail)
	lights = Lighting.new()
	add_child(lights)
	if initial:
		hud = DistrictHud.new()
		add_child(hud)
		hud.setup(host.areas, not palette_ids.is_empty())
		hud.action.connect(_key)
		hud.jump.connect(_jump)
		hud.quality_changed.connect(_reload)
		index = _find(String(args.get("area", host.areas[0].id)))
		view = int(args.get("view", 1)) - 1
		if index < 0 or view < 0 or view >= host.areas[index].views.size():
			return _fail("Choose an existing --area ID and a one-based --view number.")
		_pose(view)
	else:
		camera.global_transform = previous
		camera.fov = fov
	host.set_night(night)
	_compare(proposed)
	_frame_lights()
	if _cover:
		_cover.free()
		_cover = null
	_refresh()
	busy = false
	if initial:
		_begin()


func _begin() -> void:
	if args.has("verify"):
		busy = true
		_verify()
	elif DisplayServer.get_name() == "headless":
		_fail("Supply --verify for a headless review.")


func _reload() -> void:
	if not busy:
		busy = true
		_load.call_deferred()


func _find(id: String) -> int:
	for i in host.areas.size():
		if host.areas[i].id == id:
			return i
	return -1


func _refresh() -> void:
	hud.refresh(self)
	hud.meter.restart()


func _select_palette(id: String) -> bool:
	if id not in palette_ids or not host.set_palette(id):
		return false
	palette = id
	return true


func _frame_lights() -> void:
	lights.aim(host.areas[index], night, site == "hub", view)
	lights.visible = proposed and lit and assets.areas[host.areas[index].id].placements > 0


func _seek(value: float) -> void:
	clock = value
	if host.has_method("seek"):
		host.seek(clock)


func _compare(show_art: bool) -> void:
	var before := camera.global_transform
	var fov := camera.fov
	proposed = show_art
	host.set_proposed(proposed)
	_seek(clock)
	lights.visible = proposed and lit and assets.areas[host.areas[index].id].placements > 0
	if camera.global_transform != before:
		camera.global_transform = before
	if camera.fov != fov:
		camera.fov = fov


func _pose(which: int) -> void:
	touring = false
	free_camera = false
	view = which
	var pose: Dictionary = host.areas[index].views[view]
	camera.global_transform = pose.transform
	camera.fov = pose.fov
	# Indoor light eligibility depends on this camera position, even when paused.
	_seek(clock)
	_frame_lights()


func _jump(which: int) -> void:
	if busy:
		return
	index = posmod(which, host.areas.size())
	clock = 0.0
	_pose(0)
	_refresh()


func _sample(seconds: float) -> void:
	# The host pairs two unobstructed camera marks in each district.
	# Cut to the next location rather than flying through walls between areas.
	var frames: Array = host.areas[index].views
	var weight := smoothstep(0.025, 0.975, seconds / SPAN)
	camera.global_transform = frames[0].transform.interpolate_with(frames[1].transform, weight)
	camera.fov = lerpf(frames[0].fov, frames[1].fov, weight)
	_seek(seconds)
	hud.strip.value = seconds / SPAN


func _advance(delta: float) -> void:
	if paused or not proposed:
		return
	if touring:
		var time := clock + delta
		if time >= SPAN:
			index = (index + int(time / SPAN)) % host.areas.size()
			time = fposmod(time, SPAN)
			_frame_lights()
			hud.refresh(self)
		_sample(time)
	elif host.has_method("seek"):
		_seek(clock + delta)


func _manual() -> void:
	if not free_camera:
		touring = false
		free_camera = true
		_refresh()


func _key(key: Key) -> void:
	if busy or (hud.buttons.has(key) and hud.buttons[key].disabled):
		return
	if key >= KEY_1 and key < KEY_1 + host.areas[index].views.size():
		_pose(key - KEY_1)
		_refresh()
		return
	match key:
		KEY_PAGEUP: return _jump(index - 1)
		KEY_PAGEDOWN: return _jump(index + 1)
		KEY_SPACE: _compare(not proposed)
		KEY_T:
			night = not night
			host.set_night(night)
			_frame_lights()
		KEY_V:
			lit = not lit
			_frame_lights()
		KEY_C:
			if palette_ids.is_empty():
				return
			var next := (palette_ids.find(palette) + 1) % palette_ids.size()
			if not _select_palette(palette_ids[next]):
				return _fail("Could not apply Rustfield palette " + palette_ids[next])
		KEY_L: assets.select((assets.mode + 1) % Assets.MODES.size())
		KEY_K:
			if touring:
				_manual()
				return
			touring = true
			paused = false
			free_camera = false
			view = 0
			_frame_lights()
			_sample(0.0)
		KEY_P: paused = not paused
		KEY_HOME, KEY_LEFT, KEY_RIGHT:
			if not touring or not proposed:
				return
			paused = true
			var step := 1 if key == KEY_RIGHT else -1
			_sample(0.0 if key == KEY_HOME else clampf(clock + step / float(FPS), 0, SPAN - 1.0 / FPS))
		KEY_R: _pose(view)
		KEY_M: hud.meter.toggle()
		KEY_H: hud.visible = not hud.visible
		KEY_F, KEY_F11:
			var fullscreen := get_window().mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]
			Settings.set_value("window_mode", 0 if fullscreen else 1, false)
		KEY_ESCAPE: get_tree().quit()
		_: return
	_refresh()


func _unhandled_input(event: InputEvent) -> void:
	if busy:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_TAB:
			_jump(index + (-1 if event.shift_pressed else 1))
		else:
			_key(event.keycode)
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		_manual()
		var speed := camera.fov * 0.000045
		camera.rotation.y -= event.relative.x * speed
		camera.rotation.x = clampf(camera.rotation.x - event.relative.y * speed, -1.53, 1.53)
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_manual()
		camera.fov = clampf(camera.fov + (-3 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 3), 12, 100)


func _process(delta: float) -> void:
	if busy:
		return
	_advance(delta)
	var velocity := camera.global_basis * Vector3(_axis(KEY_A, KEY_D), 0, _axis(KEY_W, KEY_S))
	velocity.y += _axis(KEY_Q, KEY_E)
	if not velocity.is_zero_approx():
		_manual()
		var scale := 4.0 if site == "hub" else 8.0
		camera.global_position += velocity.normalized() * minf(delta, 0.1) * scale * (2.5 if Input.is_physical_key_pressed(KEY_SHIFT) else 1.0)
		if paused or not proposed:
			_seek(clock)


func _axis(negative: Key, positive: Key) -> float:
	return float(Input.is_physical_key_pressed(positive)) - float(Input.is_physical_key_pressed(negative))


func _verify() -> void:
	busy = false
	if args.has("resources"):
		print("DISTRICT_RESOURCES ", JSON.stringify(assets.resources()))
	if DisplayServer.get_name() == "headless":
		var menu := hud.display
		var prior := int(Settings.get_value("screen_aa"))
		menu.populate()
		menu.choose(menu.FILTER + 2)
		if Settings.get_value("screen_aa") != 2:
			return _fail("Could not select SMAA")
		menu.choose(menu.FILTER + prior)
		for resolution in [2, 4, 0]:
			menu.choose(menu.RESOLUTION + resolution)
			if Settings.get_value("resolution") != resolution:
				return _fail("Could not select the review resolution")
	var initial_lighting := lit
	_compare(true)
	_refresh()
	if hud.buttons.has(KEY_C) != (not palette_ids.is_empty()):
		return _fail("Unexpected palette controls")
	for i in host.areas.size():
		_jump(i)
		var area: Dictionary = host.areas[i]
		var stats: Dictionary = assets.areas[area.id]
		if not stats.placements and missing.is_empty():
			return _fail("No assets placed in " + area.id)
		if stats.placements:
			for enabled in [not initial_lighting, initial_lighting]:
				_key(KEY_V)
				if lit != enabled or lights.visible != enabled:
					return _fail("Could not toggle the study lights in " + area.id)
		if not hud.fits():
			return _fail("Review controls too wide in " + area.id)
		for j in area.views.size():
			_pose(j)
			if not camera.global_transform.is_finite() or not camera.global_transform.is_equal_approx(area.views[j].transform):
				return _fail("Invalid camera in " + area.id)
		_key(KEY_K)
		_advance(SPAN / 2.0)
		var mid := camera.global_transform
		var elapsed := clock
		if i == 0 and not palette_ids.is_empty():
			var lens := camera.fov
			var first := palette_ids.find(palette)
			for step in palette_ids.size():
				if step == 0:
					hud.buttons[KEY_C].pressed.emit()
				else:
					_key(KEY_C)
				var expected := palette_ids[(first + step + 1) % palette_ids.size()]
				if palette != expected or not hud.buttons[KEY_C].text.ends_with(expected.capitalize()) or not hud.fits():
					return _fail("Could not select or display Rustfield palette " + expected)
				if camera.global_transform != mid or camera.fov != lens or clock != elapsed or not touring:
					return _fail("Palette changed the tour, camera or clock")
			print("DISTRICT_PALETTES_OK ", palette, " ", ", ".join(palette_ids))
		_key(KEY_SPACE)
		_advance(1.0)
		if proposed or lights.visible or clock != elapsed or camera.global_transform != mid \
				or host.find_child("DistrictAssets", true, false).visible:
			return _fail("A/B changed the camera or clock")
		_key(KEY_SPACE)
		if lights.visible != (initial_lighting and stats.placements > 0):
			return _fail("A/B changed the study lights in " + area.id)
		if not host.find_child("DistrictAssets", true, false).visible:
			return _fail("Could not restore the proposed art")
		_key(KEY_P)
		_key(KEY_RIGHT)
		_key(KEY_LEFT)
		if not paused or not camera.global_transform.is_equal_approx(mid):
			return _fail("Tour stepping changed the camera")
		_key(KEY_P)
		_advance(SPAN / 2.0 + 0.01)
		if index != (i + 1) % host.areas.size():
			return _fail("Tour failed to change areas")
		print("DISTRICT ", area.id, " ", JSON.stringify(stats))
	_key(KEY_T)
	_key(KEY_V)
	_key(KEY_T)
	_key(KEY_V)
	for step in Assets.MODES.size():
		_key(KEY_L)
		if not assets.check():
			return _fail("Failed to switch distance levels")
	_key(KEY_M)
	if not hud.meter.visible:
		return _fail("Meter unavailable")
	_key(KEY_M)
	_manual()
	_key(KEY_R)
	_key(KEY_H)
	if hud.visible or free_camera or touring:
		return _fail("Camera reset or clean frame failed")
	print("DISTRICTS_OK " if missing.is_empty() else "DISTRICTS_PARTIAL ", site, " ", host.areas.size())
	get_tree().quit()
