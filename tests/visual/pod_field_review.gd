extends "res://tests/visual/hub_field_review.gd"
## Occupied public link pod 05. The chair and pilot share one origin and clock.
## This review is independent of the NPC swap and link state machines.

const POD_VIEWS := ["aisle", "hero", "visor", "controls", "hinge"]
const MARK := Transform3D(Basis(Vector3.LEFT, Vector3.UP, Vector3.FORWARD), Vector3(35.9, 0, 35.6))
const LINK := "Pod_Link"
const PERIOD := 10.0

var pod: BayPod
var chair_animation: AnimationPlayer


func stage(models: String) -> Error:
	var result := super.stage("")
	if result != OK:
		return result
	var bay := hub.modules["pilot_bay"] as BAY
	pod = bay.pod(5)
	if not pod or not pod.occupied or not pod.global_position.is_equal_approx(MARK.origin):
		return ERR_INVALID_DATA
	_build_task_lights()
	set_proposed(false)
	if models.is_empty():
		return OK

	# Keep the world-space transform on each model for independent LOD swaps.
	bench = _load_model(models.path_join("link_chair.glb"))
	tech = _load_model(models.path_join("seated_pilot.glb"))
	if not bench or not tech:
		if bench:
			bench.free()
		if tech:
			tech.free()
		return ERR_CANT_OPEN
	chair_animation = _attach(bench)
	animation = _attach(tech)
	if not chair_animation or not animation or not pose(LINK, 0.0):
		return ERR_INVALID_DATA
	_patch_leads()
	set_proposed(true)
	return OK


func _attach(model: Node3D) -> AnimationPlayer:
	proposal.add_child(model)
	model.transform = MARK
	var players := model.find_children("*", "AnimationPlayer", true, false)
	if players.size() != 1:
		return null
	var player := players[0] as AnimationPlayer
	if not player.has_animation(LINK) or not is_equal_approx(player.get_animation(LINK).length, PERIOD):
		return null
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	return player


func _patch_leads() -> void:
	# The original wall and floor leads are children of BayPod. Bridge the
	# replacement service sockets to the same endpoints in the Pilot Bay.
	var patch := Node3D.new()
	patch.name = "SupplyLeads"
	proposal.add_child(patch)
	patch.position = MARK.origin
	var jackets := [BayKit.rubber(), BayKit.rubber(Color("161b29")), BayKit.rubber(Color("6f2e1c"))]
	for i in 3:
		var x := (i - 1) * 0.07
		BayKit.cable(patch, Vector3(x, 2.2, 1.24), Vector3(x * 2.0, 4.3, 2.35), -0.15, 0.025, jackets[i], 9)
		BayKit.cable(patch, Vector3(x, 0.35, 1.24), Vector3(x * 1.5 + 0.5, 0.05, 1.7), 0.05, 0.022, jackets[i], 6)


func pose(clip: String, seconds: float) -> bool:
	if clip != LINK or not chair_animation or not super.pose(clip, seconds):
		return false
	if chair_animation.current_animation != clip:
		chair_animation.play(clip)
	chair_animation.seek(fposmod(seconds, PERIOD), true)
	return true


func set_proposed(enabled: bool) -> void:
	super.set_proposed(enabled)
	pod.visible = not enabled


func _build_task_lights() -> void:
	# A neutral lighting comparison. These remain on during both versions.
	task_lights = Node3D.new()
	task_lights.name = "TaskLighting"
	add_child(task_lights)
	var lamp := SpotLight3D.new()
	task_lights.add_child(lamp)
	lamp.transform = MARK * Hub.view(Vector3(1.38, 3.04, 2.47), Vector3(0, 1.22, -0.14))
	lamp.light_color = Color("ffd9ad")
	lamp.light_energy = 1.55
	lamp.spot_angle = 40.0
	lamp.spot_range = 6.0
	lamp.light_specular = 0.34
	lamp.shadow_enabled = PostFX.quality() != "low"
	var display := Hub.light(task_lights, MARK * Vector3(-0.68, 1.65, 0.11), Color("9ae5ff"), 0.20, 1.4)
	display.light_specular = 0.27
	var rim := Hub.light(task_lights, MARK * Vector3(0.87, 2.05, -0.94), Color("7bc8ff"), 0.6, 2.1)
	rim.light_specular = 0.32


func set_view(view: String) -> void:
	match view:
		"aisle":
			camera.transform = MARK * Hub.view(Vector3(-1.12, 1.80, 5.51), Vector3(0, 1.29, -0.1))
			camera.fov = 43.0
		"hero":
			camera.transform = MARK * Hub.view(Vector3(2.56, 2.17, 4.63), Vector3(0.2, 0.98, 0.18))
			camera.fov = 39.0
		"visor":
			camera.transform = MARK * Hub.view(Vector3(0.376, 1.678, 0.866), Vector3(0, 1.568, -0.204))
			camera.fov = 29.0
		"controls":
			camera.transform = MARK * Hub.view(Vector3(0.58, 1.30, 0.594), Vector3(0.365, 0.978, 0.205))
			camera.fov = 28.0
		"hinge":
			camera.transform = MARK * Hub.view(Vector3(1.49, 2.279, 0.208), Vector3(0, 1.865, -0.469))
			camera.fov = 39.0


func _run() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		if arg.contains("="):
			args[arg.get_slice("=", 0)] = arg.get_slice("=", 1)
	var models := String(args.get("--models", ""))
	var dir := String(args.get("--dir", ""))
	var selection := String(args.get("--view", "all"))
	var variant := String(args.get("--variant", "both"))
	var clip := String(args.get("--clip", LINK))
	var start := float(args.get("--time", 0.0))
	var frames := int(args.get("--frames", 1))
	var fps := float(args.get("--fps", 24.0))
	var lighting := String(args.get("--lighting", "task"))
	if not models.is_absolute_path() or not dir.is_absolute_path() \
			or (selection != "all" and selection not in POD_VIEWS) \
			or variant not in ["both", "before", "after"] or lighting not in ["task", "bay"] \
			or frames < 1 or fps <= 0.0:
		push_error("Use absolute --dir= and --models= paths, --view=all|aisle|hero|visor|controls|hinge and positive frames/fps.")
		get_tree().quit(1)
		return
	if stage(models) != OK or not pose(clip, start) or DirAccess.make_dir_recursive_absolute(dir) != OK:
		push_error("Cannot stage pod 05. Check models, clip and output folder.")
		get_tree().quit(1)
		return
	task_lights.visible = lighting == "task"
	if DisplayServer.get_name() == "headless":
		print("Link pod staged: ", animation.get_animation_list())
		get_tree().quit()
		return
	for view in POD_VIEWS:
		if selection != "all" and selection != view:
			continue
		set_view(view)
		for version in ["before", "after"]:
			if variant != "both" and version != variant:
				continue
			set_proposed(version == "after")
			await RenderingServer.frame_post_draw
			for i in frames:
				pose(clip, start + i / fps)
				await RenderingServer.frame_post_draw
				var suffix := "_%04d" % i if frames > 1 else ""
				var path := dir.path_join("%s_%s%s.png" % [view, version, suffix])
				if get_viewport().get_texture().get_image().save_png(path) != OK:
					push_error("Cannot save %s" % path)
					get_tree().quit(1)
					return
				print("Saved ", path)
	get_tree().quit()
