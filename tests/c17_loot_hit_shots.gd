extends Node
## C17 screenshots: TAKING FIRE inside the loot window and the Tab inventory,
## and the new pause-menu setting.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c17_hud_shots.tscn -- --dir=/tmp/c17 --size=1280x720

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var w: DeployWorld
var dir := "/tmp/c17"
var tag := ""


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("c17-%s%s.png" % [name, tag]))
	print("saved ", dir.path_join("c17-%s%s.png" % [name, tag]), " ", img.get_size())


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
		elif a.begins_with("--size="):
			var p := a.trim_prefix("--size=").split("x")
			DisplayServer.window_set_size(Vector2i(int(p[0]), int(p[1])))
			tag = "-" + a.trim_prefix("--size=")
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c17_shots_save.json"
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
	w.weather.force("clear")
	w.hud.boot_t = 0.0

	var enemy: Robot = null
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player and enemy == null:
			enemy = r
	var src: Node3D = null
	var best := INF
	for c in get_tree().get_nodes_in_group("loot_containers"):
		if c is Node3D:
			var d: float = (c as Node3D).global_position.distance_to(w.player.global_position)
			if d < best:
				best = d
				src = c
	if src:
		w.player.global_position = src.global_position + Vector3(1.2, 0.4, 0)
		w.player.velocity = Vector3.ZERO
		await _frames(4)
		w.hud.open_loot(src)
		await _frames(6)
		w.player.parts["chassis"]["hp"] = float(w.player.parts["chassis"]["max_hp"]) * 0.42
		w.player.damaged.emit("weapon_l", enemy)
		var fl: TakingFireFlash = w.hud.window_flash()
		await _frames(1)
		fl.t = 0.7
		await _frames(1)
		await _save("loot-taking-fire")
		w.hud.close_loot()
		await _frames(6)
	w.hud.open_inventory()
	await _frames(6)
	w.player.damaged.emit("legs", enemy)
	await _frames(1)
	w.hud.window_flash().t = 0.7
	await _frames(1)
	await _save("inventory-taking-fire")
	w.hud.close_inventory()
	await _frames(4)
	process_mode = Node.PROCESS_MODE_ALWAYS
	var pm := get_node("/root/PauseMenu")
	pm.open()
	await _frames(2)
	pm.open_settings(0)
	await _frames(6)
	for sc in pm.find_children("*", "ScrollContainer", true, false):
		if (sc as Control).is_visible_in_tree():
			(sc as ScrollContainer).scroll_vertical = 260
	await _frames(4)
	await _save("settings-toggle")
	get_tree().quit(0)
