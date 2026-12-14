extends Node
## C95 screenshots: Fame changes the hub (crowd reactions, VIP rope).
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/visual/c95_shots.tscn -- --shot=top --fame=200 --out=/tmp/c95.png


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var shot := "top"
	var out := "/tmp/c95.png"
	var fame := 200
	var cam_pos := Vector3(0, 60, 0)
	var cam_at := Vector3(0, 0, -8)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
		elif a.begins_with("--fame="): fame = int(a.trim_prefix("--fame="))
		elif a.begins_with("--cam="):
			var v := a.trim_prefix("--cam=").split_floats(",")
			cam_pos = Vector3(v[0], v[1], v[2])
			cam_at = Vector3(v[3], v[4], v[5])
	DisplayServer.window_set_size(Vector2i(1600, 900))
	GameState.save_path = "user://c95_shots_save.json"
	LootVault.save_path = "user://c95_shots_loot.json"
	HubState.set("save_path", "user://c95_shots_hub.json")
	GameState.new_game()
	HubState.new_game()
	HubState.fame = fame
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Tyler"
	var hub: Node = load("res://scripts/hub/hub.gd").new()
	add_child(hub)
	await _frames(10)
	var cam := Camera3D.new()
	cam.fov = 55.0
	cam.far = 400.0
	hub.add_child(cam)
	hub.pilot.controls_enabled = false
	match shot:
		"top":
			cam.global_position = cam_pos
			cam.look_at(cam_at, Vector3(0, 0, -1) if absf(cam_pos.x - cam_at.x) + absf(cam_pos.z - cam_at.z) < 0.5 else Vector3.UP)
	cam.make_current()
	await _frames(30)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out)
	get_tree().quit()
