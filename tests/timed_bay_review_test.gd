extends "res://tests/moving_bay_review_test.gd"
## Use the room collision checks from the original walk, then compare the
## clock-dependent paths against every recorded sweeper and pedestrian.

const Timed := preload("res://tests/visual/timed_bay_review.gd")
const N := Timed.LAST_TICK
const WINDOW := Timed.CHANGE_TICK

var actor: Timed
var people: Array[PackedVector2Array] = []
var lanes: Array[PackedVector2Array] = []
var eyes: Array[PackedVector2Array] = []


func _run() -> void:
	var models := ""
	var exhaustive := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--models="):
			models = arg.trim_prefix("--models=")
		elif arg == "--all-starts":
			exhaustive = true
	actor = Timed.new()
	scene = actor
	add_child(scene)
	check(actor.set_departure(0.0) == ERR_UNCONFIGURED, "cannot seek before setup")
	if actor.stage(models) != OK:
		printerr("Could not stage timed Pilot Bay walk.")
		get_tree().quit(1)
		return
	_prepare_shapes()
	await get_tree().physics_frame
	await get_tree().physics_frame
	space = scene.get_world_3d().direct_space_state
	query.transform = Transform3D(Basis.IDENTITY, Scene.BAY.FRAME_POS + Vector3.UP * 0.9)
	check(not space.intersect_shape(query, 1).is_empty(), "positive control at assembly frame")
	if not models.is_empty():
		for model in [scene.bench, scene.charger]:
			equipment.append(_equipment_bounds(model))
		for member in [scene.mechanic, scene.tech]:
			hips.append(member.find_children("*", "Skeleton3D", true, false)[0])
	_room()
	_lane(0)
	_lane(N)
	_clock()
	_departures(exhaustive)
	check(not scene.bay.can_process() and scene.bay.requests.is_empty(), "room stays offline")
	# Drop the staged room before the headless renderer shuts down.
	hips.clear()
	actor.free()
	await get_tree().process_frame
	print("Timed Pilot Bay: %d failure(s)" % failures)
	get_tree().quit(1 if failures else 0)


func _room() -> void:
	actor.set_departure(0.0)
	check(scene.bay.walkers.size() == 3, "three walkers")
	for i in 4:
		people.append(PackedVector2Array())
	for i in 2 * N + 1:
		scene.seek_traffic(i / float(Timed.HZ))
		people[0].append(_xz(scene.bay.sweeper.global_position))
		for j in scene.bay.walkers.size():
			people[j + 1].append(_xz(scene.bay.walkers[j].root.global_position))


func _lane(start: int) -> void:
	actor.set_departure(start / float(Timed.HZ))
	var steps := PackedVector2Array()
	var camera_path := PackedVector2Array()
	var previous := scene.hub.pilot.global_position
	var level := INF
	var nearest := INF
	var expected := scene.path.get_baked_length() / N
	var frame := scene.camera.get_viewport().get_visible_rect()
	var previous_eye := scene.camera.global_transform
	for i in N + 1:
		scene.seek_route(i / float(Timed.HZ))
		var position := scene.hub.pilot.global_position
		var ground := _xz(position)
		steps.append(ground)
		camera_path.append(_xz(scene.camera.global_position))
		var top := position + Vector3.UP * 1.91
		check(scene.camera.is_position_in_frustum(top), "pilot in shot")
		check(scene.camera.unproject_position(top).y > frame.size.y * 0.08, "headroom above headset")
		var current_eye := scene.camera.global_transform
		check(current_eye.origin.distance_to(previous_eye.origin) < 0.06, "no camera jumps")
		check(current_eye.basis.z.angle_to(previous_eye.basis.z) < deg_to_rad(1.25), "steady camera turn")
		previous_eye = current_eye
		if i:
			check(absf(previous.distance_to(position) - expected) < 0.001, "constant stride")
		query.transform = Transform3D(Basis.IDENTITY, previous + capsule_offset)
		query.motion = position - previous
		check(space.intersect_shape(query, 1).is_empty() and space.cast_motion(query)[0] >= 1.0, "pilot capsule clear")
		previous = position
		for box in barriers:
			level = minf(level, _gap(ground, box))
		for box in equipment:
			level = minf(level, _gap(ground, box))
		for member in hips:
			var hip := member.global_transform * member.get_bone_global_pose(member.find_bone("Hips"))
			nearest = minf(nearest, ground.distance_to(_xz(hip.origin)) - 2.0 * HUMAN)
	check(level > 0.25 and (hips.is_empty() or nearest > 0.25), "walls, equipment and crew clear")
	print("Lane ", lanes.size(), " path ", scene.path.get_baked_length(), " m, static gap ", level, " m")
	lanes.append(steps)
	eyes.append(camera_path)


func _clock() -> void:
	for invalid in [-1.0, 14.01, INF, NAN]:
		check(actor.set_departure(invalid) == ERR_INVALID_PARAMETER, "reject unsupported departure")
	check(actor.departure_tick == N, "bad departures keep the current take")
	check(lanes[0][0].is_equal_approx(lanes[1][0]) and lanes[0][-1].is_equal_approx(lanes[1][-1]), "common marks")
	for tick in [0, WINDOW - 1, WINDOW, 600, N]:
		var lane := 0 if tick < WINDOW else 1
		check(actor.set_departure(tick / float(Timed.HZ)) == OK, "departure accepted")
		for i in [0, N, N / 2, 30]:
			scene.seek_route(i / float(Timed.HZ))
			check(_xz(scene.hub.pilot.global_position).is_equal_approx(lanes[lane][i]), "right lane")
			check(_xz(scene.bay.sweeper.global_position).is_equal_approx(people[0][tick + i]), "brush on room clock")
			check(is_equal_approx(scene.bay._t, (tick + i) / float(Timed.HZ)), "absolute room time")
		var camera := scene.camera.transform
		if not actor.pilots.is_empty():
			var walker := actor.pilots[0].global_transform
			var clock := actor.players[0].current_animation_position
			scene.seek_route(8.2)
			scene.seek_route(0.5)
			check(actor.pilots[0].global_transform == walker and is_equal_approx(actor.players[0].current_animation_position, clock), "attached walker's pose rewinds")
		scene.seek_route(4.0, false)
		check(camera == scene.camera.transform, "free camera retained")


func _gap_at_start(tick: int, lane: int) -> Vector3:
	var body := lanes[lane]
	var camera_path := eyes[lane]
	var brush := INF
	var walker := INF
	var sight := INF
	for who in people.size():
		var track := people[who]
		var offset := track[tick] - body[0]
		var gap := offset.length_squared()
		for i in N + 1:
			var p := track[tick + i]
			var next := p - body[i]
			if i:
				# The relative motion over one tick is a segment. Test its
				# closest point to the origin, including between samples.
				var closest := Geometry2D.get_closest_point_to_segment(Vector2.ZERO, offset, next)
				gap = minf(gap, closest.length_squared())
			if who:
				var on_ray := Geometry2D.get_closest_point_to_segment(p, camera_path[i], body[i])
				sight = minf(sight, on_ray.distance_squared_to(p))
			offset = next
		if who:
			walker = minf(walker, sqrt(gap) - 2 * HUMAN)
		else:
			brush = sqrt(gap) - HUMAN - BRUSHES
	return Vector3(brush, walker, sqrt(sight) - HUMAN)


func _departures(exhaustive: bool) -> void:
	var chosen := PackedInt32Array([0, 120, 240, WINDOW - 1, WINDOW, 510, 600, 720, N])
	var minimum := Vector3(INF, INF, INF)
	var count := 0
	for tick in N + 1:
		if not exhaustive and tick not in chosen:
			continue
		var gap := _gap_at_start(tick, 0 if tick < WINDOW else 1)
		minimum = minimum.min(gap)
		count += 1
	print("Departures ", count, " minimum brush / pedestrian / sightline margins in metres ", minimum)
	check(minimum.is_finite() and minimum[minimum.min_axis_index()] > 0.20, "traffic and sightline margins")
	check(_gap_at_start(600, 0).y < 0.0, "west lane would meet a pedestrian on the late crossing")
