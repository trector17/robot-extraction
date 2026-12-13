extends Node
## C22 screenshots: the guided first run.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c22_shots.tscn -- --dir=/tmp/c22
## Shots: c22-spawn-prompt (right after registering), c22-board-close
## (E on the floor plate), c22-sell-marker (Gearhead's step from Vendor
## Row), c22-run-hud (FIRST SHIFT line in a run).

const HubScript := preload("res://scripts/hub/hub.gd")
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var dir := "/tmp/c22"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var path := dir.path_join("c22-%s.png" % name)
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	DisplayServer.window_set_size(Vector2i(1600, 900))
	GameState.save_path = "user://c22_save.json"
	HubState.save_path = "user://c22_hub.json"
	LootVault.save_path = "user://c22_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(20)
	var m: Node3D = hub.module("first_run")
	# 1. Right after registering: big call, PA, board and marker over a free pod.
	hub.pilot.pitch = 0.08
	await _frames(20)
	m.call("_on_profile_changed")
	for i in 200:
		if not (m.get("pa_said") as Array).is_empty():
			break
		await _frames(1)
	await _frames(2)
	await _save("spawn-prompt")
	# 2. Board close up, two steps in.
	GameState.runs = 1
	GameState.extracts = 1
	FirstRun.mark("loot")
	m.call("refresh")
	m.call("read")
	await _frames(60)
	await _save("board-close")
	hub.end_focus(0.0)
	# 3. Sell step: marker over Gearhead's, seen from the lane by Vendor Row.
	HubState.stats["crates_opened"] = 1
	m.call("refresh")
	hub.pilot.global_position = Vector3(30.5, 0, -18.0)
	hub.pilot.yaw = 1.42
	hub.pilot.pitch = 0.05
	await _frames(40)
	m.call("_place_markers")
	await _frames(10)
	await _save("sell-marker")
	hub.queue_free()
	await _frames(5)
	# 4. In a run: FIRST SHIFT line on the HUD (extract step).
	HubState.stats.erase("crates_opened")
	HubState.flags[FirstRun.FLAG] = {"done": ["link"], "intro": true}
	GameState.extracts = 0
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	var w: DeployWorld = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	add_child(w)
	await _frames(30)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.weather.force("clear")
	w.hud.boot_t = 0.0
	await _frames(30)
	print("guide: ", w.hud.guide_label.text)
	await _save("run-hud")
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	get_tree().quit()
