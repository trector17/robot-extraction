extends Node
## GLB part model trial: N robots spread in front of a camera, render stats and
## frame time. Needs a real renderer (monitors read 0 in --headless).
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --resolution 1280x720 res://tests/model_trial/crowd_probe.tscn -- \
##     --bots=120 --glb-parts --out=/tmp/crowd_glb.json [--shot=/tmp/crowd.png] [--near=8 --far=150] (--glb-no-lod keeps every part close-up)
var args := {}


func _arg(k: String, d: String) -> String:
	return String(args.get(k, d))


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv := a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1]
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _run() -> void:
	GameState.save_path = "user://crowd_save.json"
	GameState.new_game()
	var w := Weather.new()
	add_child(w)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	w.setup("rustfield", rng)
	w.auto_cycle = false
	w.advance_time = false
	w.hour = 15.0
	w.force("clear")
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(500, 500)
	ground.mesh = pm
	ground.material_override = SurfaceMats.ground(Color(0.42, 0.4, 0.37))
	add_child(ground)
	var n := int(_arg("bots", "120"))
	var near := float(_arg("near", "8"))
	var far := float(_arg("far", "150"))
	var types: Array = PartDB.enemy_types.keys()
	var r2 := RandomNumberGenerator.new()
	r2.seed = 11
	var t0 := Time.get_ticks_usec()
	var tris := 0
	var meshes_before := 0
	var meshes_after := 0
	for i in n:
		var lo: Dictionary = PartDB.enemy_types[types[i % types.size()]].get("loadout", {})
		var root := Node3D.new()
		add_child(root)
		var use_lod := PartModels.enabled and PartModels.auto_lod
		PartModels.build_lod = 1 if use_lod else 0   # same as Robot._build_body for raid bots
		RobotBuilder.build(root, lo, "enemy")
		PartModels.build_lod = 0
		if use_lod:
			PartLod.attach(root, 1)
		var anim := root.get_node_or_null("Anim") as RobotAnim
		meshes_before += MeshBake.count_meshes(root)
		var st := MeshBake.bake(root, anim.rig_nodes() if anim else [])
		meshes_after += MeshBake.count_meshes(root)
		var d := lerpf(near, far, pow(r2.randf(), 1.6))
		var ang := r2.randf_range(-0.55, 0.55)   # inside the camera's view cone
		root.position = Vector3(sin(ang) * d, 0, -cos(ang) * d)
		root.rotation.y = r2.randf() * TAU
	var build_s := (Time.get_ticks_usec() - t0) / 1e6
	var cam := Camera3D.new()
	cam.fov = 75
	cam.far = 600
	add_child(cam)
	cam.position = Vector3(0, 1.8, 0)
	cam.make_current()
	if args.has("lod"):
		get_viewport().mesh_lod_threshold = float(_arg("lod", "1"))   # 0 = automatic mesh LOD off
	for pl in find_children("*", "PartLod", true, false):
		(pl as PartLod)._t = 0.0   # decide each bot's detail level on the first frame
	await _frames(15)
	var lods := [0, 0, 0]
	for mdl in find_children("*", "Node3D", true, false):
		if mdl.has_meta("part_lod"):
			lods[int(mdl.get_meta("part_lod"))] += 1
	var ft := []
	for i in 30:
		var a := Time.get_ticks_usec()
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		ft.append((Time.get_ticks_usec() - a) / 1000.0)
	ft.sort()
	var res := {
		"bots": n, "lod": get_viewport().mesh_lod_threshold, "near": near, "far": far, "glb": PartModels.enabled, "auto_lod": PartModels.auto_lod, "parts_at_lod": lods, "textures": PartModels.textures,
		"build_s": build_s, "meshes_before_bake": meshes_before, "meshes_after_bake": meshes_after,
		"draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"objects": Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		"primitives": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"static_mem_mb": Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		"tex_mem_mb": Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0,
		"vid_mem_mb": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
		"frame_ms_median": ft[ft.size() / 2], "frame_ms_p90": ft[int(ft.size() * 0.9)],
	}
	print(JSON.stringify(res))
	var f := FileAccess.open(_arg("out", "/tmp/crowd.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(res))
	if args.has("shot"):
		get_viewport().get_texture().get_image().save_png(_arg("shot", ""))
	get_tree().quit()
