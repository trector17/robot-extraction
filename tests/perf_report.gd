extends Node
## C52 perf report: loads the hub, the casino, Rustfield and Smelter Row,
## parks a camera on fixed views and reads Godot's Performance monitors
## (draw calls, objects, primitives, nodes, static / texture / video memory)
## with the draw-distance + robot LOD pass OFF and then ON at each draw
## distance (Far 400 / Medium 300 / Near 220 m). Writes a Markdown table.
## Not part of run_all: it needs a real renderer (render monitors are 0 in
## --headless) and takes a couple of minutes on the software renderer.
##
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/perf_report.tscn -- \
##     --out=/tmp/perf.md [--shots=/tmp/shots] [--only=rustfield]
## On a real PC just run the scene from the editor (F6) or:
##   godot --path . res://tests/perf_report.tscn -- --out=perf.md

const HubScript := preload("res://scripts/hub/hub.gd")
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const DRAW_LEVELS := [400.0, 300.0, 220.0]
const SETTLE_FRAMES := 4

var out_path := "user://perf_report.md"
var shots_dir := ""
var only := ""
var cam: Camera3D
var lines: PackedStringArray = []
var scene_root: Node


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _mon(m: int) -> float:
	return Performance.get_monitor(m)


static func _mb(b: float) -> String:
	return "%.1f" % (b / 1048576.0)


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_path = a.trim_prefix("--out=")
		elif a.begins_with("--shots="):
			shots_dir = a.trim_prefix("--shots=")
		elif a.begins_with("--only="):
			only = a.trim_prefix("--only=")
	if shots_dir != "":
		DirAccess.make_dir_recursive_absolute(shots_dir)
	DisplayServer.window_set_size(Vector2i(1600, 900))
	GameState.save_path = "user://perf_report_save.json"
	HubState.save_path = "user://perf_report_hub.json"
	LootVault.save_path = "user://perf_report_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile["created"] = true
	GameState.extracts = 99

	lines.append("Renderer: %s / %s, adapter: %s, window %s" % [
		ProjectSettings.get_setting("rendering/renderer/rendering_method"),
		RenderingServer.get_current_rendering_driver_name(),
		RenderingServer.get_video_adapter_name(), str(get_viewport().get_visible_rect().size)])
	lines.append("Engine %s, date %s" % [Engine.get_version_info().string, Time.get_datetime_string_from_system()])
	lines.append("")
	lines.append("| View | LOD | Draw calls | Objects | Primitives | Ranged world meshes | Robot details ranged |")
	lines.append("|---|---|---:|---:|---:|---:|---:|")
	var mem_rows: PackedStringArray = []

	cam = Camera3D.new()
	cam.name = "PerfCam"
	cam.fov = 70
	cam.near = 0.05
	cam.far = 400
	add_child(cam)

	if only == "" or only == "hub" or only == "casino":
		await _load_hub()
		mem_rows.append(_mem_row("hub (incl. casino)"))
		if only != "casino":
			await _measure("hub_plaza", Vector3(0, 1.7, 6), Vector3(0, 1.5, -40))
			await _measure("hub_long", Vector3(10, 14, 34), Vector3(-10, 0, -40))
		if only != "hub":
			await _measure("casino", Vector3(-23, 1.7, -13), Vector3(-42, 1.3, -13))
		await _unload()
	for map_id in ["rustfield", "smelter_row"]:
		if only != "" and only != map_id:
			continue
		await _load_yard(map_id)
		mem_rows.append(_mem_row(map_id))
		var sp: Vector3 = (scene_root as DeployWorld).drop_pos
		var toward := Vector3(0, 0, 0) - sp
		toward.y = 0
		toward = toward.normalized() if toward.length() > 1.0 else Vector3(0, 0, -1)
		await _measure(map_id + "_spawn", sp - toward * 5.0 + Vector3(0, 3.2, 0), sp + toward * 30.0 + Vector3(0, 1.5, 0))
		await _measure(map_id + "_long", sp + Vector3(0, 22, 0), sp + toward * 200.0)
		await _unload()

	lines.append("")
	lines.append("| Scene loaded | Nodes | Objects | Static memory MB | Texture memory MB | Video memory MB |")
	lines.append("|---|---:|---:|---:|---:|---:|")
	lines.append_array(mem_rows)
	var text := "\n".join(lines) + "\n"
	print(text)
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f:
		f.store_string(text)
		f.close()
		print("perf report written to ", ProjectSettings.globalize_path(out_path))
	get_tree().quit(0)


func _mem_row(scene: String) -> String:
	return "| %s | %d | %d | %s | %s | %s |" % [scene,
		int(_mon(Performance.OBJECT_NODE_COUNT)), int(_mon(Performance.OBJECT_COUNT)),
		_mb(_mon(Performance.MEMORY_STATIC)), _mb(_mon(Performance.RENDER_TEXTURE_MEM_USED)),
		_mb(_mon(Performance.RENDER_VIDEO_MEM_USED))]


func _hide_ui() -> void:
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		(n as CanvasLayer).visible = false


func _load_hub() -> void:
	scene_root = HubScript.new()
	add_child(scene_root)
	await _frames(8)
	_hide_ui()


func _load_yard(map_id: String) -> void:
	GameState.deploy_map = map_id
	GameState.deploying_junk = false
	var w: DeployWorld = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	scene_root = w
	add_child(w)
	await _frames(20)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	if w.events:
		w.events.auto_schedule = false
	if w.raid_clock:
		w.raid_clock.running = false
	for r in get_tree().get_nodes_in_group("robots"):
		(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.weather.force("clear")
	_hide_ui()
	await _frames(4)


func _unload() -> void:
	scene_root.queue_free()
	scene_root = null
	await _frames(6)


func _dd_nodes() -> Array:
	return scene_root.find_children("*", "DrawDistance", true, false)


func _robot_roots() -> Array:
	var out: Array = []
	for n in scene_root.find_children("*", "Node3D", true, false):
		if n.has_meta(RobotLOD.META):
			out.append(n)
	return out


## lod_m: 0 = LOD off (no ranges at all), else the draw distance in metres.
func _set_lod(lod_m: float) -> Vector2i:
	DrawDistance.enabled = lod_m > 0.0
	var ranged := 0
	for dd in _dd_nodes():
		(dd as DrawDistance).set_meters(lod_m if lod_m > 0.0 else DrawDistance.FALLBACK_M)
		ranged += (dd as DrawDistance).ranged_count()
	var details := 0
	for r in _robot_roots():
		if lod_m > 0.0:
			details += RobotLOD.apply(r)
		else:
			RobotLOD.clear(r)
	DrawDistance.enabled = true
	return Vector2i(ranged if lod_m > 0.0 else 0, details)


func _measure(view: String, eye: Vector3, look: Vector3) -> void:
	cam.global_position = eye
	cam.look_at(look)
	cam.make_current()
	for lod_m in [0.0] + DRAW_LEVELS:
		var counts := _set_lod(lod_m)
		await _frames(SETTLE_FRAMES)
		await RenderingServer.frame_post_draw
		lines.append("| %s | %s | %d | %d | %d | %d | %d |" % [view,
			"off" if lod_m == 0.0 else "%d m" % int(lod_m),
			int(_mon(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
			int(_mon(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
			int(_mon(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
			counts.x, counts.y])
		if shots_dir != "" and (lod_m == 0.0 or lod_m == 220.0):
			var img := get_viewport().get_texture().get_image()
			var p := shots_dir.path_join("c52-%s-%s.png" % [view, "before" if lod_m == 0.0 else "after-220m"])
			img.save_png(p)
			print("saved ", p)
	_set_lod(DrawDistance.FALLBACK_M)
