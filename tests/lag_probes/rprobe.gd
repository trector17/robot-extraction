extends Node
## Throwaway render-count probe: draw calls/objects/primitives per view with
## shadows on/off, post FX quality levels, for main vs old. Software renderer,
## so only COUNTS are meaningful. Args: --scene=hub|casino|<map>  --out=
const HubScript := preload("res://scripts/hub/hub.gd")
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
var scene_name := "hub"
var out_path := ""
var lines: PackedStringArray = []
var root_scene: Node
var cam: Camera3D

func _ready() -> void:
	_run.call_deferred()

func _p(s: String) -> void:
	lines.append(s); print(s)

func _mon(m: int) -> float:
	return Performance.get_monitor(m)

func _frames(n: int) -> void:
	for i in n: await get_tree().process_frame

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scene="): scene_name = a.trim_prefix("--scene=")
		elif a.begins_with("--out="): out_path = a.trim_prefix("--out=")
	DisplayServer.window_set_size(Vector2i(640, 360))
	GameState.save_path = "user://probe_save.json"
	HubState.save_path = "user://probe_hub.json"
	LootVault.save_path = "user://probe_loot.json"
	GameState.new_game(); HubState.new_game(); LootVault.new_game()
	HubState.profile["created"] = true
	if ResourceLoader.exists("res://scripts/missions/missions.gd"):
		var M = load("res://scripts/missions/missions.gd")
		for mid in MapDB.map_ids(): (M.state()["codes"] as Array).append(mid)
	GameState.extracts = 99
	_p("## %s  %s / %s" % [scene_name, RenderingServer.get_current_rendering_driver_name(), RenderingServer.get_video_adapter_name()])
	cam = Camera3D.new(); cam.fov = 70; cam.near = 0.05; cam.far = 400
	add_child(cam)
	var views: Array = []
	if scene_name == "hub" or scene_name == "casino":
		root_scene = HubScript.new(); add_child(root_scene)
		await _frames(6)
		if scene_name == "hub":
			views = [["plaza", Vector3(0, 1.7, 6), Vector3(0, 1.5, -40)], ["long", Vector3(10, 14, 34), Vector3(-10, 0, -40)]]
		else:
			views = [["casino", Vector3(-23, 1.7, -13), Vector3(-42, 1.3, -13)]]
	else:
		GameState.deploy_map = scene_name
		GameState.deploying_junk = false
		var w = DeployWorldScript.new(); w.set_meta("seed", 4242)
		root_scene = w; add_child(w)
		await _frames(10)
		w.director.process_mode = Node.PROCESS_MODE_DISABLED
		if w.events: w.events.auto_schedule = false
		if w.raid_clock: w.raid_clock.running = false
		for r in get_tree().get_nodes_in_group("robots"): (r as Node).process_mode = Node.PROCESS_MODE_DISABLED
		w.weather.force("clear")
		var sp: Vector3 = w.drop_pos
		var toward := (Vector3.ZERO - sp); toward.y = 0
		toward = toward.normalized() if toward.length() > 1.0 else Vector3(0, 0, -1)
		views = [["spawn", sp - toward * 5.0 + Vector3(0, 3.2, 0), sp + toward * 30.0 + Vector3(0, 1.5, 0)],
				 ["long", sp + Vector3(0, 22, 0), sp + toward * 200.0]]
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false): (n as CanvasLayer).visible = false
	_p("| view | config | draw calls | objects | primitives |")
	var lights := root_scene.find_children("*", "Light3D", true, false)
	var orig: Array = []
	for l in lights: orig.append((l as Light3D).shadow_enabled)
	for cfg in ["default", "no_shadows", "low"]:
		for i in lights.size():
			(lights[i] as Light3D).shadow_enabled = false if cfg == "no_shadows" else orig[i]
		if cfg == "low":
			PostFX.set_quality("low", false); PostFX.refresh(get_tree().root)
		for v in views:
			cam.global_position = v[1]; cam.look_at(v[2]); cam.make_current()
			await _frames(4)
			await RenderingServer.frame_post_draw
			_p("| %s | %s | %d | %d | %d |" % [v[0], cfg, int(_mon(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
				int(_mon(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)), int(_mon(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))])
	if out_path != "":
		var f := FileAccess.open(out_path, FileAccess.WRITE); f.store_string("\n".join(lines) + "\n"); f.close()
	get_tree().quit(0)
