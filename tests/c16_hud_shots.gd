extends Node
## C16 HUD layering screenshots: raid-event lines with the minimap slid below
## "Nearest exit" and "Cargo", the loot window with no minimap over it, and
## the Red Yard gate banner wrapped inside the screen.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c16_hud_shots.tscn -- --dir=/tmp/c16 --size=1280x720

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var w: DeployWorld
var dir := "/tmp/c16"
var tag := ""


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("c16-%s%s.png" % [name, tag]))
	print("saved ", dir.path_join("c16-%s%s.png" % [name, tag]), " ", img.get_size())


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
		elif a.begins_with("--size="):
			var p := a.trim_prefix("--size=").split("x")
			DisplayServer.window_set_size(Vector2i(int(p[0]), int(p[1])))
			tag = "-" + a.trim_prefix("--size=")
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c16_shots_save.json"
	GameState.new_game()
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	w = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	add_child(w)
	await _frames(20)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	w.events.auto_schedule = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.weather.force("clear")
	w.hud.boot_t = 0.0

	# 1. Event stack: supply drop + hauler + POSITION REVEALED.
	w.events.start_event("supply_drop", "outer")
	w.events.start_event("hauler_convoy", "outer")
	w.revealed_timer = 30.0
	await _frames(12)
	await _save("events-stack")

	# 2. Loot window on the nearest container: the minimap stays out of it.
	var src: Node3D = null
	var best := INF
	for c in get_tree().get_nodes_in_group("loot_containers"):
		if c is Node3D:
			var d: float = (c as Node3D).global_position.distance_to(w.player.global_position)
			if d < best:
				best = d
				src = c
	if src:
		w.player.global_position = src.global_position + Vector3(1.2, 0.4, 0)
		w.player.velocity = Vector3.ZERO
		await _frames(4)
		w.hud.open_loot(src)
		await _frames(10)
		await _save("loot-window")
		w.hud.close_loot()
		await _frames(6)

	# 3. Red Yard gate banner, the longest text the game writes there.
	w.revealed_timer = 0.0
	w._banner("POINT OF NO RETURN\nPast this gate you can only extract from the Red Yard\n%s" % RunGuard.risk_line(w.map_id, "red"), 30.0)
	await _frames(10)
	await _save("redyard-banner")
	get_tree().quit(0)
