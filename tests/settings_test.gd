extends Node
## Settings autoload + pause menu: defaults, persistence, ControlsConfig
## hooks, audio buses, key rebinding with swap, and menu open/close.

const ControlsConfig := preload("res://scripts/input/controls_config.gd")

var checks := 0
var failed := 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failed += 1
		print("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	Settings.save_path = "user://settings_test.json"
	SafeSave.remove_all(Settings.save_path)
	Settings.reset_all()

	# Defaults
	check(float(Settings.get_value("fov")) == 80.0, "default FOV is 80")
	check(AudioServer.get_bus_index("SFX") >= 0 and AudioServer.get_bus_index("UI") >= 0 and AudioServer.get_bus_index("Music") >= 0, "SFX / UI / Music buses exist")

	# ControlsConfig hooks
	var base_sens := ControlsConfig.num("input", "mouse_sens", 0.0)
	Settings.set_value("mouse_sens", 2.0)
	check(is_equal_approx(ControlsConfig.num("input", "mouse_sens", 0.0), base_sens * 2.0), "mouse sensitivity multiplier reaches ControlsConfig")
	Settings.set_value("fov", 95.0)
	check(is_equal_approx(ControlsConfig.num("camera", "fp_fov", 0.0), 95.0), "FOV reaches camera.fp_fov")
	check(ControlsConfig.num("camera", "tp_fov", 0.0) > 80.0, "drone cam FOV keeps its offset")
	Settings.set_value("invert_y", true)
	check(ControlsConfig.flag("input", "invert_y", false) and ControlsConfig.num("input", "stick_sens_y_mult", 1.0) < 0.0, "invert Y flips mouse flag and stick multiplier")
	Settings.set_value("aim_assist", false)
	check(not ControlsConfig.flag("aim_assist", "enabled", true), "aim assist toggle reaches ControlsConfig")
	Settings.set_value("vol_sfx", 0.5)
	var db := AudioServer.get_bus_volume_db(AudioServer.get_bus_index("SFX"))
	check(absf(db - linear_to_db(0.5)) < 0.05, "SFX volume sets the bus (%.2f dB)" % db)
	Settings.set_value("vol_music", 0.0)
	check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Music")), "zero volume mutes the bus")
	Settings.set_value("fps_cap", 2)
	check(Engine.max_fps == 60, "FPS cap applies")
	Engine.max_fps = 0

	# Persistence
	Settings.load_settings()
	check(float(Settings.get_value("fov")) == 95.0 and bool(Settings.get_value("invert_y")), "settings survive a reload")
	check(typeof(Settings.get_value("fps_cap")) == TYPE_INT, "int settings stay ints after JSON")

	# Key rebinding
	Settings.reset_binds()
	check(Settings.binding_text("move_forward") == "W", "move_forward defaults to W (%s)" % Settings.binding_text("move_forward"))
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_UP
	var swapped := Settings.rebind("move_forward", ev)
	check(swapped == "", "binding an unused key swaps nothing")
	check(Settings.binding_text("move_forward") == "Up", "move_forward rebound to Up (%s)" % Settings.binding_text("move_forward"))
	var pad_ok := false
	for e in InputMap.action_get_events("move_forward"):
		if e is InputEventJoypadMotion:
			pad_ok = true
	check(pad_ok, "gamepad stick binding untouched by rebind")
	var ev2 := InputEventKey.new()
	ev2.physical_keycode = KEY_E
	swapped = Settings.rebind("vent", ev2)
	check(swapped == "interact", "binding E to vent swaps it off interact")
	check(Settings.binding_text("interact") == "R", "interact takes vent's old key R (%s)" % Settings.binding_text("interact"))
	var press := InputEventKey.new()
	press.physical_keycode = KEY_E
	press.pressed = true
	check(InputMap.event_is_action(press, "vent") and not InputMap.event_is_action(press, "interact"), "InputMap reflects the swap")
	Settings.load_settings()
	Settings.apply_binds()
	check(Settings.binding_text("vent") == "E", "bindings persist")
	var m := InputEventMouseButton.new()
	m.button_index = MOUSE_BUTTON_XBUTTON1
	Settings.rebind("dash", m)
	check(Settings.binding_text("dash") == "Mouse 4", "mouse buttons can be bound")
	var mk := InputEventKey.new()
	mk.physical_keycode = KEY_M
	Settings.rebind("dash", mk)
	check(Settings.binding_text("dash") == "Mouse 4", "reserved key M can't be bound")
	var bad: Dictionary = {"vent": "garbage", "dash": [{"nope": 1}]}
	Settings.values["binds"] = bad
	Settings.apply_binds()
	check(Settings.binding_text("vent") == "R" and Settings.binding_text("dash") == "Space", "broken saved bindings fall back to defaults")
	Settings.reset_binds()
	check(Settings.binding_text("vent") == "R" and Settings.binding_text("interact") == "E" and Settings.binding_text("move_forward") == "W", "reset restores default bindings")

	# Shadows toggle reaches lights added later
	Settings.set_value("shadows", 0)
	var light := DirectionalLight3D.new()
	light.shadow_enabled = true
	add_child(light)
	await get_tree().process_frame
	await get_tree().process_frame
	check(not light.shadow_enabled, "shadows Off disables shadows on new lights")
	Settings.set_value("shadows", 2)
	check(light.shadow_enabled, "shadows back on restores the light's own shadow flag")

	# C51: graphics preset, PostFX quality, particles, draw distance
	Settings.reset_all()
	check(int(Settings.get_value("gfx_preset")) == 1 and Settings.matching_preset() == 1, "defaults are the Medium preset")
	check(PostFX.quality() == "medium" and bool(Settings.get_value("gfx_auto")), "PostFX quality comes from Settings (medium), automatic quality on")
	Settings.set_value("gfx_preset", 2)
	var dd_heard: Array = []
	var dd_cb := func(m: float) -> void: dd_heard.append(m)
	Settings.draw_distance_changed.connect(dd_cb)
	var env := Environment.new()
	PostFX.apply(env, "night_city")
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	PostFX.tune_sun(sun, 140.0)
	add_child(sun)
	var cpu := CPUParticles3D.new()
	cpu.amount = 40
	add_child(cpu)
	var gpu := GPUParticles3D.new()
	add_child(gpu)
	check(env.ssao_enabled and env.ssr_enabled and not env.ssil_enabled, "High: SSAO and SSR on, bounce light off")
	Settings.set_value("gfx_preset", 0)
	check(PostFX.quality() == "low" and int(Settings.get_value("msaa")) == 0 and int(Settings.get_value("screen_aa")) == 1 and is_equal_approx(float(Settings.get_value("render_scale")), 0.75), "Low preset sets PostFX, MSAA, FXAA and render scale")
	check(get_viewport().screen_space_aa == Viewport.SCREEN_SPACE_AA_FXAA, "FXAA reaches the viewport")
	check(not env.ssao_enabled and not env.ssr_enabled, "PostFX Low turns SSAO / SSR off live on an open scene")
	check(sun.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, "PostFX Low retunes the sun live")
	check(cpu.amount == int(round(40 * Settings.VFX_SCALE[0])) and is_equal_approx(gpu.amount_ratio, Settings.VFX_SCALE[0]), "Low particles scale CPU amount and GPU ratio (%d)" % cpu.amount)
	check(dd_heard.size() > 0 and is_equal_approx(float(dd_heard[-1]), Settings.DRAW_METERS[0]) and is_equal_approx(Settings.draw_distance_m(), Settings.DRAW_METERS[0]), "draw_distance_changed fires with metres")
	var late := CPUParticles3D.new()
	late.amount = 20
	add_child(late)
	await get_tree().process_frame
	check(late.amount == int(round(20 * Settings.VFX_SCALE[0])), "particles spawned later follow the density (%d)" % late.amount)
	Settings.set_value("vfx", 2)
	check(cpu.amount == 40 and is_equal_approx(gpu.amount_ratio, 1.0), "particles High restores the authored amount")
	check(int(Settings.get_value("gfx_preset")) == Settings.GFX_CUSTOM, "changing one option shows Custom")
	Settings.set_value("vfx", 0)
	check(int(Settings.get_value("gfx_preset")) == 0, "matching values snap back to the preset")
	Settings.load_settings()
	check(int(Settings.get_value("gfx_preset")) == 0 and int(Settings.get_value("postfx")) == 0, "preset persists")
	Settings.set_value("gfx_preset", 2)
	check(env.ssao_enabled and env.ssr_enabled and sun.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS, "High preset restores PostFX live")
	PostFX.set_quality("medium", false)
	check(int(Settings.get_value("postfx")) == 1 and PostFX.quality() == "medium", "PostFX.set_quality goes through Settings")
	# Legacy user://graphics.cfg migrates into a settings file without "postfx"
	var cf := ConfigFile.new()
	cf.set_value("graphics", "quality", "low")
	cf.save(Settings.LEGACY_GFX_CFG)
	SafeSave.write_json(Settings.save_path, {"fov": 90.0})
	Settings.load_settings()
	check(PostFX.quality() == "low" and int(Settings.get_value("gfx_preset")) == Settings.GFX_CUSTOM, "graphics.cfg quality=low migrates into Settings")
	SafeSave.write_json(Settings.save_path, {"postfx": 2})
	Settings.load_settings()
	check(PostFX.quality() == "high", "once migrated, Settings wins over graphics.cfg")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.LEGACY_GFX_CFG))
	# --gfx=low: session-only preset
	Settings.reset_all()
	Settings._session = {"postfx": 0, "gfx_preset": 0}
	check(PostFX.quality() == "low" and Settings.gfx_from_command_line(), "--gfx session override wins")
	Settings.save_settings()
	Settings.load_settings()
	check(int(Settings.values["postfx"]) == 1, "--gfx override is not saved")
	Settings.set_value("postfx", 1)
	check(PostFX.quality() == "medium", "menu choice replaces the session override")
	Settings.draw_distance_changed.disconnect(dd_cb)
	Settings.reset_all()
	for n in [we, sun, cpu, gpu, late]:
		n.queue_free()

	# Pause menu
	PauseMenu.open()
	check(PauseMenu.is_open and get_tree().paused, "pause menu opens and pauses the tree")
	check(PauseMenu.main_page.visible and not PauseMenu.settings_page.visible, "opens on the main page")
	PauseMenu.close()
	check(not PauseMenu.is_open and not get_tree().paused, "closing resumes")
	PauseMenu.open_settings(3)
	check(PauseMenu.settings_page.visible and PauseMenu.tabs.current_tab == 3, "open_settings jumps to the Controls tab")
	check(PauseMenu._bind_buttons.has("move_forward"), "controls tab lists rebindable actions")
	PauseMenu.tabs.current_tab = 1
	var pick: OptionButton = PauseMenu._controls["gfx_preset"][0]
	pick.item_selected.emit(1)
	check(PostFX.quality() == "medium" and (PauseMenu._controls["postfx"][0] as OptionButton).selected == 1, "Graphics tab preset sets PostFX and refreshes the rows")
	(PauseMenu._controls["vfx"][0] as OptionButton).item_selected.emit(2)
	check(pick.selected == Settings.GFX_CUSTOM, "Graphics tab preset shows Custom after a single change")
	Settings.reset_all()
	PauseMenu.close()
	check(not get_tree().paused, "tree unpaused after settings close")
	# A stale Esc press (consumed by a scene long ago) must not decide the
	# mouse mode restored by a later open from code.
	PauseMenu._mouse_at_press = Input.MOUSE_MODE_CAPTURED
	PauseMenu._press_frame = Engine.get_process_frames() - 30
	PauseMenu.open()
	check(PauseMenu._mouse_before == Input.mouse_mode, "stale Esc press ignored when restoring the mouse")
	PauseMenu.close()

	Settings.reset_all()
	SafeSave.remove_all(Settings.save_path)
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)
