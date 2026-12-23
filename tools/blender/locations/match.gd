extends "res://review/capture.gd"
## Off-screen studio match. Generated camera.json contains only numbers,
## fixed model identifiers and their source actions. Never installed in a build.

const LOCATIONS := {"crew": "route", "lift": "lift", "pod": "pod"}
const CREW_MARK := Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3(38.11, 0.012, 22.6))


func _vector(values: Array) -> Vector3:
	return Vector3(values[0], values[1], values[2])


func _matrix(columns: Array) -> Transform3D:
	return Transform3D(_vector(columns[0]), _vector(columns[1]), _vector(columns[2]), _vector(columns[3]))


func _place(roots: Dictionary, mark: Transform3D, actors: Dictionary) -> bool:
	if actors.size() != roots.size():
		return false
	for stem in roots:
		if not actors.has(stem):
			return false
		var actor: Dictionary = actors[stem]
		var root: Node3D = roots[stem]
		root.global_transform = mark * _matrix(actor.transform)
		var players := root.find_children("*", "AnimationPlayer", true, false)
		if players.size() != 1:
			return false
		var player := players.front() as AnimationPlayer
		if not player.has_animation(actor.clip) or actor.seconds < 0 or actor.seconds >= player.get_animation(actor.clip).length:
			return false
		player.play(actor.clip)
		player.seek(actor.seconds, true)
	return true


func _project(data: Dictionary) -> bool:
	if LOCATIONS.get(data.get("studio", "")) != location:
		return false
	var size := Vector2(Settings.world_pixels(get_window()))
	if size != get_viewport().get_visible_rect().size or size.x * data.height != size.y * data.width:
		return false
	var mark: Transform3D
	var roots: Dictionary
	match location:
		"route":
			mark = CREW_MARK
			roots = {"shift_tech": stage.tech, "pilot": stage.visitor, "grid_mechanic": stage.mechanic}
		"lift":
			stage.robot.hide()
			mark = stage.lift.global_transform
			roots = {"yard_lift_rig": stage.lift, "salvage_pallet_rig": stage.pallet}
		"pod":
			mark = stage.MARK
			roots = {"seated_pilot": stage.tech, "link_chair": stage.bench}
		_:
			return false
	if not _place(roots, mark, data.actors):
		return false
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.fov = data.vertical_fov
	camera.global_transform = mark * _matrix(data.transform)
	print("MATCH ", location, " ", PostFX.quality(), " ", Settings.SCREEN_AA_LEVELS[Settings.get_value("screen_aa")], " ", size)
	# Numeric calibration in local metres, independent of the background.
	for p in [Vector3.ZERO, Vector3(0, 1.7, 0), Vector3(1, 1, 1), Vector3(-1, 1, -1)]:
		var screen := camera.unproject_position(mark * p)
		print("SCREEN ", data.studio, " ", p, " ", screen)
	return true


func _capture() -> void:
	# The game's expanded HUD rounds a 3:2 window to 1600 by 1066.
	# Read the calibration points directly in output pixels in this copy.
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	await RenderingServer.frame_post_draw
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://review/camera.json"))
	if not data is Dictionary or not _project(data):
		_fail("Check the studio, location, animation sample and camera aspect ratio.")
		return
	distances.mode = 0
	distances.apply(camera)
	await _save("lit", 3)
	lighting.set_enabled(false)
	await _save("base", 3)
	lighting.set_enabled(true)
	for level in [2, 3]:
		distances.mode = level
		distances.apply(camera)
		if not distances.check():
			_fail("Camera match changed the animation clock or visible model count.")
			return
		await _save(Distances.LABELS[level].to_lower(), 3)
	get_tree().quit()
