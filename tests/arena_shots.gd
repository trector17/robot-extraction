extends Node
## Ring screenshots (a tool, not a CI suite). Boots the real hub, seals a
## ranked fight and captures: the terminal (bookmaker line), the robot POV
## camera mid-fight, and the drone view.
## Run: xvfb-run -a -s "-screen 0 1600x900x24" godot --rendering-driver opengl3 --path . res://tests/arena_shots.tscn -- --out=/tmp/arena

const HubScript := preload("res://scripts/hub/hub.gd")

var out_dir := "/tmp/arena"


var only := ""  # --only=worn: just the terminal with worn parts (ECON-2)


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.substr(6)
		elif a.begins_with("--only="):
			only = a.substr(7)
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_dir.path_join(name + ".png"))
	print("shot ", name)


func _run() -> void:
	get_window().size = Vector2i(1600, 900)
	GameState.save_path = "user://arena_shots_game.json"
	GameState.new_game()
	HubState.save_path = "user://arena_shots_hub.json"
	HubState.new_game()
	HubState.profile["created"] = true
	var hub: Hub = HubScript.new()
	add_child(hub)
	await frames(10)
	var arena: Node3D = hub.module("arena")
	arena.auto_card = false
	if arena.is_live():
		arena.playback.skip()
	HubState.change("credits", 500, "test")
	if only == "worn":
		var insts := GameState.equipped_instances()
		insts["chassis"]["condition"] = 0.73
		insts["chassis"]["stars"] = 3
		insts["chassis"]["refine"] = 3
		var longest := ""
		for id in PartDB.parts:
			if PartDB.part_name(String(id)).length() > longest.length():
				longest = PartDB.part_name(String(id))
		PartDB.parts[insts["chassis"]["id"]]["name"] = longest  # widest row (Codex P2, PR 91)
		insts["legs"]["condition"] = 0.35
		insts["weapon_r"]["condition"] = 0.8
		arena.terminal.focus()
		arena.terminal.refresh()
		await frames(90)
		await shot("ring-terminal-worn")
		get_tree().quit()
		return
	# terminal: bookmaker line for the real build
	arena.terminal.focus()
	await frames(90)
	await shot("ring-terminal-choose")
	hub.end_focus(0.0)
	await frames(5)
	# a sealed ranked fight: the drawn rival and the sim line on screen
	arena.submit_ranked(4242)
	arena.terminal.focus()
	arena.terminal.refresh()
	await frames(90)
	await shot("ring-terminal-sealed")
	hub.end_focus(0.0)
	await frames(5)
	# ... watched live
	var pb: ArenaPlayback = arena.watch_ranked_live()
	await frames(5)
	pb.intro_t = pb.intro
	await frames(120)
	arena.cycle_watch_cam()
	await frames(60)
	await shot("ring-drone-cam")
	arena.cycle_watch_cam()
	await frames(60)
	await shot("ring-pov-player")
	arena.cycle_watch_cam()
	await frames(60)
	await shot("ring-pov-rival")
	get_tree().quit()
