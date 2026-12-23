extends Node
## Exercise the real neighbouring pods even on machines without the Blender exports.

const Review := preload("res://tests/visual/pod_field_review.gd")
var failures := 0


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("  FAIL  ", message)
	else:
		print("  PASS  ", message)


func _ready() -> void:
	GameState.save_path = "user://pod_field_review_test_unused.json"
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
		printerr("Could not stage public pod 05.")
		get_tree().quit(1)
		return
	var bay := review.hub.modules["pilot_bay"] as Review.BAY
	var original := bay.pod(5)
	check(original == review.pod and original.occupied and original.figure != null, "selected occupied pod 05")
	check(not bay.can_process() and not get_tree().paused, "frozen Pilot Bay in active review")
	check(not review.pose("Pilot_Walk", 0.0), "unknown take rejected")
	for view in Review.POD_VIEWS:
		review.set_view(view)
		review.set_proposed(false)
		var camera := review.camera.global_transform
		var fov := review.camera.fov
		check(original.is_visible_in_tree() and not review.proposal.visible, view + " original pod")
		review.set_proposed(true)
		check(not original.visible and review.proposal.visible, view + " single pod swap")
		check(bay.pod(4).is_visible_in_tree() and bay.pod(6).is_visible_in_tree(), view + " neighbours intact")
		check(review.camera.global_transform == camera and review.camera.fov == fov, view + " fixed camera")
		check(review.task_lights.is_visible_in_tree(), view + " fixed lighting")
		var mark := Vector3(0, 1.56, -0.18)
		if view == "controls":
			mark = Vector3(0.353, 0.9714, 0.228)
		elif view == "hinge":
			mark = Vector3(0.25, 1.934, -0.74)
		check(review.camera.is_position_in_frustum(Review.MARK * mark), view + " subject in frame")
	if not models.is_empty():
		var primary := review.animation
		var secondary := review.chair_animation
		for suffix in ["", "_lod1", "_lod2"]:
			if suffix:
				var loaded := true
				for asset in ["seated_pilot", "link_chair"]:
					var model := review._load_model(models.path_join(asset + suffix + ".glb"))
					if not model:
						loaded = false
						break
					var player := review._attach(model)
					if asset == "seated_pilot":
						review.animation = player
					else:
						review.chair_animation = player
				check(loaded, "LOD pair " + suffix)
				if not loaded:
					continue
			_check_take(review, suffix)
		review.animation = primary
		review.chair_animation = secondary
		review.pose(Review.LINK, 4.55)
		await get_tree().process_frame
		check(is_equal_approx(primary.current_animation_position, 4.55) and is_equal_approx(secondary.current_animation_position, 4.55), "no clock drift")
	print("Pod field review: %d failure(s)" % failures)
	get_tree().quit(1 if failures else 0)


func _skeleton(player: AnimationPlayer, file: String, bones: int) -> Skeleton3D:
	var model := player.get_parent() as Node3D
	var skeleton := model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var meshes := model.find_children("*", "MeshInstance3D", true, false)
	check(model.get_meta("review_asset") == file and model.transform == Review.MARK, file + " floor-space identity")
	check(meshes.size() == 1 and meshes[0].skin != null and meshes[0].get_meta("no_auto_surface"), file + " protected skin")
	check(skeleton.get_bone_count() == bones, file + " rig")
	check(player.get_animation_list() == PackedStringArray([Review.LINK]), file + " one authored clip")
	return skeleton


func _joint(skeleton: Skeleton3D, joint: String) -> Vector3:
	var root := Review.MARK.affine_inverse() * skeleton.global_transform
	return root * skeleton.get_bone_global_pose(skeleton.find_bone(joint)).origin


func _check_take(review: Review, suffix: String) -> void:
	var p := review.animation
	var c := review.chair_animation
	var pilot := _skeleton(p, "seated_pilot" + suffix, 27)
	var chair := _skeleton(c, "link_chair" + suffix, 12)
	check(review.pose(Review.LINK, 0.0), "ready")
	var open := _joint(chair, "Sweep")
	var ready := _joint(chair, "Input")
	var fingers := pilot.find_bone("Index.L")
	var finger := pilot.get_bone_pose_rotation(fingers)
	var head := _joint(pilot, "Head")
	check(ready.distance_to(Vector3(0.353, 0.9714, 0.228)) < 0.001, "plunger alignment")
	for frame in [41.0, 162.0]:
		review.pose(Review.LINK, frame / 24.0)
		var cap := _joint(chair, "Input")
		check(absf(ready.y - cap.y - 0.01) < 0.0001, "physical key travel, frame " + str(frame))
		check(finger.angle_to(pilot.get_bone_pose_rotation(fingers)) > 0.11, "finger contact, frame " + str(frame))
	review.pose(Review.LINK, 5.0)
	var optical := _joint(chair, "Sweep")
	check(open.y - optical.y > 0.4 and optical.distance_to(Vector3(0.0, 1.568, -0.318)) < 0.001, "visor docks")
	check(head.z - _joint(pilot, "Head").z > 0.04, "settles into headrest")
	check(_joint(pilot, "Hand.L").distance_to(Vector3(0.365, 1.009, 0.056)) < 0.001, "palm stays put")
	review.pose(Review.LINK, 20.0)
	check(open.distance_to(_joint(chair, "Sweep")) < 0.001 and head.distance_to(_joint(pilot, "Head")) < 0.001, "synchronous loop")
