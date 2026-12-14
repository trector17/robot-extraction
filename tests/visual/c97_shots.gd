extends Node
## C97 screenshots: Ring side bets and grudge cards. Boots the real hub and
## captures: the Ranked Ring terminal with a BACK YOURSELF stake armed (chips
## on the felt pad, odds on the screen), the same bout sealed with the side
## bet locked, and the bookie's booth billing a nemesis grudge card.
## Run: xvfb-run -a -s "-screen 0 1920x1080x24" godot --rendering-driver opengl3 --path . res://tests/visual/c97_shots.tscn -- --out=/tmp/c97

const HubScript := preload("res://scripts/hub/hub.gd")

var out_dir := "/tmp/c97"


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
	GameState.save_path = "user://c97_shots_game.json"
	GameState.new_game()
	HubState.save_path = "user://c97_shots_hub.json"
	HubState.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	var nem := NemesisRoster.new_pilot("hunter")
	nem["grudge"] = 2
	nem["grudge_kind"] = "nemesis"
	nem["rank"] = 2
	nem["build"] = NemesisRoster.build_for(nem)
	var hub: Hub = HubScript.new()
	add_child(hub)
	await frames(10)
	var arena: Node3D = hub.module("arena")
	arena.auto_card = false
	if arena.is_live():
		arena.playback.skip()
	HubState.change("credits", 800, "test")
	HubState.change("chips", 600, "test")
	arena.terminal.focus()
	await frames(20)
	arena.terminal.press_stake()
	arena.terminal.press_stake()
	arena.terminal.press_stake()
	await frames(25)
	await shot("c97-back-yourself-armed")
	arena.submit_ranked(11, 0)
	arena.terminal.refresh()
	await frames(25)
	await shot("c97-side-bet-locked")
	arena.reveal_ranked_quick()
	hub.end_focus(0.0)
	await frames(5)
	# grudge card at the bookie
	(arena.card() as Array).clear()
	arena.force_grudge = 1
	arena._ensure_card()
	arena._refresh_screens()
	arena.booth.focus()
	await frames(10)
	arena.booth.bet(0)
	arena.booth.bet(0)
	await frames(30)
	await shot("c97-grudge-card-booth")
	get_tree().quit()
