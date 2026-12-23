extends "res://tests/visual/rustfield_field_review.gd"
## Separate, opt-in Old Foundry study. Reuse the existing generation, weather,
## GLTF and capture paths so lighting and camera behavior match the port.

const HALL_OFFSET := Vector3(26.0, 0, 3.50)
const WRECK_POSE := Vector3(-1.98, 0, -0.62)
const SKID_POSE := Vector3(2.78, 0, 1.05)


func setup(models_dir: String, hour: float = 15.25) -> bool:
	build_map(hour)
	for mark in info.landmarks:
		if mark.name == "Old Foundry Hall":
			anchor = mark.pos + HALL_OFFSET
			break
	if anchor == Vector3.ZERO:
		push_error("Old Foundry Hall is missing from the review seed")
		return false
	print("Rustfield Old Foundry service yard ", anchor, " at ", weather.hour, " h")
	models = Node3D.new()
	models.name = "ServiceYard"
	models.position = anchor
	add_child(models)
	var placements := {
		"yard_wreck": Transform3D(Basis(Vector3.UP, deg_to_rad(133)), WRECK_POSE),
		"pipe_skid": Transform3D(Basis(Vector3.UP, deg_to_rad(167)), SKID_POSE),
	}
	for key in placements:
		var model := load_model(models_dir.path_join(key + ".glb"))
		if model == null:
			return false
		model.name = key
		model.transform = placements[key]
		models.add_child(model)
	camera = Camera3D.new()
	camera.far = Settings.draw_distance_m()
	add_child(camera)
	camera.current = true
	robot = Node3D.new()
	robot.name = "StarterRobot"
	add_child(robot)
	chest_height = float(RobotBuilder.build(robot, STARTER, "player").chest_height)
	robot.process_mode = Node.PROCESS_MODE_DISABLED
	robot.position = anchor + Vector3(4.65, 0, -3.96)
	robot.rotation.y = PI
	set_view("hero")
	return true


func set_view(view: String) -> void:
	if view == "pilot":
		super.set_view(view)
		return
	robot.visible = false
	if view == "detail" and "--focus=skid" in OS.get_cmdline_user_args():
		view = "skid"
	match view:
		"hero":
			camera.position = anchor + Vector3(0.68, 2.58, -8.74)
			camera.look_at(anchor + Vector3(0.26, 1.23, -0.46))
			camera.fov = 39
		"detail":
			camera.position = anchor + Vector3(-1.32, 1.962, -6.225)
			camera.look_at(anchor + WRECK_POSE + Vector3(0.47, 1.133, -0.75))
			camera.fov = 38
		"skid":
			camera.position = anchor + SKID_POSE + Vector3(-0.79, 1.92, -4.79)
			camera.look_at(anchor + SKID_POSE + Vector3(0.05, 1.24, 0))
			camera.fov = 40
