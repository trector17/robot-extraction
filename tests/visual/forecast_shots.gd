extends Node
## Screenshot of the drop-in log's weather forecast line (raid weather modes, 12/16).
##   godot --path . --resolution 1600x900 res://tests/visual/forecast_shots.tscn -- --out=<dir> --seed=7

var out := "user://forecast_shots"
var seed_v := 7


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--seed="):
			seed_v = int(a.trim_prefix("--seed="))
	DirAccess.make_dir_recursive_absolute(out)
	GameState.save_path = "user://forecast_shots_save.json"
	GameState.new_game()
	GameState.deploying_junk = false
	var w: DeployWorld = load("res://scripts/deploy/deploy_world.gd").new()
	w.set_meta("seed", seed_v)
	add_child(w)
	for i in 10:
		await get_tree().physics_frame
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	Input.action_press(Hud.LOG_ACTION)  # hold L: the scroll-back shows every drop-in line
	for i in 40:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var name := "forecast-%s-seed%d" % [w.weather.raid_mode, seed_v]
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("shot ", name, " :: ", w.weather.forecast_text())
	get_tree().quit()
