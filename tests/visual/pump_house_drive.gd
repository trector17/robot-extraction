extends Node
## A player movement and lens test in the optional M-08 study, seed 20417.
## Never adds a collider to a gameplay scene. See PUMP_DRIVE.md.

const Room := preload("res://tests/visual/annex_field_review.gd")
const Lens := preload("res://scripts/input/pilot_camera.gd")
const Chase := preload("res://tests/visual/pump_house_chase.gd")
const RATE := 60
const TICKS := 480
const LINE := -0.2
const ENTRY := -9.75
const EXIT := 7.25
const PACE := 3.15

# Use the game's wheels, legs, gravity, spring, optics, bob and arm aiming.
# Use scripted input and an optional authored camera track. No mouse capture, combat, loot or pilot inventory.
class Driver extends PlayerRobot:
	var chase: Chase
	var centre := Vector3.ZERO
	var tick := -30
	var direction := 1.0
	var destination := 0.0
	var change_view := false
	var frame_hook: Callable

	func _ready() -> void:
		set_process_input(false)
		set_process_unhandled_input(false)
		loco_type = String(parts.legs.data.type)
		loco = _locomotion()
		pilot_cam = chase if chase else PilotCameraScript.new()
		add_child(pilot_cam)
		pilot_cam.setup(self)
		camera = pilot_cam.camera
		camera.current = true
		if chase:
			chase.prepare(centre, direction)
			pitch = chase.track()
		_update_camera_rig(0.0)

	func _physics_process(delta: float) -> void:
		if tick > TICKS:
			return
		# Record before the next command, after the previous physics step.
		if tick >= 0:
			frame_hook.call(tick)
		if tick == TICKS:
			tick += 1
			return
		var t := float(tick) / RATE
		if change_view:
			if tick == 96:
				pilot_cam.set_drone_view(false)
			pitch = deg_to_rad(lerpf(-13, -2.5, smoothstep(1.36, 2.12, t)))
		var remaining := direction * (destination - position.z)
		var speed := minf(PACE * smoothstep(0.3, 1.05, t), maxf(remaining * 2.25, 0.0))
		var local := Basis(Vector3.UP, -yaw) * Vector3(0, 0, speed * direction)
		var strafe := float(loco.get("strafe_mult", 1.0))
		var stick := Vector2(local.x / strafe, local.z).limit_length(move_speed()) / move_speed()
		robot_tick(delta)
		_move(delta, stick, false)
		if chase:
			pitch = chase.track()
		_update_camera_rig(delta)
		_aim_arms(delta, get_aim_point())
		tick += 1


var room: Room
var collision: StaticBody3D
var profile := ""
var pilot: Driver
var contact := SphereShape3D.new()
var current: Dictionary
var cases := []
var prior := Vector3.ZERO
var failures := 0


func _ready() -> void:
	_run.call_deferred()


func _check(valid: bool, problem: String) -> void:
	if not valid:
		failures += 1
		printerr(problem)


func _shape(shape: Shape3D) -> void:
	var part := CollisionShape3D.new()
	part.shape = shape
	collision.add_child(part)


func _install(mode: String) -> void:
	profile = mode
	if collision:
		collision.free()
	collision = StaticBody3D.new()
	collision.collision_layer = 1
	collision.collision_mask = 0
	collision.position = room.anchor
	room.add_child(collision)
	if profile == "empty":
		return
	var faces := PackedVector3Array()
	for mesh: MeshInstance3D in room.models.find_children("*", "MeshInstance3D", true, false):
		var local := collision.global_transform.affine_inverse() * mesh.global_transform
		faces.append_array(local * mesh.mesh.get_faces())
	_check(not faces.is_empty(), "Expected the full-detail M-08 room")
	if profile == "ramp":
		# Replace the drive strip's tread bars and panel seams with one
		# convex slab. Its sloped ends meet grade at local Z ±4.206 m.
		var shell := PackedVector3Array()
		for i in range(0, faces.size(), 3):
			if maxf(faces[i].y, maxf(faces[i + 1].y, faces[i + 2].y)) >= 0.245:
				shell.append(faces[i])
				shell.append(faces[i + 1])
				shell.append(faces[i + 2])
		faces = shell
		var corners := PackedVector3Array()
		for side in [-2.2, 2.2]:
			for end in [-1.0, 1.0]:
				corners.append(Vector3(side, -0.05, end * 4.32))
				corners.append(Vector3(side, 0.204, end * 3.74))
		var slab := ConvexPolygonShape3D.new()
		slab.points = corners
		_shape(slab)
	var frame := ConcavePolygonShape3D.new()
	frame.backface_collision = true
	frame.set_faces(faces)
	_shape(frame)


func _sample(tick: int) -> void:
	var p := pilot.global_position - room.anchor
	var eye := pilot.camera.global_position
	var space := pilot.get_world_3d().direct_space_state
	var centre: Vector3 = pilot.global_position + Vector3.UP * pilot.pilot_cam.body_size.y * 0.5
	var ray := PhysicsRayQueryParameters3D.create(centre, eye, 1)
	if not space.intersect_ray(ray).is_empty():
		current.obstructed += 1
	var q := PhysicsShapeQueryParameters3D.new()
	q.collision_mask = 1
	q.shape = contact
	q.transform = Transform3D(Basis(), eye)
	if not space.intersect_shape(q, 1).is_empty():
		current.lens_contacts += 1
	if not pilot.is_on_floor():
		current.airborne += 1
	for i in pilot.get_slide_collision_count():
		var hit := pilot.get_slide_collision(i)
		if hit.get_collider() == collision and hit.get_normal().y < 0.68:
			current.wall_contacts += 1
	current.samples += 1
	current.highest = maxf(current.highest, p.y)
	current.drift = maxf(current.drift, absf(p.x - current.lane))
	if tick > 0:
		current.largest_step = maxf(current.largest_step, prior.distance_to(eye))
		if pilot.chase:
			q.transform = Transform3D(Basis(), prior)
			q.motion = eye - prior
			var hit := space.cast_motion(q)
			if hit.size() > 0 and hit[0] < 1.0:
				current.sweep_hits += 1
	if pilot.chase:
		var dim := pilot.chase.body_size
		var hull := AABB(Vector3(-0.5 * dim.x, 0, -0.5 * dim.z), dim)
		var inv := pilot.global_transform.affine_inverse()
		var local_eye := inv * eye
		var local_target := inv * (eye - pilot.camera.global_basis.z * 20)
		if hull.grow(0.04).intersects_segment(local_eye, local_target) != null:
			current.own_body += 1
		if not pilot.camera.is_position_in_frustum(centre):
			current.framing += 1
	prior = eye
	current.end_z = p.z


func _drive(chassis: String, feed: String, offset := 0.0, degrees := 0.0, reverse := false) -> void:
	var finish := ENTRY if reverse else EXIT
	var lane := LINE + offset
	current = {"profile": profile, "chassis": chassis, "feed": feed, "lane": lane, "angle": degrees,
		"reverse": reverse, "samples": 0, "highest": 0.0, "drift": 0.0, "airborne": 0, "wall_contacts": 0,
		"lens_contacts": 0, "obstructed": 0, "largest_step": 0.0, "end_z": 0.0}
	var loadout := Room.STARTER.duplicate()
	if chassis == "brawler":
		loadout.chassis = "brawler_hull"
		loadout.legs = "walker_legs"
	Lens.drone_view = feed != "headset"
	pilot = Driver.new()
	if feed == "chase":
		current.merge({"sweep_hits": 0, "own_body": 0, "framing": 0})
		pilot.chase = Chase.new()
		pilot.centre = room.anchor
	pilot.setup(loadout, "player", false, {})
	pilot.position = room.anchor + Vector3(lane, 0.025, EXIT if reverse else ENTRY)
	pilot.destination = room.anchor.z + finish
	pilot.direction = -1.0 if reverse else 1.0
	pilot.change_view = feed == "switch"
	pilot.yaw = (0.0 if reverse else PI) + deg_to_rad(degrees)
	pilot.rotation.y = pilot.yaw
	pilot.pitch = deg_to_rad(-13 if Lens.drone_view else -2.5)
	pilot.frame_hook = _sample
	room.add_child(pilot)
	while pilot.tick <= TICKS:
		await get_tree().process_frame
	pilot.free()
	current.arrived = absf(current.end_z - finish) < 0.02
	var id := "%s %s %s x %.2f yaw %.1f reverse %s" % [profile, chassis, feed, lane, degrees, reverse]
	_check(current.samples == 481, id + " lost a physics step")
	if profile == "empty":
		_check(current.arrived and current.highest < 0.01, "Base map changed at access line")
	elif profile == "mesh":
		_check(not current.arrived and current.end_z < -4.0 and current.wall_contacts > 0, "Recheck the detailed sill")
	else:
		_check(current.arrived and current.wall_contacts == 0, id + " did not drive through")
		_check(current.airborne == 0 and current.highest > 0.19 and current.highest < 0.26, id + " lost ramp contact")
		_check(current.obstructed == 0 and current.lens_contacts == 0, id + " lens blocked")
		# Report drone popping as evidence. It can occur despite a clear lens.
		if feed != "drone":
			_check(current.largest_step < (0.7 if feed == "switch" else 0.1), id + " camera jumped")
		if feed == "chase":
			_check(current.sweep_hits == 0, id + " lens crossed a surface between ticks")
			_check(current.own_body == 0, id + " centre ray entered the chassis envelope")
			_check(current.framing == 0, id + " chassis centre left the view")
		_check(current.drift < 0.01, id + " drifted sideways")
	print(id, " ", JSON.stringify(current))
	cases.append(current)


func _run() -> void:
	var models := ""
	var out := ""
	var chase := "--chase" in OS.get_cmdline_user_args()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--models="):
			models = arg.trim_prefix("--models=")
		elif arg.begins_with("--out="):
			out = arg.trim_prefix("--out=")
	if (DisplayServer.get_name() != "headless" or not models.is_absolute_path() or not out.is_absolute_path()
			or FileAccess.file_exists(out) or ProjectSettings.localize_path(out).begins_with("res://")
			or Engine.physics_ticks_per_second != RATE):
		printerr("Use headless Godot at 60 Hz with --models and a new external --out JSON file.")
		get_tree().quit(1)
		return
	GameState.save_path = "user://unused_pump_drive.json"
	var drone_before := Lens.drone_view
	contact.radius = 0.09
	room = Room.new()
	add_child(room)
	if not room.setup(models):
		get_tree().quit(1)
		return
	room.robot.hide()
	var feed := "chase" if chase else "headset"
	var profiles := ["ramp"] if chase else ["empty", "mesh", "ramp"]
	for mode in profiles:
		_install(mode)
		await get_tree().physics_frame
		if profile != "ramp":
			await _drive("starter", "headset")
			continue
		for chassis in ["starter", "brawler"]:
			for reverse in [false, true]:
				await _drive(chassis, feed, 0.0, 0.0, reverse)
				for x in [-0.1, 0.1]:
					for yaw in [-5.0, 5.0]:
						await _drive(chassis, feed, x, yaw, reverse)
		if not chase:
			await _drive("starter", "drone")
			await _drive("starter", "switch")
	Lens.drone_view = drone_before
	_check(cases.size() == (20 if chase else 24), "Missing a case")
	var report := {"seed": Room.MAP_SEED, "physics_hz": RATE, "seconds": float(TICKS) / RATE,
		"requested_speed": PACE, "lens_radius": contact.radius, "cases": cases, "failures": failures}
	var output := FileAccess.open(out, FileAccess.WRITE)
	if not output:
		printerr("Could not write drive report")
		get_tree().quit(1)
		return
	output.store_string(JSON.stringify(report, "  ") + "\n")
	output.close()
	print("Checked ", cases.size(), " drives. Failures ", failures)
	get_tree().quit(1 if failures else 0)
