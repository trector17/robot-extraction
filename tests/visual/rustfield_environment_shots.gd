extends Node
## Revisit survey cameras inside a populated raid. See the environment review notes.
## A separate profile and external output directory are mandatory.

const RECORDS := "res://tests/visual/rustfield_environment_cameras.json"
const TARGETS := {
	"rust_town": Vector3(0.0, 1.49, -0.41),
	"pike_street": Vector3(-0.22, 1.43, -0.42),
	"container_port": Vector3(0.44, 1.20, 0.50),
	"scrap_hills": Vector3(0.06, 1.26, -0.25),
	"old_foundry": Vector3(-0.06, 1.19, 0.02),
	"crusher_heap": Vector3(-0.12, 1.41, -0.52),
	"vault_works": Vector3(0.0, 1.91, -0.16),
	"redline_row": Vector3(-0.34, 1.42, -0.44),
}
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

	var playing := _uses_player(wanted[0])
	for key in wanted:
		if _uses_player(key) != playing or (seen.has("foundryon") and wanted.size() != 1):
			_stop("Capture the later Foundry exit, player views and fixed cameras in separate runs.")
			return

	GameState.save_path = "user://throwaway_live.json"
	GameState.new_game()
	if seen.has("foundryon"):
		for run in range(1, 45):
			if "foundry_beacon" in ExitPlan.active_ids("rustfield", run):
				GameState.runs = run
				break
		if not "foundry_beacon" in ExitPlan.active_ids("rustfield", GameState.runs):
			_stop("Could not select the active Foundry exit.")
			return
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
	if playing:
		await _wait(6)
		for key in wanted:
			if not await _pilot(key, records[key]) or not _record():
				_stop("Unsettled player, blocked sightline or capture mismatch for " + key)
				return
		raid.free()
		get_tree().quit()
		return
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
	return _save_frame(key, data, false)


func _uses_player(key: String) -> bool:
	return key == "gulchpilot" or key.ends_with("-hud")


func _save_frame(key: String, data: Array, player: bool) -> bool:
	var eye := Vector3(data[1][0], data[1][1], data[1][2])
	var facing := Vector3(data[2][0], data[2][1], data[2][2])
	var actual := camera.get_camera_transform()
	var pos := actual.origin
	var direction := -actual.basis.z
	if (get_viewport().get_camera_3d() != camera or pos.distance_to(eye) > 0.002
			or absf(camera.fov - float(data[3])) > 0.001 or raid.hud.visible != player
			or direction.distance_to(facing) > 0.0004 or stage.visible != data[4]):
		return false
	if not player:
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
	if player:
		shots[-1]["on_floor"] = raid.player.is_on_floor()
		shots[-1]["zone"] = raid.player_zone
	print("Done ", key, " ", pos, " ", Time.get_ticks_msec())
	return true


## Move the stock player rig, with the normal collision, spring and lens.
## Only an actual part of this particular site may interrupt a sightline.
func _pilot(key: String, data: Array) -> bool:
	var bot: PlayerRobot = raid.player
	camera = bot.camera
	var place: Vector3
	var heading: float
	var pitch: float
	var group: Node3D
	var focus: Vector3
	var drone := key != "gulchpilot"
	if drone:
		var id := key.trim_suffix("-hud")
		group = stage.get_node_or_null(NodePath(id))
		if not group or not TARGETS.has(id):
			return false
		var frame := group.global_transform
		var target: Vector3 = TARGETS[id]
		focus = frame * target
		var lane: Rect2 = group.get_meta("service_lane")
		var c := lane.get_center()
		var local := frame.affine_inverse() * Vector3(c.x, 0, c.y)
		var arm := float(bot.pilot_cam.tp_lateral)
		var depth := (local.z - target.z - arm * sin(0.2)) / cos(0.2)
		place = frame * Vector3(target.x + depth * sin(0.2) - arm * cos(0.2), 0.025, local.z)
		heading = wrapf(frame.basis.get_euler().y + 0.2, -PI, PI)
		var ht := bot.chest_height + float(bot.pilot_cam._c("tp_height", 0.9))
		pitch = atan2(target.y - ht, depth)
	else:
		place = Vector3(-34, 0, 268)
		place.y = LevelFeatures.surface_y(raid.world_info, place) + 0.025
		heading = atan2(57.0, 40.0)
		pitch = -0.065
	bot.global_position = place
	bot.velocity = Vector3.ZERO
	bot.yaw = heading
	bot.rotation.y = heading
	bot.pitch = pitch
	bot.pilot_cam.set_drone_view(drone)
	bot.pilot_cam.view_blend = 1.0 if drone else 0.0
	bot.reset_physics_interpolation()
	await _wait(8 if drone else 12)
	# Omit only the temporary district entry announcement from a still.
	raid._banner_queue.clear()
	raid.banner_timer = 0.0
	raid.hud.center_text = ""
	if (not bot.is_on_floor() or bot.dead or raid.run_over or not raid.hud.visible
			or bot.is_first_person() == drone or bot.global_position.distance_to(place) > 0.24):
		return false
	if drone:
		var query := PhysicsRayQueryParameters3D.create(camera.global_position, focus, 1)
		query.exclude = [bot.get_rid()]
		var hit := bot.get_world_3d().direct_space_state.intersect_ray(query)
		if not hit.is_empty() and not _site_hit(group, hit.collider):
			printerr("Obstruction ", hit.collider)
			return false
		var uv := camera.unproject_position(focus) / get_viewport().get_visible_rect().size
		if camera.is_position_behind(focus) or uv.distance_to(Vector2(0.5, 0.5)) > 0.16:
			return false
		for child in group.get_children():
			if child.has_meta("review_asset") and (not child.get_child(0).visible or child.get_child(0).transparency > 0.01):
				return false
	return _save_frame(key, data, true)


static func _site_hit(group: Node3D, target: Node) -> bool:
	return (target != null and target.get_parent() == group
			and preload("res://scripts/deploy/rustfield_colliders.gd").is_collider(target))
