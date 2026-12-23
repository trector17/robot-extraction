extends Node3D
## Opt-in check using both real rigs, their distance levels and generated port.

const Stage := preload("res://tests/visual/lift_field_review.gd")
const PAIRS := [["yard_lift_rig", "salvage_pallet_rig"],
	["yard_lift_rig_lod1", "salvage_pallet_rig_lod1"],
	["yard_lift_rig_lod2", "salvage_pallet_rig_lod2"]]
const TIMES := [0.0, 0.4, 0.65, 0.9, 1.375, 2.3, 4.0, 5.45, 7.425, 9.05, 9.3, 9.55, 10.0, 14.0, 0.0]
var checks := 0
var failures := 0
var samples := 0


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var folder := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--models="):
			folder = arg.trim_prefix("--models=")
	if not folder.is_absolute_path():
		push_error("Use --models=/absolute/path/to/complete/port/export")
		get_tree().quit(1)
		return
	var stage := Stage.new()
	add_child(stage)
	if not stage.setup(folder):
		get_tree().quit(1)
		return
	await get_tree().physics_frame
	await get_tree().physics_frame
	# The fully swept lift and its load sit below the parked spreader.
	var volume := BoxShape3D.new()
	volume.size = Vector3(1.80, 3.20, 4.98)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = volume
	query.transform = stage.lift.global_transform.translated_local(Vector3.UP * 1.64)
	query.collision_mask = Robot.MOVE_MASK
	_check(get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty(), "Swept height clear")
	_check(stage.models.find_children("*", "CollisionObject3D", true, false).is_empty(), "No collision")
	_check(stage.models.get_node_or_null("yard_lift") == null, "Static lift removed")
	_check(stage.models.get_node_or_null("salvage_pallet") == null, "Static pallet removed")
	_check(stage.heap.is_inside_tree() and stage.weeds.is_inside_tree(), "Port dressing retained")
	_check(stage.models.has_node("freight"), "Freight retained")
	_check(stage.lift.to_local(stage.pallet.global_position).distance_to(Vector3.BACK * 1.8) < 0.0001, "Fork spacing")
	_check(stage.animation.get_animation(Stage.CLIP).length == 10.0, "Stage clock")
	_check(not stage.pose("invalid", 3.0), "Reject unknown clips")
	_check(not stage.pose(Stage.CLIP, NAN), "Reject non-finite times")
	for view in ["hero", "pilot", "detail", "mast", "forks"]:
		stage.set_view(view)
		_check(stage.robot.visible == (view == "pilot"), "Starter visibility " + view)
		var framing := stage.camera.global_transform
		stage.set_proposed(false)
		_check(not stage.lift.is_visible_in_tree() and not stage.pallet.is_visible_in_tree(), "Both rigs hidden")
		stage.set_proposed(true)
		_check(framing == stage.camera.global_transform, "Matched cameras")
		var points := [Vector3(0, 2.30, 0.64), Vector3(0, 3.18, 0.64)]
		if view == "forks":
			points.clear()
		if view != "mast":
			for x in [-0.409, 0.409]:
				points.append(Vector3(x, 0.15, 2.0))
				points.append(Vector3(x, 1.29, 2.0))
		for p in points:
			_check(stage.camera.is_position_in_frustum(stage.lift.to_global(p)), view + " shows " + str(p))
	var reference := []
	for level in PAIRS.size():
		var pair := [stage.lift, stage.pallet]
		if level > 0:
			for i in 2:
				pair[i] = Stage.load_model(folder.path_join(PAIRS[level][i] + ".glb"))
				if pair[i] == null:
					get_tree().quit(1)
					return
				add_child(pair[i])
		var players := []
		var skeletons := []
		for i in 2:
			var root: Node3D = pair[i]
			_check(root.get_meta("review_asset") == PAIRS[level][i], "Distance asset metadata")
			var meshes := root.find_children("*", "MeshInstance3D", true, false)
			_check(meshes.size() == 1 and meshes[0].skin != null and meshes[0].has_meta("no_auto_surface"), "One bound mesh")
			var skels := root.find_children("*", "Skeleton3D", true, false)
			var player := Stage.player_for(root)
			_check(skels.size() == 1 and player != null, "Single skeleton and clock")
			if skels.size() != 1 or player == null:
				get_tree().quit(1)
				return
			players.append(player)
			skeletons.append(skels.front())
		_motion(stage, level, players, skeletons, reference)
		if level:
			for item in pair:
				item.free()
	_check(samples == PAIRS.size() * TIMES.size(), "All three levels sampled")
	print("Lift field study ", checks, " checks, ", failures, " failures")
	get_tree().quit(1 if failures else 0)


func _bone(skel: Skeleton3D, key: String) -> Transform3D:
	var idx := skel.find_bone(key)
	_check(idx >= 0, "Bone " + key)
	return skel.get_bone_global_pose(idx)


func _motion(stage: Stage, level: int, players: Array, skeletons: Array, reference: Array) -> void:
	var initial := {}
	for i in TIMES.size():
		var time: float = TIMES[i]
		var t := fposmod(time, Stage.DURATION)
		if level == 0:
			_check(stage.pose(Stage.CLIP, time), "Pose request")
		else:
			for player in players:
				player.play(Stage.CLIP)
				player.seek(t, true)
		for player in players:
			_check(absf(player.current_animation_position - t) < 0.0001, "Clocks in sync")
		var sample := {}
		for key in ["Truck", "Rams", "Sheaves", "Carriage", "Pitch_08", "Load"]:
			var bone := _bone(skeletons[1 if key == "Load" else 0], key)
			if i == 0:
				initial[key] = bone
			sample[key] = bone.origin - initial[key].origin
			if level:
				_check(sample[key].distance_to(reference[i][key]) < 0.0002, "Matching LOD motion " + key)
		if level == 0:
			reference.append(sample)
		var carriage: Vector3 = sample.Carriage
		var load: Vector3 = sample.Load
		_check(sample.Truck.length() < 0.0001 and absf(load.x) + absf(load.z) < 0.0001, "Truck stationary")
		_check((sample.Rams * 2 - carriage).length() < 0.0002, "Twin-cylinder stroke")
		_check((sample.Sheaves - sample.Rams).length() < 0.0002, "Travelling sheave")
		_check(load.y >= -0.0001 and load.y <= 1.1401, "Load travel")
		if t >= 0.9 and t <= 9.05:
			_check((carriage - load - Vector3.UP * 0.026).length() < 0.0002, "Fork contact")
		else:
			_check(absf(load.y) < 0.0001, "Load rests while blades take up or release")
		if t >= 4.0 and t <= 5.45:
			_check(absf(load.y - 1.14) < 0.0002, "Full height")
			_check(absf(sample.Pitch_08.z + 0.264) < 0.0002, "Roller crossed the crown")
		samples += 1
