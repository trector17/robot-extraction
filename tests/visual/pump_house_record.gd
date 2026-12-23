extends "res://tests/visual/pump_house_drive.gd"
## Headless producer and round-trip test for PUMP_PLAYBACK.md. All movement,
## camera changes and physical checks come from the existing drive scene.

const Playback := preload("res://tests/visual/pump_house_playback.gd")

var library := AnimationLibrary.new()
var channels := {}
var truth := {}
var clip: Animation
var fixed_step := true


func _process(delta: float) -> void:
	if is_instance_valid(pilot) and absf(delta - 1.0 / RATE) > 0.00001:
		fixed_step = false


# Independent world-space witnesses. Compare both ends of the articulated
# arms and all four wheels, including the actual meshes' render layers.
func _pose(body: Node3D, visual: Node3D, lens: Camera3D) -> Array:
	var out := [lens.global_transform, lens.fov, lens.near, lens.far, lens.cull_mask,
		body.global_transform, body.visible, visual.global_transform, visual.visible]
	for name in ["chassis", "head_part", "legs", "core", "weapon_l", "weapon_r",
			"weapon_l/Muzzle", "weapon_r/Muzzle"]:
		var part := visual.get_node(name) as Node3D
		out.append(part.global_transform)
		out.append(part.visible)
	var anim := visual.get_node("Anim") as RobotAnim
	for wheel in anim.wheels:
		out.append(wheel.node.global_transform)
	for spinner in anim.spinners:
		out.append(spinner.node.global_transform)
	for pulse in anim.pulses:
		out.append(pulse.material_override.emission_energy_multiplier)
	for mesh in visual.find_children("*", "VisualInstance3D", true, false):
		out.append(mesh.layers)
	return out


func _sample(tick: int) -> void:
	super._sample(tick)
	var feed: String = current.feed
	if tick == 0:
		clip = Animation.new()
		clip.length = float(TICKS) / RATE
		clip.step = 1.0 / RATE
		_check(library.add_animation(feed, clip) == OK, "Duplicate feed")
		channels = Playback.channels(pilot, pilot.visual_root, pilot.camera)
		truth[feed] = []
		for key in channels:
			var i := clip.add_track(Animation.TYPE_VALUE)
			clip.track_set_path(i, NodePath(key))
			if key.ends_with(":layers") or key.ends_with(":visible") or key.ends_with(":cull_mask"):
				clip.value_track_set_update_mode(i, Animation.UPDATE_DISCRETE)
	var i := 0
	var inverse := room.models.global_transform.affine_inverse()
	for key in channels:
		var nodes: Array = channels[key]
		var prop: String = key.get_slice(":", 1)
		var value: Variant = nodes[0].get(prop)
		if prop == "global_transform":
			value = inverse * value
		if prop == "layers":
			for mesh in nodes:
				_check(mesh.layers == value, "Mixed mesh layers on " + key)
		_check(clip.track_insert_key(i, float(tick) / RATE, value) == tick, "Missing key for " + key)
		i += 1
	truth[feed].append(_pose(pilot, pilot.visual_root, pilot.camera))


func _same(before: Array, after: Array) -> bool:
	if before.size() != after.size():
		return false
	for i in before.size():
		var a: Variant = before[i]
		var b: Variant = after[i]
		if a is Transform3D:
			if a.origin.distance_to(b.origin) > 0.0001 or not a.basis.is_equal_approx(b.basis):
				return false
		elif a is float:
			if absf(a - b) > 0.00001:
				return false
		elif a != b:
			return false
	return true


func _motion_checks(ride: Animation) -> void:
	# A static preview recorded and played back perfectly would still be wrong.
	for alias in ["chassis", "weapon_l", "weapon_r", "Wheel0", "Wheel1", "Wheel2", "Wheel3"]:
		var index := ride.find_track(NodePath(alias + ":transform"), Animation.TYPE_VALUE)
		if index < 0:
			_check(false, "Missing motion track " + alias)
			continue
		var start: Transform3D = ride.track_get_key_value(index, 0)
		var moved := false
		for step in range(1, TICKS + 1):
			if not start.is_equal_approx(ride.track_get_key_value(index, step)):
				moved = true
				break
		_check(moved, "Frozen motion track " + alias)


func _verify(saved: Resource) -> void:
	var replay := Playback.new()
	room.set_view("pilot")
	var camera := room.camera
	var original := [camera.global_transform, camera.fov, camera.near, camera.far, camera.cull_mask]
	_check(replay.attach(room, AnimationLibrary.new()) == ERR_INVALID_DATA, "Accepted missing feeds")
	if replay.attach(room, saved) != OK:
		_check(false, "Could not bind the native recording")
		return
	for feed in Playback.FEEDS:
		_motion_checks(saved.get_animation(feed))
	var actor := replay.actor
	var visual := actor.get_node("Visual") as Node3D
	_check((visual.get_node("Anim") as RobotAnim).wheels.size() == 4, "Incomplete wheels")
	_check(actor.find_children("*", "CollisionObject3D", true, false).is_empty(), "Unexpected body")
	_check(not actor.can_process() and not actor.visible and room.robot.visible, "Attach changed the stage")
	_check(replay.seek("missing", 3.0) == ERR_INVALID_PARAMETER, "Accepted unknown feed")
	var checked := 0
	# 127 is coprime to 481. Visit every tick once, interleaving both feeds.
	for n in TICKS + 1:
		var tick := (n * 127 + 211) % (TICKS + 1)
		for feed in Playback.FEEDS:
			var ok := replay.seek(feed, float(tick) / RATE) == OK
			if not ok or not _same(truth[feed][tick], _pose(actor, visual, camera)):
				_check(false, "Mismatch at %s step %d" % [feed, tick])
				return
			checked += 1
	_check(not room.robot.visible and actor.visible, "Expected just the moving pilot")
	# Between frames, the camera blends while visibility masks hold.
	for tick in [99, 104, 109, 113, 221]:
		var a: Array = truth.switch[tick]
		var b: Array = truth.switch[tick + 1]
		replay.seek("switch", (tick + 0.5) / RATE)
		var expected: Transform3D = a[0].interpolate_with(b[0], 0.5)
		_check(_same([expected, lerpf(a[1], b[1], 0.5), a[4]],
			[camera.global_transform, camera.fov, camera.cull_mask]), "Incorrect fractional seek")
	replay.seek("switch", 99)
	_check(camera.cull_mask & Lens.OWN_BODY_LAYER == 0, "Expected a headset")
	_check(_same(truth.switch[TICKS], _pose(actor, visual, camera)), "Bad final pose")
	var fixed := camera.global_transform
	replay.seek("switch", 3.7, false)
	_check(camera.global_transform == fixed, "Unexpected free camera motion")
	_check(_same(truth.switch[222].slice(5), _pose(actor, visual, camera).slice(5)), "Free inspection lost pose")
	for mesh in visual.find_children("*", "VisualInstance3D", true, false):
		_check(camera.cull_mask & mesh.layers != 0, "Hidden mesh in free camera")
	replay.reset()
	_check(_same(original, [camera.global_transform, camera.fov, camera.near, camera.far, camera.cull_mask])
		and room.robot.visible and not actor.visible, "Reset changed the pilot view")
	room.set_view("hero")
	replay.seek("chase", -1)
	_check(_same(truth.chase[0], _pose(actor, visual, camera)), "Bad initial pose")
	replay.reset()
	_check(not room.robot.visible and not actor.visible, "Reset changed hero visibility")
	print("Replayed ", checked, " poses in permuted order plus fractional, free and reset checks.")


func _run() -> void:
	var models := ""
	var out := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--models="):
			models = arg.trim_prefix("--models=")
		elif arg.begins_with("--out="):
			out = arg.trim_prefix("--out=").simplify_path()
	if (DisplayServer.get_name() != "headless" or Engine.physics_ticks_per_second != RATE
			or not models.is_absolute_path() or not out.is_absolute_path() or not out.ends_with(".res")
			or not DirAccess.dir_exists_absolute(out.get_base_dir()) or FileAccess.file_exists(out)
			or ProjectSettings.localize_path(out).begins_with("res://")):
		printerr("Use --headless --fixed-fps 60, --models and a fresh external --out .res file.")
		get_tree().quit(1)
		return
	GameState.save_path = "user://unused_pump_record.json"
	contact.radius = 0.09
	room = Room.new()
	add_child(room)
	if not room.setup(models):
		get_tree().quit(1)
		return
	room.robot.hide()
	_install("ramp")
	await get_tree().physics_frame
	var drone_before := Lens.drone_view
	for feed in Playback.FEEDS:
		await _drive("starter", feed)
		channels.clear()
	Lens.drone_view = drone_before
	_check(fixed_step, "Visual animation needs --fixed-fps 60")
	_check(cases.size() == 2, "Missing a drive")
	if not failures:
		var err := ResourceSaver.save(library, out, ResourceSaver.FLAG_COMPRESS)
		_check(err == OK, "Could not save " + error_string(err))
		if err == OK:
			var saved := ResourceLoader.load(out, "AnimationLibrary", ResourceLoader.CACHE_MODE_IGNORE)
			_verify(saved)
			if failures:
				DirAccess.remove_absolute(out)
	print("Pump house recording. Failures ", failures)
	get_tree().quit(1 if failures else 0)
