extends Node3D
## The ten container liveries, then a stretch of the Container Port.
## Run off-screen: godot --path . --resolution 1280x720 res://tests/container_shots.tscn -- --dir=/tmp/containers
## --raid=SEED shows the Container Port of a real raid instead; --old draws it
## with the code-built boxes, for comparing pictures and draw calls.

var out := "/tmp/containers"
var only := ""
var raid := -1
var cam := Camera3D.new()


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--dir="):
			out = arg.trim_prefix("--dir=")
		if arg.begins_with("--only="):
			only = arg.trim_prefix("--only=")
		if arg.begins_with("--raid="):
			raid = int(arg.trim_prefix("--raid="))
		if arg == "--old":
			ShippingContainers._available = 0
	DirAccess.make_dir_recursive_absolute(out)
	if raid >= 0:
		await _raid()
		get_tree().quit()
		return
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.56, 0.68, 0.76)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.78, 0.84, 0.96)
	env.ambient_light_energy = 0.35
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, 38, 0)
	sun.light_energy = 1.1
	sun.light_color = Color(1, 0.9, 0.76)
	sun.shadow_enabled = true
	add_child(sun)
	cam.environment = env
	cam.fov = 45
	add_child(cam)
	cam.current = true
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.mesh = BoxMesh.new()
	(floor_mesh.mesh as BoxMesh).size = Vector3(300, 0.2, 300)
	floor_mesh.position.y = -0.1
	floor_mesh.material_override = SurfaceMats.family("asphalt", false)
	add_child(floor_mesh)

	var row := Node3D.new()
	add_child(row)
	for i in 10:
		_box(row, 6.1, i, Vector3((i % 5) * 6.6, 0, (i / 5) * -7.0), 0.0)
	await _shot(Vector3(13.2, 9.5, 23), Vector3(13.2, 0.6, -3), "sides_20.png")
	await _shot(Vector3(4.2, 1.7, 5.0), Vector3(0.6, 1.3, 0), "close_20.png")
	row.free()
	row = Node3D.new()
	add_child(row)
	for i in 10:
		_box(row, 12.2, i, Vector3((i % 2) * 12.8, 0, (i / 2) * -8.0), PI if i % 2 else 0.0)
	await _shot(Vector3(6.4, 13, 24), Vector3(6.4, 0, -10), "sides_40.png")
	row.free()
	row = Node3D.new()
	add_child(row)
	for i in 10:
		_box(row, 6.1, i, Vector3((i % 5) * 3.2, 0, (i / 5) * -9.0), -PI * 0.5 if i < 5 else PI * 0.5)
	await _shot(Vector3(6.4, 2.6, 12), Vector3(6.4, 1.6, 0), "doors.png")
	await _shot(Vector3(0.6, 1.6, 5.8), Vector3(0.1, 1.35, 3), "door_close.png")
	await _shot(Vector3(6.4, 2.6, -21), Vector3(6.4, 1.6, -9), "ends.png")
	row.free()

	var g := WorldGen._Gen.new()
	g.root = Node3D.new()
	add_child(g.root)
	g.half = 80
	g.nc = 80
	g.grid.resize(g.nc * g.nc)
	g.map_id = "rustfield"
	g.rng = RandomNumberGenerator.new()
	g.rng.seed = 24
	var district := {"name": "Port", "rect": Rect2(-50, -50, 100, 100), "zone": "outer"}
	g._container_props(district, true)
	g._container_props(district, false)
	g._finish()
	await _shot(Vector3(-46, 2.2, 6.5), Vector3(0, 2.4, 0), "lane.png")
	await _shot(Vector3(-55, 22, 60), Vector3(0, 0, 0), "yard.png")
	get_tree().quit()


func _raid() -> void:
	GameState.save_path = "user://container_shots.json"
	GameState.new_game()
	var world: Node = (load("res://scripts/deploy/deploy_world.gd") as GDScript).new()
	world.set_meta("seed", raid)
	add_child(world)
	for i in 3:
		await get_tree().process_frame
	var sky: Weather = world.weather
	sky.auto_cycle = false
	sky.advance_time = false
	sky.hour = 15.0
	sky.force("clear")
	add_child(cam)
	cam.fov = 60
	cam.current = true
	for layer in get_tree().root.find_children("*", "CanvasLayer", true, false):
		(layer as CanvasLayer).visible = false
	var port := Rect2()
	for d: Dictionary in WorldGen.config("rustfield").districts:
		if d.style == "containers" and d.name == "Container Port":
			port = Rect2(d.center[0] - d.size[0] * 0.5, d.center[1] - d.size[1] * 0.5, d.size[0], d.size[1])
	var mid := Vector3(port.get_center().x, 0, port.get_center().y)
	print("port ", port)
	for i in 20:
		await get_tree().process_frame
	await _shot(mid + Vector3(-port.size.x * 0.5, 30, port.size.y * 0.75), mid, "raid_yard.png")
	await _shot(mid + Vector3(-port.size.x * 0.42, 2.4, 0), mid + Vector3(0, 2, 0), "raid_lane_x.png")
	for prop: Node3D in get_tree().root.find_children("freight*", "Node3D", true, false):
		if not prop.has_meta("review_asset"):
			continue
		var body: MeshInstance3D = prop.find_children("*", "MeshInstance3D", true, false)[0]
		var at := body.global_transform * body.mesh.get_aabb().get_center()
		print("freight prop at ", at, " livery ", prop.get_meta("livery", -1))
		await _shot(at + Vector3(5.5, 1.6, 6.5), at, "raid_prop_a.png")
		await _shot(at + Vector3(-5.5, 1.6, -6.5), at, "raid_prop_b.png")
		await _shot(at + Vector3(-5.5, 1.6, 6.5), at, "raid_prop_c.png")
		break
	var picks: Array = world.find_children("WorldGen", "Node3D", true, false)[0].get_meta("shipping_containers", [])
	print("boxes on the map ", picks.size())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameState.save_path))


func _box(parent: Node3D, length_m: float, livery: int, at: Vector3, turn: float) -> void:
	var node := MeshInstance3D.new()
	node.mesh = ShippingContainers.mesh(length_m, 0)
	var paint := ShippingContainers.material(length_m).duplicate() as ShaderMaterial
	var look := ShippingContainers.look_of(livery, at)
	paint.set_shader_parameter("single", Vector4(look.r, look.g, look.b, look.a))
	node.material_override = paint
	node.position = at + Vector3.UP * 1.3
	node.rotation.y = turn
	parent.add_child(node)


func _shot(eye: Vector3, target: Vector3, file: String) -> void:
	if only != "" and not file.begins_with(only):
		return
	cam.position = eye
	cam.look_at(target)
	for i in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join(file))
	print("shot ", file, " draws ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		" tris ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
