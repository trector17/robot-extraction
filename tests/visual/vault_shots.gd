extends Node
## The Vault Works vault in a real raid: shut, being cracked, opening, open.
##   godot --path . --resolution 1280x720 res://tests/visual/vault_shots.tscn -- --dir=OUT [--seed=N]


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var dir := "/tmp"
	var map_seed := 20417
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
		if a.begins_with("--seed="):
			map_seed = int(a.trim_prefix("--seed="))
	GameState.save_path = "user://vault_shots.json"
	HubState.save_path = "user://vault_shots_hub.json"
	GameState.new_game()
	GameState.deploying_junk = false
	var raid := DeployWorld.new()
	raid.set_meta("seed", map_seed)
	seed(map_seed)
	add_child(raid)
	for i in 5:
		await get_tree().physics_frame
	var vault := raid.find_children("VaultRoom", "VaultRoom", true, false)[0] as VaultRoom
	raid.player.global_position = vault.lock.to_global(Vector3(0.6, -1.6, 7.0))
	get_tree().paused = true
	for layer in raid.find_children("*", "CanvasLayer", true, false):
		layer.visible = false
	vault.process_mode = Node.PROCESS_MODE_ALWAYS
	var cam := Camera3D.new()
	cam.fov = 60
	cam.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(cam)
	await _shoot(cam, vault, Vector3(-2.2, 0.9, 6.5), Vector3(0.2, 0.2, 0), dir + "/vault_shut.png")
	vault.start_cracking()
	vault.set_process(false)
	vault.crack(0.7)
	await _shoot(cam, vault, Vector3(-0.8, 0.3, 2.6), Vector3(0.1, 0, 0), dir + "/vault_cracking.png")
	vault._open("open")
	await get_tree().create_timer(1.9).timeout
	await _shoot(cam, vault, Vector3(-2.2, 0.9, 6.5), Vector3(0.2, 0.2, 0), dir + "/vault_opening.png")
	await get_tree().create_timer(3.0).timeout
	await _shoot(cam, vault, Vector3(-2.2, 0.9, 6.5), Vector3(0.2, 0.2, 0), dir + "/vault_open.png")
	await _shoot(cam, vault, Vector3(-0.5, 0.1, 1.6), Vector3(0.1, -0.5, -2), dir + "/vault_inside.png")
	await _shoot(cam, vault, Vector3(5.2, 0.3, 4.6), Vector3(1.8, 0, 0.6), dir + "/vault_door_back.png")
	get_tree().quit()


func _shoot(cam: Camera3D, vault: VaultRoom, from: Vector3, at: Vector3, path: String) -> void:
	cam.look_at_from_position(vault.lock.to_global(from), vault.lock.to_global(at))
	cam.make_current()
	for i in 4:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)
