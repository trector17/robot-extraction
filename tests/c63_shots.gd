extends Node
## C63 screenshots: the Last Lift inbound (lander coming down by the Red
## Yard wall late in the raid), landed and open, and the tactical map with
## the Last Lift pin after the Outer Yard beacons have gone dark.
##   xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c63_shots.tscn -- --dir=/tmp/c63

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var w: DeployWorld
var cam: Camera3D
var dir := "/tmp/c63"
var only := 0  # --only=N renders just shot N (software GL is slow)


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir.path_join(name))
	print("saved ", dir.path_join(name))


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
		if a.begins_with("--only="):
			only = int(a.trim_prefix("--only="))
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c63_shots_save.json"
	GameState.new_game()
	GameState.extracts = 99
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	RaidEvents.force_seed = 6363
	for tid in FieldTips.RUN_TIPS:
		FieldTips.seen[tid] = true  # no tip cards over the shots
	w = DeployWorldScript.new()
	w.set_meta("seed", 6363)
	add_child(w)
	await _frames(10)
	w.weather.force("clear")
	w.weather.hour = 17.5
	w.weather.day_length_seconds = 1e9
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	w.events.auto_schedule = false
	w.events.late_schedule = []
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.safe_timer = 0.0
	for slot in w.player.parts:
		w.player.parts[slot]["hp"] = 1e6
	# Late in the raid: the Outer Yard beacons have gone dark.
	w.raid_clock.advance(1215.0)
	w.events.elapsed = 1215.0
	cam = Camera3D.new()
	cam.far = 900.0
	w.add_child(cam)
	var ll := w.events.start_event("last_lift", "outer", -1, true) as LastLiftEvent
	if ll == null:
		push_error("no Last Lift")
		get_tree().quit(1)
		return
	var site := ll.site
	# 1. Inbound: lander halfway down, flare smoke on the pad.
	var stand := site + Vector3(10.0, 0, 22.0)
	w.player.global_position = stand + Vector3(0, 0.4, 0)
	w.player.rotation.y = atan2(-(site.x - stand.x), -(site.z - stand.z))
	ll.pad.timer = ll.inbound * 0.45
	await _frames(6)
	cam.global_position = stand + Vector3(3.0, 3.0, 9.0)
	cam.look_at(site + Vector3(0, 14.0, 0), Vector3.UP)
	cam.fov = 66.0
	cam.current = true
	w.hud.center_text = ""
	w.banner_timer = 0.0
	await _frames(6)
	if only == 0 or only == 1:
		await _save("c63-last-lift-inbound.png")
	# 2. Landed and open, raiders closing on the pad.
	w._banner_queue.clear()
	w.banner_timer = 0.0
	w.hud.center_text = ""
	ll.pad.timer = 0.05
	await _frames(8)
	for g in ll.guards:
		(g as Node).process_mode = Node.PROCESS_MODE_DISABLED
	stand = site + Vector3(4.0, 0, 9.0)
	w.player.global_position = stand + Vector3(0, 0.4, 0)
	w.player.rotation.y = atan2(-(site.x - stand.x), -(site.z - stand.z))
	await _frames(4)
	cam.global_position = stand + Vector3(2.0, 3.2, 8.0)
	cam.look_at(site + Vector3(0, 2.5, 0), Vector3.UP)
	await _frames(6)
	if only == 0 or only == 2:
		await _save("c63-last-lift-open.png")
	# 3. Tactical map: Outer Yard dark, Last Lift pinned by the wall.
	w.hud.center_text = ""
	w.banner_timer = 0.0
	w.minimap.set_full_open(true)
	await _frames(6)
	if only == 0 or only == 3:
		await _save("c63-map-last-lift.png")
	RaidEvents.force_seed = 0
	get_tree().quit(0)
