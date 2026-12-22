extends Node
## Dash feel test: the space-bar dash is a real burst (eased 5 m lunge with no
## hard stop), the camera, body and world all react, and the effects clean up.
## Run headless:  godot --headless --path . res://tests/dash_feel_test.tscn

const YardScript := preload("res://scripts/yard/yard.gd")
const PilotCamera := preload("res://scripts/input/pilot_camera.gd")
const ControlsConfig := preload("res://scripts/input/controls_config.gd")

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


func _seconds(t: float) -> void:
	await get_tree().create_timer(t).timeout


func _run() -> void:
	print("== Dash feel test ==")
	GameState.save_path = "user://dash_feel_test_save.json"
	GameState.new_game()
	GameState.deploying_junk = false
	PilotCamera.drone_view = false
	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
		(e as Node3D).global_position += Vector3(0, -60, 0)
	var p: PlayerRobot = yard.player
	var cam: PilotCamera = p.pilot_cam
	p.heat = 0.0
	p.velocity = Vector3.ZERO
	await _frames(5)

	# The curve: full burst first, easing down, never below end_frac.
	var f0 := PlayerRobot.dash_speed_factor(0.0)
	var fm := PlayerRobot.dash_speed_factor(0.5)
	var f1 := PlayerRobot.dash_speed_factor(1.0)
	var end_frac := ControlsConfig.num("dash", "end_frac", 0.25)
	check(is_equal_approx(f0, 1.0) and fm < f0 and f1 < fm, "dash speed eases down (%.2f > %.2f > %.2f)" % [f0, fm, f1])
	check(is_equal_approx(f1, end_frac), "dash ends at end_frac of peak, not zero")
	check(ControlsConfig.num("dash", "duration", 0.0) >= 0.25, "dash lasts long enough to read (>= 0.25 s)")

	# A forward dash: far enough to feel like a lunge, and no hard stop at the end.
	var fwd := Vector3(0, 0, -1)
	var p0 := p.global_position
	var spds: Array[float] = []
	check(p.try_dash(Vector2(0, -1)), "dash starts")
	check(p.dash_total > 0.0 and p.dash_dir.length() > 0.99, "dash records its length and direction")
	var t := 0.0
	while t < p.dash_total + 0.2:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		spds.append(Vector2(p.velocity.x, p.velocity.z).length())
		if t > 0.1 and t < 0.15:
			check(cam._dash_env > 0.5, "camera dash feel builds during the burst (env %.2f)" % cam._dash_env)
			check(p.pilot_cam._speed_lines != null and p.pilot_cam._speed_lines.get_child(0).visible, "speed lines show during the dash")
	var dist := Vector2(p.global_position.x - p0.x, p.global_position.z - p0.z).length()
	check(dist >= 4.0 and dist <= 7.5, "dash covers a real lunge (%.2f m)" % dist)
	var peak := 0.0
	for s in spds:
		peak = maxf(peak, s)
	var drop_max := 0.0
	for i in range(1, spds.size()):
		drop_max = maxf(drop_max, spds[i - 1] - spds[i])
	check(peak > 20.0, "peak speed is a burst (%.1f m/s)" % peak)
	check(drop_max < peak * 0.4, "no single-frame hard stop (biggest drop %.1f of %.1f m/s)" % [drop_max, peak])
	check(DashFx.spawned >= 1, "a dash effect spawns")

	# Camera and effects settle afterwards.
	await _seconds(1.3)
	check(cam._dash_env < 0.05, "camera dash feel releases (env %.2f)" % cam._dash_env)
	check(p.pilot_cam._speed_lines == null or not p.pilot_cam._speed_lines.get_child(0).visible, "speed lines hide again")
	check(yard.get_node_or_null("DashFx") == null, "the ribbon cleans itself up")

	# Motion blur off (Settings): the camera's dash feel is muted.
	cam._cam["motion_scale"] = 0.0
	p.dash_cooldown_left = 0.0
	p.try_dash(Vector2(1, 0))
	await _seconds(0.12)
	check(cam._fov_kick_total < 0.01, "Motion blur off: no dash FOV rush")
	cam._cam["motion_scale"] = 1.0

	# Dash is cancelled by a shutdown, like before.
	await _seconds(1.4)
	p.dash_cooldown_left = 0.0
	p.heat = 0.0
	p.try_dash(Vector2(0, -1))
	p.shutdown_timer = 1.0
	await _frames(3)
	check(not p.is_dashing(), "shutdown cancels the dash")
	p.shutdown_timer = 0.0

	GameState.save_path = "user://save.json"
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
