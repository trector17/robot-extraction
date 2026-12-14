extends Node
## C122 screenshots (Fame bar, Fame job tab, Real economy starter note).
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a godot --path . --resolution 1600x900 \
##     res://tests/visual/c122_shots.tscn -- --shot=terminal|board|pilot --fame=32 --out=/abs/x.png


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var shot := "terminal"
	var out := "/tmp/c122.png"
	var fame := 32
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
		elif a.begins_with("--fame="): fame = int(a.trim_prefix("--fame="))
	GameState.save_path = "user://c122_shots_save.json"
	LootVault.save_path = "user://c122_shots_loot.json"
	HubState.set("save_path", "user://c122_shots_hub.json")
	GameState.new_game()
	HubState.new_game()
	Progression.reset()
	Progression.xp = Progression.xp_for_level(3) + 120
	HubState.credits = 1110
	HubState.fame = fame
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Tyler"
	JobBoard.starters_override = 1   # as on a Real economy save
	JobBoard.today_override = "2028-05-01"
	HubState.flags.erase("jobs")
	JobBoard.take(String(JobBoard.offers()[1]))
	GameState.extracts += 1  # starter 1/3
	var hub: Node = load("res://scripts/hub/hub.gd").new()
	add_child(hub)
	await _frames(10)
	var cam := Camera3D.new()
	cam.fov = 55.0
	hub.add_child(cam)
	hub.pilot.controls_enabled = false
	match shot:
		"terminal", "pilot":
			var term: Node = hub.modules["pilot_terminal"]
			var t: Node3D = term.get_node("PilotTerminal")
			cam.global_position = t.to_global(Vector3(-0.7, 1.75, 2.3))
			cam.look_at(t.to_global(Vector3(-0.1, 1.65, 0)))
			hub.pilot.global_position = t.to_global(Vector3(0, 0, 6))
			if shot == "pilot":
				term.call("open_screen")
		"board":
			var vend: Node3D = hub.modules["vendors"]
			var board: Node3D = vend.get("board")
			board.call("rebuild")
			cam.global_position = board.to_global(Vector3(30.6, 2.3, 0))
			cam.look_at(board.to_global(Vector3(34.0, 2.15, 0)))
			hub.pilot.global_position = board.to_global(Vector3(26, 0, 3))
	cam.current = true
	await _frames(40)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out, " ", img.get_size(), " offers ", JobBoard.offers())
	get_tree().quit(0)
