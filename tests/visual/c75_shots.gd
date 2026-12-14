extends Node
## C75 screenshots: the crate lift prompt and the carry prompt show each
## tier's weight and the speed it costs on this chassis.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . res://tests/visual/c75_shots.tscn -- --dir=/tmp/c75

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var w: DeployWorld
var dir := "/tmp/c75"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("c75-%s.png" % name))
	print("saved c75-%s.png  prompt: %s" % [name, w.player.prompt_text.replace("\n", " | ")])


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c75_shots_save.json"
	GameState.new_game()
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	w = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	add_child(w)
	await _frames(20)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	w.events.auto_schedule = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
			(r as Node3D).global_position += Vector3(0, -200, 0)
	for c in get_tree().get_nodes_in_group(LockedCrate.GROUP):
		(c as Node).queue_free()
	w.weather.force("clear")
	w.hud.boot_t = 0.0
	var p := w.player
	var fwd := -p.global_transform.basis.z
	fwd.y = 0
	fwd = fwd.normalized()

	# Lift prompt in front of a heavy Encrypted crate.
	var heavy := LockedCrate.create(4)
	w.add_child(heavy)
	heavy.global_position = p.global_position + fwd * 2.0
	await _frames(10)
	await _save("lift-encrypted")

	# Carrying a Rust crate: the prompt shows its smaller slow.
	heavy.queue_free()
	var light := LockedCrate.create(1)
	w.add_child(light)
	light.global_position = p.global_position + fwd * 1.5
	await _frames(4)
	p.loot_interact.pick_up_crate(light)
	await _frames(10)
	await _save("carry-rust")
	print("speed x%.2f" % LootInteract.carry_speed_mult(p))
	get_tree().quit(0)
