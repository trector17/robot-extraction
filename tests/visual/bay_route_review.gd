extends "res://tests/visual/hub_field_review.gd"
## One seekable walk in the existing Pilot Bay, outside gameplay.
## The camera and all three performers use one clock. No input or physics.

const Grid := preload("res://tests/visual/grid_field_review.gd")
const DURATION := 14.0
const METRES_PER_CYCLE := 1.16
const SHOTS := ["follow", "relay", "grid", "aisle"]

var path := Curve3D.new()
var visitor: Node3D
var mechanic: Node3D
var charger: Node3D
var walk: AnimationPlayer
var service: AnimationPlayer
var shot := "follow"


func stage(models: String) -> Error:
	var result := super.stage(models)
	if result != OK:
		return result
	# Past the north charger, west of the walker beside the assembly frame,
	# then around the corner to the technician at the relay bench.
	path.bake_interval = 0.025
	path.add_point(Vector3(35.60, FLOOR_Y, 17.68), Vector3.ZERO, Vector3(0.80, 0, 0.35))
	path.add_point(Vector3(36.75, FLOOR_Y, 21.12), Vector3(0, 0, -1.95), Vector3(0, 0, 1.90))
	path.add_point(Vector3(36.90, FLOOR_Y, 26.52), Vector3(-0.23, 0, -1.8), Vector3(0.31, 0, 2.34))
	path.add_point(Vector3(39.42, FLOOR_Y, 29.63), Vector3(-1.15, 0, -0.17), Vector3(1.0, 0, 0.15))
	path.add_point(Vector3(42.10, FLOOR_Y, 29.36), Vector3(-0.45, 0, 0.64))
	if not models.is_empty():
		visitor = _load_model(models.path_join("pilot.glb"))
		mechanic = _load_model(models.path_join("grid_mechanic.glb"))
		charger = _load_model(models.path_join("charge_post.glb"))
		for item in [visitor, mechanic, charger]:
			if item:
				proposal.add_child(item)
		if not visitor or not mechanic or not charger:
			return ERR_CANT_OPEN
		mechanic.transform = Grid.STANCE
		charger.transform = Grid.STANCE.translated_local(Grid.POST_OFFSET)
		service = _actor(mechanic, "Grid_Rounds")
		walk = _actor(visitor, "Pilot_Walk")
		if not walk or not service:
			return ERR_INVALID_DATA
		Grid.add_charger_lights(task_lights)
	set_proposed(visitor != null)
	set_view("follow")
	return OK


func _actor(model: Node3D, clip: String) -> AnimationPlayer:
	var players := model.find_children("*", "AnimationPlayer", true, false)
	if players.size() != 1 or not players[0].has_animation(clip):
		return null
	var player := players[0] as AnimationPlayer
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	player.play(clip)
	return player


func set_proposed(enabled: bool) -> void:
	super.set_proposed(enabled)
	hub.pilot.model_root.visible = not enabled


func cue(view: String) -> float:
	match view:
		"grid": return 1.1
		"aisle": return 6.37
		"relay": return DURATION - 0.28
	return 0.0


func set_view(view: String) -> void:
	# The parent calls set_view before its proposal has been created.
	if not proposal:
		return
	shot = view if view in SHOTS else "follow"
	seek_route(cue(shot), true)


func at_time(seconds: float) -> Transform3D:
	var distance := clampf(seconds / DURATION, 0.0, 1.0) * path.get_baked_length()
	var heading := path.sample_baked(distance + 0.12, true) - path.sample_baked(distance - 0.12, true)
	return Transform3D(Basis(Vector3.UP, atan2(heading.x, heading.z)), path.sample_baked(distance, true))


func seek_route(seconds: float, track_camera: bool = true) -> void:
	var t := clampf(seconds, 0.0, DURATION)
	var position_on_path := at_time(t)
	var distance := t * path.get_baked_length() / DURATION
	var pilot := hub.pilot
	pilot.position = position_on_path.origin
	# The current pilot faces -Z. The authored GLB faces +Z.
	pilot.model_root.basis = position_on_path.basis.rotated(Vector3.UP, PI)
	PilotModel.animate(pilot.model_parts, distance / HubPilot.WALK_SPEED, 0.55)
	if visitor:
		visitor.transform = position_on_path
		walk.seek(fposmod(distance / METRES_PER_CYCLE, 1.0) * walk.current_animation_length, true)
		pose("Radio_Check", t + 0.33)
		# The mechanic crosses the aisle only once. Sample the held final
		# pose after they have left the charging post, without wrapping.
		service.seek(minf(t + 3.15, service.current_animation_length - 0.0001), true)
	if track_camera:
		_frame(t, position_on_path.origin)


func _frame(t: float, point: Vector3) -> void:
	match shot:
		"grid":
			camera.transform = Hub.view(Vector3(33.72, 1.65, 18.61), Vector3(38.47, 1.13, 16.47))
			camera.fov = 36
		"aisle":
			camera.transform = Hub.view(Vector3(32.10, 1.44, 27.81), Vector3(37.21, 1.10, 24.06))
			camera.fov = 31
		"relay":
			camera.transform = Hub.view(Vector3(42.90, 1.63, 32.75), Vector3(43.10, 1.18, 28.42))
			camera.fov = 34
		_:
			var exit_grid := smoothstep(0.45, 4.25, t)
			var turn := smoothstep(7.4, 12.65, t)
			var approach := smoothstep(9.65, 13.42, t)
			var offset := Vector3(-2.66, 1.85, 0.46).lerp(Vector3(-1.0, 1.98, -3.14), exit_grid)
			offset = offset.lerp(Vector3(-3.20, 1.73, 0.67), turn)
			offset = offset.lerp(Vector3(0.81, 1.60, 3.02), approach)
			var look := Vector3(1.72, 1.07, -0.86).lerp(Vector3(0.42, 1.11, 1.54), exit_grid)
			look = look.lerp(Vector3(1.25, 1.10, -0.65), turn)
			look = look.lerp(Vector3(1.00, 1.16, -0.90), approach)
			camera.transform = Hub.view(point + offset, point + look)
			camera.fov = lerpf(42, 35, approach)


func _run() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		if arg.contains("="):
			args[arg.get_slice("=", 0)] = arg.substr(arg.find("=") + 1)
	var models := String(args.get("--models", ""))
	var dir := String(args.get("--dir", ""))
	var view := String(args.get("--view", "follow"))
	var frames := int(args.get("--frames", 1))
	var fps := float(args.get("--fps", 24))
	var start := float(args.get("--time", cue(view)))
	var variant := String(args.get("--variant", "after"))
	if (DisplayServer.get_name() == "headless" or view not in SHOTS or not dir.is_absolute_path()
			or not models.is_absolute_path() or frames < 1 or fps <= 0 or start < 0
			or start + (frames - 1) / fps > DURATION or variant not in ["before", "after"]):
		printerr("Use off-screen rendering, external --models and --dir paths, a named camera and a time within the walk.")
		get_tree().quit(1)
		return
	var quality := Settings.POSTFX_IDS.find(args.get("--gfx", "high"))
	if quality < 0 or ProjectSettings.localize_path(dir).begins_with("res://"):
		get_tree().quit(1)
		return
	Settings.apply_preset(quality, false)
	if DirAccess.make_dir_recursive_absolute(dir) != OK or stage(models) != OK:
		get_tree().quit(1)
		return
	set_proposed(variant == "after")
	set_view(view)
	await RenderingServer.frame_post_draw
	for i in frames:
		seek_route(start + i / fps)
		await RenderingServer.frame_post_draw
		var name_part := "%s_%s_%04d.png" % [view, variant, i]
		var file := dir.path_join(name_part)
		if FileAccess.file_exists(file) or get_viewport().get_texture().get_image().save_png(file) != OK:
			get_tree().quit(1)
			return
	get_tree().quit()
