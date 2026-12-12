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
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.save_path))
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

	# Pause menu
	PauseMenu.open()
	check(PauseMenu.is_open and get_tree().paused, "pause menu opens and pauses the tree")
	check(PauseMenu.main_page.visible and not PauseMenu.settings_page.visible, "opens on the main page")
	PauseMenu.close()
	check(not PauseMenu.is_open and not get_tree().paused, "closing resumes")
	PauseMenu.open_settings(3)
	check(PauseMenu.settings_page.visible and PauseMenu.tabs.current_tab == 3, "open_settings jumps to the Controls tab")
	check(PauseMenu._bind_buttons.has("move_forward"), "controls tab lists rebindable actions")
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
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.save_path))
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)
