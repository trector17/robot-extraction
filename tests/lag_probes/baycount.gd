extends Node
## Render-count probe for the Pilot Bay (lag work 12/23). Builds the hub on the
## game's own Medium preset, teleports the pilot to several spots and prints
## draw calls / objects / primitives per view, with the default shadows and with
## every light's shadow off. Also counts the lights near the view, the shadow
## casting ones, and the meshes in the view frustum that a wall hides (ray from
## the camera to the mesh centre hits solid world first).
## Software renderer: only COUNTS and relative ranking mean anything.
## Args: --gfx=medium|low|high  --out=<file>  --shots=<dir> (JPEG per view, 1280x720)
const HubScript := preload("res://scripts/hub/hub.gd")
var out_path := ""
var shots_dir := ""
var lines: PackedStringArray = []
var hub: Node3D
var cam: Camera3D

func _p(s: String) -> void:
	lines.append(s); print(s)

func _mon(m: int) -> int:
	return int(Performance.get_monitor(m))

func _ready() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n: await get_tree().process_frame

func _in_frustum(aabb: AABB, planes: Array) -> bool:
	for p in planes:
		var pl: Plane = p
		if pl.is_point_over(aabb.get_support(-pl.normal)):
			return false
	return true

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): out_path = a.trim_prefix("--out=")
		elif a.begins_with("--shots="): shots_dir = a.trim_prefix("--shots=")
		elif a.begins_with("--gfx="): PostFX.set_quality(a.trim_prefix("--gfx="), false)
	GameState.save_path = "user://probe_save.json"
	HubState.save_path = "user://probe_hub.json"
	LootVault.save_path = "user://probe_loot.json"
	GameState.new_game(); HubState.new_game(); LootVault.new_game()
	HubState.profile["created"] = true
	_p("## baycount quality=%s  %s / %s" % [PostFX.quality(), RenderingServer.get_current_rendering_driver_name(), RenderingServer.get_video_adapter_name()])
	hub = HubScript.new(); add_child(hub)
	await _frames(8)
	await get_tree().create_timer(1.0).timeout
	_p("hub build_ms total=%d  MeshInstance3D=%d  nodes=%d" % [int(hub.build_ms.values().reduce(func(a, b): return a + b, 0.0)),
		hub.find_children("*", "MeshInstance3D", true, false).size(), int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))])
	_p("occluders=%d  occlusion_culling=%s" % [get_tree().root.find_children("*", "OccluderInstance3D", true, false).size(), str(get_viewport().use_occlusion_culling)])
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false): (n as CanvasLayer).visible = false
	var pilot = hub.pilot
	# [name, pilot position, yaw]. yaw PI = default facing (+z, south); PI/2 = west (out the roller door).
	var views := [
		["bay_default", Vector3(31, 0, 30), PI],
		["bay_west_door", Vector3(31, 0, 30), PI / 2.0],
		["bay_east_frame", Vector3(31, 0, 22), -PI / 2.0],
		["door_looking_in", Vector3(17, 0, 20.5), -PI / 2.0],
		["plaza", Vector3(0, 0, 6), 0.0],
		["lane_to_bay", Vector3(12, 0, 20.5), -PI / 2.0],
	]
	_p("| view | config | draw calls | objects | primitives | lights in view | shadow lights in view | meshes in frustum | of which behind a wall |")
	_p("|---|---|---|---|---|---|---|---|---|")
	var lights := hub.find_children("*", "Light3D", true, false)
	var orig: Array = []
	for l in lights: orig.append((l as Light3D).shadow_enabled)
	for v in views:
		pilot.global_position = v[1]
		pilot.velocity = Vector3.ZERO
		pilot.yaw = v[2]
		pilot.pitch = -0.08
		pilot._update_camera()
		await _frames(3)
		await get_tree().create_timer(0.6).timeout   # moon tween, draw-distance pass
		await _frames(3)
		cam = pilot.camera
		var cpos := cam.global_position
		var planes := cam.get_frustum()
		# lights in view / shadow casters
		var nl := 0; var ns := 0
		for l in lights:
			var li := l as Light3D
			if not li.is_visible_in_tree(): continue
			var inview := true
			if li is OmniLight3D or li is SpotLight3D:
				var r: float = (li as OmniLight3D).omni_range if li is OmniLight3D else (li as SpotLight3D).spot_range
				inview = _in_frustum(AABB(li.global_position - Vector3.ONE * r, Vector3.ONE * r * 2.0), planes)
			if inview:
				nl += 1
				if li.shadow_enabled: ns += 1
		# meshes in frustum, and those with a wall between camera and centre
		var space := hub.get_world_3d().direct_space_state
		var nf := 0; var nh := 0
		for m in hub.find_children("*", "MeshInstance3D", true, false):
			var mi := m as MeshInstance3D
			if mi.mesh == null or not mi.is_visible_in_tree(): continue
			var wa := mi.global_transform * mi.get_aabb()
			if not _in_frustum(wa, planes): continue
			var c := wa.get_center()
			var d := cpos.distance_to(c)
			if mi.visibility_range_end > 0.0 and d > mi.visibility_range_end: continue
			nf += 1
			var q := PhysicsRayQueryParameters3D.create(cpos, c)
			q.collision_mask = 1
			q.exclude = [pilot.get_rid()]
			var hit := space.intersect_ray(q)
			if not hit.is_empty() and (hit.position as Vector3).distance_to(c) > maxf(wa.size.length() * 0.5 + 0.3, 0.6):
				nh += 1
		for cfg in ["default", "no_shadows"]:
			for i in lights.size():
				(lights[i] as Light3D).shadow_enabled = false if cfg == "no_shadows" else orig[i]
			await _frames(3)
			await RenderingServer.frame_post_draw
			_p("| %s | %s | %d | %d | %d | %d | %d | %d | %d |" % [v[0], cfg, _mon(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				_mon(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME), _mon(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), nl, ns, nf, nh])
			if shots_dir != "" and cfg == "default":
				DirAccess.make_dir_recursive_absolute(shots_dir)
				await RenderingServer.frame_post_draw
				var img := get_viewport().get_texture().get_image()
				img.save_jpg("%s/%s.jpg" % [shots_dir, v[0]], 0.82)
		for i in lights.size(): (lights[i] as Light3D).shadow_enabled = orig[i]
	if out_path != "":
		var f := FileAccess.open(out_path, FileAccess.WRITE); f.store_string("\n".join(lines) + "\n"); f.close()
	get_tree().quit(0)
