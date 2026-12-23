extends Node
## Exercise the actual Graphics tab, root viewport and saved preferences
## with a simulated desktop. No display server needed for these checks.

var checks := 0
var failed := 0


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failed += 1
	print("  PASS  " if ok else "  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	Settings.save_path = "user://display_settings_test.json"
	SafeSave.remove_all(Settings.save_path)
	Settings.reset_all()
	var window := get_window()
	window.size = Vector2i(3840, 2160)
	PauseMenu.open_settings(1)
	var resolution: OptionButton = PauseMenu._controls["resolution"][0]
	var aa: OptionButton = PauseMenu._controls["screen_aa"][0]
	var info: Label = PauseMenu._resolution_note
	check(resolution.item_count == 5 and resolution.selected == 0 and is_equal_approx(window.scaling_3d_scale, 1.0), "Native starts at the current size")
	check(Settings.fit_window(Vector2i(1920, 1080), Vector2i(2500, 1400)) == Vector2i(1920, 1080), "window fits exactly when there is room")
	check(Settings.fit_window(Vector2i(3840, 2160), Vector2i(1900, 990)) == Vector2i(1760, 990), "oversized window fits available desktop and keeps its shape")
	check(Settings.fit_window(Vector2i(3840, 2160), Vector2i.ZERO) == Vector2i.ZERO, "unavailable desktop size skips resizing")
	for i in range(1, Settings.RESOLUTIONS.size()):
		resolution.item_selected.emit(i)
		var pixels := Vector2i(Vector2(window.size) * window.scaling_3d_scale)
		check(pixels == Settings.RESOLUTIONS[i], "4K display renders the requested %s" % Settings.RESOLUTION_LABELS[i])
	check(Settings.matching_preset() == 1 and Settings.can_auto_lower(), "display choices leave the preset and governor alone")
	resolution.item_selected.emit(2)
	Settings.apply_preset(0)
	check(is_equal_approx(window.scaling_3d_scale, 0.375) and window.size == Vector2i(3840, 2160), "Low renders 75% of the 1080p target while UI stays at 4K")
	check(info.text.contains("3840 × 2160") and info.text.contains("1440 × 810"), "live note shows both display and 3D sizes")
	window.size = Vector2i(1366, 768)
	await get_tree().process_frame
	check(Settings.world_pixels(window) == Vector2i(1024, 576) and info.text.contains("1024 × 576"),
		"the review and pause menu both drop fractional pixels on Low")
	Settings.apply_preset(1)
	window.size = Vector2i(3440, 1440)
	await get_tree().process_frame
	check(is_equal_approx(window.scaling_3d_scale, 0.75) and info.text.contains("2580 × 1080"), "ultrawide resize preserves aspect and recalculates the scale")
	window.size = Vector2i(1280, 720)
	await get_tree().process_frame
	check(is_equal_approx(window.scaling_3d_scale, 1.0), "a smaller window never supersamples")
	aa.item_selected.emit(2)
	check(window.screen_space_aa == Viewport.SCREEN_SPACE_AA_SMAA and Settings.matching_preset() == Settings.GFX_CUSTOM, "SMAA applies live as a custom quality choice")
	check(not Settings.can_auto_lower(), "manual filter choice is protected from the governor")
	Settings.load_settings()
	check(Settings.get_value("resolution") == 2 and Settings.get_value("screen_aa") == 2, "resolution and SMAA survive a reload")
	var report := BugReport.graphics_summary()
	check(report["screen_aa"] == "SMAA" and report["resolution"].contains("1080p"), "bug report names both choices")
	PauseMenu._reset_tab()
	check(resolution.selected == 0 and aa.selected == 1 and Settings.can_auto_lower(), "Graphics reset restores Native, FXAA and automatic quality")
	PauseMenu.close()

	var sun := DirectionalLight3D.new()
	PostFX.tune_sun(sun)
	add_child(sun)
	var steel := SurfaceMats.detail_family(StandardMaterial3D.new(), "steel")
	var anisotropic := BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	check(steel.texture_filter != anisotropic and is_equal_approx(sun.shadow_blur, 1.0), "Medium starts with its lightweight filter and shadow settings")
	Settings.apply_preset(3)
	steel = SurfaceMats.detail_family(StandardMaterial3D.new(), "steel")
	check(steel.texture_filter == anisotropic and SurfaceMats.ground(Color.WHITE).texture_filter == anisotropic, "Ultra preserves detail on oblique ground and steel")
	check(is_equal_approx(sun.shadow_blur, 1.5) and sun.light_angular_distance > 0.0 and sun.directional_shadow_blend_splits, "Ultra softens and blends cascades on the existing sun")
	Settings.apply_preset(2)
	check(not sun.directional_shadow_blend_splits, "leaving Ultra drops cascade blending")

	SafeSave.write_json(Settings.save_path, {"gfx_ver": 2, "gfx_preset": 3, "fxaa": false, "gfx_auto": false})
	Settings.load_settings()
	check(Settings.get_value("gfx_preset") == 3 and Settings.get_value("screen_aa") == 0 and not Settings.get_value("gfx_auto"), "version 2 keeps explicit Ultra and disabled FXAA")
	SafeSave.write_json(Settings.save_path, {"gfx_preset": 3, "fxaa": true})
	Settings.load_settings()
	check(Settings.get_value("gfx_preset") == Settings.GFX_CUSTOM and Settings.get_value("screen_aa") == 1, "pre-Ultra Custom keeps FXAA")
	SafeSave.write_json(Settings.save_path, {"resolution": -5, "screen_aa": 99})
	Settings.load_settings()
	check(Settings.get_value("resolution") == 0 and Settings.get_value("screen_aa") == 1, "invalid saved choices fall back to defaults")
	SafeSave.remove_all(Settings.save_path)
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)
