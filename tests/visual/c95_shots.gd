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
	var fx: FameCrowd = hub.module("fame_hub").crowd_fx
	fx._check_t = 9999.0   # the shot drives the reactions itself
	fx._auto_cd = 9999.0
	match shot:
		"top":
			cam.global_position = cam_pos
			cam.look_at(cam_at, Vector3(0, 0, -1) if absf(cam_pos.x - cam_at.x) + absf(cam_pos.z - cam_at.z) < 0.5 else Vector3.UP)
		"vip":
			# The lounge from the plaza; open (rank >= Contender) puts the pilot inside.
			var lounge: VipLounge = hub.module("fame_hub").lounge
			hub.pilot.global_position = lounge.to_global(Vector3(0.6, 0.1, 1.2)) if lounge.is_open else lounge.to_global(Vector3(3.3, 0.1, 1.9))
			hub.pilot.rotation.y = PI / 2 if lounge.is_open else -PI / 2
			cam.global_position = lounge.to_global(Vector3(6.2, 2.6, 3.4))
			cam.look_at(lounge.to_global(Vector3(-0.2, 1.0, -0.2)))
			await _frames(5)
			lounge._greet_cd = 0.0
		"crowd":
			hub.pilot.global_position = Vector3(1.0, 0.1, -13.5)
			await _frames(5)
			var pp: Vector3 = hub.pilot.global_position
			cam.global_position = pp + Vector3(2.4, 3.0, 6.2)
			cam.look_at(pp + Vector3(-1.2, 1.0, -2.5))
			# The nearest walkers/chatters in front of the camera react.
			var nodes: Array = fx.crowd.npc_nodes()
			nodes.sort_custom(func(a: Node3D, b: Node3D) -> bool: return a.global_position.distance_to(pp) < b.global_position.distance_to(pp))
			var fan := fx.start_autograph(true)
			if fan:
				fan.global_position = pp + Vector3(-1.4, 0, -1.0)
				fx._update_fan(0.05)
			var kinds := ["cheer", "wave", "point", "cheer", "wave", "look", "cheer", "wave"]
			var k := 0
			for n: Node3D in nodes:
				if k >= kinds.size():
					break
				if n == fan or n.global_position.distance_to(pp) > 14.0:
					continue
				var kind: String = kinds[k]
				if fx._chatter(n) and k % 2 == 1:
					kind = "whisper"
				fx.react(kind, n, true)
				k += 1
			for re in fx.reactions:
				re.t = 60.0
				re.w = 1.0
			Engine.time_scale = 0.02
	cam.make_current()
	await _frames(12 if shot == "crowd" else 30)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out)
	get_tree().quit()
