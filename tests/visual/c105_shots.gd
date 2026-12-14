extends Node
## C105 screenshots: the compass strip under the raid clock (exits, a tracked
## bounty, survey-pinged loot, your wreck) and the off-screen chevrons, then
## the strip with the HOT ZONE tag stacked under it.
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --path . --rendering-driver opengl3 \
##     res://tests/visual/c105_shots.tscn -- --dir=/tmp/c105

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


func _run() -> void:
	var dir := "/tmp/c105"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c105_shot_save.json"
	HubState.save_path = "user://c105_shot_hub.json"
	LootVault.save_path = "user://c105_shot_loot.json"
	GameState.new_game()
	HubState.new_game()
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	var spawn := MapDB.v3(MapDB.get_map("rustfield").get("spawn", [0, 72]))
	var lost: Array = []
	for sl in ["chassis", "weapon_l"]:
		lost.append({"slot": sl, "instance": GameState.get_instance(String(GameState.equipped[sl]))})
	var wc := WreckRecovery.cfg()
	wc["equipped_keep_chance"] = 1.0
	wc["haul_keep_chance"] = 1.0
	var rec := WreckRecovery.build_record("rustfield", "outer", "Outer Yard", spawn + Vector3(-30, 0, 45), 0.6,
		GameState.loadout, lost, [], 60)
	GameState.lost_wrecks = [rec]
	GameState.runs = int(rec["left_run"])

	var w: DeployWorld = DeployWorldScript.new()
	w.set_meta("seed", 1055)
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
	w.weather.hour = 15.5
	w.weather.day_length_seconds = 1e9
	for slot in w.player.parts:
		w.player.parts[slot]["hp"] = 1e6
	w.events.start_event("bounty_mark", "outer")
	var pp := w.player.global_position
	for off in [Vector3(25, 0, -30), Vector3(-40, 0, -15), Vector3(10, 0, -60)]:
		w.events.revealed.append({"pos": pp + off, "until": 1e9, "crate": off.x > 0})
	w.player.yaw = 0.0  # face north: the wreck is behind-left
	await get_tree().create_timer(4.5).timeout  # link-in banner fades
	await _frames(4)
	await _shot(dir.path_join("c105-compass-chevrons.png"))
	# Turn to face the nearest exit, with the alert up so the HOT ZONE tag stacks under the strip.
	var cs := w.hud.get_node("CompassStrip") as CompassStrip
	for m in cs.markers():
		if String(m["kind"]) == "exit" and bool(m["prio"]):
			var rel: Vector2 = (m["pos"] as Vector2) - Vector2(pp.x, pp.z)
			w.player.yaw = deg_to_rad(-CompassStrip.bearing_of(rel)) + 0.05
	w.director.add_alert(70.0, "gunfight")
	await _frames(8)
	await _shot(dir.path_join("c105-compass-hot-zone.png"))
	get_tree().quit(0)
