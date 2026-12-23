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
	if session == "overview":
		await _overview()
		return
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


func _overview() -> void:
	# A wide shot, with the two full-detail proposals sharing
	# a generated map. The existing review scenes stay independent.
	if location != "foundry" or not layout.has("overview") or not layout.poses.has("annex"):
		_fail("Prepare a combined report with --joint and choose --location=foundry.")
		return
	var resolution := get_window().size
	if resolution.x * 9 != resolution.y * 16:
		_fail("Use a 16:9 window for the joint camera.")
		return
	var annex: Dictionary = layout.poses.annex
	var centre := Vector3.ZERO
	for landmark in stage.info.landmarks:
		if landmark.name == "Old Foundry":
			centre = landmark.pos
			break
	var original: Vector3 = centre + preload("res://tests/visual/annex_field_review.gd").DISTRICT_OFFSET
	if original.distance_to(_point(annex.original)) > 0.001:
		_fail("Pump house landmark changed. Regenerate the audits.")
		return
	var mark := original if annex.source == "fixed" else centre + _point(annex.offset)
	if mark.distance_to(_point(annex.anchor)) > 0.001:
		_fail("Pump house mark disagrees with the audit.")
		return
	var shell: Node3D = stage.load_model(models.path_join("foundry_annex.glb"))
	if not shell:
		_fail("Provide the full pump house export.")
		return
	lighting.set_enabled(false)
	shell.name = "foundry_annex"
	stage.models.add_child(shell)
	shell.global_transform = Transform3D(Basis(Vector3.UP, PI + deg_to_rad(float(annex.yaw))), mark)
	stage.robot.hide()
	var shot: Dictionary = layout.overview
	camera.global_position = _point(shot.eye)
	camera.look_at(_point(shot.target))
	camera.fov = shot.fov
	lighting.set_enabled(true)
	print("OVERVIEW ", int(layout.seed), " pump house ", mark, " camera ", shot)
	for period in ["day", "evening"]:
		if period == "evening":
			_key(KEY_T)
		_key(KEY_SPACE)
		await _save(period + "-before", 2)
		_key(KEY_SPACE)
		_key(KEY_V)
		await _save(period + "-art", 2)
		_key(KEY_V)
		await _save(period + "-lit", 2)
	get_tree().quit()
