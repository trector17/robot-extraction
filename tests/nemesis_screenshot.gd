extends Node
## Renders rival nemesis screenshots: a nemesis linking in near the player
## in the Red Yard (name tag, emblem, ground ring, announcement in the log and
## banner), and the Wanted board in the hub Base.
## Needs a real renderer (not --headless), e.g.:
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver vulkan res://tests/nemesis_screenshot.tscn -- --out=/tmp/nemesis_1.png
## User args after `--`:  --out=path.png (encounter)  --board_out=path.png (Wanted board)
##   --drone (encounter from the third-person drone camera)

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const HubScript := preload("res://scripts/hub/hub.gd")


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _grab() -> Image:
	await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()


func _seed_roster() -> void:
	NemesisRoster.reset()
	NemesisRoster.salt = 2026
	var a := NemesisRoster.new_pilot("hunter")
	NemesisRoster.on_killed_player(a, {"uid": "p_901", "id": "ion_laser", "condition": 0.92, "stars": 1, "refine": 1, "affixes": [], "slot": "weapon_r"})
	NemesisRoster.on_killed_player(a, {"uid": "p_902", "id": "reactor_core", "condition": 0.8, "stars": 0, "refine": 0, "affixes": [], "slot": "core"})
	var b := NemesisRoster.new_pilot("duelist")
	NemesisRoster.on_killed_player(b, {"uid": "p_903", "id": "heavy_treads", "condition": 0.7, "stars": 0, "refine": 0, "affixes": [], "slot": "legs"})
	var c := NemesisRoster.new_pilot("ambusher")
	c["grudge"] = 1
	c["grudge_kind"] = "revenge"
	c["defeats"] = 1
	c["rank"] = 2
	var d := NemesisRoster.new_pilot("scavenger")
	d["encounters"] = 3


func _run() -> void:
	var out := "/tmp/nemesis_1.png"
	var board_out := "/tmp/nemesis_2.png"
	var drone := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--board_out="):
			board_out = a.trim_prefix("--board_out=")
		elif a == "--drone":
			drone = true
	GameState.save_path = "user://nemesis_shot_save.json"
	HubState.save_path = "user://nemesis_shot_hub.json"
	LootVault.save_path = "user://nemesis_shot_loot.json"
	GameState.new_game()
	HubState.new_game()
	HubState.profile["created"] = true
	GameState.deploying_junk = false
	GameState.runs = 0
	GameState.last_report = ""
	_seed_roster()

	# --- 1. Wanted board in the Base
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(20)
	hub.pilot.controls_enabled = false
	hub.pilot.global_position = Vector3(0, 0, 29.5)
	var cam := Camera3D.new()
	hub.add_child(cam)
	cam.global_position = Vector3(0.6, 2.35, 29.6)
	cam.look_at(Vector3(0, 2.55, 35.7), Vector3.UP)
	cam.fov = 60
	cam.current = true
	await _frames(30)
	var img := await _grab()
	img.save_png(board_out)
	print("saved ", board_out)
	hub.queue_free()
	await _frames(5)

	# --- 2. Nemesis links in next to the player in the Red Yard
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
	w.weather.hour = 15.5
	var red := MapDB.zone(w.map_id, "red")
	var gate: Array = red["gates"][0]
	var gz := float((red["bounds"]["z"] as Array)[1])
	var spot := Vector3(float(gate[0]) + float(OS.get_environment("SHOT_DX") if OS.get_environment("SHOT_DX") != "" else "0"), 0, gz - 26)
	w.player.global_position = spot + Vector3(0, 0.4, 0)
	w.player.rotation.y = 0.0
	for slot in w.player.parts:
		w.player.parts[slot]["hp"] = 1e6
	await _frames(10)
	# Clear nearby rogue bots out of the shot.
	for e in get_tree().get_nodes_in_group("enemies"):
		if (e as Node3D).global_position.distance_to(spot) < 40.0:
			(e as Node).queue_free()
	w.director.rng.seed = 3
	var nem: RivalRobot = null
	for i in 6:
		var rv := w.director.spawn_rival(-1, spot + Vector3(1.5, 0, -8.5))
		rv.process_mode = Node.PROCESS_MODE_DISABLED
		if NemesisRoster.is_nemesis(NemesisRoster.get_pilot(rv.nemesis_id)) and (NemesisRoster.get_pilot(rv.nemesis_id)["stolen"] as Array).size() > 0:
			nem = rv
			break
		rv.queue_free()
	await _frames(3)
	if nem:
		nem.rotation.y = 0.0
		nem.look_at(w.player.global_position, Vector3.UP)
		nem.rotation.x = 0.0
		nem.rotation.z = 0.0
		nem.rotate_y(PI)  # robots face -Z: turn the model toward the player
	if drone:
		# Close-up of the nemesis after the banner fades (log lines stay ~7 s).
		for r in get_tree().get_nodes_in_group("robots"):
			if r != w.player and r != nem and (r as Node3D).global_position.distance_to(spot) < 20.0:
				(r as Node3D).visible = false
				for c in (r as Node).get_children():
					if c is Label3D:
						(c as Label3D).visible = false
		var cc := Camera3D.new()
		w.add_child(cc)
		var np := nem.global_position if nem else spot
		cc.global_position = np + Vector3(-3.2, 2.0, 5.2)
		cc.look_at(np + Vector3(0, 2.1, 0), Vector3.UP)
		cc.fov = 58
		cc.current = true
		await get_tree().create_timer(4.0).timeout
	await _frames(int(OS.get_environment("SHOT_FRAMES")) if OS.get_environment("SHOT_FRAMES") != "" else 8)
	img = await _grab()
	img.save_png(out)
	print("saved ", out)
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	get_tree().quit()
