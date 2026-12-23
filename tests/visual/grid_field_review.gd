extends "res://tests/visual/hub_field_review.gd"
## Separate vignette in the north service aisle. The hand and fork follow
## authored animation, with no per-frame attachments or animation in the post.

const GRID_VIEWS := ["player", "hero", "meter", "walk"]
const CONTACT_TIME := 4.25
const STANCE := Transform3D(Basis(Vector3.BACK, Vector3.UP, Vector3.LEFT), Vector3(39.83, FLOOR_Y, 16.08))
const POST_OFFSET := Vector3(-1.22, 0, 0.055)
const CURRENT_LOOP := Vector3(0.664, 1.32, 0.295)


func stage(models: String) -> Error:
	# The baseline creates the real location, follow camera and review root.
	var result := super.stage("")
	if result != OK:
		return result
	var pilot := hub.pilot
	pilot.position = Vector3(36.82, FLOOR_Y, 18.41)
	pilot.yaw = -1.29
	pilot.model_root.rotation.y = pilot.yaw
	pilot._update_camera()
	if models.is_empty():
		return OK
	for file in ["charge_post.glb", "grid_mechanic.glb"]:
		var model := _load_model(models.path_join(file))
		if not model:
			return ERR_CANT_OPEN
		proposal.add_child(model)
		model.transform = STANCE
		if file == "charge_post.glb":
			bench = model
			bench.transform = STANCE.translated_local(POST_OFFSET)
		else:
			tech = model
	var players := tech.find_children("*", "AnimationPlayer", true, false)
	if players.size() != 1:
		return ERR_INVALID_DATA
	animation = players[0]
	animation.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	if not pose("Grid_Rounds", CONTACT_TIME):
		return ERR_INVALID_DATA
	_build_task_lights()
	return OK


func _build_task_lights() -> void:
	task_lights = Node3D.new()
	task_lights.name = "TaskLighting"
	proposal.add_child(task_lights)
	add_charger_lights(task_lights)


static func add_charger_lights(parent: Node3D) -> void:
	var lamp := SpotLight3D.new()
	parent.add_child(lamp)
	lamp.transform = STANCE * Hub.view(Vector3(1.35, 4.46, 2.15), Vector3(-0.67, 0.7, 0))
	lamp.light_color = Color("ffcf9a")
	lamp.light_energy = 4.2
	lamp.light_specular = 0.19
	lamp.spot_range = 8.2
	lamp.spot_angle = 44.0
	lamp.shadow_enabled = PostFX.quality() != "low"
	var spill := Hub.light(parent, STANCE * Vector3(-0.712, 1.68, 0.60), Color("80dfff"), 0.42, 2.5)
	spill.light_specular = 0.075


func set_view(view: String) -> void:
	hub.pilot.model_root.hide()
	match view:
		"player", "pilot":
			super.set_view("player")
		"hero":
			camera.transform = STANCE * Hub.view(Vector3(1.1, 2.95, 4.16), Vector3(-0.61, 0.996, 0.1))
			camera.fov = 29.7
		"meter":
			camera.transform = STANCE * Hub.view(Vector3(0.03, 2.05, 2.18), Vector3(-0.658, 1.375, 0.239))
			camera.fov = 31.0
		"walk":
			camera.transform = STANCE * Hub.view(Vector3(5.96, 1.48, 2.8), Vector3(-0.412, 1.035, 0.29))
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
	var clip := String(args.get("--clip", "Grid_Rounds"))
	var start := float(args.get("--time", CONTACT_TIME))
	var frames := int(args.get("--frames", 1))
	var fps := float(args.get("--fps", 24.0))
	var lighting := String(args.get("--lighting", "task"))
	if not models.is_absolute_path() or not dir.is_absolute_path() \
			or (selection != "all" and selection not in GRID_VIEWS) \
			or variant not in ["both", "before", "after"] or lighting not in ["task", "bay"] \
			or frames < 1 or fps <= 0.0:
		push_error("Use absolute --dir= and --models= paths, --view=all|player|hero|meter|walk and positive frames/fps.")
		get_tree().quit(1)
		return
	if stage(models) != OK or not pose(clip, start) or DirAccess.make_dir_recursive_absolute(dir) != OK:
		push_error("Cannot stage charge post. Check models, clip and output folder.")
		get_tree().quit(1)
		return
	task_lights.visible = lighting == "task"
	if DisplayServer.get_name() == "headless":
		print("Charge post staged: ", animation.get_animation_list())
		get_tree().quit()
		return
	for view in GRID_VIEWS:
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
