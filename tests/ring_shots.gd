extends Node
## Piloted ring bout screenshots (a tool, not a CI suite). The pilot auto-fires
## at the rival so the shots show real combat.
## Run: xvfb-run -a -s "-screen 0 1600x900x24" godot --rendering-driver opengl3 --path . res://tests/ring_shots.tscn -- --out=/tmp/ring

const RingFightScript := preload("res://scripts/hub/arena/ring_fight.gd")

var out_dir := "/tmp/ring"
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


func _process(_d: float) -> void:
	if ring and not ring.run_over and ring.clock > 0.0 and ring.player and ring.rival and not ring.rival.dead:
		var aim: Vector3 = ring.rival.chest_point()
		ring.player.yaw = atan2(-(aim.x - ring.player.global_position.x), -(aim.z - ring.player.global_position.z))
		for slot in ["weapon_l", "weapon_r"]:
			if ring.player.weapon_ready(slot):
				ring.player.fire_weapon(slot, aim)


func _run() -> void:
	get_window().size = Vector2i(1600, 900)
	GameState.save_path = "user://ring_shots_game.json"
	GameState.new_game()
	HubState.save_path = "user://ring_shots_hub.json"
	HubState.new_game()
	HubState.flags["arena"] = {"piloting": {"rival_id": "r16", "pool_seed": 4242, "rival_elo": 1060,
		"names": ["Rookie", "Rival"], "title": "RANKED  -  LIGHT CLASS"}}
	ring = RingFightScript.new()
	add_child(ring)
	await frames(2)
	ring.clock = -2.5
	await shot("ring-pilot-countdown")
	ring.clock = -0.05
	await frames(40)
	await shot("ring-pilot-fight-1")
	await frames(25)
	await shot("ring-pilot-fight-2")
	ring.clock = 61.0
	ring.player.global_position = Vector3(-4.0, 0.3, -1.5)
	await frames(30)
	await shot("ring-pilot-hazards")
	PauseMenu.open()
	await frames(10)
	await shot("ring-pilot-pause")
	PauseMenu._quit()
	await frames(5)
	await shot("ring-pilot-quit-confirm")
	PauseMenu.close()
	get_tree().quit()
