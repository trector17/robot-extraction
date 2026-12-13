extends Node
## Camera + controls test: headset camera, view toggle, dash, gamepad
## bindings, aim point, own-body culling, camera feel hooks.
## Run headless:  godot --headless --path . res://tests/camera_controls_test.tscn

const YardScript := preload("res://scripts/yard/yard.gd")
const InputSetup := preload("res://scripts/input/input_setup.gd")
const PilotCamera := preload("res://scripts/input/pilot_camera.gd")
const PadInput := preload("res://scripts/input/pad_input.gd")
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


func _meshes(n: Node, out: Array) -> Array:
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		_meshes(c, out)
	return out


func _tap(action: String) -> void:
	Input.action_press(action)
	await _frames(2)
	Input.action_release(action)
	await _frames(1)


func _spawn_yard() -> Node3D:
	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
		(e as Node3D).global_position += Vector3(0, -60, 0)
	return yard


func _run() -> void:
	print("== Camera + controls test ==")
	GameState.save_path = "user://camera_controls_test_save.json"
	GameState.new_game()
	GameState.deploying_junk = false
	PilotCamera.drone_view = false

	# 1. Input map
	for a in ["move_forward", "move_back", "move_left", "move_right", "boost", "interact", "release_mouse", "fire_left", "fire_right"]:
		check(InputMap.has_action(a) and not InputMap.action_get_events(a).is_empty(), "legacy action '%s' still bound" % a)
	var missing: Array[String] = []
	for a in InputSetup.GAMEPAD_ACTIONS:
		if not InputSetup.has_gamepad_event(a):
			missing.append(a)
	check(missing.is_empty(), "every action has a gamepad binding (missing %s)" % [missing])
	for a in ["vent", "camera_toggle", "dash"]:
		var has_key := false
		for ev in InputMap.action_get_events(a):
			if ev is InputEventKey:
				has_key = true
		check(has_key, "'%s' has a keyboard binding" % a)

	# 2. Headset camera
	var yard: Node3D = await _spawn_yard()
	var player: PlayerRobot = yard.player
	var cam := player.camera
	check(cam != null and cam.current, "player camera is the current camera")
	check(player.is_first_person() and is_equal_approx(player.pilot_cam.view_blend, 0.0), "headset (first-person) view is the default")
	var head: Vector3 = player.global_position + Basis(Vector3.UP, player.rotation.y) * player.pilot_cam.head_offset
	check(cam.global_position.distance_to(head) < 0.35, "FP camera sits at the optics head (%.2f m off)" % cam.global_position.distance_to(head))
	check(cam.global_position.y > player.chest_point().y, "FP camera is above chest height")
	check(cam.near <= 0.06, "FP near plane is small (%.3f)" % cam.near)

	var own_culled := true
	var chassis_meshes := _meshes(player.pivots["chassis"], [])
	for m in chassis_meshes:
		if ((m as MeshInstance3D).layers & cam.cull_mask) != 0:
			own_culled = false
	check(chassis_meshes.size() > 0 and own_culled, "own chassis + optics meshes are culled from the FP camera (%d meshes)" % chassis_meshes.size())
	var arm_visible := false
	for slot in ["weapon_l", "weapon_r"]:
		if player.pivots.has(slot):
			for m in _meshes(player.pivots[slot], []):
				if ((m as MeshInstance3D).layers & cam.cull_mask) != 0:
					arm_visible = true
	check(arm_visible, "arms stay visible in the FP camera (cockpit view)")

	# 3. Aim point
	var aim := player.get_aim_point()
	var fwd := -cam.global_transform.basis.z
	check((aim - cam.global_position).dot(fwd) > 1.0, "get_aim_point is in front of the camera")
	var robot_fwd := -player.global_transform.basis.z
	check((aim - player.global_position).dot(robot_fwd) > 0.0, "get_aim_point is in front of the robot")
	var ray_from: Vector3 = player.pilot_cam.aim_transform.origin
	check(ray_from.distance_to(head) < 0.35, "FP aim ray starts at the optics camera")

	# 4. View toggle (V / pad Y)
	await _tap("camera_toggle")
	check(PilotCamera.drone_view and not player.is_first_person(), "camera_toggle switches to the drone feed")
	await _seconds(0.5)
	check(is_equal_approx(player.pilot_cam.view_blend, 1.0), "transition to drone feed completes smoothly (blend %.2f)" % player.pilot_cam.view_blend)
	check(cam.global_position.distance_to(head) > 2.0, "drone camera is behind/above the robot")
	check((cam.cull_mask & PilotCamera.OWN_BODY_LAYER) != 0, "drone feed shows the own chassis")
	var aim_tp := player.get_aim_point()
	check((aim_tp - player.global_position).dot(robot_fwd) > 0.0, "get_aim_point still in front in drone view")
	yard.queue_free()
	await _frames(3)
	yard = await _spawn_yard()
	player = yard.player
	check(not player.is_first_person() and is_equal_approx(player.pilot_cam.view_blend, 1.0), "view choice is remembered for the session")
	player.toggle_camera()
	await _seconds(0.5)
	check(player.is_first_person() and is_equal_approx(player.pilot_cam.view_blend, 0.0), "toggles back to the headset view")

	# 5. Dash
	player.heat = 0.0
	player.velocity = Vector3.ZERO
	await _frames(5)
	var p0 := player.global_position
	await _tap("dash")
	var heat_after := player.heat
	check(heat_after >= ControlsConfig.num("dash", "heat", 22.0) * 0.8, "dash adds heat (%.1f)" % heat_after)
	check(player.dash_cooldown_left > 0.0, "dash starts its cooldown")
	check(not player.try_dash(), "second dash is blocked by the cooldown")
	await _seconds(0.3)
	var moved := Vector2(player.global_position.x - p0.x, player.global_position.z - p0.z).length()
	check(moved > 1.5, "dash moved the robot (%.2f m)" % moved)
	await _seconds(ControlsConfig.num("dash", "cooldown", 1.2))
	player.heat = 0.0
	check(player.try_dash(Vector2(1, 0)), "dash available again after the cooldown")

	# 6. Camera feel hooks
	await _seconds(0.4)
	player.pilot_cam._trauma = 0.0
	player.take_hit("chassis", 20.0, "kinetic", null)
	check(player.pilot_cam._trauma > 0.3, "chassis hit shakes the camera (trauma %.2f)" % player.pilot_cam._trauma)
	player.cooldowns["weapon_l"] = 0.0
	player.heat = 0.0
	player.fire_weapon("weapon_l", player.get_aim_point())
	check(player.pilot_cam._recoil.x > 0.0, "firing kicks the camera (recoil)")
	player.shutdown_timer = 1.0
	await _seconds(0.3)
	check(player.pilot_cam._droop > 0.2, "camera droops while shut down")
	player.shutdown_timer = 0.0

	# 7. Gamepad shaping, aim assist, locomotion data
	var pad = PadInput.new()
	check(pad.shape_stick(Vector2(0.1, 0.0), 0.016) == Vector2.ZERO, "right stick deadzone ignores small input")
	var half: float = pad.shape_stick(Vector2(0.55, 0.0), 0.016).x
	var pad2 = PadInput.new()
	var full: float = pad2.shape_stick(Vector2(1.0, 0.0), 0.016).x
	check(full > half * 2.5, "response curve: full stick turns much faster than half (%.4f vs %.4f)" % [full, half])
	var enemy: Robot = get_tree().get_nodes_in_group("enemies")[0]
	enemy.global_position = player.global_position + Vector3(0, 60, -15)
	await _frames(2)
	var eye: Vector3 = player.pilot_cam.aim_transform.origin
	var target_pt: Vector3 = (enemy.hitboxes[0].get_child(0) as Node3D).global_position
	PadInput.using_gamepad = true
	var on_target := PadInput.aim_friction(Transform3D.IDENTITY.looking_at(target_pt - eye, Vector3.UP).translated(eye), player)
	var off_target := PadInput.aim_friction(Transform3D.IDENTITY.looking_at(Vector3(1, 0, 0), Vector3.UP).translated(eye), player)
	PadInput.using_gamepad = false
	var kbm := PadInput.aim_friction(Transform3D.IDENTITY.looking_at(target_pt - eye, Vector3.UP).translated(eye), player)
	check(on_target < 0.95 and is_equal_approx(off_target, 1.0), "aim assist slows look on target only (%.2f / %.2f)" % [on_target, off_target])
	check(is_equal_approx(kbm, 1.0), "aim assist is gamepad-only")
	var w := ControlsConfig.locomotion("wheels")
	var t := ControlsConfig.locomotion("treads")
	check(float(t["accel"]) < float(w["accel"]) and float(t["strafe_mult"]) < float(w["strafe_mult"]) and float(w["grip"]) < 1.0,
		"locomotion momentum is data-driven (treads slow, wheels drift)")

	# 8. Crosshair never sits on the player's own robot (drone feed and headset)
	for drone in [true, false]:
		player.pilot_cam.set_drone_view(drone)
		await _seconds(0.5)
		var worst := ""
		for want in [0.5, 0.0, -0.4, -0.9, -1.2]:
			player.pitch = clampf(want, player._pitch_min(), player._pitch_max())
			await _frames(3)
			var hit_mesh := _centre_on_own_mesh(player)
			if hit_mesh != "":
				worst = "%s at pitch %.2f" % [hit_mesh, want]
		check(worst == "", "%s: crosshair clear of own robot at every pitch %s" % ["drone feed" if drone else "headset", worst])
	PilotCamera.drone_view = false
	yard.queue_free()
	await _frames(3)

	PilotCamera.drone_view = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameState.save_path))
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


## Name of the first own visible mesh the camera's centre ray passes through,
## or "" if none. Headset ignores meshes culled from its view.
func _centre_on_own_mesh(p: PlayerRobot) -> String:
	var cam := p.camera
	var from := cam.global_position
	var to := from - cam.global_transform.basis.z * 80.0
	for vi in p.find_children("*", "VisualInstance3D", true, false):
		var v := vi as VisualInstance3D
		if not v.is_visible_in_tree() or (v.layers & cam.cull_mask) == 0:
			continue
		var inv := v.global_transform.affine_inverse()
		if v.get_aabb().intersects_segment(inv * from, inv * to):
			return String(v.get_path()).get_file()
	return ""
