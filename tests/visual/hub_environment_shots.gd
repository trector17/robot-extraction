extends Node
## Revisit survey cameras with the real third-person pilot and collision spring. See the environment review notes.
## A separate profile and external output directory are mandatory.

const RECORDS := "res://tests/visual/hub_environment_cameras.json"
var hub: Hub
var pilot: HubPilot
var stage: Node3D
var output: String
var shots: Array[Dictionary] = []


func _ready() -> void:
	_run.call_deferred()


func _stop(message: String) -> void:
	printerr("FAIL ", message)
	get_tree().quit(1)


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
		_stop("Pass --take=market-site,market-away or other camera names in " + RECORDS)
		return
	var seen := {}
	for key in wanted:
		if not records.has(key) or seen.has(key):
			_stop("Invalid or repeated shot: " + key)
			return
		seen[key] = true
	seed(2241)
	HubState.profile.created = true
	HubState.flags["first_run"] = {"done": ["link", "loot", "extract", "crack", "sell", "home"]}
	GameState.companion = {"enabled": false}
	if DisplayServer.get_name() != "headless":
		_update_mode(RenderingServer.VIEWPORT_UPDATE_DISABLED)
	var main = load("res://scripts/main.gd").new()
	main.name = "Main"
	get_tree().root.add_child(main)
	hub = main.current
	stage = hub.get_node_or_null("DistrictAssets")
	if not stage or stage._motion.size() < 30:
		_stop("Expected the complete hub district art.")
		return
	pilot = hub.pilot
	# Let the returning pilot banner and initial notifications expire normally.
	Engine.time_scale = 5.0
	for i in 155:
		await get_tree().process_frame
	Engine.time_scale = 1.0
	for key in wanted:
		if not await _capture(key, records[key]):
			_stop("Pilot camera or output mismatch for " + key)
			return
		if not _record():
			_stop("Could not record camera metadata.")
			return
	get_tree().quit()


func _record() -> bool:
	var file := FileAccess.open(output.path_join("play.json"), FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(shots, "  ") + "\n")
	file.close()
	return true


func _update_mode(mode: RenderingServer.ViewportUpdateMode) -> void:
	RenderingServer.viewport_set_update_mode(get_viewport().get_viewport_rid(), mode)


func _capture(key: String, data: Array) -> bool:
	var feet := Vector3(data[0], data[1], data[2])
	pilot.position = feet
	pilot.yaw = data[3]
	pilot.pitch = data[4]
	pilot.model_root.rotation.y = pilot.yaw
	pilot.velocity = Vector3.ZERO
	pilot._update_camera()
	pilot.reset_physics_interpolation()
	stage.seek(1.75)
	for i in 8:
		await get_tree().process_frame
	var camera: Camera3D = pilot.camera
	var expected := Vector3(data[7][0], data[7][1], data[7][2])
	if (get_viewport().get_camera_3d() != camera or hub.is_panel_open() or hub.is_focused()
			or not pilot.controls_enabled or camera.global_position.distance_to(expected) > 0.002
			or (is_instance_valid(hub.rank_banner) and hub.rank_banner.visible)):
		print("Expected ", expected, " actual ", camera.global_position)
		return false
	if not data[6]:
		hub.ui_layer.hide()
		pilot.model_root.hide()
		stage._player_art.hide()
	if not data[5]:
		stage.set_proposed(false)
		pilot.model_root.hide()
	var pos := camera.global_position
	var direction := -camera.global_basis.z
	if DisplayServer.get_name() != "headless":
		_update_mode(RenderingServer.VIEWPORT_UPDATE_ALWAYS)
		for i in 3:
			RenderingServer.force_draw(true, 1.0 / 60.0)
		var picture := get_viewport().get_texture().get_image()
		_update_mode(RenderingServer.VIEWPORT_UPDATE_DISABLED)
		if (picture == null or picture.get_size() != Vector2i(1600, 900)
				or picture.save_png(output.path_join(key + ".png")) != OK):
			return false
	shots.append({"stem": key, "camera": [pos.x, pos.y, pos.z], "fov": camera.fov,
			"view": [direction.x, direction.y, direction.z], "art": stage.visible,
			"hud": hub.ui_layer.visible, "seed": 2241, "arm": pilot.spring.get_hit_length(),
			"zone": hub.zone_at(pilot.position), "on_floor": pilot.is_on_floor(),
			"feet": [pilot.position.x, pilot.position.y, pilot.position.z],
			"yaw": pilot.yaw, "pitch": pilot.pitch})
	if not data[5]:
		stage.set_proposed(true)
	pilot.model_root.show()
	stage._player_art.show()
	stage._sync_player()
	hub.ui_layer.show()
	print("Done ", key, " ", pos, " ", Time.get_ticks_msec())
	return true
