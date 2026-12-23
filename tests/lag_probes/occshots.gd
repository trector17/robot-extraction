extends Node
## Occlusion correctness probe (lag work 12/23): renders the same hub views with
## occlusion culling on, off, and on again (the 2nd "on" is the noise floor) and
## saves PNGs so a script can diff them pixel by pixel. The tree is paused after
## the pilot is placed so walkers and tweens do not move between captures.
## Args: --dir=<out dir>  --gfx=medium  --views=a,b  --extra (more views)
## Run with --resolution 960x540 off-screen (see AGENTS.md section 7).
const HubScript := preload("res://scripts/hub/hub.gd")
var out_dir := "/tmp/shots-render2/occ"
var only_views: PackedStringArray = []
var hub: Node3D
var shadow_ab := false   # "on1/on2" = old 0.3 m trim, "off" = a hub-wide 0.5 / bay 0.8 trim tried and dropped (it removed shadows under characters) (occlusion stays on)
var orig_cast := {}

func _ready() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n: await get_tree().process_frame

func _grab(path: String) -> void:
	await _frames(2)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="): out_dir = a.trim_prefix("--dir=")
		elif a.begins_with("--views="): only_views = a.trim_prefix("--views=").split(",")
		elif a.begins_with("--shadowmin="): ShadowTrim.force_min = float(a.trim_prefix("--shadowmin="))   # A/B: 0.3 = the old trim everywhere
		elif a == "--shadowab": shadow_ab = true; ShadowTrim.force_min = 0.3
		elif a.begins_with("--gfx="): PostFX.set_quality(a.trim_prefix("--gfx="), false)
	GameState.save_path = "user://occ_save.json"
	HubState.save_path = "user://occ_hub.json"
	LootVault.save_path = "user://occ_loot.json"
	GameState.new_game(); HubState.new_game(); LootVault.new_game()
	HubState.profile["created"] = true
	hub = HubScript.new(); add_child(hub)
	await _frames(8)
	await get_tree().create_timer(1.0).timeout
	print("occluders=%d" % get_tree().root.find_children("*", "OccluderInstance3D", true, false).size())
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false): (n as CanvasLayer).visible = false
	var pilot = hub.pilot
	# yaw 0 = north (-z), PI/2 = west (-x), PI = south (+z), -PI/2 = east (+x)
	var views := [
		["bay_south", Vector3(31, 0, 30), PI],
		["bay_west_door", Vector3(31, 0, 30), PI / 2.0],
		["bay_west_door_b", Vector3(31, 0, 30), PI / 2.0 + 0.5],
		["bay_west_door_c", Vector3(31, 0, 30), PI / 2.0 - 0.5],
		["bay_east", Vector3(31, 0, 22), -PI / 2.0],
		["bay_north", Vector3(31, 0, 22), 0.0],
		["bay_corner_ne", Vector3(44, 0, 15), PI * 0.75],
		["bay_corner_sw", Vector3(22, 0, 36), -PI * 0.25],
		["door_out", Vector3(22, 0, 20.5), PI / 2.0],
		["door_in", Vector3(17, 0, 20.5), -PI / 2.0],
		["door_edge_n", Vector3(17, 0, 15.2), -PI / 2.0 + 0.6],
		["door_edge_s", Vector3(17, 0, 25.8), -PI / 2.0 - 0.6],
		["lane_to_bay", Vector3(2, 0, 20.5), -PI / 2.0],
		["lane_back", Vector3(12, 0, 20.5), PI / 2.0],
		["lane_north", Vector3(12, 0, 20.5), 0.0],
		["base_front", Vector3(0, 0, 14), PI],
		["plaza_n", Vector3(0, 0, 6), 0.0],
		["plaza_s", Vector3(0, 0, -10), PI],
		["plaza_e", Vector3(-8, 0, -6), -PI / 2.0],
		["plaza_w", Vector3(8, 0, -6), PI / 2.0],
		["arena_entrance", Vector3(0, 0, -78), 0.0],
		["arena_inside", Vector3(0, 0, -92), 0.0],
		["arena_inside_b", Vector3(10, 0, -100), PI * 0.75],
		["casino_front", Vector3(-72, 0, -13), PI / 2.0],
		["casino_inside", Vector3(-88, 0, -13), PI / 2.0],
		["casino_inside_b", Vector3(-88, 0, -13), -PI / 2.0],
		["vendors_front", Vector3(70, 0, -18), -PI / 2.0],
		["vendors_inside", Vector3(86, 0, -18), 0.0],
		["arcade_front", Vector3(70, 0, 2), -PI / 2.0],
		["arcade_inside", Vector3(86, 0, 2), -PI / 2.0],
		["hangar", Vector3(-24, 0, 24), PI],
		["base_inside", Vector3(-6, 0, 24), PI],
		["base_inside_b", Vector3(-6, 0, 24), 0.0],
	]
	DirAccess.make_dir_recursive_absolute(out_dir)
	var vp := get_viewport()
	if shadow_ab:
		ShadowTrim.force_min = 0.0
		for g in hub.find_children("*", "GeometryInstance3D", true, false): orig_cast[g] = (g as GeometryInstance3D).cast_shadow
	for v in views:
		if not only_views.is_empty() and not (v[0] in only_views): continue
		pilot.global_position = v[1]
		pilot.velocity = Vector3.ZERO
		pilot.yaw = v[2]
		pilot.pitch = -0.05
		pilot._update_camera()
		await _frames(3)
		await get_tree().create_timer(0.7).timeout   # moon tween, draw-distance pass
		await _frames(3)
		get_tree().paused = true
		vp.use_occlusion_culling = true
		if shadow_ab:
			for g in orig_cast: if is_instance_valid(g): (g as GeometryInstance3D).cast_shadow = orig_cast[g]
			await _grab("%s/%s_on1.png" % [out_dir, v[0]])
			ShadowTrim.trim(hub, 0.5)
			ShadowTrim.trim(hub.module("pilot_bay"), 0.8)
			await _grab("%s/%s_off.png" % [out_dir, v[0]])
			for g in orig_cast: if is_instance_valid(g): (g as GeometryInstance3D).cast_shadow = orig_cast[g]
			await _grab("%s/%s_on2.png" % [out_dir, v[0]])
		else:
			await _grab("%s/%s_on1.png" % [out_dir, v[0]])
			vp.use_occlusion_culling = false
			await _grab("%s/%s_off.png" % [out_dir, v[0]])
			vp.use_occlusion_culling = true
			await _grab("%s/%s_on2.png" % [out_dir, v[0]])
		get_tree().paused = false
		print("shot ", v[0])
	get_tree().quit(0)
