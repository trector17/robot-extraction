extends Node3D
## Compare the same step at two angles alongside a Plaza carrier.
## tests/visual/pilot_motion_shots.tscn -- --out=/tmp/pilots.png --phase=1.45


func _ready() -> void:
	var out := "/tmp/pilots.png"
	var phase := 1.45
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out = arg.trim_prefix("--out=")
		if arg.begins_with("--phase="):
			phase = float(arg.trim_prefix("--phase="))
	var crowd := PlazaCrowd.new()
	add_child(crowd)
	crowd.set_process(false)
	for i in 3:
		var w := PlazaCrowd.Walker.new()
		w.node = Node3D.new()
		crowd.add_child(w.node)
		w.node.position.x = (1 - i) * 1.22
		w.node.rotation.y = [1.05, -0.45, -1.3][i]
		w.parts = PilotModel.build(w.node, PilotModel.look_from_profile({
			"body": i, "skin": i + 1, "jacket": [2, 0, 4][i], "hair": [7, 0, 4][i],
			"outfit": [1, 3, 0][i], "headset": [1, 0, 1][i], "accessory": [0, 0, 1][i],
		}))
		w.anim_t = (phase + (PI if i > 0 else 0.0)) / PilotModel.WALK_RATE
		if i == 0:
			crowd._attach_carry(w, "ramen")
		crowd._pose_walker(w, 1.0)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color("25303c")
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color("a0bed6")
	world.environment.ambient_light_energy = 0.65
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, 145, 0)
	sun.light_energy = 1.7
	sun.shadow_enabled = true
	add_child(sun)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-28, -35, 0)
	rim.light_color = Color("90d5ff")
	add_child(rim)
	RobotBuilder.add_box(self, Vector3(9, 0.08, 5), Vector3(0, -0.04, 0), Color("424950"))
	var cam := Camera3D.new()
	cam.fov = 31
	add_child(cam)
	cam.position = Vector3(0, 1.38, -4.2)
	cam.look_at(Vector3(0, 0.95, 0))
	cam.make_current()
	if DisplayServer.get_name() == "headless":
		get_tree().quit()
		return
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var err := get_viewport().get_texture().get_image().save_png(out)
	print("Saved ", out, " (", error_string(err), ")")
	get_tree().quit(err)
