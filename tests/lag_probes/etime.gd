extends Node
## Throwaway: software-renderer frame-time ablation of post effects / shadows / MSAA, relative to default (High).
const HubScript := preload("res://scripts/hub/hub.gd")
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
var lines: PackedStringArray = []
func _ready() -> void:
	_run.call_deferred()
func _p(s: String) -> void:
	lines.append(s); print(s)
func _t(n := 6) -> float:
	for i in 2: await RenderingServer.frame_post_draw
	var best := 1e12
	for r in 3:
		var t0 := Time.get_ticks_usec()
		for i in n: await RenderingServer.frame_post_draw
		best = minf(best, (Time.get_ticks_usec() - t0) / (1000.0 * n))
	return best
func _run() -> void:
	var out := ""; var scene := "rustfield"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): out = a.trim_prefix("--out=")
		elif a.begins_with("--scene="): scene = a.trim_prefix("--scene=")
	DisplayServer.window_set_size(Vector2i(640, 360))
	GameState.save_path = "user://probe_save.json"; HubState.save_path = "user://probe_hub.json"; LootVault.save_path = "user://probe_loot.json"
	GameState.new_game(); HubState.new_game(); LootVault.new_game(); HubState.profile["created"] = true
	if ResourceLoader.exists("res://scripts/missions/missions.gd"):
		var M = load("res://scripts/missions/missions.gd")
		for mid in MapDB.map_ids(): (M.state()["codes"] as Array).append(mid)
	var root: Node; var eye := Vector3.ZERO; var look := Vector3.ZERO
	if scene == "hub":
		root = HubScript.new(); add_child(root)
		eye = Vector3(0, 1.7, 6); look = Vector3(0, 1.5, -40)
		for i in 8: await get_tree().process_frame
	else:
		GameState.deploy_map = scene; GameState.deploying_junk = false
		var w = DeployWorldScript.new(); w.set_meta("seed", 4242); root = w; add_child(w)
		for i in 10: await get_tree().process_frame
		w.director.process_mode = Node.PROCESS_MODE_DISABLED
		if w.events: w.events.auto_schedule = false
		if w.raid_clock: w.raid_clock.running = false
		for r in get_tree().get_nodes_in_group("robots"): (r as Node).process_mode = Node.PROCESS_MODE_DISABLED
		w.weather.force("clear")
		var sp: Vector3 = w.drop_pos
		var toward := (Vector3.ZERO - sp); toward.y = 0
		toward = toward.normalized() if toward.length() > 1.0 else Vector3(0, 0, -1)
		eye = sp - toward * 5.0 + Vector3(0, 3.2, 0); look = sp + toward * 30.0 + Vector3(0, 1.5, 0)
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false): (n as CanvasLayer).visible = false
	var cam := Camera3D.new(); cam.fov = 70; cam.far = 400; add_child(cam); cam.global_position = eye; cam.look_at(look); cam.make_current()
	var envs: Array = []
	for we in root.find_children("*", "WorldEnvironment", true, false): envs.append((we as WorldEnvironment).environment)
	var suns: Array = root.find_children("*", "DirectionalLight3D", true, false)
	var lights: Array = root.find_children("*", "Light3D", true, false)
	_p("## %s: %d environments, %d sun(s); msaa_3d=%d scale=%.2f" % [scene, envs.size(), suns.size(), get_viewport().msaa_3d, get_viewport().scaling_3d_scale])
	var e0: Environment = envs[0]
	_p("env flags: ssao=%s ssil=%s ssr=%s(steps %d) volfog=%s glow=%s fog=%s" % [e0.ssao_enabled, e0.ssil_enabled, e0.ssr_enabled, e0.ssr_max_steps, e0.volumetric_fog_enabled, e0.glow_enabled, e0.fog_enabled])
	var base := await _t()
	_p("baseline (default settings): %.0f ms/frame software" % base)
	var props := [["ssao", "ssao_enabled"], ["ssil", "ssil_enabled"], ["ssr", "ssr_enabled"], ["volumetric_fog", "volumetric_fog_enabled"], ["glow", "glow_enabled"], ["fog", "fog_enabled"], ["adjustments", "adjustment_enabled"]]
	for p in props:
		var old: Array = []
		for e in envs: old.append(e.get(p[1])); e.set(p[1], false)
		var ms := await _t()
		for i in envs.size(): envs[i].set(p[1], old[i])
		_p("%-16s off: %.0f ms (%+.0f%%)" % [p[0], ms, (ms / base - 1.0) * 100.0])
	var sh: Array = []
	for l in lights: sh.append(l.shadow_enabled); l.shadow_enabled = false
	var ms2 := await _t()
	for i in lights.size(): lights[i].shadow_enabled = sh[i]
	_p("%-16s off: %.0f ms (%+.0f%%)" % ["all shadows", ms2, (ms2 / base - 1.0) * 100.0])
	var ad: Array = []
	for s in suns: ad.append(s.light_angular_distance); s.light_angular_distance = 0.0
	var ms3 := await _t()
	for i in suns.size(): suns[i].light_angular_distance = ad[i]
	_p("%-16s off: %.0f ms (%+.0f%%)" % ["sun PCSS softness", ms3, (ms3 / base - 1.0) * 100.0])
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED
	var ms4 := await _t()
	_p("%-16s off: %.0f ms (%+.0f%%)" % ["msaa 2x", ms4, (ms4 / base - 1.0) * 100.0])
	get_viewport().msaa_3d = Viewport.MSAA_2X
	PostFX.set_quality("low", false); PostFX.refresh(get_tree().root)
	var ms5 := await _t()
	_p("%-16s: %.0f ms (%+.0f%%)" % ["PostFX Low", ms5, (ms5 / base - 1.0) * 100.0])
	if out != "":
		var f := FileAccess.open(out, FileAccess.WRITE); f.store_string("\n".join(lines) + "\n"); f.close()
	get_tree().quit(0)
