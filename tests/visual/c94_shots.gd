extends Node
## C94 screenshots: Ring title bouts and seasons. Boots the real hub as a
## Tin League pilot with a title shot earned and captures: the terminal with
## TITLE SHOT armed (the champion shown before you pay), the belt case after
## you win the belt (your name, gold belt, trophy rail, season board), and
## the result slip carrying the season report.
## Run: VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1920x1080x24" godot --path . res://tests/visual/c94_shots.tscn -- --out=/tmp/c94

const HubScript := preload("res://scripts/hub/hub.gd")

var out_dir := "/tmp/c94"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.substr(6)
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
	GameState.save_path = "user://c94_shots_game.json"
	GameState.new_game()
	HubState.save_path = "user://c94_shots_hub.json"
	HubState.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	HubState.change("fame", 30, "test")
	HubState.flags.erase("pending_rank_up")  # no rank-up banner over the shots
	HubState.flags.erase("pending_rank_from")
	var hub: Hub = HubScript.new()
	add_child(hub)
	await frames(10)
	var arena: Node3D = hub.module("arena")
	arena.auto_card = false
	if arena.is_live():
		arena.playback.skip()
	HubState.change("credits", 800, "test")
	var s: Dictionary = arena.state()
	s["season"]["bouts"] = 9
	s["season"]["wins"] = 6
	s["season"]["losses"] = 3
	s["contender"]["wins"] = RingTitles.shot_wins_needed()
	arena.toggle_title_shot()
	arena.title_case.refresh()
	arena.terminal.focus()
	arena.terminal.refresh()
	await frames(25)
	await shot("c94-title-shot-terminal")
	# win the belt
	var champ_i: int = arena.champion_index()
	var champ: Dictionary = arena.pool[champ_i]
	var mine: Dictionary = arena.fight_insts(GameState.equipped_instances())
	var sd := 1
	for k in range(1, 400):
		var r := ArenaSim.simulate(GameState.loadout, champ["loadout"], k, {"inst_a": mine, "inst_b": champ.get("insts", {})})
		if int(r["winner"]) == 0:
			sd = k
			break
	arena.submit_ranked(sd)
	arena.reveal_ranked_quick()
	hub.end_focus(0.0)
	await frames(5)
	arena.title_case.focus()
	await frames(25)
	await shot("c94-belt-case-champion")
	hub.end_focus(0.0)
	await frames(5)
	# finish the season: the last bout's slip carries the season report
	s["season"]["bouts"] = RingTitles.season_bouts() - 1
	arena.terminal.focus()
	await frames(30)
	arena.submit_ranked(7)
	arena.reveal_ranked_quick()
	await frames(5)
	hub.move_focus(arena.terminal.slip_view(), 0.1, 50.0)
	await frames(25)
	await shot("c94-season-report-slip")
	get_tree().quit()
