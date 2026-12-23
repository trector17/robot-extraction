extends Node
## Rendered check of the multi-storey blocks: puts the pilot inside the first
## block on a given floor and shoots headset and drone views looking up/around.
##   xvfb-run -a godot --path . res://tests/visual/floors_shots.tscn -- --dir=/tmp/fl --map=rustfield --floor=0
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
	var dir := "/tmp/fl"
	var map_id := "rustfield"
	var floor_k := 0
	var small := false   # --small: stand inside the first single-storey building instead of a tower
	var tag := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
		elif a.begins_with("--map="):
			map_id = a.trim_prefix("--map=")
		elif a.begins_with("--floor="):
			floor_k = int(a.trim_prefix("--floor="))
		elif a == "--small":
			small = true
		elif a.begins_with("--tag="):
			tag = a.trim_prefix("--tag=")
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://fl_shot_save.json"
	HubState.save_path = "user://fl_shot_hub.json"
	LootVault.save_path = "user://fl_shot_loot.json"
	GameState.new_game()
	HubState.new_game()
	GameState.deploy_map = map_id
	GameState.deploying_junk = false
	print("building world")
	var w: DeployWorld = DeployWorldScript.new()
	w.set_meta("seed", 1055)
	add_child(w)
	await _frames(15)
	print("world up")
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	if w.events:
		w.events.auto_schedule = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.weather.force("clear")
	w.weather.hour = 13.0
	w.weather.day_length_seconds = 1e9
	for slot in w.player.parts:
		w.player.parts[slot]["hp"] = 1e6
	var stacks: Array = w.world_info.get("levels", {}).get("stacks", [])
	var st: Dictionary = stacks[0]
	var c: Vector3 = st["center"]
	var rot: float = st["rot"]
	var sz: Vector2 = st["size"]
	if small:
		for b in w.world_info["buildings"]:
			if String(b.get("type", "")) != "tower":
				st = {"floors": 1}
				c = b["center"]
				rot = float(b.get("rot", 0.0))
				sz = Vector2((b["size"] as Vector3).x, (b["size"] as Vector3).z)
				break
	var spot := c + Basis(Vector3.UP, rot) * Vector3(sz.x * 0.1, float(floor_k) * LevelFeatures.FH + 0.3, sz.y * 0.15)
	w.player.global_position = spot
	w.player.velocity = Vector3.ZERO
	await _frames(20)
	print("player at ", w.player.global_position, " floors ", st["floors"])
	w.player.yaw = rot
	for mode in (["after"] if small else ["before", "after"]):
		LevelFeatures.hide_upper_storeys = (mode == "before")
		for view in ["fp", "tp"]:
			w.player.pilot_cam.set_drone_view(view == "tp")
			for pitch in [0.0, 0.8]:
				w.player.pitch = pitch
				await _frames(25)
				await _shot(dir.path_join("%s%s_f%d_%s_p%d.png" % [mode, "_small" if small else "", floor_k, view, int(pitch * 10)]))
	get_tree().quit(0)
