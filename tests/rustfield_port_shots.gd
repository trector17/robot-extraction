extends Node3D
## Fixed views of the procedural freight and hoist pieces.
## Run off-screen: godot --path . --resolution 1280x720 res://tests/rustfield_port_shots.tscn -- --dir=/tmp/port

func _ready() -> void:
	var out := "/tmp/port"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--dir="):
			out = arg.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(out)
	var g := WorldGen._Gen.new()
	g.root = self
	g.half = 80
	g.nc = 80
	g.grid.resize(g.nc * g.nc)
	g.map_id = "rustfield"
	g.rng = RandomNumberGenerator.new()
	g.rng.seed = 24
	g.fam = "concrete"
	g.vbox(g.xf(Vector3.DOWN * 0.1), Vector3(120, 0.2, 120), Color(0.47, 0.46, 0.43))
	g._gantry(Vector3.ZERO, {"name": "Container Port"}, 0)
	var port := WorldGen.RustfieldPort.new()
	g._container(Vector3(-5, 0, 9), 0.0, 6.1, 2, "outer", port)
	g._container(Vector3(-8, 0, -10), 0.0, 12.2, 3, "outer", port)
	g._container(Vector3(8, 0, -10), PI * 0.5, 6.1, 1, "outer", port)
	g._container(Vector3(0, 0, -18), 0.0, 12.2, 2, "outer", port)
	port.build_doors(self, WorldGen._Geo.new(), g.mat_w)
	g._finish()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.56, 0.68, 0.76)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.78, 0.84, 0.96)
	env.ambient_light_energy = 0.65
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 49, 0)
	sun.light_energy = 1.7
	sun.light_color = Color(1, 0.87, 0.7)
	sun.shadow_enabled = true
	add_child(sun)
	var cam := Camera3D.new()
	cam.environment = env
	cam.fov = 48
	add_child(cam)
	cam.current = true
	await _shot(cam, Vector3(16, 6.5, 33), Vector3(0, 10.8, 0), out.path_join("gantry.png"))
	await _shot(cam, Vector3(1.7, 1.8, 11.7), Vector3(-2.3, 1.5, 9), out.path_join("doors.png"))
	get_tree().quit()


func _shot(cam: Camera3D, eye: Vector3, target: Vector3, path: String) -> void:
	cam.position = eye
	cam.look_at(target)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var result := get_viewport().get_texture().get_image().save_png(path)
	if result != OK:
		push_error(error_string(result))
