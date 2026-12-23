extends Node3D
## Standalone, external LOD2 study. No model or gameplay dependencies.
## See docs/far-shadow-study.md for commands and counter interpretation.
const Shadow := preload("res://tests/visual/far_shadow.gd")
const GROUPS := {"yard": ["yard_lift", "salvage_pallet"], "bench": ["relay_bench"],
	"rig": ["yard_lift_rig", "salvage_pallet_rig"]}
var camera: Camera3D
var parts: Array[MeshInstance3D] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		var kv := arg.trim_prefix("--").split("=", true, 1)
		if kv.size() == 2:
			args[kv[0]] = kv[1]
	var group := String(args.get("group", "yard"))
	var models := String(args.get("models", ""))
	var out := String(args.get("out", ""))
	var capture := DisplayServer.get_name() != "headless"
	if group not in GROUPS or not _external(models):
		_fail("Supply --models=/absolute/model/folder and --group=yard|bench|rig.")
		return
	if capture and (not _external(out) or DirAccess.make_dir_recursive_absolute(out) != OK):
		_fail("Supply --out=/absolute/output/folder outside the project.")
		return
	for asset in GROUPS[group]:
		if not _load_prop(models, asset):
			_fail("Invalid LOD2 model: " + asset)
			return
	var original := []
	if capture:
		_stage()
		original = await _record(group, "original", out)
		if original.size() != 2:
			_fail("Could not save the original PNGs.")
			return
	var studies := []
	for part in parts:
		var study := Shadow.new()
		if study.attach(part) != OK:
			_fail("The caster requires opaque indexed surfaces and static or rigid skinning.")
			return
		studies.append(study)
		var indices := 0
		for i in part.mesh.get_surface_count():
			indices += part.mesh.surface_get_array_index_len(i)
		if study.caster.mesh.surface_get_array_index_len(0) != indices:
			_fail("Shadow triangle count changed.")
			return
		print(part.get_path(), " shadow surfaces ", part.mesh.get_surface_count(), " -> 1, triangles ", indices / 3)
	if capture:
		var proxy := await _record(group, "proxy", out)
		if proxy.size() != 2:
			_fail("Could not save the comparison PNGs.")
			return
		for i in 2:
			print(["near", "far"][i], " identical image bytes: ", original[i] == proxy[i])
	for study in studies:
		study.detach()
	get_tree().quit()


func _external(path: String) -> bool:
	return path.is_absolute_path() and not path.contains("://") \
			and not ProjectSettings.localize_path(path.simplify_path()).begins_with("res://")


func _fail(message: String) -> void:
	push_error(message)
	get_tree().quit(1)


func _load_prop(folder: String, asset: String) -> bool:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_file(folder.path_join(asset + "_lod2.glb"), state) != OK:
		return false
	for texture in state.get_images():
		if texture is ImageTexture:
			var image := texture.get_image()
			if image and not image.has_mipmaps() and image.generate_mipmaps() == OK:
				texture.set_image(image)
	var model := document.generate_scene(state) as Node3D
	if not model:
		return false
	model.name = asset
	add_child(model)
	if asset.begins_with("salvage_pallet"):
		model.position.z = 1.8
	var meshes := model.find_children("*", "MeshInstance3D", true, false)
	if meshes.size() != 1:
		return false
	meshes[0].set_meta("no_auto_surface", true)
	parts.append(meshes[0])
	if asset.ends_with("_rig"):
		var players := model.find_children("*", "AnimationPlayer", true, false)
		if players.size() != 1 or not players[0].has_animation("Pallet_Lift"):
			return false
		players[0].callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		players[0].play("Pallet_Lift")
		players[0].seek(4.5, true)
	return true


func _record(group: String, mode: String, out: String) -> Array:
	var images := []
	for view in ["near", "far"]:
		_view(group, view == "far")
		for frame in 3:
			await RenderingServer.frame_post_draw
		var id := "%s_%s_%s" % [group, view, mode]
		var calls := Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
		var visible_calls := get_viewport().get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, calls)
		var shadow_calls := get_viewport().get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, calls)
		print(id, " visible draws ", visible_calls, ", shadow draws ", shadow_calls)
		var image := get_viewport().get_texture().get_image()
		if not image or image.save_png(out.path_join(id + ".png")) != OK:
			return []
		images.append(image.get_data())
	return images


func _view(kind: String, faraway: bool) -> void:
	var bench := kind == "bench"
	var target := Vector3(0, 1.05 if bench else 1.25, 0)
	var delta := Vector3(-0.42, 0.15, 0.90) if bench else Vector3(0.81, 0.25, 0.60)
	var distance := 4.5 if bench else 7.7
	camera.fov = 35.0
	if faraway:
		delta.y = 0.056
		distance = 36.0
		camera.fov = 58.0
	camera.look_at_from_position(target + delta.normalized()*distance, target)


func _stage() -> void:
	var root := get_viewport()
	root.scaling_3d_scale = 1.0
	camera = Camera3D.new()
	camera.near = 0.05
	camera.far = 130.0
	add_child(camera)
	camera.make_current()
	root.positional_shadow_atlas_size = 0
	root.msaa_3d = Viewport.MSAA_DISABLED
	root.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	root.use_taa = false
	root.use_debanding = false
	var world := WorldEnvironment.new()
	var sky := Environment.new()
	sky.background_mode = Environment.BG_COLOR
	sky.background_color = Color("647283")
	sky.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	sky.ambient_light_color = Color("b7cdea")
	sky.ambient_light_energy = 0.78
	sky.tonemap_mode = Environment.TONE_MAPPER_ACES
	sky.tonemap_exposure = 1.13
	world.environment = sky
	add_child(world)
	var light := DirectionalLight3D.new()
	add_child(light)
	light.look_at_from_position(Vector3(-2.5, 5.2, 4.4), Vector3.ZERO)
	light.light_color = Color("ffe6c3")
	light.light_energy = 2.75
	light.light_specular = 0.35
	light.shadow_enabled = true
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	light.directional_shadow_max_distance = 47.0
	light.shadow_bias = 0.025
	light.shadow_normal_bias = 1.1
	light.shadow_opacity = 0.90
	light.shadow_blur = 1.3
	RenderingServer.directional_shadow_atlas_set_size(2048, true)
	var rim := DirectionalLight3D.new()
	add_child(rim)
	rim.look_at_from_position(Vector3(1.5, 1.2, -2.0), Vector3.ZERO)
	rim.light_color = Color("b0cafa")
	rim.light_energy = 0.68
	rim.light_specular = 0.46
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(140, 140)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("57626d")
	material.roughness = 0.94
	plane.material = material
	ground.mesh = plane
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ground.position.y = -0.001
	add_child(ground)
