extends Node
## 12/18 feedback, Settings: Motion blur and Screen shake on/off toggles,
## and Reset save moved from the mech bay into Settings > Gameplay > Save.
## Run headless:  godot --headless --path . res://tests/settings_toggles_test.tscn

const ControlsConfig := preload("res://scripts/input/controls_config.gd")
const PilotCameraScript := preload("res://scripts/input/pilot_camera.gd")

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


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _run() -> void:
	# Never touch the real saves (tests share the game's user folder).
	Settings.save_path = "user://settings_toggles_test_settings.json"
	GameState.save_path = "user://settings_toggles_test_save.json"
	HubState.save_path = "user://settings_toggles_test_hub.json"
	LootVault.save_path = "user://settings_toggles_test_loot.json"
	Customize.save_path = "user://settings_toggles_test_custom.json"
	SafeSave.remove_all(Settings.save_path)
	Settings.reset_all()
	_test_screen_shake()
	_test_motion_blur()
	await _test_menu()
	_test_garage()
	_test_reset_save()
	Settings.reset_all()
	for p in [Settings.save_path, GameState.save_path, HubState.save_path, LootVault.save_path, Customize.save_path]:
		SafeSave.remove_all(p)
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)


func _test_screen_shake() -> void:
	print("-- screen shake toggle")
	check(Settings.DEFAULTS.has("screen_shake") and bool(Settings.get_value("screen_shake")), "Screen shake exists, on by default")
	var on := ControlsConfig.num("camera", "shake_scale", 0.0)
	check(on > 0.0, "shake scale is live while on (%.2f)" % on)
	Settings.set_value("screen_shake", false)
	check(is_zero_approx(ControlsConfig.num("camera", "shake_scale", 1.0)), "off zeroes the shake scale")
	Settings.set_value("camera_shake", 1.5)
	check(is_zero_approx(ControlsConfig.num("camera", "shake_scale", 1.0)), "moving the strength slider while off keeps it off")
	Settings.set_value("reduce_flashing", true)
	Settings.set_value("reduce_flashing", false)
	check(is_zero_approx(ControlsConfig.num("camera", "shake_scale", 1.0)), "toggling Reduce flashing keeps it off")
	# A camera with shake off: trauma, recoil and punch do nothing.
	var pc := _camera()
	pc.add_trauma(1.0)
	pc.add_recoil(0.09, false)
	pc.add_recoil(0.1, true)
	check(pc._recoil == Vector2.ZERO and is_zero_approx(pc._punch), "no recoil kick or melee punch with shake off")
	pc.free()
	Settings.set_value("camera_shake", 1.0)
	Settings.set_value("screen_shake", true)
	check(is_equal_approx(ControlsConfig.num("camera", "shake_scale", 0.0), on), "on again restores the shake (%.2f)" % on)
	var Persist := load("res://scripts/autoload/settings.gd")
	var s2: Node = Persist.new()
	s2.save_path = Settings.save_path
	Settings.set_value("screen_shake", false)
	s2.load_settings()
	check(not bool(s2.get_value("screen_shake")), "Screen shake off is saved")
	s2.free()
	Settings.set_value("screen_shake", true)


func _test_motion_blur() -> void:
	print("-- motion blur toggle")
	check(Settings.DEFAULTS.has("motion_blur") and bool(Settings.get_value("motion_blur")), "Motion blur exists, on by default")
	var pc := _camera()
	pc._fov_kick_total = 14.0
	pc._apply_lens(0.0)
	var base := ControlsConfig.num("camera", "fp_fov", 80.0)
	check(pc.camera.fov > base + 10.0, "on: boost / dash rushes the FOV (%.1f)" % pc.camera.fov)
	Settings.set_value("motion_blur", false)
	pc._apply_lens(0.0)
	check(is_equal_approx(pc.camera.fov, base), "off: the FOV stays put during a dash (%.1f)" % pc.camera.fov)
	Settings.set_value("screen_shake", false)
	Settings.set_value("motion_blur", true)
	pc._apply_lens(0.0)
	check(pc.camera.fov > base + 10.0, "Screen shake off does not take away the speed rush")
	Settings.set_value("screen_shake", true)
	pc.free()


func _test_menu() -> void:
	print("-- Settings > Gameplay")
	PauseMenu.open_settings(0)
	await _frames(2)
	for k in ["screen_shake", "camera_shake", "motion_blur"]:
		check(PauseMenu._controls.has(k), "Gameplay tab has a control for %s" % k)
	check(PauseMenu._controls["screen_shake"][0] is CheckButton and PauseMenu._controls["motion_blur"][0] is CheckButton, "both are on/off switches")
	check(PauseMenu._reset_button != null and PauseMenu._reset_button.is_inside_tree() and PauseMenu._reset_button.text == "Reset save", "Reset save button is in Settings")
	# Headless tests are outside the hub / mech bay, so the button refuses.
	PauseMenu._on_reset_save()
	check(not PauseMenu._reset_armed and PauseMenu._reset_note.text.contains("hub or mech bay"), "Reset save refuses outside the hub / mech bay")
	Settings.set_value("motion_blur", false)
	Settings.set_value("screen_shake", false)
	PauseMenu._reset_tab()
	check(bool(Settings.get_value("motion_blur")) and bool(Settings.get_value("screen_shake")), "Reset this tab turns both back on")
	PauseMenu.close()
	await _frames(1)


func _test_garage() -> void:
	print("-- mech bay")
	var gs: Script = load("res://scripts/garage/garage.gd")
	var names: Array = gs.get_script_property_list().map(func(p: Dictionary) -> String: return String(p["name"]))
	check(not names.has("reset_button"), "the mech bay no longer has a Reset save button")
	var methods: Array = gs.get_script_method_list().map(func(m: Dictionary) -> String: return String(m["name"]))
	check(not methods.has("_on_reset"), "no reset handler left in the mech bay")


func _test_reset_save() -> void:
	print("-- reset save wipes the pilot, keeps settings")
	Settings.set_value("motion_blur", false)
	GameState.scrap = 12345
	HubState.profile["callsign"] = "TESTER"
	PauseMenu.reset_save()
	check(GameState.scrap != 12345, "raid save reset (scrap %d)" % GameState.scrap)
	check(String(HubState.profile.get("callsign", "")) != "TESTER", "hub profile reset")
	check(not bool(Settings.get_value("motion_blur")), "settings survive a reset save")
	Settings.set_value("motion_blur", true)


func _camera() -> Node:
	var pc: Node = PilotCameraScript.new()
	pc._cam = ControlsConfig.section("camera")
	pc.camera = Camera3D.new()
	pc.add_child(pc.camera)
	return pc
