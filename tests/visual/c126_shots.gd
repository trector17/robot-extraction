extends Node
## C126 screenshots: a junkyard bot at the Red Yard gate (sign, banner and
## prompt risk only the haul) and the quit confirm listing the parts, wear
## and gadget belt a Red Yard quit would cost.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/visual/c126_shots.tscn -- --dir=/tmp/c126

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var dir := "/tmp/c126"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("c126-%s.png" % name))
	print("saved ", dir.path_join("c126-%s.png" % name), " ", img.get_size())


func _world() -> DeployWorld:
	GameState.deploy_map = "rustfield"
	var w: DeployWorld = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	add_child(w)
	await _frames(20)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	w.events.auto_schedule = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.weather.force("clear")
	w.hud.boot_t = 0.0
	return w


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DisplayServer.window_set_size(Vector2i(1280, 720))
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c126_shots_save.json"
	HubState.save_path = "user://c126_shots_hub.json"
	LootVault.save_path = "user://c126_shots_loot.json"
	GameState.new_game()

	# 1. Junk bot at the gate.
	GameState.deploying_junk = true
	var w := await _world()
	var gate: Array = (MapDB.zone(w.map_id, "red")["gates"] as Array)[1]
	var gx := float(gate[0])
	var gz := float(gate[1])
	w.player.global_position = Vector3(gx, 0.4, gz + 8)
	w.player.velocity = Vector3.ZERO
	await _frames(25)
	print("prompt: ", w.player.prompt_text.replace("\n", " | "))
	await _save("junk-gate")
	w.run_over = true
	w.queue_free()
	await _frames(5)
	GameState.deploying_junk = false

	# 2. Own bot inside the Red Yard: Esc > Quit to desktop.
	w = await _world()
	for g in w.red_gates:
		g.unseal()
	w.player.global_position = Vector3(gx, 0.4, gz - 10)
	w.player.velocity = Vector3.ZERO
	await _frames(30)
	PauseMenu.open()
	PauseMenu._quit_button.pressed.emit()
	await _frames(10)
	await _save("quit-confirm-red")
	PauseMenu.close()
	get_tree().quit(0)
