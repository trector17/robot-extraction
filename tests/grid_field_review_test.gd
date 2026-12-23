extends Node
## Use --models=/absolute/export/directory to exercise the actual imported
## skeleton at each authored distance. Baseline checks require no asset files.

const Review := preload("res://tests/visual/grid_field_review.gd")
const TIP := Vector3(-0.316, 1.117, 0.156)
const GRIP := Vector3(-0.316, 0.938, 0.156)
const HOLDER := Vector3(-0.193, 1.018, 0.161)
var failures := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("  FAIL  ", label)
	else:
		print("  PASS  ", label)


func _ready() -> void:
	GameState.save_path = "user://grid_field_review_test_unused.json"
	_run.call_deferred()


func _run() -> void:
	# Match the review captures. Headless Godot defaults to a square viewport.
	get_window().size = Vector2i(1280, 720)
	await get_tree().process_frame
	var models := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--models="):
			models = arg.trim_prefix("--models=")
	var review := Review.new()
	add_child(review)
	if review.stage(models) != OK:
		printerr("Could not stage the north aisle review.")
		get_tree().quit(1)
		return
	var loop := Review.STANCE * (Review.POST_OFFSET + Review.CURRENT_LOOP)
	var bay := review.hub.modules["pilot_bay"] as Review.BAY
	check(not bay.can_process() and not get_tree().paused, "frozen Pilot Bay in active host")
	for view in Review.GRID_VIEWS:
		review.set_view(view)
		review.set_proposed(false)
		var original := review.camera.global_transform
		var fov := review.camera.fov
		review.set_proposed(true)
		check(review.camera.global_transform == original and review.camera.fov == fov, view + " camera match")
		check(review.camera.is_position_in_frustum(loop), view + " visible test loop")
		if view == "walk":
			for distance in [-2.3, 2.55]:
				var ground := Review.STANCE * Vector3(0, 0, distance)
				check(review.camera.is_position_in_frustum(ground) and review.camera.is_position_in_frustum(ground + Vector3.UP * 1.9), "walk frames route at " + str(distance))
				check(ground.z > 14.9 and ground.z < 17.1 and ground.x > 33.5, "aisle clear of crates, counter and assembly stripe")
	if not models.is_empty():
		review.set_proposed(false)
		check(not review.task_lights.is_visible_in_tree() and bay.is_visible_in_tree(), "original bay without task lighting")
		review.set_proposed(true)
		for suffix in ["", "_lod1", "_lod2"]:
			_check_pair(review, models, suffix)
	print("Grid field review: %d failure(s)" % failures)
	get_tree().quit(1 if failures else 0)


func _joint(skeleton: Skeleton3D, name: String) -> Transform3D:
	var bone := skeleton.find_bone(name)
	return skeleton.global_transform * skeleton.get_bone_global_pose(bone) * skeleton.get_bone_global_rest(bone).affine_inverse()


func _check_pair(review: Review, models: String, suffix: String) -> void:
	var worker := review.tech
	var cabinet := review.bench
	var player := review.animation
	if suffix != "":
		worker = review._load_model(models.path_join("grid_mechanic" + suffix + ".glb"))
		cabinet = review._load_model(models.path_join("charge_post" + suffix + ".glb"))
		if not worker or not cabinet:
			check(false, suffix + " missing export")
			if worker:
				worker.free()
			if cabinet:
				cabinet.free()
			return
		review.proposal.add_child(worker)
		review.proposal.add_child(cabinet)
		worker.transform = review.tech.transform
		cabinet.transform = review.bench.transform
		player = worker.find_children("*", "AnimationPlayer", true, false)[0]
		player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var skeleton := worker.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var target := cabinet.to_global(Review.CURRENT_LOOP)
	var level := "ASSET" if suffix == "" else suffix
	var intact := true
	for asset in [worker, cabinet]:
		for mesh in asset.find_children("*", "MeshInstance3D", true, false):
			intact = intact and mesh.has_meta("no_auto_surface") and mesh.material_override == null
	check(intact, level + " original GLB surfaces")
	for action in ["Grid_Rounds", "Line_Walk", "Off_Duty"]:
		check(player.has_animation(action), level + " imported " + action)
		if not player.has_animation(action):
			continue
		player.play(action)
		player.seek(0, true)
		var waist := _joint(skeleton, "Hips") * HOLDER
		check((_joint(skeleton, "Meter") * GRIP).distance_to(waist) < 0.001, level + " stowed in " + action)
		if action != "Grid_Rounds":
			continue
		for frame in [98, 110, 130]:
			player.seek(frame / 24.0, true)
			var meter := _joint(skeleton, "Meter")
			# Runtime GLTFDocument resamples at 30 fps. Two millimetres is well
			# inside the 15.5 mm clearance on each side of the insulated cable.
			check((meter * TIP).distance_to(target) < 0.002, level + " test loop contact at " + str(frame))
			check((meter * GRIP).distance_to(_joint(skeleton, "Hand.R") * GRIP) < 0.001, level + " grip remains registered")
		player.seek(9.0, true)
		var end := _joint(skeleton, "Hips") * HOLDER
		check(waist.x - end.x > 4 and (_joint(skeleton, "Meter") * GRIP).distance_to(end) < 0.001, level + " traversed aisle and stowed meter")
	if suffix != "":
		worker.free()
		cabinet.free()
