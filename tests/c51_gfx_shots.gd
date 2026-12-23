extends Node
## C51 screenshots: the same yard view on the Low and High graphics presets
## (preset comes from --gfx, the session-only command-line path), plus the
## Graphics tab of the settings menu.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c51_gfx_shots.tscn -- --gfx=low --dir=/tmp/c51 [--menu]

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var w: DeployWorld
var dir := "/tmp/c51"
var menu := false


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := dir.path_join("c51-%s.png" % name)
	img.save_png(path)
	print("saved ", path, " ", img.get_size())


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
		elif a == "--menu":
			menu = true
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c51_shots_save.json"
	GameState.new_game()
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	w = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	add_child(w)
	await _frames(20)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	w.events.auto_schedule = false
	w.weather.force("clear")
	w.hud.boot_t = 0.0
	# A spark fountain in view so particle density shows.
	var fx_at := w.player.global_position + (-w.player.global_transform.basis.z) * 7.0 + Vector3(0, 1.2, 0)
	for i in 3:
		WorldFx.sparks(w, fx_at + Vector3(i - 1, 0, 0) * 1.5, Vector3.UP, "kinetic", 2.0)
	await _frames(8)
	var label := Settings.GFX_PRESETS[int(Settings.get_value("gfx_preset"))].to_lower()
	if not menu:
		await _save("yard-" + label)
		get_tree().quit(0)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	var pm := get_node("/root/PauseMenu")
	pm.open()
	await _frames(2)
	pm.open_settings(1)
	await _frames(8)
	await _save("graphics-menu")
	var page := pm.tabs.get_tab_control(1) as ScrollContainer
	page.scroll_vertical = int(page.get_v_scroll_bar().max_value)
	await _frames(2)
	await _save("display-settings")
	get_tree().quit(0)
