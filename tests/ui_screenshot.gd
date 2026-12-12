extends Node
## Renders UI screens for playtesting / docs. Needs a real renderer:
##   xvfb-run -a godot --path . --rendering-method gl_compatibility --resolution 1600x900 res://tests/ui_screenshot.tscn -- --shot=pause --out=/tmp/p.png
## Shots: pause, settings, settings_graphics, settings_audio, settings_controls

func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var shot := "pause"
	var out := "/tmp/ui_shot.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	Settings.save_path = "user://ui_shot_settings.json"
	GameState.save_path = "user://ui_shot_save.json"
	GameState.new_game()
	var scene := "garage"
	Customize.save_path = "user://ui_shot_custom.json"
	var paint := RobotPaint.default_paint()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scene="):
			scene = a.trim_prefix("--scene=")
		elif a.begins_with("--scheme="):
			paint = RobotPaint.from_scheme(a.trim_prefix("--scheme="), paint)
		elif a.begins_with("--finish="):
			paint["finish"] = a.trim_prefix("--finish=")
		elif a.begins_with("--emblem="):
			paint["emblem"] = a.trim_prefix("--emblem=")
		elif a.begins_with("--number="):
			paint["number"] = a.trim_prefix("--number=")
		elif a.begins_with("--wear="):
			paint["wear"] = float(a.trim_prefix("--wear="))
		elif a.begins_with("--chassis="):
			GameState.equip_id("chassis", a.trim_prefix("--chassis="))
		elif a.begins_with("--yaw="):
			pass
		elif a.begins_with("--ecol="):
			paint["emblem_color"] = a.trim_prefix("--ecol=")
		elif a == "--veteran":
			GameState.runs = 20
			GameState.extracts = 12
	Customize.set_paint(paint)
	var g: Node
	match scene:
		"deploy":
			g = load("res://scripts/deploy/deploy_world.gd").new()
		"hub":
			g = load("res://scripts/hub/hub.gd").new()
		"none":
			g = Node3D.new()
		_:
			g = load("res://scripts/garage/garage.gd").new()
	add_child(g)
	for i in 3:
		await get_tree().process_frame
	if scene == "deploy" or scene == "hub":
		for i in 90:
			await get_tree().process_frame
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--yaw=") and g.get("bay") != null:
			g.bay.set("_yaw", float(a.trim_prefix("--yaw=")))
			g.bay.set("_idle", -1000.0)
	if "--dronecam" in OS.get_cmdline_user_args():
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_V
		ev.pressed = true
		Input.parse_input_event(ev)
		for i in 40:
			await get_tree().process_frame
	if "--loadouts" in OS.get_cmdline_user_args():
		Customize.save_loadout(0, "Starter brawler")
		Customize.save_loadout(1, "Night raider")
		Customize.save_loadout(2)
		if g.has_method("refresh_all"):
			g.call("refresh_all")
	match shot:
		"pilot":
			var layer := CanvasLayer.new()
			layer.layer = 50
			add_child(layer)
			var w := HubUI.window("CHANGE YOUR LOOK", Vector2(900, 580), HubUI.CYAN)
			layer.add_child(w["root"])
			var cr := PlazaPilotCreator.new()
			cr.setup("")
			(w["body"] as VBoxContainer).add_child(cr)
			cr.draft.merge({"body": 2, "skin": 3, "hair": 2, "hair_color": 7, "facial": 2, "outfit": 3, "jacket": 1, "pants": 4, "accessory": 5, "headset": 1, "visor": 3}, true)
			cr.call("_refresh")
			for i in 30:
				await get_tree().process_frame
		"lineup":
			var vp_root := Node3D.new()
			add_child(vp_root)
			var cam := Camera3D.new()
			cam.position = Vector3(0, 1.3, 6.2)
			cam.fov = 45
			vp_root.add_child(cam)
			cam.current = true
			var l := DirectionalLight3D.new()
			l.rotation_degrees = Vector3(-30, 25, 0)
			vp_root.add_child(l)
			var we := WorldEnvironment.new()
			we.environment = Environment.new()
			we.environment.background_mode = Environment.BG_COLOR
			we.environment.background_color = Color(0.06, 0.07, 0.1)
			we.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			we.environment.ambient_light_color = Color(0.55, 0.57, 0.7)
			vp_root.add_child(we)
			for i in 7:
				var fig := Node3D.new()
				fig.position = Vector3(-3.3 + i * 1.1, 0, 0)
				fig.rotation.y = PI + (0.5 if i % 2 == 0 else -0.5)
				vp_root.add_child(fig)
				var look := PilotModel.random_look(77 + i * 31)
				look["outfit"] = i % PilotModel.OUTFITS.size()
				look["hair"] = (i * 3) % PilotModel.HAIR_STYLES.size()
				look["accessory"] = (i + 1) % PilotModel.ACCESSORIES.size()
				PilotModel.build(fig, look)
			for i in 10:
				await get_tree().process_frame
		"paint":
			g.call("set_mode", "paint")
			await get_tree().process_frame
		"esc":
			# Real key press: exercises the Esc -> pause menu path.
			var ev := InputEventKey.new()
			ev.physical_keycode = KEY_ESCAPE
			ev.keycode = KEY_ESCAPE
			ev.pressed = true
			Input.parse_input_event(ev)
			await get_tree().process_frame
			var up := ev.duplicate()
			up.pressed = false
			Input.parse_input_event(up)
			await get_tree().process_frame
			print("pause menu open after Esc: ", PauseMenu.is_open)
		"pause":
			PauseMenu.open()
		"settings":
			PauseMenu.open_settings(0)
		"settings_graphics":
			PauseMenu.open_settings(1)
		"settings_audio":
			PauseMenu.open_settings(2)
		"settings_controls":
			PauseMenu.open_settings(3)
	for i in 8:
		await get_tree().process_frame
	if "--dump" in OS.get_cmdline_user_args():
		for mi in g.find_children("*", "MeshInstance3D", true, false):
			var m := (mi as MeshInstance3D).material_override as StandardMaterial3D
			if m and mi.get_parent() and String(mi.get_parent().name) in ["chassis", "weapon_l", "weapon_r", "legs"]:
				print(mi.get_parent().name, " px=", (m.albedo_texture.get_image().get_pixel(5,5) if m.albedo_texture else Color.BLACK), " tex=", m.albedo_texture != null, " col=", m.albedo_color, " tri=", m.uv1_triplanar, " metal=", m.metallic, " vis=", mi.visible)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out, " ", img.get_size())
	get_tree().quit()
