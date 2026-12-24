extends Node
## Wire board screenshot: the Scrapline Wire board on the Plaza notice wall.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a godot --path . --resolution 1280x720 \
##     res://tests/visual/wire_board_shots.tscn -- --shot=board|paper --out=/abs/x.png [--day=2028-03-06]


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var shot := "board"
	var out := "/tmp/wire_board.png"
	var day := "2028-03-06"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
		elif a.begins_with("--day="): day = a.trim_prefix("--day=")
	GameState.save_path = "user://wb_shots_save.json"
	LootVault.save_path = "user://wb_shots_loot.json"
	HubState.set("save_path", "user://wb_shots_hub.json")
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	Progression.reset()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Tyler"
	GameState.runs = 6
	GameState.extracts = 4
	MorningFeed.today_override = day
	JobBoard.today_override = day
	HubState.flags[MorningFeed.FLAG] = day   # today's edition already read: the lamp is green
	if shot == "board":
		HubState.flags.erase(MorningFeed.FLAG)   # unread: amber lamp, "NEW" strip
	HomeBase.debug_unlock_all()
	var hub: Node = load("res://scripts/hub/hub.gd").new()
	add_child(hub)
	await _frames(5)
	hub.pilot.global_position = Vector3(16.4, 0, -19.2)
	hub.pilot.set("yaw", 0.0)
	await get_tree().create_timer(1.5).timeout
	if shot == "paper":
		hub.modules["wire_board"].call("read_paper")
		await get_tree().create_timer(1.6).timeout
	await _frames(20)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out, " ", img.get_size())
	get_tree().quit(0)
