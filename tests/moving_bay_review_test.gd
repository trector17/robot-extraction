extends Node
## Report measured floor clearances for one Pilot Bay walk and a later
## crossing with a moving sweeper. GLBs stay outside the game project.

const Scene := preload("res://tests/visual/moving_bay_review.gd")
const HUMAN := 0.45
const BRUSHES := 0.82

var scene: Scene
var failures := 0
var equipment: Array[AABB] = []
var hips: Array[Skeleton3D] = []
var barriers: Array[AABB] = []
var query := PhysicsShapeQueryParameters3D.new()
var capsule_offset := Vector3.ZERO
var space: PhysicsDirectSpaceState3D


func _ready() -> void:
	GameState.save_path = "user://moving_bay_review_test_unused.json"
	get_window().size = Vector2i(1280, 720)
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func _run() -> void:
	var models := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--models="):
			models = arg.trim_prefix("--models=")
	scene = Scene.new()
	add_child(scene)
	if scene.stage(models) != OK:
		printerr("Could not stage Pilot Bay traffic.")
		get_tree().quit(1)
		return
	_prepare_shapes()
	await get_tree().physics_frame
	await get_tree().physics_frame
	space = scene.get_world_3d().direct_space_state
	# Positive control. Disabled review nodes normally drop their bodies
	# from physics, so passing an empty-space query would be misleading.
	query.transform = Transform3D(Basis.IDENTITY, Scene.BAY.FRAME_POS + Vector3.UP * 0.9)
	check(not space.intersect_shape(query, 1).is_empty(), "assembly frame blocker present")
	check(not scene.hub.pilot.can_process() and not scene.bay.can_process(), "gameplay remains stopped")
	if not models.is_empty():
		for model in [scene.bench, scene.charger]:
			var bounds := _equipment_bounds(model)
			check(bounds.has_volume(), "external equipment footprint")
			equipment.append(bounds)
		for actor in [scene.mechanic, scene.tech]:
			hips.append(actor.find_children("*", "Skeleton3D", true, false)[0])
		check(scene.walk.current_animation == "Pilot_Walk" and scene.animation.current_animation == "Radio_Check" and scene.service.current_animation == "Grid_Rounds", "existing performer roles")
	_test_clock()
	var still := _measure("frozen")
	var moving := _measure("moving")
	var crossing := _measure("moving", true)
	var passing := _measure("pass")
	check(still.walker != moving.walker, "pedestrian traffic changes nearest approach")
	check(crossing.sweeper < 0.0, "later crossing obstructs the original lane")
	check(passing.sweeper > 0.0, "later walk clears the sweeper")
	print("Moving Pilot Bay: %d failure(s)" % failures)
	get_tree().quit(1 if failures else 0)


func _prepare_shapes() -> void:
	var pilot := scene.hub.pilot
	var shape := pilot.find_children("*", "CollisionShape3D", true, false)[0] as CollisionShape3D
	query.shape = shape.shape
	capsule_offset = shape.position
	query.collision_mask = pilot.collision_mask
	query.collide_with_areas = false
	# Register only the room's static bodies. Leave the mover and every
	# controller disabled so the test cannot run the actual game.
	for node in scene.hub.find_children("*", "StaticBody3D", true, false):
		var body := node as StaticBody3D
		if not (body.collision_layer & query.collision_mask):
			continue
		body.process_mode = Node.PROCESS_MODE_ALWAYS
		for child in body.get_children():
			var cs := child as CollisionShape3D
			if not cs or cs.disabled or not cs.shape is BoxShape3D:
				continue
			var size := (cs.shape as BoxShape3D).size
			var box := cs.global_transform * AABB(-size / 2.0, size)
			if box.end.y > Scene.FLOOR_Y and box.position.y < Scene.FLOOR_Y + 1.8:
				barriers.append(box)
	check(not barriers.is_empty(), "solid room geometry")


func _equipment_bounds(model: Node3D) -> AABB:
	var box := AABB()
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		var world := mesh.global_transform * mesh.get_aabb()
		box = box.merge(world) if box.has_volume() else world
	return box


func _state() -> Array:
	var result := [scene.camera.transform, scene.hub.pilot.transform, scene.bay._beacon_mat.emission_energy_multiplier]
	for part in scene._parts:
		result.append(part.transform)
	if scene.visitor:
		for player in [scene.walk, scene.animation, scene.service]:
			result.append(player.current_animation_position)
	return result


func _test_clock() -> void:
	check(scene.bay.walkers.size() == 3 and scene.bay.sweeper != null, "real room controllers")
	check(scene.bay.find_children("*Bubble", "", true, false).is_empty(), "speech tween omitted")
	scene.seek_route(5.375)
	var middle := _state()
	scene.seek_route(1.0)
	check(middle != _state(), "room advances")
	scene.seek_route(5.375)
	check(_state() == middle, "subframe rewind matches the entire cast")
	scene.seek_route(0.0)
	for i in scene.bay.walkers.size():
		var root: Node3D = scene.bay.walkers[i].root
		check(root.position.is_equal_approx(Scene.BAY.WAYPOINTS[i * 3]), "original waypoint %d" % i)
	scene.seek_route(2.5)
	var walker := scene.bay.walkers[1].root as Node3D
	check(absf(walker.position.z - (27.0 - 1.5 * 1.3)) < 0.03, "one second wait then 1.3 m/s")
	check(scene.bay.sweeper.position.x > Scene.BAY.SWEEP_LOOP[0].x + 0.9, "sweeper off its mark")
	var camera := scene.camera.transform
	scene.seek_route(6.0, false)
	check(camera == scene.camera.transform, "retains manual camera")
	check(scene.bay.requests.is_empty(), "no link events")
	for mode in Scene.MODES:
		scene.set_traffic(mode)
		for view in Scene.SHOTS:
			scene.set_view(view)
			var head := scene.hub.pilot.global_position + Vector3.UP * 1.55
			check(scene.camera.is_position_in_frustum(head), mode + " " + view + " view")
			if mode == "pass" and view == "aisle":
				var feet := scene.camera.unproject_position(scene.hub.pilot.global_position)
				var screen := scene.camera.get_viewport().get_visible_rect()
				check(feet.y < screen.end.y - screen.size.y * 0.10, "aisle leaves space below boots")
				var pedestrian := scene.bay.walkers[0].root as Node3D
				check(scene.camera.is_position_in_frustum(pedestrian.global_position + Vector3.UP * 1.55), "aisle frames passing walker")
				check(scene.camera.is_position_in_frustum(scene.bay.sweeper.global_position + Vector3.UP * 0.45), "aisle frames sweeper")
			if mode == "pass" and view in ["grid", "follow"]:
				scene.seek_route(1.0)
				check(scene.camera.is_position_in_frustum(scene.bay.sweeper.global_position + Vector3.UP * 0.45), view + " sweeper in frame")
				check(scene.camera.is_position_in_frustum(Scene.Grid.STANCE.origin + Vector3.UP * 1.6), view + " mechanic in frame")
	scene.set_view("follow")


func _xz(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


func _gap(p: Vector2, box: AABB) -> float:
	return p.distance_to(p.clamp(_xz(box.position), _xz(box.end))) - HUMAN


func _measure(mode: String, unaltered_crossing := false) -> Dictionary:
	scene.set_traffic(mode)
	var label := "crossing without pass" if unaltered_crossing else mode
	var least := {"walker": INF, "sweeper": INF, "walls": INF, "camera": INF}
	var first_hit := -1.0
	var nearest := Vector2.ZERO
	var in_frame := PackedInt32Array()
	var previous_traffic: Array[Vector2] = []
	var previous := scene.at_time(0.0).origin
	var stride := scene.path.get_baked_length() / (Scene.DURATION * Scene.HZ)
	if scene.visitor:
		least["crew"] = INF
		least["equipment"] = INF
		least["traffic_to_station"] = INF
	for i in int(Scene.DURATION * Scene.HZ) + 1:
		var t := i / float(Scene.HZ)
		scene.seek_route(t)
		if unaltered_crossing:
			# Counterfactual. Keep the same later traffic as "pass" but
			# walk the original curve to demonstrate why it needs a detour.
			scene.seek_traffic(t + Scene.CROSSING)
		var p := scene.hub.pilot.global_position
		var ground := _xz(p)
		if i:
			check(absf(previous.distance_to(p) - stride) < 0.001, label + " steady gait")
		query.transform = Transform3D(Basis.IDENTITY, previous + capsule_offset)
		query.motion = p - previous
		if first_hit < 0 and (not space.intersect_shape(query, 1).is_empty() or space.cast_motion(query)[0] < 1.0):
			first_hit = t
		previous = p
		for box in barriers:
			least.walls = minf(least.walls, _gap(ground, box))
		var traffic: Array[Vector2] = []
		var eye := _xz(scene.camera.global_position)
		var walking := false
		for item in scene.bay.walkers:
			var center := _xz(item.root.global_position)
			if i and center.distance_to(previous_traffic[traffic.size()]) > 0.01:
				if scene.camera.is_position_in_frustum(item.root.global_position + Vector3.UP * 1.5):
					walking = true
			traffic.append(center)
			var gap := ground.distance_to(center) - 2.0 * HUMAN
			if gap < least.walker:
				nearest.x = t
				least.walker = gap
			var sight := Geometry2D.get_closest_point_to_segment(center, eye, ground)
			least.camera = minf(least.camera, sight.distance_to(center) - HUMAN)
		previous_traffic = traffic
		if walking:
			in_frame.append(i)
		var sweeper := _xz(scene.bay.sweeper.global_position)
		var sweep_gap := ground.distance_to(sweeper) - HUMAN - BRUSHES
		if sweep_gap < least.sweeper:
			nearest.y = t
			least.sweeper = sweep_gap
		for actor in hips:
			var hip := actor.global_transform * actor.get_bone_global_pose(actor.find_bone("Hips"))
			var crew := _xz(hip.origin)
			least.crew = minf(least.crew, ground.distance_to(crew) - 2.0 * HUMAN)
			for center in traffic:
				least.traffic_to_station = minf(least.traffic_to_station, center.distance_to(crew) - 2.0 * HUMAN)
			least.traffic_to_station = minf(least.traffic_to_station, sweeper.distance_to(crew) - HUMAN - BRUSHES)
		for box in equipment:
			least.equipment = minf(least.equipment, _gap(ground, box))
			for center in traffic:
				least.traffic_to_station = minf(least.traffic_to_station, _gap(center, box))
			least.traffic_to_station = minf(least.traffic_to_station, _gap(sweeper, box) + HUMAN - BRUSHES)
	check(first_hit < 0, "%s static collision at %.3f" % [label, first_hit])
	print(label, " length ", scene.path.get_baked_length(), " m, minimum gaps ", least, ", nearest walker / sweeper at ", nearest, " s")
	if not unaltered_crossing:
		for key in least:
			check(is_finite(least[key]) and least[key] > 0.0, label + " positive clearance to " + key)
		check(in_frame.is_empty() == (mode == "frozen"), label + " moving bystander enters follow shot")
		if not in_frame.is_empty():
			print("Moving pedestrian in frustum for %.2f s total, first seen at %.2f s" % [
				in_frame.size() / float(Scene.HZ), in_frame[0] / float(Scene.HZ)])
	return least
