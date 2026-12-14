extends Node
## C102 screenshots: pipe-network stops at the far venues.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/visual/c102_shots.tscn -- --dir=/tmp/c102 [--top]

const HubScript := preload("res://scripts/hub/hub.gd")

var dir := "/tmp/c102"
var top := false
var only := ""


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("c102-%s.png" % name))
	print("saved ", dir.path_join("c102-%s.png" % name), " ", img.get_size())


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
		if a == "--top":
			top = true
		if a.begins_with("--shot="):
			only = a.trim_prefix("--shot=")
	DisplayServer.window_set_size(Vector2i(1280, 720))
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c102_shots_save.json"
	HubState.save_path = "user://c102_shots_hub.json"
	GameState.new_game()
	HubState.new_game()
	HubState.profile["created"] = true
	HubState.fame = 30   # Regular rank: the pipe network is open
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(20)
	if top:
		var cam := Camera3D.new()
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.size = 100
		hub.add_child(cam)
		cam.global_transform = Hub.view(Vector3(0, 80, -12), Vector3(0, 0, -12.01))
		cam.make_current()
		await _frames(5)
		await _save("top")
		cam.size = 50
		cam.global_transform = Hub.view(Vector3(0, 80, -15), Vector3(0, 0, -15.01))
		await _frames(3)
		await _save("top-plaza")
		get_tree().quit(0)
		return
	await _shots(hub)
	get_tree().quit(0)


func _cam(hub: Hub, eye: Vector3, at: Vector3, fov: float = 60.0) -> void:
	hub.focus_view(self, Hub.view(eye, at), "", Callable(), 0.0)
	hub.focus_cam.fov = fov
	await _frames(12)


func _shots(hub: Hub) -> void:
	var net := hub.module("pipe_network")
	net.call("refresh")
	var stops: Dictionary = net.get("stops")
	# 1. The Ring stop with the arena behind it, from the plaza.
	var rp := (stops["ring"]["node"] as Node3D).global_position
	if only in ["", "1"]:
		hub.pilot.global_position = rp + Vector3(1.5, 0, 5.5)
		await _cam(hub, rp + Vector3(4.5, 2.6, 8.5), rp + Vector3(1.2, 2.4, -1.0), 62.0)
		await _save("ring-stop")
		hub.end_focus(0.0)
	if only in ["", "2"]:
		# 2. The destination board at the Ring stop (what E at the stop shows).
		hub.pilot.global_position = rp + Vector3(3.5, 0, 2.5)
		await _cam(hub, Vector3.ZERO, Vector3(0, 0, -1))
		hub.focus_cam.global_transform = net.call("board_view", "ring")
		hub.set_hint("Click a destination plate   Esc: leave")
		await _frames(8)
		await _save("destination-board")
		hub.end_focus(0.0)
	if only in ["", "3"]:
		# 3. Wide view over the plaza: stops, risers and the runs over the roofs.
		await _cam(hub, Vector3(9, 19, 17), Vector3(-1, 3, -11), 66.0)
		await _save("network-wide")
		hub.end_focus(0.0)
