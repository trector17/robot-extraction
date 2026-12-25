extends Node3D
## Close-ups of the hand-modelled raid props the way WorldGen places them.
##   godot --path . --resolution 1280x720 res://tests/visual/world_prop_shots.tscn -- --dir=OUT [--only=cars]
const VIEWS := {
	"cars": [Vector3(7.5, 3.0, 9.5), Vector3(-1.0, 0.4, 0)],
	"car_near": [Vector3(-1.0, 1.7, 4.6), Vector3(-4.2, 0.6, 0)],
	"barrels": [Vector3(20, 2.2, 5.4), Vector3(20, 0.5, 0)],
	"tyres": [Vector3(32, 2.4, 6.0), Vector3(32, 0.5, 0)],
	"cartons": [Vector3(43.4, 1.5, 2.6), Vector3(44.2, 0.2, 0)],
}


func _ready() -> void:
	var dir := "/tmp"
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=")
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_SKY
	env.environment.sky = Sky.new()
	env.environment.sky.sky_material = ProceduralSkyMaterial.new()
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.85, 0.6, 0)
	sun.shadow_enabled = true
	sun.light_energy = 1.2
	add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(200, 200)
	ground.mesh = plane
	ground.material_override = StandardMaterial3D.new()
	ground.material_override.albedo_color = Color(0.36, 0.31, 0.25)
	add_child(ground)
	var g := WorldGen._Gen.new()
	g.root = Node3D.new()
	add_child(g.root)
	g.map_id = "rustfield"
	g.half = 240
	g.nc = 240
	g.grid.resize(g.nc * g.nc)
	g.rng = RandomNumberGenerator.new()
	g.rng.seed = 5
	g.drng.seed = 9137
	for i in 4:
		g._car(Vector3(-4 + (i % 2) * 5.4, 0, -(i / 2) * 5.0), 0.5 + i * 1.9, true)
	g._cover_piece("barrels", Vector3(18.4, 0, 0), "outer")
	g._cover_piece("barrels", Vector3(22.2, 0, -0.6), "outer")
	g._cover_piece("tires", Vector3(32, 0, 0), "outer")
	for i in 3:
		g._loose_tyre(Vector3(30.4 + i * 1.6, 0, 2.5), Transform3D(Basis.from_euler(Vector3(PI * 0.5 if i == 1 else 0.0, i, 0)), Vector3.ZERO), 0)
	g._finish()
	for i in 3:
		var holder := Node3D.new()
		holder.position = Vector3(43 + i * 1.3, 0, -0.2 * i)
		holder.rotation.y = 0.3 - i * 0.5
		add_child(holder)
		var built := ContainerModels.build(holder, "scrap_heap" if i == 2 else "box", Vector3(1.4, 0.6, 1.2) if i == 2 else Vector3(0.7, 0.55, 0.7), Color(0.65, 0.5, 0.3), 11 + i * 3)
		if i == 1:
			(built["lid"] as Node3D).rotation = built["lid_open"]
	var cam := Camera3D.new()
	cam.fov = 50
	add_child(cam)
	cam.make_current()
	for view: String in VIEWS:
		if only != "" and view != only:
			continue
		cam.look_at_from_position(VIEWS[view][0], VIEWS[view][1])
		for i in 4:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, view])
	get_tree().quit()
