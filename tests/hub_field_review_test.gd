extends Node
## Run normally to check the real Pilot Bay and camera pairs. Supply --models=
## after -- to also check external GLBs, including skin motion in both clips.

const Review := preload("res://tests/visual/hub_field_review.gd")

var failures := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("  FAIL  ", label)
	else:
		print("  PASS  ", label)


func _ready() -> void:
	GameState.save_path = "user://hub_field_review_test_unused.json"
	_run.call_deferred()


func _run() -> void:
	var models := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--models="):
			models = arg.trim_prefix("--models=")
	var review := Review.new()
	add_child(review)
	if review.stage(models) != OK:
		printerr("Could not load the requested review assets.")
		get_tree().quit(1)
		return
	var bay := review.hub.modules["pilot_bay"] as Review.BAY
	check(bay.frame.robot_root != null and not bay.pods.is_empty() and bay.walkers.size() == 3, "production Pilot Bay, robot, pods and walkers")
	check(not bay.frame.rating_label.visible and bay.frame.plaque.visible, "floating build readout hidden, physical sign intact")
	var clock := bay._t
	await get_tree().process_frame
	await get_tree().process_frame
	check(bay._t == clock and not review.hub.pilot.can_process() and not get_tree().paused, "bay frozen without pausing host")
	for view in Review.VIEWS:
		review.set_view(view)
		review.set_proposed(false)
		var before := review.camera.global_transform
		var fov := review.camera.fov
		check(not review.proposal.is_visible_in_tree() and bay.is_visible_in_tree(), view + " keeps the bay in the original")
		review.set_proposed(true)
		check(review.camera.global_transform == before and review.camera.fov == fov, view + " uses a matched lens and transform")
		check(review.hub.pilot.model_root.visible == (view == "player"), view + " pilot visibility")
		if view in ["hero", "player"]:
			for pos in [Review.TECH_POS, Review.BENCH_POS]:
				check(review.camera.is_position_in_frustum(pos) and review.camera.is_position_in_frustum(pos + Vector3.UP * 1.9), view + " frames " + str(pos))
		if view == "player":
			var pilot := review.hub.pilot
			var player_x := review.camera.unproject_position(pilot.global_position + Vector3.UP).x
			var tech_x := review.camera.unproject_position(Review.TECH_POS + Vector3.UP).x
			check(absf(tech_x - player_x) > get_viewport().get_visible_rect().size.x * 0.075, "pilot leaves the technician visible")
			check(fov == pilot.camera.fov and is_equal_approx(pilot.spring.global_position.distance_to(before.origin), pilot.spring.spring_length), "real pilot lens and follow distance")
	if not models.is_empty():
		_check_exports(review)
	print("Hub field review: %d failure(s)" % failures)
	get_tree().quit(1 if failures else 0)


func _check_exports(review: Review) -> void:
	var footprints: Array[AABB] = []
	for asset in [review.bench, review.tech]:
		var meshes: Array[Node] = asset.find_children("*", "MeshInstance3D", true, false)
		var protected := not meshes.is_empty()
		var bounds := AABB()
		for mesh in meshes:
			protected = protected and mesh.has_meta("no_auto_surface") and mesh.material_override == null
			var box: AABB = mesh.global_transform * mesh.get_aabb()
			bounds = bounds.merge(box) if bounds.has_volume() else box
		footprints.append(bounds)
		check(protected, asset.name + " retains the embedded surfaces")
		check(asset.get_meta("review_asset", "") == ("relay_bench" if asset == review.bench else "shift_tech"), "identified " + asset.name)
		check(absf(bounds.position.y - Review.FLOOR_Y) < 0.01 and bounds.size.y > 1.8, asset.name + " stands on the floor at human scale")
		# Outside the gantry hatch, pilot route, link pods and east wall girders.
		check(bounds.position.x > 38.75 and bounds.end.x < 47.2 and bounds.position.z > 26.375 and bounds.end.z < 33.3, asset.name + " clear of bay traffic")
	check(not footprints[0].intersects(footprints[1]), "technician has room beside the bench")
	var skeletons := review.tech.find_children("*", "Skeleton3D", true, false)
	check(skeletons.size() == 1, "one technician rig")
	if skeletons.size() != 1:
		return
	var bones := skeletons[0] as Skeleton3D
	var hand := bones.find_bone("Hand.R")
	check(hand >= 0, "radio hand present")
	if hand < 0:
		return
	for clip in ["Radio_Check", "Shift_Idle"]:
		check(review.pose(clip, 0.0), clip + " loaded")
		var rest := bones.get_bone_global_pose(hand)
		review.pose(clip, 2.25)
		var held := bones.get_bone_global_pose(hand)
		check(not rest.is_equal_approx(held), clip + " deforms the rig")
		if clip == "Radio_Check":
			check(held.origin.y > rest.origin.y + 0.05, "radio rises to the visor")
		review.pose(clip, 0.0)
		check(rest.is_equal_approx(bones.get_bone_global_pose(hand)), clip + " seeks reproducibly")
