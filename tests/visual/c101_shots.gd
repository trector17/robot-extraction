extends Node
## C101 screenshots (scheduled hub events: the Plaza Events board).
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a godot --path . --resolution 1600x900 \
##     res://tests/visual/c101_shots.tscn -- --shot=board|free --at=<hub minute> --out=/abs/x.png
##   --cam=x,y,z --look=x,y,z for a free camera.


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _ready() -> void:
	_run.call_deferred()


func _v3(s: String) -> Vector3:
	var p := s.split(",")
	return Vector3(float(p[0]), float(p[1]), float(p[2]))


func _run() -> void:
	var shot := "free"
	var out := "/tmp/c101.png"
	var cam_pos := Vector3(0, 30, 20)
	var look := Vector3(0, 0, -5)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
		elif a.begins_with("--cam="): cam_pos = _v3(a.trim_prefix("--cam="))
		elif a.begins_with("--look="): look = _v3(a.trim_prefix("--look="))
	GameState.save_path = "user://c101_shots_save.json"
	LootVault.save_path = "user://c101_shots_loot.json"
	HubState.set("save_path", "user://c101_shots_hub.json")
	GameState.new_game()
	HubState.new_game()
	HubState.credits = 2400
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Tyler"
	# A hub day with every event, the clock pinned per shot.
	var d := 20000
	while d < 20400:
		var ids: Array = []
		for ev in HubEvents.schedule(d):
			ids.append(String(ev["id"]))
		if ids.size() == 4:
			break
		d += 1
	var evs := {}
	for ev in HubEvents.schedule(d):
		evs[String(ev["id"])] = ev
	match shot:
		"board":
			var g: Dictionary = evs["gearhead_sale"]
			HubEvents.now_override = HubEvents.at(d, float(g["start"]) + 50.0)
		_:
			cam.global_position = cam_pos
			cam.look_at(look)
	var behind := cam.global_position + cam.global_transform.basis.z * 2.5
	hub.pilot.global_position = Vector3(behind.x, 0.0, behind.z)
	cam.current = true
	await _frames(40)
	# Keep passers-by from standing between the camera and the prop.
	for n in hub.find_children("*", "Node", true, false):
		if n is PlazaCrowd:
			for w in (n as PlazaCrowd).walkers:
				var wn: Node3D = w.node
				var to := wn.global_position - cam.global_position
				if to.length() < 9.0 and to.normalized().dot(-cam.global_transform.basis.z) > 0.5:
					wn.visible = false
	await _frames(2)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out)
	get_tree().quit(0)
