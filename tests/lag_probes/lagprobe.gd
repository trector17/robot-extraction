extends Node
## Throwaway lag probe (diagnosis). Loads one scene, lets AI run, then reports
## census + per-frame CPU time + script ablation. Args after --:
##   --scene=hub|<map_id>  --frames=600  --out=file  --ablate=1  --render=1
const HubScript := preload("res://scripts/hub/hub.gd")
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
var scene_name := "hub"
var TL_SECS := 40
var frames := 600
var out_path := ""
var ablate := true
var lines: PackedStringArray = []
var root_scene: Node
var cam: Camera3D

func _ready() -> void:
	_run.call_deferred()

func _p(s: String) -> void:
	lines.append(s)
	print(s)

func _mon(m: int) -> float:
	return Performance.get_monitor(m)

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scene="): scene_name = a.trim_prefix("--scene=")
		elif a.begins_with("--frames="): frames = int(a.trim_prefix("--frames="))
		elif a.begins_with("--out="): out_path = a.trim_prefix("--out=")
		elif a.begins_with("--secs="): TL_SECS = int(a.trim_prefix("--secs="))
		elif a.begins_with("--ablate="): ablate = a.trim_prefix("--ablate=") == "1"
	GameState.save_path = "user://probe_save.json"
	HubState.save_path = "user://probe_hub.json"
	LootVault.save_path = "user://probe_loot.json"
	GameState.new_game(); HubState.new_game(); LootVault.new_game()
	HubState.profile["created"] = true
	if ResourceLoader.exists("res://scripts/missions/missions.gd"):
		var M = load("res://scripts/missions/missions.gd")
		for mid in MapDB.map_ids(): (M.state()["codes"] as Array).append(mid)
	GameState.extracts = 99
	_p("## %s  (engine %s, headless=%s)" % [scene_name, Engine.get_version_info().string, str(DisplayServer.get_name() == "headless")])
	var t0 := Time.get_ticks_usec()
	if scene_name == "hub":
		root_scene = HubScript.new()
		add_child(root_scene)
	else:
		GameState.deploy_map = scene_name
		GameState.deploying_junk = false
		var w = DeployWorldScript.new()
		w.set_meta("seed", 4242)
		root_scene = w
		add_child(w)
	var build_ms := (Time.get_ticks_usec() - t0) / 1000.0
	_p("build (sync _ready) ms: %.0f" % build_ms)
	# first frames: stutter/spike log
	Engine.max_fps = 0
	var spikes: Array = []
	var last := Time.get_ticks_usec()
	for i in 60:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		spikes.append((now - last) / 1000.0)
		last = now
	spikes.sort()
	_p("first 60 frames ms: max %.1f  p90 %.1f  median %.1f" % [spikes[-1], spikes[54], spikes[30]])
	Engine.max_fps = 60
	await _census()
	# timeline: per-second buckets of process/physics ms and frames per second, for 40 s
	var tl := "timeline (per second after load: process ms / physics ms / frames):"
	var tnow := Time.get_ticks_msec()
	var bucket_end := tnow + 1000
	var bp := 0.0; var bph := 0.0; var bn := 0
	var steady_after := -1
	var sec := 0
	var lastt := Time.get_ticks_usec()
	var spikes_log: Array = []
	var t_start := Time.get_ticks_msec()
	while sec < TL_SECS:
		await get_tree().process_frame
		var nowu := Time.get_ticks_usec()
		var dtms := (nowu - lastt) / 1000.0
		lastt = nowu
		if dtms > 40.0: spikes_log.append("t+%.1fs %.0fms(proc %.0f phys %.0f)" % [(Time.get_ticks_msec() - t_start) / 1000.0, dtms, _mon(Performance.TIME_PROCESS) * 1000.0, _mon(Performance.TIME_PHYSICS_PROCESS) * 1000.0])
		bp += _mon(Performance.TIME_PROCESS); bph += _mon(Performance.TIME_PHYSICS_PROCESS); bn += 1
		if Time.get_ticks_msec() >= bucket_end:
			tl += "\n  t+%2ds: %6.1f / %5.1f / %3d fps" % [sec + 1, bp / bn * 1000.0, bph / bn * 1000.0, bn]
			bucket_end += 1000; sec += 1; bp = 0.0; bph = 0.0; bn = 0
	_p(tl)
	_p("frames over 40 ms wall time (%d): %s" % [spikes_log.size(), ", ".join(spikes_log.slice(0, 60))])
	_p("after timeline: nodes %d, objects %d, static MB %.0f" % [int(_mon(Performance.OBJECT_NODE_COUNT)), int(_mon(Performance.OBJECT_COUNT)), _mon(Performance.MEMORY_STATIC) / 1048576.0])
	var base := await _avg(frames)
	_p("steady (t+40..): avg per-frame CPU ms: process %.3f  physics_step %.3f   (n=%d frames)" % [base.x, base.y, frames])
	if ablate:
		await _ablation(base)
	if out_path != "":
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		f.store_string("\n".join(lines) + "\n")
		f.close()
	get_tree().quit(0)

func _avg(n: int) -> Vector2:
	var ps: Array = []
	var phs: Array = []
	for i in n:
		await get_tree().process_frame
		ps.append(_mon(Performance.TIME_PROCESS))
		phs.append(_mon(Performance.TIME_PHYSICS_PROCESS))
	ps.sort(); phs.sort()
	# trimmed mean: drop top 10% (hitches) so one-off spikes don't skew the comparison
	var k := int(n * 0.9)
	var sp := 0.0; var sph := 0.0
	for i in k: sp += ps[i]; sph += phs[i]
	return Vector2(sp / k, sph / k) * 1000.0

func _census() -> void:
	var cnt := {}
	var scripts := {}
	var lights := {"omni": 0, "omni_sh": 0, "spot": 0, "spot_sh": 0, "dir": 0, "dir_sh": 0}
	var mats := {}
	var shmats := {}
	var shaders := {}
	var mesh_inst := 0
	var shadow_cast := 0
	var tris := 0
	var proc_nodes := 0
	var phys_nodes := 0
	var transp := 0
	var ranged := 0
	var multimesh_inst := 0
	var all := root_scene.find_children("*", "", true, false)
	all.append(root_scene)
	for n in all:
		var c := n.get_class()
		cnt[c] = int(cnt.get(c, 0)) + 1
		if n is Node and (n.is_processing() or n.is_physics_processing()):
			var sp := ""
			var s = n.get_script()
			if s: sp = String(s.resource_path)
			else: sp = "<engine>:" + c
			var e: Dictionary = scripts.get(sp, {"n": 0, "proc": 0, "phys": 0})
			e["n"] += 1
			if n.is_processing(): e["proc"] += 1; proc_nodes += 1
			if n.is_physics_processing(): e["phys"] += 1; phys_nodes += 1
			scripts[sp] = e
		if n is OmniLight3D:
			lights["omni"] += 1
			if n.shadow_enabled: lights["omni_sh"] += 1
		elif n is SpotLight3D:
			lights["spot"] += 1
			if n.shadow_enabled: lights["spot_sh"] += 1
		elif n is DirectionalLight3D:
			lights["dir"] += 1
			if n.shadow_enabled: lights["dir_sh"] += 1
		if n is GeometryInstance3D:
			var g := n as GeometryInstance3D
			if g.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF: shadow_cast += 1
			if g.visibility_range_end > 0.0: ranged += 1
			if g.material_override: _count_mat(g.material_override, mats, shmats, shaders)
		if n is MeshInstance3D:
			mesh_inst += 1
			var m := (n as MeshInstance3D).mesh
			if m:
				for s in m.get_surface_count():
					var mt := m.surface_get_material(s)
					if mt: _count_mat(mt, mats, shmats, shaders)
					var arr := m.surface_get_arrays(s)
					if arr.size() > Mesh.ARRAY_INDEX and arr[Mesh.ARRAY_INDEX] != null:
						tris += (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
					elif arr[Mesh.ARRAY_VERTEX] != null:
						tris += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
			var sm = (n as MeshInstance3D).get("surface_material_override/0")
		if n is MultiMeshInstance3D:
			multimesh_inst += (n as MultiMeshInstance3D).multimesh.instance_count if (n as MultiMeshInstance3D).multimesh else 0
	var top_cls: Array = cnt.keys()
	top_cls.sort_custom(func(a, b): return cnt[a] > cnt[b])
	var s := "node classes: "
	for i in mini(14, top_cls.size()): s += "%s=%d " % [top_cls[i], cnt[top_cls[i]]]
	_p(s)
	_p("nodes %d, MeshInstance3D %d (cast shadow %d, visrange %d), MultiMesh instances %d, scene tris (all meshes, incl. unseen) %d" % [all.size(), mesh_inst, shadow_cast, ranged, multimesh_inst, tris])
	_p("lights: %s" % [lights])
	_p("unique materials seen on meshes: %d (ShaderMaterial %d, unique Shader resources %d)" % [mats.size(), shmats.size(), shaders.size()])
	_p("nodes with _process on: %d, _physics_process on: %d" % [proc_nodes, phys_nodes])
	var keys: Array = scripts.keys()
	keys.sort_custom(func(a, b): return scripts[a]["n"] > scripts[b]["n"])
	for i in mini(10, keys.size()):
		_p("  proc-script %s  n=%d proc=%d phys=%d" % [keys[i], scripts[keys[i]]["n"], scripts[keys[i]]["proc"], scripts[keys[i]]["phys"]])
	_p("monitors: nodes %d, objects %d, orphans %d, static MB %.0f, phys3d active %d, pairs %d, islands %d, audio3d? n/a" % [
		int(_mon(Performance.OBJECT_NODE_COUNT)), int(_mon(Performance.OBJECT_COUNT)), int(_mon(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		_mon(Performance.MEMORY_STATIC) / 1048576.0, int(_mon(Performance.PHYSICS_3D_ACTIVE_OBJECTS)),
		int(_mon(Performance.PHYSICS_3D_COLLISION_PAIRS)), int(_mon(Performance.PHYSICS_3D_ISLAND_COUNT))])
	_scripts_cache = scripts
	await get_tree().process_frame

var _scripts_cache := {}

func _count_mat(mt: Material, mats: Dictionary, shmats: Dictionary, shaders: Dictionary) -> void:
	mats[mt.get_instance_id()] = true
	if mt is ShaderMaterial:
		shmats[mt.get_instance_id()] = true
		if (mt as ShaderMaterial).shader:
			shaders[(mt as ShaderMaterial).shader.get_instance_id()] = true

func _ablation(base: Vector2) -> void:
	var by: Dictionary = {}   # script path -> Array[Node]
	var all := root_scene.find_children("*", "", true, false)
	all.append(root_scene)
	for n in all:
		if n.is_processing() or n.is_physics_processing():
			var s = n.get_script()
			var sp: String = String(s.resource_path) if s else ("<engine>:" + n.get_class())
			if not by.has(sp): by[sp] = []
			by[sp].append(n)
	# also autoloads
	for n in get_tree().root.get_children():
		if n == self or n == root_scene: continue
		if n.is_processing() or n.is_physics_processing():
			var s2 = n.get_script()
			var sp2: String = "AUTOLOAD " + (String(s2.resource_path) if s2 else n.name)
			if not by.has(sp2): by[sp2] = []
			by[sp2].append(n)
	var rows: Array = []
	var n_frames := 90
	await _avg(120)   # let the post-census frames settle
	var prev := await _avg(n_frames)
	for sp in by.keys():
		var nodes: Array = by[sp]
		var st: Array = []
		for n in nodes:
			st.append([n.is_processing(), n.is_physics_processing()])
			n.set_process(false); n.set_physics_process(false)
		var r := await _avg(n_frames)
		for i in nodes.size():
			if is_instance_valid(nodes[i]):
				nodes[i].set_process(st[i][0]); nodes[i].set_physics_process(st[i][1])
		var nxt := await _avg(n_frames)
		var bavg := (prev + nxt) / 2.0
		rows.append([sp, nodes.size(), (bavg.x - r.x), (bavg.y - r.y)])
		prev = nxt
	_p("ablation (interleaved baselines; trimmed mean ms/frame). Last baseline %.2f / %.2f (process / physics)" % [prev.x, prev.y])
	rows.sort_custom(func(a, b): return (a[2] + a[3]) > (b[2] + b[3]))
	_p("ablation: ms/frame saved when this script's _process/_physics_process is switched off (process / physics); noise about +-0.5:")
	for i in mini(16, rows.size()):
		_p("  %-62s n=%-5d  %+.2f / %+.2f ms" % [rows[i][0], rows[i][1], rows[i][2], rows[i][3]])
