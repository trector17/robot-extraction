extends Node
## The Vault Works vault in a real raid: shut, from the side and the back, the keypad,
## opening, open, inside.
## --keypad takes only the keypad picture.
##   godot --path . --resolution 1280x720 res://tests/visual/vault_shots.tscn -- --dir=OUT [--seed=N] [--keypad]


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
	raid.player.global_position = vault.to_global(Vector3(-2.0, 0.1, 9.0))
	var layers := raid.find_children("*", "CanvasLayer", true, false).filter(func(l: CanvasLayer) -> bool: return l.visible)
	for layer: CanvasLayer in layers:
		layer.visible = false
	var cam := Camera3D.new()
	cam.fov = 65
	cam.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(cam)
	var keypad_only := "--keypad" in OS.get_cmdline_user_args()
	if not keypad_only:
		await _shoot(cam, vault, Vector3(-3.4, 2.6, 8.5), Vector3(0.4, 2.2, 0), dir + "/vault_shut.png")
		await _shoot(cam, vault, Vector3(8.0, 5.0, 7.0), Vector3(0, 2.0, -3.0), dir + "/vault_building.png")
		await _shoot(cam, vault, Vector3(-9.0, 5.0, -11.0), Vector3(0, 2.0, -4.0), dir + "/vault_rear.png")
	# The keypad as the pilot sees it.
	LootVault.run_items[VaultRoom.ITEM] = 1
	raid.player.global_position = vault.to_global(Vector3(-2.3, 0.1, 3.2))
	await get_tree().create_timer(4.0).timeout   # the Red Yard's static is over
	for layer: CanvasLayer in layers:
		layer.visible = true
	vault.use_keypad(raid.player)
	await get_tree().create_timer(0.8).timeout
	vault.keypad.press(vault.code[0])
	vault.keypad.press(vault.code[1])
	for i in 3:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir + "/vault_keypad.png")
	if keypad_only:
		get_tree().quit()
		return
	for layer: CanvasLayer in layers:
		layer.visible = false
	vault.keypad.press(vault.code[2])
	vault.keypad.press(vault.code[3])
	raid.player.global_position = vault.to_global(Vector3(-2.0, 0.1, 9.0))
	await get_tree().create_timer(3.0).timeout
	await _shoot(cam, vault, Vector3(-3.4, 2.6, 8.5), Vector3(0.4, 2.2, 0), dir + "/vault_opening.png")
	await get_tree().create_timer(5.0).timeout
	await _shoot(cam, vault, Vector3(-3.4, 2.6, 8.5), Vector3(0.4, 2.2, 0), dir + "/vault_open.png")
	await _shoot(cam, vault, Vector3(0.0, 2.3, -0.6), Vector3(0, 1.5, -6), dir + "/vault_inside.png")
	await _shoot(cam, vault, Vector3(1.6, 2.3, -6.0), Vector3(-1.0, 1.7, 0), dir + "/vault_way_out.png")
	get_tree().quit()


func _shoot(cam: Camera3D, vault: VaultRoom, from: Vector3, at: Vector3, path: String) -> void:
	cam.look_at_from_position(vault.to_global(from), vault.to_global(at))
	cam.make_current()
	for i in 4:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)
