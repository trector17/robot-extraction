extends Node
## C107 screenshots (a tool, not a CI suite): the skyline past the perimeter
## wall, a handler radio bark (and an intercepted rival transmission) over
## the HUD, and footfall dust at a mech's feet.
##   xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --rendering-driver opengl3 \
##     res://tests/c107_shots.tscn -- --dir=/tmp/c107

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var w: DeployWorld
var dir := "/tmp/c107"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("c107-%s.png" % name))
	print("saved ", dir.path_join("c107-%s.png" % name), " ", img.get_size())


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	DisplayServer.window_set_size(Vector2i(1280, 720))
	GameState.save_path = "user://c107_shots_save.json"
	GameState.new_game()
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	w = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	add_child(w)
	await _frames(8)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	w.events.auto_schedule = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.weather.force("clear")
	w.hud.boot_t = 0.0
	var radio := w.get_node("HandlerRadio") as HandlerRadio
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=")
	if only == "dust":
		await _dust()
		get_tree().quit()
		return

	# 1. Skyline: from the player's drop spot, looking out over the south wall.
	var cam := Camera3D.new()
	w.add_child(cam)
	cam.far = 400.0
	cam.fov = 70.0
	cam.global_position = Vector3(-120, 9, -60)
	cam.look_at(Vector3(-400, 25, -160), Vector3.UP)
	cam.make_current()
	w.hud.visible = false
	radio.visible = false
	await _frames(8)
	await _save("skyline")
	w.hud.visible = true
	radio.visible = true

	# 2. Handler bark over the normal HUD, then a rival intercept.
	cam.clear_current()
	cam.current = false
	var pc := get_viewport().get_camera_3d()
	if pc == cam:
		cam.queue_free()
	await _frames(5)
	radio._now = 100.0
	radio._quiet_until = -1.0
	radio.bark("extract_called")
	await _frames(6)
	await _save("radio-bark")
	radio._quiet_until = -1.0
	var fake := RivalRobot.new()
	fake.display_name = "Rust Baron"
	radio.bark("rival_arrived", {"name": fake.display_name})
	fake.free()
	await _frames(6)
	await _save("radio-intercept")
	radio._on_air_until = -1.0

	await _dust()
	get_tree().quit()


func _dust() -> void:
	# 3. Footfall dust at a legged bot's feet.
	var bot: Robot = null
	for r in get_tree().get_nodes_in_group("robots"):
		for n in (r as Node).find_children("*", "", true, false):
			if n is RobotAnim and not (n as RobotAnim).hips.is_empty():
				bot = r
				break
		if bot:
			break
	var cam2 := Camera3D.new()
	w.add_child(cam2)
	var target: Node3D = bot if bot else w.player
	target.global_position = w.player.global_position + Vector3(5, 0, 8)
	cam2.global_position = target.global_position + Vector3(-2.6, 1.1, 3.6)
	cam2.look_at(target.global_position + Vector3(0, 0.8, 0), Vector3.UP)
	cam2.make_current()
	w.hud.visible = false
	(w.get_node("HandlerRadio") as CanvasLayer).visible = false
	await _frames(3)
	Engine.time_scale = 0.04   # software rendering is slow: keep the puffs young
	var anim: RobotAnim = null
	for n in target.find_children("*", "", true, false):
		if n is RobotAnim and not (n as RobotAnim).hips.is_empty():
			anim = n
	for k in 4:
		FootfallDust._window_n = 0
		if anim:
			anim._gait += PI * 1.01
			anim._footfall(1.0)
		else:
			FootfallDust.spawn(target, target.global_position + Vector3(0.5 * (k % 2 * 2 - 1), 0, 0.4 * k), "biped", 1.0)
		await _frames(2)
	await _save("footfall-dust")
	Engine.time_scale = 1.0
