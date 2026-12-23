extends Node
## Screenshots of the flashlight: night, beam off vs on, headset and drone feed,
## with the HUD chip. Needs a real renderer (not --headless), e.g.:
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver vulkan res://tests/flashlight_shots.tscn -- --out=/tmp/flash

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var out_dir := "/tmp/flash"
var world: DeployWorld


func _ready() -> void:
	_run.call_deferred()


func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(name: String) -> void:
	await _secs(0.7)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])
	print("SHOT ", name)


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(out_dir)
	GameState.save_path = "user://flash_save.json"
	HubState.save_path = "user://flash_hub.json"
	LootVault.save_path = "user://flash_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	GameState.deploying_junk = false
	world = DeployWorldScript.new()
	add_child(world)
	await _secs(0.3)
	world.weather.force("clear")
	world.weather.hour = 21.5
	world.weather.day_length_seconds = 1.0e9
	world.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != world.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	world.player.health_mult = 100.0
	await _secs(2.0)
	var p := world.player
	var f := Flashlight.of(p)
	for view in ["headset", "drone"]:
		p.pilot_cam.set_drone_view(view == "drone")
		p.pitch = -0.08
		f.set_on(false)
		await _shot("%s_night_off" % view)
		f.set_on(true)
		await _shot("%s_night_on" % view)
	for path in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(path)
	get_tree().quit(0)
