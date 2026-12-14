extends Node
## C58 screenshots: the mech bay's extract streak pill on the reason line beside the stake, and the
## run-end screen after an extract on a streak (XP row, Scrap bonus, streak line).
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c58_streak_shots.tscn -- --dir=/tmp/c58

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const GarageScript := preload("res://scripts/garage/garage.gd")

var dir := "/tmp/c58"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("c58-%s.png" % name))
	print("saved ", dir.path_join("c58-%s.png" % name), " ", img.get_size())


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DisplayServer.window_set_size(Vector2i(1600, 900))
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c58_shots_save.json"
	HubState.save_path = "user://c58_shots_hub.json"
	LootVault.save_path = "user://c58_shots_loot.json"
	GameState.new_game()
	Progression.toasts_enabled = false
	Progression.last_debrief = {}
	Progression.lifetime["extract_streak"] = 3
	Progression.lifetime["best_streak"] = 4

	# 1. Mech bay: the streak pill in the pre-deploy strip.
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(30)
	await _save("mech-bay-pill")
	g.queue_free()
	await _frames(3)

	# 2. Extract on streak 3: +15% XP and Scrap on the run-end screen.
	GameState.deploying_junk = false
	var w: DeployWorld = DeployWorldScript.new()
	w.set_meta("seed", 7)
	add_child(w)
	await _frames(10)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	var rt := RunTracker.find(w)
	rt.elapsed = 412.0
	rt.kills["normal"] = 4
	for id in ["needle_rail", "flock_pod", "brass_hornet"]:
		w.player.add_cargo(id)
	w.player.cargo_scrap = 120
	LootVault.run_add_item("gold_contacts", 2)
	w.end_run(true)
	var s: RunEndScreen = null
	for i in 400:
		await get_tree().process_frame
		var found := w.find_children("RunEndScreen", "", true, false)
		if found.size() > 0:
			s = found[0]
			break
	await _frames(2)
	s.finish_now()
	await _frames(6)
	await _save("debrief")
	for p in ["user://c58_shots_save.json", "user://c58_shots_hub.json", "user://c58_shots_loot.json"]:
		SafeSave.remove_all(p)
	get_tree().quit(0)
