extends Node3D
## Hub characters on the new pilot body, one pose each.
## tests/visual/npc_pilot_shots.tscn -- --dir=/tmp/npc


func _ready() -> void:
	var dir := "/tmp/npc"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--dir="):
			dir = arg.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	_stage()
	var cam := Camera3D.new()
	cam.fov = 32
	add_child(cam)
	cam.current = true
	# Row 1: a walk cycle. Row 2: poses. Row 3: a crowd of looks.
	var crowd := PlazaCrowd.new()
	add_child(crowd)
	crowd.set_process(false)
	for i in 6:
		var w := PlazaCrowd.Walker.new()
		w.node = Node3D.new()
		crowd.add_child(w.node)
		w.node.position.x = (i - 2.5) * 1.15
		w.node.rotation.y = -1.25
		w.parts = PilotModel.build(w.node, PilotModel.random_look(500 + i))
		if i == 5:
			crowd._attach_carry(w, "ramen")
		if i == 4:
			crowd._attach_carry(w, "chips")
		w.anim_t = TAU * i / 6.0 / PilotModel.WALK_RATE
		crowd._pose_walker(w, 1.0)
	await _snap(cam, Vector3(0, 1.25, 8.2), Vector3(0, 0.95, 0), dir + "/walk.png")
	await _snap(cam, Vector3(0, 1.25, -8.2), Vector3(0, 0.95, 0), dir + "/walk_back.png")
	crowd.position.z = 100
	var row := Node3D.new()
	add_child(row)
	for i in 6:
		var n := Node3D.new()
		row.add_child(n)
		n.position.x = (i - 2.5) * 1.15
		n.rotation.y = PI + [0.5, -0.4, 0.2, -1.1, 0.0, 0.6][i]
		var look := PilotModel.random_look(40 + i * 3)
		if i < 3:
			look["body"] = i
			look["outfit"] = 0 if i != 1 else 1
		var p := PilotModel.build(n, look)
		match i:
			0:
				PilotModel.animate(p, 0, 0)
			1:   # talking with a hand up
				p.elbow_r.rotation.x = 1.25
				p.arm_r.rotation = Vector3(0.5, 0, 0.2)
				p.arm_l.rotation.x = 0.4
				p.head.rotation.y = 0.4
			2:   # announcer
				p.arm_r.rotation.x = 1.9
				p.arm_l.rotation.x = 1.4
			3:   # seated
				for leg in ["l", "r"]:
					p["leg_" + leg].rotation.x = 1.5
					p["knee_" + leg].rotation.x = -1.5
					p["arm_" + leg].rotation.x = 0.8
			4:   # cheering
				p.arm_r.rotation.x = 2.7
				p.arm_l.rotation.x = 2.7
			5:   # dealing
				p.arm_r.rotation.x = 0.7
				p.arm_l.rotation.x = 0.7
	await _snap(cam, Vector3(0, 1.25, 8.2), Vector3(0, 0.95, 0), dir + "/poses.png")
	await _snap(cam, Vector3(-1.2, 1.55, 2.6), Vector3(-2.0, 1.25, 0), dir + "/close.png")
	row.position.z = 100
	await _dressed(cam, dir)
	var many := Node3D.new()
	add_child(many)
	for i in 18:
		var n := Node3D.new()
		many.add_child(n)
		n.position = Vector3((i % 9 - 4) * 0.95, 0, -(i / 9) * 1.5)
		n.rotation.y = PI + sin(i * 1.7) * 0.8
		PilotModel.animate(PilotModel.build(n, PilotModel.random_look(4100 + i * 7919)), 0, 0)
	await _snap(cam, Vector3(0, 2.0, 12.0), Vector3(0, 0.9, -0.5), dir + "/crowd.png")
	get_tree().quit()


## Badges, armbands and scars on plaza rivals, one per body width.
func _dressed(cam: Camera3D, dir: String) -> void:
	var rivals := PlazaRivals.new()
	var folk := Node3D.new()
	add_child(folk)
	for i in 6:
		var n := Node3D.new()
		folk.add_child(n)
		n.position.x = (i - 2.5) * 0.9
		n.rotation.y = PI + 0.3
		var look := PilotModel.random_look(70 + i)
		look["body"] = i % 3
		look["outfit"] = i % 2
		var parts := PilotModel.build(n, look)
		var scars := ["weapon_l", "weapon_r", "legs", "head", "chassis", "core"].map(func(s: String) -> Dictionary: return {"slot": s})
		rivals._dress(n, parts, {"kind": "nemesis" if i < 3 else "ring", "entry": {"scars": scars}}, look)
	await _snap(cam, Vector3(0, 1.3, 5.6), Vector3(0, 1.05, 0), dir + "/rivals.png")
	folk.queue_free()
	rivals.free()


func _snap(cam: Camera3D, from: Vector3, at: Vector3, file: String) -> void:
	cam.look_at_from_position(from, at)
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(file)


func _stage() -> void:
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color("3b4550")
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color("c0d0e0")
	world.environment.ambient_light_energy = 0.6
	world.environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	add_child(world)
	for s in 2:
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = Vector3(-42, 35 if s == 0 else 200, 0)
		sun.light_energy = 1.5 if s == 0 else 0.9
		sun.shadow_enabled = s == 0
		add_child(sun)
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.mesh = PlaneMesh.new()
	floor_mesh.mesh.size = Vector2(30, 30)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color("5a5e62")
	floor_mesh.material_override = m
	add_child(floor_mesh)
