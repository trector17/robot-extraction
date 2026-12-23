extends Node3D
## Opt-in, frozen Container Port comparison. The same generated map, weather,
## and camera serve both captures. Only the three external models toggle.

const MAP_SEED := 20417
const Controls := preload("res://scripts/input/controls_config.gd")
const VIEWS := ["pilot", "hero", "detail"]
const STARTER := {"chassis": "light_frame", "head": "scrap_visor", "legs": "scout_wheels",
	"weapon_r": "scrap_rifle", "weapon_l": "buzz_saw", "core": "battery_core"}
var map_id := "rustfield"
var info: Dictionary
var gantries: Array[Vector3] = []
var weather: Weather
var camera: Camera3D
var models: Node3D
var robot: Node3D
var anchor: Vector3
var chest_height: float


func _ready() -> void:
	if get_tree().current_scene == self:
		_run.call_deferred()


func build_map(hour: float) -> void:
	seed(MAP_SEED)
	var rng := RandomNumberGenerator.new()
	rng.seed = MAP_SEED
	weather = Weather.new()
	add_child(weather)
	weather.setup(map_id, rng)
	weather.auto_cycle = false
	weather.advance_time = false
	# Match DeployWorld's map inputs without beginning a run or spawning AI.
	var cfg := MapDB.get_map(map_id)
	var keep := [{"pos": MapDB.v3(cfg.spawn), "radius": 18.0}]
	for e in MapDB.extracts(map_id):
		keep.append({"pos": MapDB.v3(e.pos), "radius": MapDB.extract_radius() + 8.0})
	for zone in cfg.zones.values():
		for entry in zone.get("roster", []):
			if entry.get("at") is Array:
				keep.append({"pos": MapDB.v3(entry.at), "radius": 9.0})
	info = WorldGen.build(self, map_id, rng, keep)
	ShadowTrim.trim(self)
	DrawDistance.attach(self)
	Skyline.attach(self)
	weather.hour = hour
	weather.force("clear")
	weather.process_mode = Node.PROCESS_MODE_DISABLED
	for mark in info.landmarks:
		if String(mark.name).begins_with("Container Port Gantry"):
			gantries.append(mark.pos)


func setup(models_dir: String, hour: float = 15.25) -> bool:
	build_map(hour)
	if gantries.is_empty():
		push_error("The map seed did not generate the Container Port gantry")
		return false
	anchor = gantries[0]
	print("Rustfield gantry ", anchor, " at ", weather.hour, " h")
	# A single clear apron beneath the crane. Keep the reviewed forklift
	# and its load in their shared local coordinates (Blender -Y -> Godot +Z).
	models = Node3D.new()
	models.name = "ReviewAssets"
	models.position = anchor
	add_child(models)
	var lift_pose := Transform3D(Basis(Vector3.UP, deg_to_rad(132)), Vector3(-1.89, 0, -1.16))
	var poses := {
		"yard_lift": lift_pose,
		"salvage_pallet": lift_pose.translated_local(Vector3.BACK * 1.80),
		"freight": Transform3D(Basis(Vector3.UP, deg_to_rad(-121)), Vector3(2.63, 0, 2.83)),
	}
	for key in poses:
		var item := load_model(models_dir.path_join(key + ".glb"))
		if item == null:
			return false
		item.name = key
		item.transform = poses[key]
		models.add_child(item)
	camera = Camera3D.new()
	camera.far = Settings.draw_distance_m()
	add_child(camera)
	camera.current = true
	robot = Node3D.new()
	robot.name = "StarterRobot"
	add_child(robot)
	var built := RobotBuilder.build(robot, STARTER, "player")
	chest_height = float(built.chest_height)
	robot.process_mode = Node.PROCESS_MODE_DISABLED
	robot.position = anchor + Vector3(2.67, 0, -4.45)
	robot.rotation.y = PI
	set_view("hero")
	return true


static func load_model(path: String) -> Node3D:
	var gltf := GLTFDocument.new()
	var state := GLTFState.new()
	var err := gltf.append_from_file(path, state)
	if err != OK:
		push_error("Cannot load %s (%s)" % [path, error_string(err)])
		return null
	var model := gltf.generate_scene(state) as Node3D
	if model == null:
		return null
	model.set_meta("review_asset", path.get_file().get_basename())
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		mesh.set_meta("no_auto_surface", true)
		# Runtime GLTFDocument imports can omit the editor-generated mip chain.
		# Avoid shimmering paint and stencils when the camera pulls back.
		for i in mesh.mesh.get_surface_count():
			var mat := mesh.get_active_material(i) as BaseMaterial3D
			if mat == null:
				continue
			for slot in [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_METALLIC, BaseMaterial3D.TEXTURE_ROUGHNESS]:
				var tex := mat.get_texture(slot) as ImageTexture
				if tex != null and not tex.has_meta("review_mips"):
					var image := tex.get_image()
					if image != null and not image.has_mipmaps() and image.generate_mipmaps() == OK:
						tex.set_image(image)
					tex.set_meta("review_mips", true)
	return model


func set_proposed(enabled: bool) -> void:
	models.visible = enabled


func set_view(view: String) -> void:
	robot.visible = view == "pilot"
	match view:
		"pilot":
			var pitch := deg_to_rad(13)
			var length := Controls.num("camera", "tp_spring_length", 6.5)
			var eye := chest_height + Controls.num("camera", "tp_height", 0.9)
			var offset := Vector3(-2.47, eye + length * sin(pitch), -length * cos(pitch))
			camera.position = robot.position + offset
			camera.look_at(camera.position + Vector3(0, -sin(pitch), cos(pitch)))
			camera.fov = Controls.num("camera", "tp_fov", 72.0)
		"hero":
			camera.position = anchor + Vector3(-0.47, 2.43, -8.93)
			camera.look_at(anchor + Vector3(0.13, 1.20, -0.25))
			camera.fov = 39
		"detail":
			camera.position = anchor + Vector3(0.15, 1.61, -5.84)
			camera.look_at(anchor + Vector3(-1.05, 0.85, -1.83))
			camera.fov = 43


func _run() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		var kv := arg.trim_prefix("--").split("=", true, 1)
		if kv.size() == 2:
			args[kv[0]] = kv[1]
	var view := String(args.get("view", "all"))
	var variant := String(args.get("variant", "both"))
	var dir := String(args.get("dir", ""))
	var folder := String(args.get("models", ""))
	var hour := String(args.get("hour", "15.25"))
	if (not dir.is_absolute_path() or not folder.is_absolute_path()
			or (view != "all" and view not in VIEWS) or variant not in ["both", "before", "after"]
			or not hour.is_valid_float() or float(hour) < 0 or float(hour) >= 24):
		push_error("Use --models=/abs/folder --dir=/abs/output --view=all|pilot|hero|detail --variant=both|before|after --hour=15.25")
		get_tree().quit(1)
		return
	if DisplayServer.get_name() == "headless":
		push_error("PNG review requires an off-screen renderer. Use rustfield_field_test.tscn for headless checks.")
		get_tree().quit(1)
		return
	if DirAccess.make_dir_recursive_absolute(dir) != OK or not setup(folder, float(hour)):
		get_tree().quit(1)
		return
	for shot in VIEWS:
		if view != "all" and view != shot:
			continue
		set_view(shot)
		for pass_name in ["before", "after"]:
			if variant != "both" and variant != pass_name:
				continue
			set_proposed(pass_name == "after")
			await get_tree().process_frame
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var filename := dir.path_join("rustfield_%s_%s.png" % [shot, pass_name])
			var frame := get_viewport().get_texture().get_image()
			if frame.save_png(filename) != OK:
				push_error("Cannot write " + filename)
				get_tree().quit(1)
				return
			print("Saved ", filename, " ", frame.get_size())
	get_tree().quit()
