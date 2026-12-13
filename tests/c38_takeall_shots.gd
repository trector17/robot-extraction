extends Node
## C38 screenshots: Take All on a wreck with a bag that has no 2x2 gap left.
## The small parts are stripped, the big ones stay, and the message says so.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c38_takeall_shots.tscn -- --dir=/tmp/c38

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var w: DeployWorld
var dir := "/tmp/c38"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("c38-%s.png" % name))
	print("saved ", dir.path_join("c38-%s.png" % name), " ", img.get_size())


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c38_shots_save.json"
	GameState.new_game()
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	w = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	add_child(w)
	await _frames(20)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	w.events.auto_schedule = false
	var enemy: Robot = null
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
			if enemy == null and r is Robot and r.is_in_group("enemies"):
				enemy = r
	w.weather.force("clear")
	w.hud.boot_t = 0.0
	if enemy == null:
		printerr("no enemy")
		get_tree().quit(1)
		return
	enemy.process_mode = Node.PROCESS_MODE_INHERIT
	enemy.global_position = w.player.global_position + Vector3(0, 0, -2.0)
	enemy.die()
	await _frames(4)
	# RUST-4 repro: a bag with free cells but no 2x2 gap.
	var p := w.player
	p.cargo_parts.clear()
	p.cargo_instances.clear()
	p.cargo_layout.clear()
	var k := 0
	while p.cargo_bag().fits(Vector2i(2, 2)) and k < 80:
		p.add_cargo("scrap_rifle")
		k += 1
	if not p.cargo_bag().fits(Vector2i(1, 2)):
		p.cargo_instances.pop_back()
		p.cargo_parts.pop_back()
		p.cargo_layout.clear()
	enemy.salvage = [{"slot": "chassis", "id": "light_frame"}, {"slot": "legs", "id": "walker_legs"},
		{"slot": "right_arm", "id": "longsight_rifle"}, {"slot": "core", "id": "battery_core"}]
	w.hud.open_loot(enemy)
	await _frames(6)
	var ls: LootScreen = w.hud.loot_screen
	ls.take_all()
	await _frames(8)
	await _save("takeall-start")
	var guard := 0
	while not ls.strip_job.is_empty() and guard < 10:
		ls.strip_job["t"] = 999.0
		await _frames(3)
		guard += 1
	await _frames(6)
	await _save("takeall-done")
	print("message: ", ls.message_label.text)
	get_tree().quit(0)
