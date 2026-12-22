extends Node
## Render the actual parts for design review and the optional Parts Lab
## list. On a private display run this scene at 1450x1000 with -- --dir=...
## A second run with --pack-only can rebuild just the thumbnail sheet.

const TILE := Vector2i(174, 120)
const COLUMNS := 12
const YAW := {"chassis": 3.89, "head": 3.74, "core": 0.51, "weapon": -2.167, "chip": 0.341, "legs": 3.93}
const PITCH := {"chassis": -0.24, "head": -0.194, "core": -0.184, "weapon": -0.331, "chip": -0.331, "legs": -0.164}

var _dir := "user://catalog_portraits"
var _camera: Camera3D


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	for arg in args:
		if arg.begins_with("--dir="):
			_dir = arg.trim_prefix("--dir=")
	if DirAccess.make_dir_recursive_absolute(_dir) != OK:
		push_error("Cannot create " + _dir)
		get_tree().quit(1)
		return
	var ids := PartDB.parts.keys()
	if not "--pack-only" in args:
		if DisplayServer.get_name() == "headless":
			push_error("Portraits need an offscreen renderer.")
			get_tree().quit(1)
			return
		_light_stage()
		for id in ids:
			if not await _capture(id):
				push_error("Failed to render " + str(id))
				get_tree().quit(1)
				return
	ids.sort()
	get_tree().quit(0 if _pack(ids) else 1)


func _pack(ids: Array) -> bool:
	var sheet := Image.create_empty(COLUMNS * TILE.x, ceili(float(ids.size()) / COLUMNS) * TILE.y, false, Image.FORMAT_RGB8)
	var index := {}
	for i in ids.size():
		var image := Image.load_from_file(_dir.path_join(ids[i] + ".png"))
		if not image or image.is_empty():
			push_error("Missing portrait for " + str(ids[i]))
			return false
		image.convert(Image.FORMAT_RGB8)
		image.resize(TILE.x, TILE.y, Image.INTERPOLATE_LANCZOS)
		var at := Vector2i(i % COLUMNS, floori(float(i) / COLUMNS)) * TILE
		sheet.blit_rect(image, Rect2i(Vector2i.ZERO, TILE), at)
		index[ids[i]] = [at.x, at.y, TILE.x, TILE.y]
	var manifest := FileAccess.open(_dir.path_join("catalog_portraits.json"), FileAccess.WRITE)
	if not manifest or sheet.save_webp(_dir.path_join("portraits.webp"), true, 0.93) != OK:
		push_error("Cannot write the portrait sheet")
		return false
	manifest.store_string(JSON.stringify(index, "\t") + "\n")
	print("Packed ", ids.size(), " part portraits at ", TILE)
	return true


func _light_stage() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("121c26")
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.95
	env.tonemap_white = 5.0
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("d3dfff")
	env.ambient_light_energy = 0.48
	var mat := ProceduralSkyMaterial.new()
	mat.sky_top_color = Color("364557")
	mat.sky_horizon_color = Color("f1faff")
	mat.ground_horizon_color = Color("e1ad7d")
	mat.ground_bottom_color = Color("121d30")
	env.sky = Sky.new()
	env.sky.sky_material = mat
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	_light(Vector3(-2.1, 2.7, 1.8), Color("ffebd3"), 1.25, true)
	_light(Vector3(2.4, 2.7, -2), Color("9ddeff"), 1.83)
	_light(Vector3(2.4, 0.9, 2.8), Color("a8d8ff"), 0.71)
	_light(Vector3(-1.75, -0.74, -3.1), Color("ffa467"), 1.64)
	_camera = Camera3D.new()
	add_child(_camera)
	_camera.current = true
	_camera.fov = 29
	get_viewport().msaa_3d = Viewport.MSAA_4X


func _light(from: Vector3, color: Color, power: float, shadow: bool = false) -> void:
	var light := DirectionalLight3D.new()
	add_child(light)
	light.look_at_from_position(from, Vector3.ZERO)
	light.light_color = color
	light.light_energy = power
	light.shadow_enabled = shadow
	light.directional_shadow_max_distance = 6.5
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	light.shadow_bias = 0.026


func _capture(id: String) -> bool:
	var body := Node3D.new()
	add_child(body)
	if not RobotModels.attach(body, id, "player"):
		body.free()
		return false
	var slot: String = PartDB.get_part(id).slot
	body.rotation.y = YAW[slot]
	if slot == "chip":
		body.rotation.x = 1.02
	_camera.rotation.x = PITCH[slot]
	# Frame the projection of the actual vertices. A diagonal weapon's
	# bounding box would waste most of the image on empty space.
	var verts := PackedVector3Array()
	var view := Transform3D(_camera.basis.inverse(), Vector3.ZERO)
	for node in body.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		var xf := view * mesh.global_transform
		for surface in mesh.mesh.get_surface_count():
			var points: PackedVector3Array = mesh.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			verts.append_array(xf * points)
	var box := AABB(verts[0], Vector3.ZERO)
	for point in verts:
		box = box.expand(point)
	var center := box.get_center()
	var dist := 0.0
	var size := get_viewport().get_visible_rect().size
	var half := tan(deg_to_rad(_camera.fov * 0.5))
	for v in verts:
		var p := v - center
		dist = maxf(dist, p.z + maxf(absf(p.x) * size.y / size.x, absf(p.y)) * 1.164 / half)
	_camera.position = _camera.basis * (center + Vector3.BACK * dist)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	body.free()
	return image.save_png(_dir.path_join(id + ".png")) == OK
