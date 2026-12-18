extends Node
## Chassis salvage screenshots: a bot killed through the chassis leaves a
## badly worn frame (15-35%) in its wreck loot window.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/chassis_salvage_shots.tscn -- --dir=/tmp/chassis

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var w: DeployWorld
var dir := "/tmp/chassis"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("chassis-%s.png" % name))
	print("saved ", dir.path_join("chassis-%s.png" % name), " ", img.get_size())


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://chassis_shots_save.json"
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
	var shot_off: Array = []
	for sl in ["weapon_r", "weapon_l", "head"]:
		if enemy.parts.has(sl) and not bool(enemy.parts[sl]["data"].get("junk", false)):
			enemy.take_hit(sl, 1e7, "kinetic", w.player)
			shot_off.append(sl)
			break
	enemy.take_hit("chassis", 1e7, "kinetic", w.player)
	await _frames(4)
	for sl in ["chassis"] + shot_off:  # the 40% rolls missed: force them so the shot shows the drops
		var has := false
		for e in enemy.salvage:
			if String(e.get("slot", "")) == sl:
				has = true
		if not has:
			var pid := String(enemy.parts[sl]["id"])
			enemy.salvage.push_front({"slot": sl, "id": pid, "instance": Robot.wrecked_part_instance(pid), "wrecked": true})
	w.player.look_at(enemy.global_position, Vector3.UP)
	await _frames(30)
	await _save("wreck")
	w.hud.open_loot(enemy)
	await _frames(10)
	await _save("loot-window")
	var ls: LootScreen = w.hud.loot_screen
	ls.take_all()
	var guard := 0
	while not ls.strip_job.is_empty() and guard < 40:
		await _frames(3)
		guard += 1
	await _frames(8)
	await _save("after-strip")
	for i in w.player.cargo_instances.size():
		print("cargo: ", w.player.cargo_parts[i], " cond=", (w.player.cargo_instances[i] as Dictionary).get("condition"), " plain=", (w.player.cargo_instances[i] as Dictionary).get("plain", false))
	get_tree().quit(0)
