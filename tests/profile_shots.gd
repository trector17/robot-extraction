extends Node
## Screenshots of the economy profile in the real game (main scene).
##   xvfb-run -a godot --path . --rendering-driver opengl3 --resolution 1600x900 res://tests/profile_shots.tscn -- --profile=real --out=/tmp/shots
## Shots: hub, pause menu, Settings > Gameplay (economy profile), mech bay.

var out_dir := "/tmp/profile_shots"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _wait(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_dir.path_join(name + ".png"))
	print("shot ", name, " profile=", SaveProfile.active(), " credits=", HubState.balance("credits"), " level=", Progression.level())


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _wait(90)
	await _shot("01-hub")
	PauseMenu.open()
	await _wait(10)
	await _shot("02-pause")
	PauseMenu._show_settings(0)
	await _wait(5)
	var sc := PauseMenu.tabs.get_child(0) as ScrollContainer
	if sc:
		sc.scroll_vertical = 100000
	await _wait(10)
	await _shot("03-settings-economy-profile")
	PauseMenu.close()
	GameState.request_scene("garage")
	await _wait(90)
	await _shot("04-mech-bay")
	get_tree().quit(0)
