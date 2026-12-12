extends Node
## Renders UI screens for playtesting / docs. Needs a real renderer:
##   xvfb-run -a godot --path . --rendering-method gl_compatibility --resolution 1600x900 res://tests/ui_screenshot.tscn -- --shot=pause --out=/tmp/p.png
## Shots: pause, settings, settings_graphics, settings_audio, settings_controls

func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var shot := "pause"
	var out := "/tmp/ui_shot.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	Settings.save_path = "user://ui_shot_settings.json"
	GameState.save_path = "user://ui_shot_save.json"
	GameState.new_game()
	var scene := "garage"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scene="):
			scene = a.trim_prefix("--scene=")
	var g: Node
	match scene:
		"deploy":
			g = load("res://scripts/deploy/deploy_world.gd").new()
		"hub":
			g = load("res://scripts/hub/hub.gd").new()
		_:
			g = load("res://scripts/garage/garage.gd").new()
	add_child(g)
	for i in 3:
		await get_tree().process_frame
	if scene == "deploy" or scene == "hub":
		for i in 90:
			await get_tree().process_frame
	match shot:
		"esc":
			# Real key press: exercises the Esc -> pause menu path.
			var ev := InputEventKey.new()
			ev.physical_keycode = KEY_ESCAPE
			ev.keycode = KEY_ESCAPE
			ev.pressed = true
			Input.parse_input_event(ev)
			await get_tree().process_frame
			var up := ev.duplicate()
			up.pressed = false
			Input.parse_input_event(up)
			await get_tree().process_frame
			print("pause menu open after Esc: ", PauseMenu.is_open)
		"pause":
			PauseMenu.open()
		"settings":
			PauseMenu.open_settings(0)
		"settings_graphics":
			PauseMenu.open_settings(1)
		"settings_audio":
			PauseMenu.open_settings(2)
		"settings_controls":
			PauseMenu.open_settings(3)
	for i in 8:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out, " ", img.get_size())
	get_tree().quit()
