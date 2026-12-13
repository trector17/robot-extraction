extends Node
## C110 screenshots (a tool, not a CI suite): the Ring pause menu's
## "Forfeit bout" button, its confirm, and the "Quit = bout forfeited" confirm.
## Run: xvfb-run -a -s "-screen 0 1600x900x24" godot --rendering-driver opengl3 --path . res://tests/c110_shots.tscn -- --out=/tmp/c110

const RingFightScript := preload("res://scripts/hub/arena/ring_fight.gd")

var out_dir := "/tmp/c110"
var ring: Node3D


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
	get_viewport().get_texture().get_image().save_png(out_dir.path_join(name + ".png"))
	print("shot ", name)


func _run() -> void:
	get_window().size = Vector2i(1600, 900)
	GameState.save_path = "user://c110_shots_game.json"
	GameState.new_game()
	HubState.save_path = "user://c110_shots_hub.json"
	HubState.new_game()
	HubState.flags["arena"] = {"piloting": {"rival_id": "r16", "pool_seed": 4242, "rival_elo": 1060,
		"names": ["Rookie", "Rival"], "title": "RANKED  -  LIGHT CLASS"}}
	ring = RingFightScript.new()
	add_child(ring)
	await frames(2)
	ring.clock = 12.0
	await frames(20)
	PauseMenu.open()
	await frames(10)
	await shot("c110-ring-pause-forfeit-button")
	PauseMenu._concede_button.pressed.emit()
	await frames(5)
	await shot("c110-ring-forfeit-confirm")
	PauseMenu._confirm_back.pressed.emit()
	PauseMenu._quit_button.pressed.emit()
	await frames(5)
	await shot("c110-ring-quit-forfeit-confirm")
	PauseMenu.close()
	get_tree().quit()
