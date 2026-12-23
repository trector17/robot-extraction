extends "res://tests/visual/bay_route_review.gd"
## Optional traffic take. Keep the parent walk, stations and shot clock intact.
## Record the actual bay movement once, then sample it in either direction.

const HZ := 60
const CROSSING := 14.0
const MODES := ["frozen", "moving", "pass"]

var bay: BAY
var traffic := "moving"
var _direct: Curve3D
var _passing: Curve3D
var _parts: Array[Node3D] = []
var _frames: Array[Array] = []
var _light := PackedFloat32Array()


func stage(models: String) -> Error:
	var result := super.stage(models)
	if result != OK:
		return result
	bay = hub.modules["pilot_bay"]
	for walker in bay.walkers:
		_parts.append(walker.root)
		for joint in walker.parts.values():
			_parts.append(joint)
	_parts.append(bay.sweeper)
	for node in bay.sweeper.get_children():
		if node.name.begins_with("Brush"):
			_parts.append(node)

	# The room stays disabled. Stepping its full _process would also swap
	# occupied pods, issue PA messages and trigger unrelated room effects.
	_record()
	for tick in int((DURATION + CROSSING) * HZ):
		bay._t = (tick + 1) / float(HZ)
		bay._step_walkers(1.0 / HZ)
		bay._step_sweeper(1.0 / HZ)
		for i in bay.walkers.size():
			var walker: Dictionary = bay.walkers[i]
			var torso := walker.parts.torso as Node3D
			if is_zero_approx(torso.rotation.x):
				_idle(walker.parts, bay._t, i)
			# Let the real controller consume its seeded chatter draws.
			# Discard only the resulting wall-clock tween and caption.
			var caption: Node = walker.root.get_node_or_null("SpeechBubble")
			if caption:
				caption.free()
		_record()
	_direct = path
	_passing = path.duplicate() as Curve3D
	# For the later start the sweeper enters the north aisle at the
	# same time as the pilot. Give it the right of way and pass west.
	_passing.set_point_out(0, Vector3(-1.31, 0, 0.65))
	_passing.set_point_position(1, Vector3(34.94, FLOOR_Y, 21.12))
	_passing.set_point_in(1, Vector3(-0.76, 0, -1.95))
	_passing.set_point_out(1, Vector3(0.62, 0, 1.59))
	_passing.set_point_position(2, Vector3(35.62, FLOOR_Y, 26.52))
	_passing.set_point_in(2, Vector3(-0.58, 0, -1.86))
	_passing.set_point_out(2, Vector3(0.63, 0, 2.31))
	set_traffic(traffic)
	return OK


func set_traffic(mode: String) -> void:
	assert(mode in MODES)
	traffic = mode
	path = _passing if traffic == "pass" else _direct
	seek_route(0.0)


func _idle(parts: Dictionary, t: float, index: int) -> void:
	# PilotModel uses wall time and instance IDs while waiting. Preserve
	# the same idle amplitude and rate with a stable phase per pedestrian.
	var breath := sin(t * 1.7 + index * 2.0) * 0.007
	PilotModel._ride(parts.head, Vector3.UP * breath * 1.2)
	for side in ["l", "r"]:
		PilotModel._ride(parts["arm_" + side], Vector3.UP * breath)
		(parts["elbow_" + side] as Node3D).rotation.x = PilotModel.ELBOW_REST + breath * 3.0


func _record() -> void:
	var frame: Array[Transform3D] = []
	for part in _parts:
		frame.append(part.transform)
	_frames.append(frame)
	_light.append(bay._beacon_mat.emission_energy_multiplier)


func seek_route(seconds: float, track_camera: bool = true) -> void:
	super.seek_route(seconds, track_camera)
	if _frames.is_empty():
		return
	var t := clampf(seconds, 0.0, DURATION)
	if traffic == "frozen":
		t = 0.0
	elif traffic == "pass":
		t += CROSSING
	seek_traffic(t)


func seek_traffic(t: float) -> void:
	t = clampf(t, 0.0, DURATION + CROSSING)
	bay._t = t
	var frame := t * HZ
	var a := floori(frame)
	var b := mini(a + 1, _frames.size() - 1)
	for i in _parts.size():
		var start: Transform3D = _frames[a][i]
		_parts[i].transform = start.interpolate_with(_frames[b][i], frame - a)
	bay._beacon_mat.emission_energy_multiplier = lerpf(_light[a], _light[b], frame - a)


func cue(view: String) -> float:
	if traffic == "pass" and view == "aisle":
		return 6.88
	return super.cue(view)


func _frame(t: float, point: Vector3) -> void:
	if traffic == "pass" and shot == "grid":
		# The passing lane crosses in front of the original fixed camera.
		camera.transform = Hub.view(Vector3(32.17, 1.89, 20.75), Vector3(36.8, 1.03, 18.6))
		camera.fov = 39.0
	elif traffic == "pass" and shot == "aisle":
		# The detour brings the pilot closer. Leave room for the boots
		# and the walker entering from the right at the new cue.
		camera.transform = Hub.view(Vector3(33.27, 1.55, 28.95), Vector3(37.66, 0.63, 24.32))
		camera.fov = 37.5
	else:
		super._frame(t, point)


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--traffic="):
			traffic = arg.trim_prefix("--traffic=")
	if traffic not in MODES:
		printerr("Choose --traffic=frozen, moving or pass.")
		get_tree().quit(1)
		return
	await super._run()
