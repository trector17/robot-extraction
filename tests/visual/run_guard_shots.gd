extends Node
## Screenshots for run integrity (RunGuard): Red Yard gate warning before you
## commit, and the mid-run quit confirm in the Outer Yard and the Red Yard.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a godot --path . --resolution 1600x900 res://tests/visual/run_guard_shots.tscn -- --out=/tmp/rg

var out := "/tmp/rg"


func _ready() -> void:
	_run.call_deferred()


func _shot(name: String) -> void:
	for i in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	print("shot ", name)


func _place(w: DeployWorld, pos: Vector3, yaw: float) -> void:
	w.player.global_position = pos + Vector3(0, 0.4, 0)
	w.player.velocity = Vector3.ZERO
	w.player.yaw = yaw
	w.player.rotation.y = yaw
	for i in 20:
		await get_tree().physics_frame


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(out)
	GameState.save_path = "user://rg_shots_save.json"
	GameState.new_game()
	GameState.deploying_junk = false
	var w: DeployWorld = load("res://scripts/deploy/deploy_world.gd").new()
	w.set_meta("seed", 7)
	add_child(w)
	for i in 10:
		await get_tree().physics_frame
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.safe_timer = 0.0
	if OS.get_cmdline_user_args().has("--extract"):
		await _extract_shot(w)
		get_tree().quit()
		return
	var gate: Array = (MapDB.zone(w.map_id, "red")["gates"] as Array)[1]
	var gz := float(gate[1])
	var gx := float(gate[0])
	if OS.get_cmdline_user_args().has("--mouth"):
		# Gate mouth: past the wall, short of the commit line, gate timer out.
		var mg: RedGate = null
		for g in w.red_gates:
			if absf(g.gate_x - gx) < 0.5:
				mg = g
		mg.unseal()
		await _place(w, Vector3(gx, 0, gz - 2.5), PI)
		mg.open_timer = 0.05
		for i in 60:
			await get_tree().physics_frame
		await _shot("07-gate-mouth-held-open")
		get_tree().quit()
		return
	# 1. Walking up to the gate: the warning sign names the part loss.
	await _place(w, Vector3(gx + 2, 0, gz + 34), 0.0)
	await _shot("01-gate-warning-sign")
	# 2. At the shutter: hold prompt + banner.
	await _place(w, Vector3(gx, 0, gz + 9), 0.0)
	w._gate_warned = false
	w._gate_warn_cooldown = 0.0
	await _shot("02-gate-hold-prompt")
	# 3. Outer Yard quit confirm.
	PauseMenu.open()
	PauseMenu._show_confirm()
	await _shot("03-quit-confirm-outer-yard")
	PauseMenu.close()
	# 4. Red Yard quit confirm.
	await _place(w, Vector3(gx, 0, gz - 20), 0.0)
	PauseMenu.open()
	await _shot("04-pause-menu-red-yard")
	PauseMenu._show_confirm()
	await _shot("05-quit-confirm-red-yard")
	PauseMenu.close()
	w.sever_on_quit()
	print("LAST RUN: ", GameState.last_report)
	get_tree().quit()


## After EXTRACTED: a bot keeps shooting, but the lifted bot takes no damage.
func _extract_shot(w: DeployWorld) -> void:
	var beacon: ExtractPoint = null
	for ep in w.extract_points:
		if ep.zone == "outer" and ep.mode == "fixed":
			beacon = ep
	await _place(w, beacon.global_position + Vector3(0, 0, 3), PI)
	await _place(w, beacon.global_position, 0.0)
	var shooter: Robot = null
	for e in get_tree().get_nodes_in_group("enemies"):
		shooter = e
		break
	for i in int((w.hold_seconds + 0.5) * 60):
		await get_tree().physics_frame
		if w.run_over:
			break
	for i in 10:
		w.player.take_hit("chassis", 500.0, "kinetic", shooter)
		w.player.take_hit("core", 500.0, "kinetic", shooter)
		await get_tree().physics_frame
	await _shot("06-extracted-no-damage")
