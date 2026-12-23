extends "res://tests/visual/rustfield_field_review.gd"
## Isolated M-08 walk-through study. No lights or scene dressing are added.
## Reuse the port's generator, weather, GLTF loader, starter robot and captures.

const DISTRICT_OFFSET := Vector3(-20, 0, -4)


func setup(models_dir: String, hour: float = 15.25) -> bool:
	build_map(hour)
	for mark in info.landmarks:
		if mark.name == "Old Foundry":
			anchor = mark.pos + DISTRICT_OFFSET
			break
	if anchor == Vector3.ZERO:
		push_error("Expected Old Foundry in the review seed")
		return false
	print("Rustfield pump house ", anchor, " at ", weather.hour, " h")
	var shell := load_model(models_dir.path_join("foundry_annex.glb"))
	if shell == null:
		return false
	models = Node3D.new()
	models.name = "PumpHouse"
	models.position = anchor
	add_child(models)
	shell.name = "foundry_annex"
	shell.rotation.y = PI
	models.add_child(shell)
	camera = Camera3D.new()
	camera.far = Settings.draw_distance_m()
	add_child(camera)
	camera.current = true
	robot = Node3D.new()
	robot.name = "StarterRobot"
	add_child(robot)
	chest_height = float(RobotBuilder.build(robot, STARTER, "player").chest_height)
	robot.process_mode = Node.PROCESS_MODE_DISABLED
	robot.position = anchor + Vector3(2.47, 0, -6.68)
	robot.rotation.y = PI
	set_view("hero")
	return true


func set_view(view: String) -> void:
	if view == "pilot":
		super.set_view(view)
		return
	robot.visible = false
	if view == "detail" and "--focus=inside" in OS.get_cmdline_user_args():
		view = "inside"
	match view:
		"hero":
			camera.position = anchor + Vector3(-8.85, 5.92, -16.31)
			camera.look_at(anchor + Vector3(0.0, 2.98, -0.38))
			camera.fov = 35
		"detail":
			camera.position = anchor + Vector3(-0.12, 2.04, -5.69)
			camera.look_at(anchor + Vector3(0.46, 1.98, -0.18))
			camera.fov = 70
		"inside":
			camera.position = anchor + Vector3(-0.91, 1.93, 2.39)
			camera.look_at(anchor + Vector3(1.28, 1.88, -1.86))
			camera.fov = 74
