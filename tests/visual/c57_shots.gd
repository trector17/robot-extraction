extends Node
## C57 screenshots: your lost bot's wreck and its recovery beacon, the loot
## window on it, and the full map marking it.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1920x1080x24" \
##     godot --path . res://tests/visual/c57_shots.tscn -- --dir=/tmp/c57

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var dir := "/tmp/c57"


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(file: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir.path_join(file))
	print("saved ", dir.path_join(file))


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c57_shots_save.json"
	GameState.new_game()
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	# A wreck from "last run": lost Red Yard parts (right arm was Recall-tagged)
	# plus some haul, left a short walk from the drop zone so it frames well.
	var spawn := MapDB.v3(MapDB.get_map("rustfield").get("spawn", [0, 72]))
	var lost: Array = []
	for sl in ["chassis", "legs", "weapon_l", "core", "head"]:
		lost.append({"slot": sl, "instance": GameState.get_instance(String(GameState.equipped[sl]))})
	var cfg := WreckRecovery.cfg()
	cfg["equipped_keep_chance"] = 1.0
	cfg["haul_keep_chance"] = 1.0
	var rec := WreckRecovery.build_record("rustfield", "outer", "Outer Yard", spawn + Vector3(5, 0, -16), 0.6,
		GameState.loadout, lost, [String(PartDB.starter_loadout["weapon_r"])], 60)
	GameState.lost_wrecks = [rec]
	GameState.runs = int(rec["left_run"])

	var w: DeployWorld = DeployWorldScript.new()
	w.set_meta("seed", 5757)
	add_child(w)
	await _frames(10)
	w.weather.force("clear")
	w.weather.hour = 15.5
	w.weather.day_length_seconds = 1e9
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	if w.events:
		w.events.auto_schedule = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	var wr := w.lost_wreck
	# 1. Walk up to it: third-person view of the wreck, beacon and prompt.
	var stand := wr.global_position + Vector3(4.5, 0, 3.5)
	w.player.global_position = stand + Vector3(0, 0.4, 0)
	w.player.rotation.y = atan2(-(wr.global_position.x - stand.x), -(wr.global_position.z - stand.z))
	await _frames(6)
	var cam := Camera3D.new()
	cam.far = 900.0
	w.add_child(cam)
	cam.global_position = wr.global_position + Vector3(-3.0, 2.6, 6.5)
	cam.look_at(wr.global_position + Vector3(1.6, 1.0, 0), Vector3.UP)
	cam.fov = 58.0
	cam.current = true
	await _frames(20)
	await _save("c57-wreck-beacon.png")
	# 2. The loot window on your wreck.
	w.hud.open_loot(wr)
	await _frames(10)
	await _save("c57-wreck-loot.png")
	w.hud.close_loot()
	await _frames(6)
	# 3. The full map marks it.
	w.player.global_position = spawn + Vector3(0, 0.4, 0)
	await _frames(4)
	w.minimap.set_full_open(true)
	await _frames(8)
	await _save("c57-map-marker.png")
	get_tree().quit(0)
