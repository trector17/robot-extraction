extends Node
## C69 melee magnetism screenshots (headset view): a blade swing at a robot
## 20 deg off the crosshair and past normal reach. Shot 1 lines it up, shot 2
## is mid-lunge with the amber bracket on the target and the view turned
## toward it.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1920x1080x24" \
##     godot --path . res://tests/visual/c69_shots.tscn -- --dir=/tmp/c69

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var w: DeployWorld
var dir := "/tmp/c69"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var p := dir.path_join("c69-%s.png" % name)
	img.save_png(p)
	print("saved ", p, " ", img.get_size())


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DisplayServer.window_set_size(Vector2i(1600, 900))
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c69_shots_save.json"
	GameState.new_game()
	var why := GameState.equip("weapon_r", GameState.add_part("rebar_machete"), true)
	if why != "":
		push_error("c69: could not fit the machete: " + why)
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	w = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	add_child(w)
	await _frames(20)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	w.events.auto_schedule = false
	w.weather.force("clear")
	w.hud.boot_t = 0.0
	var p := w.player
	var target: Robot = null
	for r in get_tree().get_nodes_in_group("enemies"):
		if r is Robot and not (r as Robot).dead:
			if target == null:
				target = r
			else:
				(r as Node).queue_free()
	if target == null:
		push_error("c69: no enemy to aim at")
		get_tree().quit(1)
		return
	target.process_mode = Node.PROCESS_MODE_DISABLED
	var yaw := p.yaw
	var a := deg_to_rad(20.0)
	var pos := p.global_position + Basis(Vector3.UP, yaw) * Vector3(-sin(a) * 5.6, 0.0, -cos(a) * 5.6)
	target.global_position = Vector3(pos.x, p.global_position.y, pos.z)
	target.rotation.y = yaw + PI
	p.pitch = -0.08
	await _frames(15)
	await _save("lineup")
	p.cooldowns["weapon_r"] = 0.0
	p.fire_weapon("weapon_r", p.get_aim_point())
	print("c69 magnet target: ", p.magnet_target)
	# Software rendering runs several physics steps per drawn frame, so grab
	# the very next frame (the bracket lives bracket_time = 0.45 s).
	await _frames(1)
	await _save("lunge-bracket")
	get_tree().quit(0)
