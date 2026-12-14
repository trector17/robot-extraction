extends Node
## C28 extraction feedback screenshots: the hold ring (HUD + pad), the
## EXTRACTION INTERRUPTED flash, and the lift chip while a lift is inbound.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c28_extract_shots.tscn -- --dir=/tmp/c28

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var w: DeployWorld
var dir := "/tmp/c28"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("c28-%s.png" % name))
	print("saved ", dir.path_join("c28-%s.png" % name), " ", img.get_size())


func _put(pos: Vector3) -> void:
	w.player.global_position = pos + Vector3(0, 0.4, 0)
	w.player.velocity = Vector3.ZERO
	await _frames(3)


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	DisplayServer.window_set_size(Vector2i(1600, 900))
	GameState.save_path = "user://c28_shots_save.json"
	GameState.new_game()
	GameState.extracts = 99
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	w = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	add_child(w)
	await _frames(20)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	if w.events:
		w.events.auto_schedule = false
	if w.raid_clock:
		w.raid_clock.running = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.weather.force("clear")
	w.hud.boot_t = 0.0
	var outer: ExtractPoint = null
	var lift: ExtractPoint = null
	for p in w.extract_points:
		if p.zone != "red" and p.is_open() and outer == null:
			outer = p
		if p.mode == "call_in" and lift == null:
			lift = p
	w.hold_seconds = 1000.0

	# 1. Mid-hold: ring around the reticle and on the pad.
	await _put(outer.global_position + Vector3(0, 0, outer.radius * 0.5))
	w.extract_timer = 620.0
	await _frames(6)
	await _save("hold-ring")

	# 2. Step off: EXTRACTION INTERRUPTED.
	await _put(outer.global_position + Vector3(0, 0, outer.radius + 3.0))
	await _frames(2)
	await _save("interrupted")

	# 3. Lift chip: a called Red Yard lift, still inbound.
	await get_tree().create_timer(ExtractFeedback.FLASH_TIME + 0.3).timeout
	lift.call_in(w.player)
	lift.timer = 42.0
	await _put(lift.global_position + Vector3(lift.radius + 12.0, 0, 6.0))
	w.player.rotation.y = 0.0
	await _frames(8)
	w.hud.center_text = ""
	await _frames(2)
	await _save("lift-chip-inbound")
	# 4. The same lift once open, at 1280x720: the long LIFT OPEN line wraps
	# inside the top-right box instead of pushing objective/cargo off-screen.
	lift.tick(lift.call_seconds + 0.1)
	lift.timer = 18.0
	DisplayServer.window_set_size(Vector2i(1280, 720))
	await _frames(8)
	w.hud.center_text = ""
	await _frames(2)
	await _save("lift-chip")
	SafeSave.remove_all(GameState.save_path)
	get_tree().quit()
