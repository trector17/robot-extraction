extends "res://tests/visual/pilot_crowd_review.gd"
## One recorded room and two walking lanes. Departures are sampled at 60 Hz.
## The timing rule applies only to this rehearsal and the first 28 seconds.

const CHANGE_TICK := 390  # 6.50 seconds into the room clock.
const LAST_TICK := int(CROSSING * HZ)

var departure_tick := 10 * HZ
var _east: Curve3D


func stage(models: String) -> Error:
	var result := super.stage(models)
	if result != OK:
		return result
	# Skirt the charge post, stay west of the board, then round the
	# assembly frame. Both lanes meet the technician with the same heading.
	_east = Curve3D.new()
	_east.bake_interval = path.bake_interval
	_east.add_point(_direct.get_point_position(0), Vector3.ZERO, Vector3(2.10, 0, -0.55))
	_east.add_point(Vector3(38.95, FLOOR_Y, 20.70), Vector3(-0.60, 0, -1.98), Vector3(0.436, 0, 1.44))
	_east.add_point(Vector3(40.00, FLOOR_Y, 24.85), Vector3(-0.08, 0, -1.80), Vector3(0.08, 0, 1.80))
	_east.add_point(Vector3(40.24, FLOOR_Y, 29.14), Vector3(-0.77, 0, -0.57), Vector3(0.832, 0, 0.616))
	var last := _direct.point_count - 1
	_east.add_point(_direct.get_point_position(last), _direct.get_point_in(last))
	return set_departure(departure_tick / float(HZ))


func set_departure(seconds: float) -> Error:
	if not _east:
		return ERR_UNCONFIGURED
	if not is_finite(seconds) or seconds < 0.0 or seconds > CROSSING:
		return ERR_INVALID_PARAMETER
	departure_tick = roundi(seconds * HZ)
	traffic = "moving"
	path = _east if departure_tick >= CHANGE_TICK else _passing
	set_view("follow")
	return OK


func seek_traffic(t: float) -> void:
	# The parent already clamps the pilot's clock to the 14-second walk.
	# Only the recorded pedestrians and floor sweeper use room time.
	super.seek_traffic(t + departure_tick / float(HZ) if _east else t)


func _frame(t: float, point: Vector3) -> void:
	super._frame(t, point)
	if not _east or shot != "follow":
		return
	var eye := camera.position
	var look: Vector3
	if path == _east:
		# Approach the standing board from the west. Move around the
		# pilot on an arc to avoid cutting through the head on the turn.
		var behind := point + Vector3(0.0, 1.98, -2.5)
		behind.x = minf(point.x, 39.07) + 1.45 * smoothstep(6.1, 9.65, t)
		var yaw := deg_to_rad(lerpf(-12.0, 165.0, smoothstep(8.5, 14.0, t)))
		var radius := lerpf(2.5, 2.1, smoothstep(8.55, 10.25, t)) + smoothstep(11.65, 13.8, t)
		var arc := point + Vector3(radius * sin(yaw), 1.91, -radius * cos(yaw))
		eye = eye.lerp(behind, smoothstep(1.15, 3.4, t)).lerp(arc, smoothstep(8.02, 9.5, t))
		eye = eye.lerp(point + Vector3(0.81, 1.60, 3.02), smoothstep(12.9, 14.0, t))
		look = point + Vector3(0.2, 1.19, 0.42)
		look = look.lerp(point + Vector3(0, 1.31, 0.04), smoothstep(8.65, 10.65, t))
		look = look.lerp(point + Vector3(1.0, 1.16, -0.9), smoothstep(11.7, 13.65, t))
		camera.fov = lerpf(42.0, 35.0, smoothstep(11.8, 13.8, t))
	else:
		# Move west to keep the waiting pedestrian clear of the lens.
		var amount := smoothstep(1.55, 4.7, t) - smoothstep(6.95, 9.6, t)
		eye += Vector3(-1.5, 0, 1.35) * amount
		look = point + Vector3(0.6, 1.10, 0.48)
		look = look.lerp(point + Vector3(1.0, 1.16, -0.9), smoothstep(9.65, 13.42, t))
		look.y += 0.19 * (smoothstep(8.6, 10.65, t) - smoothstep(11.45, 13.42, t))
		camera.fov = lerpf(42.0, 35.0, smoothstep(11.25, 13.42, t))
	camera.transform = Hub.view(eye, look)


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--departure="):
			var value := arg.trim_prefix("--departure=")
			if value.is_valid_float() and is_finite(float(value)) and float(value) >= 0 and float(value) <= CROSSING:
				departure_tick = roundi(float(value) * HZ)
				continue
		elif not arg.begins_with("--traffic=") and (not arg.begins_with("--view=") or arg == "--view=follow"):
			continue
		printerr("Use --departure=0 through 14 with the follow camera and no --traffic option.")
		get_tree().quit(1)
		return
	await super._run()
