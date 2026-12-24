extends Node
## Revisit survey cameras inside a populated raid. See the environment review notes.
## A separate profile and external output directory are mandatory.

const RECORDS := "res://tests/visual/rustfield_environment_cameras.json"
var raid: DeployWorld
var camera: Camera3D
var stage: Node3D
var output: String
var shots: Array[Dictionary] = []


func _ready() -> void:
	_run.call_deferred()


func _stop(message: String) -> void:
	printerr("FAIL ", message)
	get_tree().quit(1)


func _wait(ticks: int) -> void:
	for i in ticks:
		await get_tree().physics_frame
	await get_tree().process_frame
	await get_tree().process_frame


func _run() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		var kv := arg.trim_prefix("--").split("=", true, 1)
		if kv.size() == 2:
			args[kv[0]] = kv[1]
	output = args.get("dir", "")
	var home := OS.get_environment("SCRAPLINE_CAPTURE_HOME")
	if (not home.is_absolute_path() or home != OS.get_environment("XDG_DATA_HOME")
			or not OS.get_user_data_dir().begins_with(home + "/")):
		_stop("Use an isolated XDG_DATA_HOME and set SCRAPLINE_CAPTURE_HOME to match it.")
		return
	if (not output.is_absolute_path() or ProjectSettings.localize_path(output).begins_with("res://")
			or DirAccess.make_dir_recursive_absolute(output) != OK or not DirAccess.get_files_at(output).is_empty()):
		_stop("Use a fresh, empty external --dir=/absolute/path")
		return
	var records: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(RECORDS))
	var wanted := String(args.get("take", "")).split(",", false)
	if wanted.is_empty():
		_stop("Pass --take=rust_town-site,rust_town-away or other camera names in " + RECORDS)
		return
	var layout := int(args.get("seed", "20417"))
	var hour := float(args.get("hour", "15.25"))
	var seen := {}
	for key in wanted:
		if (not records.has(key) or seen.has(key) or int(records[key][0]) != layout
				or not is_equal_approx(float(records[key][5]), hour)):
			_stop("Invalid or repeated shot for this seed and hour: " + key)
			return
		seen[key] = true

	GameState.save_path = "user://throwaway_live.json"
	GameState.new_game()
	GameState.deploying_junk = false
	raid = DeployWorld.new()
	raid.set_meta("seed", layout)
	seed(layout)
	add_child(raid)
	stage = raid.get_node_or_null("DistrictAssets")
	if (not stage or raid.map_id != "rustfield" or raid.director.live_cap != 50
			or raid.director.cap_live_count() != 50 or raid.director.reserve_left() != 70):
		_stop("Expected a populated Rustfield with district art.")
		return
	for actor in raid.director.robots():
		actor.set_physics_process(false)
		actor.set_process(false)
	raid.director.set_process(false)
	raid.director.set_physics_process(false)
	raid.weather.advance_time = false
	raid.weather.auto_cycle = false
	raid.weather.hour = hour
	raid.weather.force("clear")
	raid.hud.boot_t = 0.0
	await _wait(7)
	raid.process_mode = Node.PROCESS_MODE_DISABLED
	for node in raid.find_children("*", "CanvasLayer", true, false):
		node.hide()
	for companion in get_tree().get_nodes_in_group("companions"):
		companion.hide()
	raid.player.hide()
	camera = Camera3D.new()
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera.near = 0.05
	camera.far = Settings.draw_distance_m()
	add_child(camera)
	camera.make_current()
	for key in wanted:
		if not await _capture(key, records[key]):
			_stop("Camera or output mismatch for " + key)
			return
		if not _record():
			_stop("Could not record camera metadata.")
			return
	raid.free()
	get_tree().quit()


func _record() -> bool:
	var file := FileAccess.open(output.path_join("play.json"), FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(shots, "  ") + "\n")
	file.close()
	return true


func _capture(key: String, data: Array) -> bool:
	var eye := Vector3(data[1][0], data[1][1], data[1][2])
	var facing := Vector3(data[2][0], data[2][1], data[2][2])
	raid.set_rustfield_art_visible(data[4])
	camera.fov = data[3]
	camera.global_position = eye
	camera.look_at(eye + facing)
	camera.force_update_transform()
	camera.reset_physics_interpolation()
	LevelFeatures.update_levels(raid.world_info, eye)
	await _wait(2)
	var actual := camera.get_camera_transform()
	var pos := actual.origin
	var direction := -actual.basis.z
	if (get_viewport().get_camera_3d() != camera or pos.distance_to(eye) > 0.002
			or direction.distance_to(facing) > 0.0004 or stage.visible != data[4]):
		return false
	RenderingServer.camera_set_transform(camera.get_camera_rid(), actual)
	if DisplayServer.get_name() != "headless":
		for i in 3:
			RenderingServer.force_draw(true, 1.0 / 60.0)
		var picture := get_viewport().get_texture().get_image()
		if (picture == null or picture.get_size() != Vector2i(1600, 900)
				or picture.save_png(output.path_join(key + ".png")) != OK):
			return false
	shots.append({"stem": key, "camera": [pos.x, pos.y, pos.z], "fov": camera.fov,
			"view": [direction.x, direction.y, direction.z], "art": stage.visible,
			"hud": raid.hud.visible, "seed": int(data[0]), "hour": raid.weather.hour})
	print("Done ", key, " ", pos, " ", Time.get_ticks_msec())
	return true
