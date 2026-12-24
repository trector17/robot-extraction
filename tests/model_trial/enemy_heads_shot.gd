extends Node
## A row of raid enemies seen from the front, with their cosmetic heads (or with the old sensor
## puck: --puck). Needs a real renderer.
## godot --path . res://tests/model_trial/enemy_heads_shot.tscn -- --out=/tmp/heads.png [--puck]
class Arena extends Node3D:
	func log_msg(_t: String) -> void:
		pass
	func spawn_part_pickup(_id: String, _pos: Vector3, _inst: Dictionary = {}) -> void:
		pass

func _ready() -> void:
	_run.call_deferred()

func _arg(key: String, d: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(key + "="):
			return a.substr(key.length() + 1)
	return d

func _run() -> void:
	var arena := Arena.new()
	add_child(arena)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.5, 0.58, 0.66)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.7, 0.7, 0.72)
	env.environment.ambient_light_energy = 0.8
	arena.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 150, 0)
	arena.add_child(sun)
	var ground := StaticBody3D.new()
	var gcs := CollisionShape3D.new()
	var gbs := BoxShape3D.new()
	gbs.size = Vector3(300, 1, 300)
	gcs.shape = gbs
	gcs.position.y = -0.5
	ground.add_child(gcs)
	var gm := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(300, 300)
	gm.mesh = pm
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.42, 0.38, 0.32)
	gm.material_override = gmat
	ground.add_child(gm)
	arena.add_child(ground)
	var cam := Camera3D.new()
	arena.add_child(cam)
	cam.current = true
	cam.fov = 55
	cam.global_position = Vector3(0, 2.6, -12)
	cam.look_at(Vector3(0, 1.3, 0), Vector3.UP)
	var puck := OS.get_cmdline_user_args().has("--puck")
	var kinds := [["scav", ""], ["patrol", ""], ["sniper", ""], ["brute", ""], ["torch", ""], ["shieldbearer", ""], ["boss", "b_scrap_king"], ["boss", "b_crucible_matron"]]
	var i := 0
	for k in kinds:
		var t := String(k[0])
		var lo: Variant = PartDB.enemy_types[t]["loadout"] if t != "boss" else PartDB.enemy_types["juggernaut"]["loadout"]
		if lo is String:
			lo = PartDB.junkyard_loadout
		var e := EnemyRobot.new()
		e.display_name = "Probe %d" % i
		e.cosmetic_head = EnemyHeads.NONE if puck else EnemyHeads.pick(t, String(k[1]), e.display_name)
		e.setup(lo, "enemy")
		arena.add_child(e)
		e.brain = null
		e.global_position = Vector3((i - 3.5) * 2.7, 0.3, 0)
		e.rotation.y = PI
		if t == "boss":
			for c in e.get_children():
				if c is Node3D and not (c is Label3D):
					(c as Node3D).scale *= 1.3
		i += 1
	await get_tree().create_timer(2.5).timeout
	get_viewport().get_texture().get_image().save_png(_arg("--out", "/tmp/heads.png"))
	get_tree().quit()
