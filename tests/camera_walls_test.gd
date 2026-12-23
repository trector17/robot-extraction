extends Node
## The pilot camera never ends up inside (or past) a wall, floor or ceiling,
## whatever the robot's size, view, yaw or pitch: pressed against the side of
## a building the view must stay on the robot's side of the wall (Tyler 12/22:
## "I should not be able to see inside a building just because I am pressed up
## against the side of it").
## Run headless:  godot --headless --path . res://tests/camera_walls_test.tscn

const YardScript := preload("res://scripts/yard/yard.gd")
const PilotCamera := preload("res://scripts/input/pilot_camera.gd")

const CLEARANCE := 0.04      # camera near plane is 0.04-0.05; stay at least this far from any face

var failures: int = 0
var checks: int = 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _slab(parent: Node, centre: Vector3, size: Vector3, layer: int = 1) -> void:
	var b := StaticBody3D.new()
	b.collision_layer = layer
	b.collision_mask = 0
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	b.add_child(cs)
	b.position = centre
	parent.add_child(b)


func _run() -> void:
	print("== Camera vs walls test ==")
	GameState.save_path = "user://camera_walls_test_save.json"
	GameState.new_game()
	GameState.deploying_junk = false
	for chassis in ["", "iron_choir"]:
		for fp in [true, false]:
			await _case(chassis, fp)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _case(chassis: String, first_person: bool) -> void:
	GameState.new_game()
	if chassis != "":
		GameState.loadout["chassis"] = chassis
	PilotCamera.drone_view = not first_person
	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
		(e as Node3D).global_position += Vector3(0, -60, 0)
	var player: PlayerRobot = yard.player
	var label := "%s %s" % [chassis if chassis != "" else "default chassis", "headset" if first_person else "drone feed"]
	# a test pad far from the yard: floor, a tall wall on +x and a ceiling
	var base := Vector3(0, 300, 0)
	var holder := Node3D.new()
	add_child(holder)
	_slab(holder, base + Vector3(0, -0.5, 0), Vector3(80, 1, 80))
	player.global_position = base + Vector3(0, 0.05, 0)
	player.velocity = Vector3.ZERO
	player.controls_enabled = false
	await _frames(4)
	var pc: PilotCamera = player.pilot_cam
	var bs: Vector3 = pc.body_size
	var half := 0.5 * maxf(bs.x, bs.z)
	# wall pressed against the robot's right side (as close as it can get)
	var wall_x := base.x + half + 0.02
	_slab(holder, base + Vector3(wall_x + 0.5, 15, 0), Vector3(1, 30, 60))
	# a ceiling 2 m above the robot
	var ceil_y := base.y + bs.y + 2.0
	# (on the camera-only layer, like a building roof)
	_slab(holder, base + Vector3(0, ceil_y - base.y + 0.5, 0), Vector3(80, 1, 80), PilotCamera.CAM_BLOCK_LAYER)
	await _frames(3)
	var worst_x := -INF
	var worst_up := -INF
	var worst_down := INF
	var samples := 0
	for yi in 24:
		var yaw := TAU * float(yi) / 24.0
		for pitch in [-1.0, -0.4, 0.0, 0.5, 0.9]:
			player.global_position = base + Vector3(0, 0.05, 0)
			player.rotation.y = yaw + 0.3 * float(yi % 3)   # body turned under the view
			pc.update_view(1.0, yaw, pitch, 0.0, false)
			pc.update_view(1.0, yaw, pitch, 0.0, yi % 2 == 0)   # also with the dash FOV kick on
			var p := pc.camera.global_position
			samples += 1
			worst_x = maxf(worst_x, p.x - base.x)
			worst_up = maxf(worst_up, p.y)
			worst_down = minf(worst_down, p.y - base.y)
	check(worst_x <= wall_x - CLEARANCE, "%s: camera stays on the robot's side of the wall (%.2f m vs wall face %.2f, %d views)" % [label, worst_x, wall_x, samples])
	check(worst_up <= ceil_y - CLEARANCE, "%s: camera stays under the ceiling (%.2f vs %.2f)" % [label, worst_up, ceil_y])
	check(worst_down >= CLEARANCE, "%s: camera stays above the floor (%.2f)" % [label, worst_down])
	holder.queue_free()
	yard.queue_free()
	await _frames(3)
