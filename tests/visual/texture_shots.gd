extends Node
## Before / after pictures of surfaces: one boot, many cameras.
##
##   godot --path . --resolution 1280x720 res://tests/visual/texture_shots.tscn -- \
##       --place=hub|raid --dir=/abs/out [--take=road,windows] [--views=/abs/views.json]
##       [--gfx=medium] [--seed=20417] [--hour=13] [--map=rust_yard] [--frames=6]
##
## Views are {"name": [[camera x, y, z], [look-at x, y, z], fov]} per place in
## texture_views.json (or --views). Needs a real renderer (not --headless).

var args := {}


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() == 2 else "1"
	_run.call_deferred()


func _v(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


func _run() -> void:
	seed(2241)
	# The software renderer spends minutes on anisotropic taps.
	get_viewport().anisotropic_filtering_level = Viewport.ANISOTROPY_DISABLED
	var place := String(args.get("place", "hub"))
	var out := String(args.get("dir", "/tmp/texture_shots"))
	DirAccess.make_dir_recursive_absolute(out)
	var sets: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(String(args.get("views", "res://tests/visual/texture_views.json"))))
	var views: Dictionary = sets.get(place, sets)
	GameState.save_path = "user://texture_shots_save.json"
	GameState.new_game()
	GameState.companion = {"enabled": false}
	if place == "hub":
		HubState.profile["created"] = true
		HubState.flags["first_run"] = {"done": ["link", "loot", "extract", "crack", "sell", "home"]}
		add_child(load("res://scripts/hub/hub.gd").new())
	else:
		if args.has("map"):
			GameState.set_deploy_map(String(args["map"]))
		var d: Node = load("res://scripts/deploy/deploy_world.gd").new()
		d.set_meta("seed", int(args.get("seed", "20417")))
		add_child(d)
		await get_tree().process_frame
		await get_tree().process_frame
		var w: Node = d.get("weather")
		if w:
			w.set("auto_cycle", false)
			w.set("advance_time", false)
			w.set("hour", float(args.get("hour", "13")))
			w.call("force", String(args.get("weather", "clear")))
	for i in 4:
		await get_tree().process_frame
	print("saved nothing yet, booted at ", Time.get_ticks_msec() / 1000, " s")
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		(n as CanvasLayer).visible = false
	var cam := Camera3D.new()
	cam.far = 900.0
	add_child(cam)
	var wanted := String(args.get("take", "")).split(",", false)
	for key in views:
		if not wanted.is_empty() and not wanted.has(key):
			continue
		var v: Array = views[key]
		cam.global_position = _v(v[0])
		cam.look_at(_v(v[1]))
		cam.fov = float(v[2]) if v.size() > 2 else 60.0
		cam.make_current()
		for f in int(args.get("frames", "6")):
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg(out.path_join(String(key) + ".jpg"), 0.9)
		print("saved ", key, " at ", Time.get_ticks_msec() / 1000, " s")
	get_tree().quit(0)
