extends "res://tests/visual/hub_field_review.gd"
## In-place avatar study in the real queue for Pilot Bay's public link pods.
## Preserve the bay, player transform, framing and lighting across the swap.

const PILOT_VIEWS := ["full", "medium", "portrait", "profile", "back"]
const MARK := Transform3D(Basis(Vector3.LEFT, Vector3.UP, Vector3.FORWARD), Vector3(32.83, FLOOR_Y, 31.08))


func stage(models: String) -> Error:
	var result := super.stage("")
	if result != OK:
		return result
	var pilot := hub.pilot
	pilot.position = MARK.origin
	pilot.yaw = 0.0
	pilot.model_root.rotation.y = pilot.yaw
	pilot._update_camera()
	_build_task_lights()
	set_view("full")
	set_proposed(false)
	if models.is_empty():
		return OK
	tech = _load_model(models.path_join("pilot.glb"))
	if not tech:
		return ERR_CANT_OPEN
	proposal.add_child(tech)
	tech.transform = MARK
	var players := tech.find_children("*", "AnimationPlayer", true, false)
	if players.size() != 1:
		return ERR_INVALID_DATA
	animation = players[0]
	animation.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	if not pose("Preflight", 0.0):
		return ERR_INVALID_DATA
	set_proposed(true)
	return OK


func set_proposed(enabled: bool) -> void:
	super.set_proposed(enabled)
	hub.pilot.model_root.visible = not enabled


func _build_task_lights() -> void:
	# The warm queue lamp and blue spill from the pods apply equally to both
	# figures. Parent them beside the proposal so the camera toggle is neutral.
	task_lights = Node3D.new()
	task_lights.name = "TaskLighting"
	add_child(task_lights)
	var lamp := SpotLight3D.new()
	task_lights.add_child(lamp)
	lamp.transform = MARK * Hub.view(Vector3(-1.59, 3.28, 2.53), Vector3(0, 1.1, 0.0))
	lamp.light_color = Color("ffd6ad")
	lamp.light_energy = 1.6
	lamp.spot_angle = 41.0
	lamp.spot_range = 7.5
	lamp.light_specular = 0.16
	lamp.shadow_enabled = PostFX.quality() != "low"
	var rim := Hub.light(task_lights, MARK * Vector3(0.94, 2.23, -0.91), Color("93e4ff"), 0.71, 2.9)
	rim.light_specular = 0.23


func set_view(view: String) -> void:
	match view:
		"full", "hero":
			camera.transform = MARK * Hub.view(Vector3(1.07, 1.41, 4.26), Vector3(0.0, 0.96, 0.0))
			camera.fov = 29.0
		"medium":
			camera.transform = MARK * Hub.view(Vector3(-0.79, 1.80, 2.3), Vector3(0.0, 1.28, 0.01))
			camera.fov = 30.0
		"portrait":
			camera.transform = MARK * Hub.view(Vector3(0.44, 1.785, 1.16), Vector3(0.0, 1.659, 0.065))
			camera.fov = 24.0
		"profile":
			camera.transform = MARK * Hub.view(Vector3(1.3, 1.67, 0.28), Vector3(0.0, 1.64, 0.08))
			camera.fov = 24.0
		"back":
			camera.transform = MARK * Hub.view(Vector3(-0.87, 1.67, -2.46), Vector3(0.0, 1.346, 0.0))
			camera.fov = 30.0


func _run() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		if arg.contains("="):
			args[arg.get_slice("=", 0)] = arg.get_slice("=", 1)
	var models := String(args.get("--models", ""))
	var dir := String(args.get("--dir", ""))
	var selection := String(args.get("--view", "all"))
	var variant := String(args.get("--variant", "both"))
	var clip := String(args.get("--clip", "Preflight"))
	var start := float(args.get("--time", 0.0))
	var frames := int(args.get("--frames", 1))
	var fps := float(args.get("--fps", 24.0))
	var lighting := String(args.get("--lighting", "task"))
	if not models.is_absolute_path() or not dir.is_absolute_path() \
			or (selection != "all" and selection not in PILOT_VIEWS) \
			or variant not in ["both", "before", "after"] or lighting not in ["task", "bay"] \
			or frames < 1 or fps <= 0.0:
		push_error("Use absolute --dir= and --models= paths, --view=all|full|medium|portrait|profile|back and positive frames/fps.")
		get_tree().quit(1)
		return
	if stage(models) != OK or not pose(clip, start) or DirAccess.make_dir_recursive_absolute(dir) != OK:
		push_error("Cannot stage pilot. Check models, clip and output folder.")
		get_tree().quit(1)
		return
	task_lights.visible = lighting == "task"
	if DisplayServer.get_name() == "headless":
		print("Pilot staged: ", animation.get_animation_list())
		get_tree().quit()
		return
	for view in PILOT_VIEWS:
		if selection != "all" and selection != view:
			continue
		set_view(view)
		for version in ["before", "after"]:
			if variant != "both" and version != variant:
				continue
			set_proposed(version == "after")
			await RenderingServer.frame_post_draw
			for i in frames:
				pose(clip, start + i / fps)
				await RenderingServer.frame_post_draw
				var suffix := "_%04d" % i if frames > 1 else ""
				var path := dir.path_join("%s_%s%s.png" % [view, version, suffix])
				if get_viewport().get_texture().get_image().save_png(path) != OK:
					push_error("Cannot save %s" % path)
					get_tree().quit(1)
					return
				print("Saved ", path)
	get_tree().quit()
