extends Node
## C73 screenshots: both arms gone, the HUD plate under the crosshair names
## the fire keys that now shoulder-ram; then the ram landing on a scav, seen
## from the drone camera.
##   xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --rendering-driver opengl3 --path . res://tests/visual/c73_shots.tscn -- --dir=/tmp/c73

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var w: DeployWorld
var dir := "/tmp/c73"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("c73-%s.png" % name))
	print("saved c73-%s.png" % name)


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c73_shots_save.json"
	GameState.new_game()
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	w = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	add_child(w)
	await _frames(20)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	w.events.auto_schedule = false
	var p := w.player
	var foe: Robot = null
	for r in get_tree().get_nodes_in_group("robots"):
		if r == p:
			continue
		(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
		if foe == null and r is Robot and (r as Robot).team != "player":
			foe = r
		else:
			(r as Node3D).global_position += Vector3(0, -200, 0)
	w.weather.force("clear")
	w.hud.boot_t = 0.0
	p.health_mult = 20.0
	var fwd := -p.global_transform.basis.z
	fwd.y = 0
	fwd = fwd.normalized()
	foe.global_position = p.global_position + fwd * 4.5
	foe.look_at(p.global_position, Vector3.UP)
	p._destroy_part("weapon_l", "kinetic")
	await _frames(30)
	p._destroy_part("weapon_r", "cutting")
	await _frames(40)
	await _save("arms-lost-hint")

	# Drone camera, ram into the scav.
	p.toggle_camera()
	await _frames(30)
	var ram: Node = p.shoulder_ram()
	ram.cooldown_left = 0.0
	var hit := [false]
	ram.connect("rammed", func(_t: Robot, _a: float) -> void: hit[0] = true)
	p.fire_weapon("weapon_r", foe.chest_point())
	var p0 := p.global_position
	for i in 40:
		await get_tree().physics_frame
		if hit[0]:
			break
	print("moved %.2f m, foe at %.2f m" % [p0.distance_to(p.global_position), p.global_position.distance_to(foe.global_position)])
	await _frames(1)
	await _save("ram-impact")
	print("hit=%s" % hit[0])
	get_tree().quit(0)
