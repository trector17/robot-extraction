extends Node
## C33 screenshots: Red Yard rivals with rank-1 builds above the starter kit,
## a live Jackpot carrier (gold strongbox glint on its back) and its wreck
## under the gold Jackpot beacon.
## Needs a real renderer (not --headless), e.g.:
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c33_rival_shots.tscn -- --dir=/tmp/

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)


func _face(r: Node3D, at: Vector3) -> void:
	r.look_at(Vector3(at.x, r.global_position.y, at.z), Vector3.UP)
	r.rotate_y(PI)  # robots face -Z


func _run() -> void:
	var dir := "/tmp/"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	GameState.save_path = "user://c33_shot_save.json"
	HubState.save_path = "user://c33_shot_hub.json"
	LootVault.save_path = "user://c33_shot_loot.json"
	GameState.new_game()
	HubState.new_game()
	GameState.deploying_junk = false
	NemesisRoster.reset()
	NemesisRoster.salt = 3301

	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(15)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for i in w.director.wave_armed.size():
		w.director.wave_armed[i] = false
	if w.events:
		w.events.auto_schedule = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.weather.force("clear")
	w.weather.hour = 17.0
	var red := MapDB.zone(w.map_id, "red")
	var gate: Array = red["gates"][0]
	var gz := float((red["bounds"]["z"] as Array)[1])
	var spot := Vector3(float(gate[0]), 0, gz - 26)
	w.player.global_position = spot + Vector3(0, 0.4, 0)
	w.player.rotation.y = 0.0
	for slot in w.player.parts:
		w.player.parts[slot]["hp"] = 1e6
	await _frames(10)
	for e in get_tree().get_nodes_in_group("enemies"):
		if (e as Node3D).global_position.distance_to(spot) < 45.0:
			(e as Node).queue_free()
	w.director.rng.seed = 33
	var rich := w.director.spawn_rival(-1, spot + Vector3(-2.2, 0, -9.0), true)
	var plain := w.director.spawn_rival(-1, spot + Vector3(2.6, 0, -9.5), false)
	for rv in [rich, plain]:
		(rv as Node).process_mode = Node.PROCESS_MODE_DISABLED
	await _frames(3)
	_face(rich, w.player.global_position)
	_face(plain, w.player.global_position)
	print("rich: %s %s  jackpot=%s" % [rich.display_name, rich.loadout, rich.jackpot_part])
	print("plain: %s %s" % [plain.display_name, plain.loadout])

	var cam := Camera3D.new()
	w.add_child(cam)
	cam.global_position = spot + Vector3(0.6, 3.0, -1.0)
	cam.look_at(spot + Vector3(0, 1.8, -9.2), Vector3.UP)
	cam.fov = 55
	cam.current = true
	await get_tree().create_timer(4.0).timeout  # link-in banner fades
	await _frames(6)
	await _shot(dir + "c33-rivals-rank1-jackpot-carrier.png")

	# Back view of the carrier: the gold strongbox glint
	cam.global_position = rich.global_position + Vector3(-2.6, 2.8, -3.6)
	cam.look_at(rich.global_position + Vector3(0, 2.0, 0), Vector3.UP)
	await _frames(6)
	await _shot(dir + "c33-jackpot-glint-closeup.png")

	# Kill it: the wreck raises the gold beacon
	rich.process_mode = Node.PROCESS_MODE_INHERIT
	rich.take_hit("core", 99999.0, "energy", w.player)
	plain.visible = false
	await _frames(10)
	cam.global_position = spot + Vector3(7.0, 4.5, 6.0)
	cam.look_at(rich.global_position + Vector3(0, 4.0, 0), Vector3.UP)
	cam.fov = 62
	await _frames(10)
	await _shot(dir + "c33-jackpot-wreck-beacon.png")

	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(p)
	get_tree().quit()
