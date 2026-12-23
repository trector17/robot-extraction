extends "res://review/capture.gd"
## Preview one audit-approved placement in a fresh disposable project.

var layout: Dictionary
var move_by := Transform3D.IDENTITY


func _point(v: Array) -> Vector3:
	return Vector3(v[0], v[1], v[2])


func _ready() -> void:
	layout = JSON.parse_string(FileAccess.get_file_as_string("res://review/placement.json"))
	var request := "port"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--location="):
			request = arg.trim_prefix("--location=")
	if not layout.poses.has(request):
		_fail("No audited placement on this seed for " + request)
		return
	super._ready()


func _match_landmark() -> bool:
	var pose: Dictionary = layout.poses[location]
	var anchor: Vector3 = stage.anchor
	if layout.seed != stage.MAP_SEED or anchor.distance_to(_point(pose.original)) > 0.001:
		return false
	var centre := anchor
	match pose.source:
		"port", "port2":
			var crane := 0 if pose.source == "port" else 1
			if stage.gantries.size() <= crane:
				return false
			centre = stage.gantries[crane]
		"yard":
			centre -= stage.HALL_OFFSET
		"annex":
			centre -= stage.DISTRICT_OFFSET
		"fixed":
			pass
		_:
			return false
	centre += _point(pose.offset)
	# The audit rounds world positions to the nearest mm. Reconstruct
	# from the actual generated landmark, never from the rounded value.
	if centre.distance_to(_point(pose.anchor)) > 0.001:
		return false
	var turn := Basis(Vector3.UP, deg_to_rad(float(pose.yaw)))
	move_by = Transform3D(turn, centre) * Transform3D(Basis.IDENTITY, -anchor)
	print("AUDITED ", int(layout.seed), " ", location, " ", centre, " turn ", pose.yaw)
	return true


func _capture() -> void:
	if not _match_landmark():
		_fail("Regenerate the audit for the current map, seed and generator revision.")
		return
	var original_robot: Transform3D = stage.robot.global_transform
	stage.models.global_transform = move_by * stage.models.global_transform
	for i in views.size():
		if (focus and views[i] not in focus) or (not focus and i > 1):
			continue
		stage.robot.global_transform = original_robot
		_select(i)
		camera.global_transform = move_by * camera.global_transform
		stage.robot.global_transform = move_by * original_robot
		distances.apply(camera)
		_key(KEY_SPACE)
		await _save(views[i] + "-before", 2)
		_key(KEY_SPACE)
		await _save(views[i] + "-lit", 2)
	get_tree().quit()
