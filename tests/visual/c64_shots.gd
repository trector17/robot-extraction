extends Node
## C64 screenshots: the Red Yard gate manifest board (rivals inside, active
## events, what you're risking) beside the gate.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/visual/c64_shots.tscn -- --dir=/tmp/c64

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var w: DeployWorld
var dir := "/tmp/c64"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("c64-%s.png" % name))
	print("saved ", dir.path_join("c64-%s.png" % name), " ", img.get_size())


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DisplayServer.window_set_size(Vector2i(1600, 900))
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c64_shots_save.json"
	GameState.new_game()
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	w = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	add_child(w)
	await _frames(20)
	w.events.auto_schedule = false
	w.director.rivals_enabled = false
	w.director.spawn_rival(0, Vector3.INF, false)
	w.director.spawn_rival(1, Vector3.INF, true)
	w.events.start_event("supply_drop", "red")
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.weather.force("clear")
	w.hud.boot_t = 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 64
	w.player.add_cargo("ion_laser", Loot.make_instance("ion_laser", rng))
	LootVault.run_add_item("gold_contacts", 3)
	if w.red_gates.is_empty():
		get_tree().quit(1)
		return
	var g: RedGate = w.red_gates[1]
	# Close-up: in front of the manifest board.
	var mp := g.global_position + Vector3(-(g.width * 0.5 + 4.5), 0, 16.0)
	w.player.global_position = Vector3(mp.x, w.player.global_position.y + 0.5, mp.z + 9.0)
	w.player.velocity = Vector3.ZERO
	w.player.rotation.y = 0.0
	w.set("_manifest_timer", 0.0)
	await _frames(30)
	w.hud.center_text = ""
	await _frames(2)
	await _save("gate-manifest")
	# Wide: the approach, manifest board left, warning sign right, shutter ahead.
	w.player.global_position = Vector3(g.gate_x, w.player.global_position.y, g.wall_z + 30.0)
	w.player.velocity = Vector3.ZERO
	await _frames(30)
	w.hud.center_text = ""
	await _frames(2)
	await _save("gate-approach")
	get_tree().quit()
