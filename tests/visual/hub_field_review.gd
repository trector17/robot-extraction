extends Node3D
## Opt-in Pilot Bay comparison. When embedded, call stage() on the ready node.
## Only the review scene knows about the external Blender exports.

const BAY := preload("res://scripts/hub/modules/pilot_bay.gd")
const VIEWS := ["player", "hero", "detail", "radio"]
const FLOOR_Y := 0.012
const BENCH_POS := Vector3(44.65, FLOOR_Y, 27.22)
const TECH_POS := Vector3(42.88, FLOOR_Y, 27.98)

var hub: Hub
var camera: Camera3D
var tech: Node3D
var bench: Node3D
var animation: AnimationPlayer
var task_lights: Node3D
var proposal: Node3D


# Build the gameplay location, with no map switch, HUD, input capture or progression.
class PilotBay extends Hub:
	func _ready() -> void:
		_build_environment()
		_moon.moon.visible = false  # settled indoor state
		_build_ground()
		pilot = HubPilot.new()
		pilot.position = Vector3(40.85, FLOOR_Y, 30.45)
		pilot.yaw = -0.41
		pilot.pitch = -0.20
		pilot.controls_enabled = false
		add_child(pilot)
		var bay := BAY.new()
		add_child(bay)
		bay.setup(self)
		bay.frame.rating_label.hide()  # floating build-rating UI, like the HUD
		modules["pilot_bay"] = bay
		_trim_shadows()


func _ready() -> void:
	if get_tree().current_scene == self:
		# Skip the gameplay autoload's deferred abandoned-run settlement.
		GameState.save_path = "user://hub_field_review_unused.json"
		_run.call_deferred()


func _load_model(path: String) -> Node3D:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(path, state) != OK:
		push_error("Cannot read review model %s" % path)
		return null

	# Runtime GLBs bypass the editor importer's mip generation. Keep the weave,
	# decals and roughness maps stable in the over-the-shoulder view.
	for texture in state.get_images():
		if texture is ImageTexture:
			var image := texture.get_image()
			if image and not image.has_mipmaps() and image.generate_mipmaps() == OK:
				texture.set_image(image)
	var model := doc.generate_scene(state) as Node3D
	if model:
		model.set_meta("review_asset", path.get_file().get_basename())
		for mesh in model.find_children("*", "MeshInstance3D", true, false):
			mesh.set_meta("no_auto_surface", true)
	return model


## Empty path stages only the existing bay, useful for baseline checks without art files.
func stage(models: String) -> Error:
	if hub:
		return ERR_ALREADY_IN_USE
	hub = PilotBay.new()
	hub.process_mode = Node.PROCESS_MODE_DISABLED
	add_child(hub)
	camera = Camera3D.new()
	camera.near = 0.02
	camera.far = hub.pilot.camera.far
	add_child(camera)
	camera.make_current()
	set_view("hero")
	proposal = Node3D.new()
	proposal.name = "RelayStation"
	add_child(proposal)
	if models.is_empty():
		return OK
	bench = _load_model(models.path_join("relay_bench.glb"))
	if not bench:
		return ERR_CANT_OPEN
	proposal.add_child(bench)
	bench.position = BENCH_POS
	tech = _load_model(models.path_join("shift_tech.glb"))
	if not tech:
		return ERR_CANT_OPEN
	proposal.add_child(tech)
	tech.position = TECH_POS
	tech.rotation.y = -0.25
	var players := tech.find_children("*", "AnimationPlayer", true, false)
	if players.size() != 1:
		return ERR_INVALID_DATA
	animation = players[0]
	animation.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	if not pose("Radio_Check", 2.25):
		return ERR_INVALID_DATA
	_build_task_lights()
	return OK


# In the proposal only: a warm overhead pool, cool spill from the instrument
# rack and the small inspection lamp on the right side of the worktop.
func _build_task_lights() -> void:
	task_lights = Node3D.new()
	task_lights.name = "TaskLighting"
	proposal.add_child(task_lights)
	var downlight := SpotLight3D.new()
	task_lights.add_child(downlight)
	downlight.transform = Hub.view(Vector3(42.4, 4.3, 30.1), Vector3(44.1, 0.6, 27.4))
	downlight.light_color = Color("ffcb93")
	downlight.spot_angle = 40.0
	downlight.spot_range = 8.0
	downlight.shadow_enabled = PostFX.quality() != "low"
	downlight.light_energy = 5.6
	downlight.light_specular = 0.22
	Hub.light(task_lights, BENCH_POS + Vector3(-0.63, 1.82, 0.43), Color("8ad8ff"), 0.6, 2.2).light_specular = 0.08
	Hub.light(task_lights, BENCH_POS + Vector3(0.5, 1.21, 0.28), Color("ffcb83"), 0.22, 0.7).light_specular = 0.13


func set_view(view: String) -> void:
	hub.pilot.model_root.visible = view in ["player", "pilot"]
	match view:
		"player", "pilot":
			# The pilot is frozen, so use its unobstructed spring-arm endpoint.
			var pilot := hub.pilot
			camera.transform = pilot.spring.global_transform.translated_local(Vector3.BACK * pilot.spring.spring_length)
			camera.fov = pilot.camera.fov
		"hero":
			camera.transform = Hub.view(Vector3(42.38, 1.63, 32.12), Vector3(44.1, 0.99, 27.53))
			camera.fov = 35.0
		"detail":
			camera.transform = Hub.view(Vector3(44.07, 1.46, 29.90), Vector3(44.7, 1.23, 27.38))
			camera.fov = 34.0
		"radio":
			camera.transform = Hub.view(Vector3(43.12, 1.46, 30.11), Vector3(43.21, 1.43, 27.95))
			camera.fov = 31.0


func set_proposed(enabled: bool) -> void:
	proposal.visible = enabled


func pose(clip: String, seconds: float) -> bool:
	if not animation or not animation.has_animation(clip):
		return false
	if animation.current_animation != clip:
		animation.play(clip)
	animation.seek(fposmod(seconds, animation.current_animation_length), true)
	return true


func _run() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		if arg.contains("="):
			args[arg.get_slice("=", 0)] = arg.get_slice("=", 1)
	var models := String(args.get("--models", ""))
	var dir := String(args.get("--dir", ""))
	var selection := String(args.get("--view", "all"))
	if selection == "pilot":
		selection = "player"
	var variant := String(args.get("--variant", "both"))
	var clip := String(args.get("--clip", "Radio_Check"))
	var start := float(args.get("--time", 2.25))
	var frames := int(args.get("--frames", 1))
	var fps := float(args.get("--fps", 24.0))
	var lighting := String(args.get("--lighting", "task"))
	if not models.is_absolute_path() or not dir.is_absolute_path() \
			or (selection != "all" and selection not in VIEWS) \
			or variant not in ["both", "before", "after"] or lighting not in ["task", "bay"] \
			or frames < 1 or fps <= 0.0:
		push_error("Provide absolute --dir= and --models= paths, a valid view, variant and positive frames/fps.")
		get_tree().quit(1)
		return
	if DirAccess.make_dir_recursive_absolute(dir) != OK or stage(models) != OK or not pose(clip, start):
		push_error("Cannot prepare Pilot Bay review. Check output path, models and clip.")
		get_tree().quit(1)
		return
	task_lights.visible = lighting == "task"
	if DisplayServer.get_name() == "headless":
		print("Pilot Bay staged: ", animation.get_animation_list())
		get_tree().quit()
		return
	for view in VIEWS:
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
