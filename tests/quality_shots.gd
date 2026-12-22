extends Node
## Off-screen before/after renders and render counts of the graphics presets
## (lag report 12/22, causes 3 and 4). Works on main and on a branch, so the
## same scene gives both sides of a comparison. Software renderer: only the
## counts and the look mean anything, never the milliseconds.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --resolution 960x540 res://tests/quality_shots.tscn -- \
##     --scene=hub|casino|<map_id> --presets=0,1,2,3 --dir=/tmp/q [--tag=new]
## Preset numbers are Settings.GFX_PRESETS indices (0 Low, 1 Medium, 2 High, 3 Ultra
## on this branch). Writes <tag>-<scene>-<view>-<preset>.jpg and prints a table.

const HubScript := preload("res://scripts/hub/hub.gd")
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var scene_name := "hub"
var presets: Array = [0, 1, 2]
var dir := "/tmp/quality_shots"
var tag := "q"
var root_scene: Node
var cam: Camera3D


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _mon(m: int) -> float:
	return Performance.get_monitor(m)


func _casters(root: Node) -> int:
	var n := 0
	for g in root.find_children("*", "GeometryInstance3D", true, false):
		if (g as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			n += 1
	return n


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scene="):
			scene_name = a.trim_prefix("--scene=")
		elif a.begins_with("--presets="):
			presets = []
			for p in a.trim_prefix("--presets=").split(","):
				presets.append(int(p))
		elif a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
		elif a.begins_with("--tag="):
			tag = a.trim_prefix("--tag=")
	DirAccess.make_dir_recursive_absolute(dir)
	Settings.save_path = "user://quality_shots_settings.json"
	GameState.save_path = "user://quality_shots_save.json"
	HubState.save_path = "user://quality_shots_hub.json"
	LootVault.save_path = "user://quality_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile["created"] = true
	GameState.extracts = 99
	cam = Camera3D.new()
	cam.fov = 70
	cam.near = 0.05
	cam.far = 400
	add_child(cam)
	var views: Array = []
	var pilot_at := Vector3.ZERO
	if scene_name == "hub" or scene_name == "casino":
		root_scene = HubScript.new()
		add_child(root_scene)
		await _frames(8)
		var pilot := root_scene.get("pilot") as Node3D
		if scene_name == "hub":
			pilot_at = Vector3(0, 0, 2)
			views = [["plaza", Vector3(0, 1.7, 6), Vector3(0, 1.5, -40)], ["street", Vector3(-30, 1.7, -8), Vector3(-60, 2.0, -10)]]
		else:
			pilot_at = Vector3(-84, 0, -13)
			views = [["floor", Vector3(-80, 1.7, -13), Vector3(-96, 1.3, -13)]]
		pilot.global_position = pilot_at
		pilot.set("controls_enabled", false)
		await _frames(30)   # zone change, moon fade
	else:
		GameState.deploy_map = scene_name
		GameState.deploying_junk = false
		var w := DeployWorldScript.new()
		w.set_meta("seed", 4242)
		root_scene = w
		add_child(w)
		await _frames(10)
		w.director.process_mode = Node.PROCESS_MODE_DISABLED
		w.events.auto_schedule = false
		w.raid_clock.running = false
		for r in get_tree().get_nodes_in_group("robots"):
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
		w.weather.force("clear")
		w.hud.boot_t = 0.0
		var sp: Vector3 = w.drop_pos
		var toward := Vector3.ZERO - sp
		toward.y = 0
		toward = toward.normalized() if toward.length() > 1.0 else Vector3(0, 0, -1)
		views = [["spawn", sp - toward * 5.0 + Vector3(0, 3.2, 0), sp + toward * 30.0 + Vector3(0, 1.5, 0)],
				["long", sp + Vector3(0, 22, 0), sp + toward * 200.0]]
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		(n as CanvasLayer).visible = false
	print("## %s %s casters=%d  lights_with_shadow=%d" % [tag, scene_name, _casters(root_scene), _shadow_lights()])
	print("| view | preset | draw calls | objects | primitives (k) | 6 frames ms |   (brightness lines: mean luminance of the frame)")
	for p in presets:
		Settings.apply_preset(int(p), false)
		PostFX.refresh(get_tree().root)
		for v in views:
			cam.global_position = v[1]
			cam.look_at(v[2])
			cam.make_current()
			await _frames(4)
			await RenderingServer.frame_post_draw
			var t0 := Time.get_ticks_usec()
			await _frames(6)
			await RenderingServer.frame_post_draw
			var ms := (Time.get_ticks_usec() - t0) / 1000.0
			print("| %s | %s | %d | %d | %d | %.0f |" % [v[0], Settings.GFX_PRESETS[int(p)], int(_mon(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
					int(_mon(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)), int(_mon(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)) / 1000, ms])
			var img := get_viewport().get_texture().get_image()
			var small := img.duplicate() as Image
			small.resize(48, 27)
			var lum := 0.0
			for yy in 27:
				for xx in 48:
					var c := small.get_pixel(xx, yy)
					lum += 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
			print("  brightness %s %s %s = %.3f" % [scene_name, v[0], Settings.GFX_PRESETS[int(p)], lum / (48.0 * 27.0)])
			img.save_jpg(dir.path_join("%s-%s-%s-%s.jpg" % [tag, scene_name, v[0], str(Settings.GFX_PRESETS[int(p)]).to_lower()]), 0.85)
	get_tree().quit(0)


func _shadow_lights() -> int:
	var n := 0
	for l in root_scene.find_children("*", "Light3D", true, false):
		if (l as Light3D).shadow_enabled and (l as Light3D).visible:
			n += 1
	return n
