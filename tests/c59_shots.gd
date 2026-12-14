extends Node
## C59 screenshots: the Courier Uplink dish in the yard (idle, with the
## hack prompt), mid-shipment (beam, hold ring, HUD line) and on the map.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c59_shots.tscn -- --dir=/tmp/c59

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var w: DeployWorld
var cam: Camera3D
var dir := "/tmp/c59"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir.path_join(name))
	print("saved ", dir.path_join(name))


func _uplink() -> HackTerminal:
	for t in w.events.terminals:
		if (t as HackTerminal).terminal_type == "courier":
			return t
	for s in range(1, 300):
		var plan := TerminalPlacer.plan(w.world_info, w.map_id, s, w.events.avoid_list())
		for p in plan:
			if String(p["type"]) == "courier":
				var made := TerminalPlacer.spawn(w, [p], w.events)
				w.events.register_terminal(made[0])
				return made[0]
	return null


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c59_shots_save.json"
	GameState.new_game()
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	LootVault.save_path = "user://c59_shots_loot.json"
	LootVault.new_game()
	w = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	add_child(w)
	await _frames(10)
	w.weather.force("clear")
	w.weather.hour = 17.5
	w.weather.day_length_seconds = 1e9
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	w.events.auto_schedule = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.safe_timer = 0.0
	cam = Camera3D.new()
	cam.far = 900.0
	w.add_child(cam)
	var t := _uplink()
	if t == null:
		printerr("no uplink")
		get_tree().quit(1)
		return
	# A find worth shipping and the fee.
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var inst := Loot.make_instance("ion_laser", rng)
	w.player.cargo_parts.append("ion_laser")
	w.player.cargo_instances.append(inst)
	LootVault.run_add_item("copper_coil", 3)
	w.player.cargo_scrap = 42
	var fwd := t.global_transform.basis.z
	var side := t.global_transform.basis.x
	var stand := t.global_position + fwd * 2.2 + side * 0.4
	w.player.global_position = stand + Vector3(0, 0.4, 0)
	w.player.velocity = Vector3.ZERO
	w.player.rotation.y = atan2(fwd.x, fwd.z)
	await _frames(6)
	cam.global_position = t.global_position + fwd * 7.5 + side * 4.0 + Vector3(0, 3.2, 0)
	cam.look_at(t.global_position + Vector3(0, 2.0, 0), Vector3.UP)
	cam.fov = 60.0
	cam.current = true
	await _frames(10)
	await _save("c59-uplink-dish.png")

	t.set_state("done")
	w.events._reward(t)
	w.events.courier.progress = w.events.courier.seconds() * 0.55
	w.events.courier.time_scale = 0.0  # hold the readout still for the shot
	await get_tree().create_timer(4.0).timeout  # let the banner fade
	w.events.courier.time_scale = 0.01
	cam.global_position = t.global_position + fwd * 10.0 + side * 5.0 + Vector3(0, 4.5, 0)
	cam.look_at(t.global_position + Vector3(0, 3.0, 0), Vector3.UP)
	await _frames(12)
	await _save("c59-uplink-shipping.png")

	w.minimap.set_full_open(true)
	await _frames(8)
	await _save("c59-uplink-map.png")
	get_tree().quit(0)
