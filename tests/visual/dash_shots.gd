extends "res://tests/abilities_screenshot.gd"
## Dash screenshots: the dash seen from the drone feed and the headset, a few
## frames apart (launch, mid-burst, end), forward and sideways.
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver opengl3 \
##     --path . res://tests/visual/dash_shots.tscn -- --dir=/tmp/dash

const PilotCamera := preload("res://scripts/input/pilot_camera.gd")

var dir := "/tmp/dash"


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://dash_shots_save.json"
	HubState.save_path = "user://dash_shots_hub.json"
	LootVault.save_path = "user://dash_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	GameState.deploying_junk = false
	await _setup_world()
	var p := world.player
	p.pitch = -0.1
	for view in ["drone", "headset"]:
		PilotCamera.drone_view = view == "drone"
		await _secs(0.8)
		for mode in ["fwd", "side"]:
			p.dash_cooldown_left = 0.0
			p.heat = 0.0
			await _secs(0.5)
			p.try_dash(Vector2(0, -1) if mode == "fwd" else Vector2(1, 0))
			# Step the clock by hand so each frame is a known moment of the dash.
			for i in 5:
				await _save("%s-%s-%d" % [view, mode, i])
			await _secs(1.2)
	for path in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(path)
	get_tree().quit(0)


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, name])
	print("saved ", name, " t_left ", world.player.dash_timer)
