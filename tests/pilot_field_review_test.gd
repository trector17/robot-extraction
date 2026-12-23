extends Node
## Always exercise the actual bay comparison. With --models= also check
## imported gestures, walk timing and skinned meshes at each detail level.

const Review := preload("res://tests/visual/pilot_field_review.gd")
const DURATIONS := {"Preflight": 8.0, "At_Rest": 6.0, "Pilot_Walk": 1.0}
var failures := 0


func check(ok: bool, label: String) -> void:
	if ok:
		print("  PASS  ", label)
	else:
		failures += 1
		printerr("  FAIL  ", label)


func _ready() -> void:
	GameState.save_path = "user://pilot_field_review_test_unused.json"
	_run.call_deferred()


func _run() -> void:
	get_window().size = Vector2i(1280, 720)
	await get_tree().process_frame
	var models := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--models="):
			models = arg.trim_prefix("--models=")
	var review := Review.new()
	add_child(review)
	if review.stage(models) != OK:
		printerr("Could not stage the pilot study.")
		get_tree().quit(1)
		return
	var old := review.hub.pilot.model_root
	var bay := review.hub.modules["pilot_bay"] as Review.BAY
	check(not bay.can_process() and not get_tree().paused, "frozen Pilot Bay inside active host")
	check(old.global_position == Review.MARK.origin and -old.global_basis.z == Review.MARK.basis.z, "same player position and facing")
	check(not review.pose("Unknown", 0.0), "unknown clip rejected")
	for view in Review.PILOT_VIEWS:
		review.set_view(view)
		review.set_proposed(false)
		var original := review.camera.global_transform
		var fov := review.camera.fov
		check(old.is_visible_in_tree() and not review.proposal.visible and review.task_lights.is_visible_in_tree(), view + " original avatar")
		review.set_proposed(true)
		check(not old.visible and review.proposal.visible and review.task_lights.is_visible_in_tree(), view + " swap with same lights")
		check(review.camera.global_transform == original and review.camera.fov == fov, view + " fixed framing")
		var low := 0.0 if view == "full" else 1.555
		for height in [low, 1.89]:
			check(review.camera.is_position_in_frustum(Review.MARK.origin + Vector3.UP * height), view + " includes height " + str(height))
	if not models.is_empty():
		check(review.tech.global_transform == Review.MARK, "new avatar exactly on mark")
		for suffix in ["", "_lod1", "_lod2"]:
			_check_export(review, models, suffix)
	print("Pilot field study: %d failure(s)" % failures)
	get_tree().quit(1 if failures else 0)


func _check_export(review: Review, models: String, suffix: String) -> void:
	var pilot := review.tech
	var player := review.animation
	var file := "pilot" + suffix
	if not suffix.is_empty():
		pilot = review._load_model(models.path_join(file + ".glb"))
		if not pilot:
			check(false, file + " missing")
			return
		review.proposal.add_child(pilot)
		pilot.transform = Review.MARK
		player = pilot.find_children("*", "AnimationPlayer", true, false)[0]
		player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var meshes := pilot.find_children("*", "MeshInstance3D", true, false)
	var skeleton := pilot.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	check(pilot.get_meta("review_asset") == file and meshes.size() == 1 and meshes[0].skin != null, file + " LOD identity and skin")
	check(meshes[0].get_meta("no_auto_surface") and meshes[0].material_override == null, file + " preserves authored surfaces")
	check(skeleton.get_bone_count() == 26 and skeleton.find_bone("Radio") == -1, file + " pilot skeleton")
	for clip in DURATIONS:
		var valid := player.has_animation(clip) and is_equal_approx(player.get_animation(clip).length, DURATIONS[clip])
		check(valid, file + " imported " + clip)
		if not valid:
			continue
		player.play(clip)
		player.seek(0.0, true)
		match clip:
			"Preflight":
				var lid := skeleton.find_bone("UpperLid.R")
				var open := skeleton.get_bone_pose_rotation(lid)
				player.seek(21.5 / 24.0, true)
				check(open.angle_to(skeleton.get_bone_pose_rotation(lid)) > 0.36, file + " full blink")
				player.seek(25.0 / 24.0, true)
				check(open.angle_to(skeleton.get_bone_pose_rotation(lid)) < 0.05, file + " eyes open")
			"Pilot_Walk":
				# Account for runtime GLTFDocument resampling at 30 fps.
				for i in 2:
					var boot := skeleton.find_bone("Boot.R" if i == 0 else "Boot.L")
					var start := i * 0.5 + 0.16
					player.seek(start, true)
					var first := skeleton.get_bone_global_pose(boot).origin
					player.seek(start + 0.22, true)
					var second := skeleton.get_bone_global_pose(boot).origin
					check((second + Vector3.BACK * 0.22 * 1.16).distance_to(first) < 0.002, file + " planted foot " + str(i))
	if not suffix.is_empty():
		pilot.free()
	else:
		check(review.pose("Preflight", 8.125) and is_equal_approx(player.current_animation_position, 0.125), "looped pose seek")
