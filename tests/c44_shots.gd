extends Node
## C44 screenshots: the Job Board and tracked jobs on the run HUD.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c44_shots.tscn -- --dir=/tmp/c44
## Shots: c44-board (4 notes: one tracked with progress, one finished and
## glowing, two on offer), c44-board-full (2/2 tracked, notes say so),
## c44-run-hud (two tracked jobs with progress in the objective block).

const HubScript := preload("res://scripts/hub/hub.gd")
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var dir := "/tmp/c44"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var path := dir.path_join("c44-%s.png" % name)
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	DisplayServer.window_set_size(Vector2i(1600, 900))
	GameState.save_path = "user://c44_save.json"
	HubState.save_path = "user://c44_hub.json"
	LootVault.save_path = "user://c44_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	HubState.flags[FirstRun.FLAG] = {"done": FirstRun.STEPS.duplicate(), "intro": true}
	Progression.award_xp(Progression.xp_for_level(3))
	JobBoard.today_override = "2026-12-13"
	HubState.flags["jobs"] = {"date": "2026-12-13", "offers": ["scrapper", "extract_1", "rummager", "sell_3"], "taken": {}, "claimed": []}
	JobBoard.take("scrapper")
	JobBoard.take("extract_1")
	JobBoard.bump("kills", 6)
	GameState.extracts += 1
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(20)
	var m: Node3D = hub.module("vendors")
	(m.get("interactables")["board"] as HubInteractable).trigger()
	await _frames(60)
	await _save("board-full")
	# Tear off the finished note, so a slot frees up.
	var bd: Node3D = m.get("board")
	bd.call("press", "extract_1")
	await _frames(70)
	await _save("board")
	hub.end_focus(0.0)
	hub.queue_free()
	await _frames(5)
	# In a run: both tracked jobs in the objective block.
	JobBoard.take("rummager")
	JobBoard.bump("searches", 3, true)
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
	print("jobs: ", w.hud.jobs_label.text)
	await _save("run-hud")
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	get_tree().quit()
