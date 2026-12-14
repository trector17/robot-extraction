extends Node
## C41 screenshots: the pre-deploy checklist's "Junkyard bot: half XP" note,
## a junkyard bot run's debrief (half XP, no Red Yard bonus) and the Red Yard
## gate warning on a junk run (haul only, parts never lost).
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c41_junk_shots.tscn -- --dir=/tmp/c41

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const GarageScript := preload("res://scripts/garage/garage.gd")

var dir := "/tmp/c41"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("c41-%s.png" % name))
	print("saved ", dir.path_join("c41-%s.png" % name), " ", img.get_size())


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DisplayServer.window_set_size(Vector2i(1280, 720))
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c41_shots_save.json"
	HubState.save_path = "user://c41_shots_hub.json"
	LootVault.save_path = "user://c41_shots_loot.json"
	GameState.new_game()
	Progression.last_debrief = {}

	# 1. Mech bay: the checklist names the junk bot's half XP.
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(30)
	await _save("checklist")
	g.queue_free()
	await _frames(3)

	# 2. Debrief after a junkyard bot run that went into the Red Yard.
	var c := {"kills": {"normal": 5, "elite": 2}, "searches": {"box": 4, "locker": 1},
		"crates": [], "parts": [1, 2, 2], "seconds": 420.0, "visited_red": true, "junk": true}
	var b := RunTracker.compute_breakdown(c, true)
	b["challenges"] = []
	b["total"] = int(b["run_xp"])
	b["xp_before"] = Progression.xp
	b["xp_after"] = Progression.xp + int(b["total"])
	b["level_before"] = Progression.level()
	b["level_after"] = Progression.level_for_xp(int(b["xp_after"]))
	b["seen"] = false
	Progression.last_debrief = b
	g = GarageScript.new()
	add_child(g)
	await _frames(3)
	for d in g.find_children("*", "", true, false):
		if d is RunDebrief:
			(d as RunDebrief).finish_now()
	await _frames(30)
	await _save("debrief")
	g.queue_free()
	await _frames(3)

	# 3. Junk run at the Red Yard gate: haul only, parts never lost.
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = true
	var w: DeployWorld = DeployWorldScript.new()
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
	var red := MapDB.zone(w.map_id, "red")
	var gate: Array = (red["gates"] as Array)[1]
	var gz := float(gate[1])
	w.player.global_position = Vector3(float(gate[0]), 0.4, gz + 8)
	w.player.velocity = Vector3.ZERO
	await _frames(20)
	print("prompt: ", w.player.prompt_text.replace("\n", " | "))
	print("banner: ", w.hud.center_text.replace("\n", " | "))
	await _save("junk-gate")
	get_tree().quit(0)
