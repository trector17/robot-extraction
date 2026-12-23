extends Node
## Repro for "my robot vanishes after I wear looted parts in a raid": builds the
## raid, refits the pilot's robot like FieldSwap does, prints what is visible and
## saves a picture behind the robot before and after.
##   godot --path . res://tests/model_trial/swap_probe.tscn -- [--glb-parts] --out=/tmp/swap
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _stats(p: Robot, tag: String) -> void:
	var vis := 0
	var total := 0
	for mi in p.visual_root.find_children("*", "MeshInstance3D", true, false):
		total += 1
		if (mi as MeshInstance3D).is_visible_in_tree():
			vis += 1
	print(tag, ": visual_root visible=", p.visual_root.visible, " meshes visible ", vis, "/", total, " scale ", p.visual_root.scale, " pos ", p.visual_root.position, " root pos ", p.global_position)


func _shot(p: Robot, cam: Camera3D, path: String) -> void:
	if cam == null:
		await _frames(8)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(path)
		var pc: Node = p.get("pilot_cam")
		if pc and pc.has_method("set_drone_view"):
			pc.call("set_drone_view", true)
			await _frames(30)
			var cm: Camera3D = pc.get("camera")
			print("DRONE cam ", cm.global_position, " robot ", p.global_position, " dist ", cm.global_position.distance_to(p.global_position), " spring ", (pc.get("spring") as SpringArm3D).get_hit_length(), " cull ", cm.cull_mask)
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(path.replace(".png", "_drone.png"))
			pc.call("set_drone_view", false)
		return
	cam.global_position = p.global_position + p.global_transform.basis.z * 7.0 + Vector3(0, 3.0, 0)
	cam.look_at(p.global_position + Vector3(0, 1.2, 0))
	await _frames(8)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "/tmp/swap"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(out)
	GameState.save_path = "user://swap_probe_save.json"
	GameState.new_game()
	GameState.loadout = {"chassis": "brawler_hull", "head": "scrap_visor", "legs": "scout_wheels", "weapon_l": "buzz_saw", "weapon_r": "scrap_rifle", "core": "battery_core", "chip": "coolant_logic"}
	var d: Node = DeployWorldScript.new()
	d.set_meta("seed", 3)
	add_child(d)
	await _frames(5)
	d.hud.boot_t = 0.0
	var p: Robot = d.get("player")
	var cam := Camera3D.new()
	cam.fov = 60
	if "--realcam" in OS.get_cmdline_user_args():
		cam = null   # use the pilot's own camera (headset view, then the drone view)
	else:
		add_child(cam)
		cam.make_current()
	print("loadout before: ", p.loadout)
	_stats(p, "before")
	await _shot(p, cam, out + "/before.png")
	var lo := p.loadout.duplicate()
	lo["weapon_l"] = "ripsaw_bar"
	lo["weapon_r"] = "power_fist"
	lo["core"] = "reactor_core"
	p.refit(lo, p.part_instances.duplicate(), {})
	await _frames(3)
	_stats(p, "after wearing looted parts")
	var inv := p.global_transform.affine_inverse()
	for vi in p.find_children("*", "VisualInstance3D", true, false):
		var v := vi as VisualInstance3D
		var bb := v.get_aabb()
		var rmax := 0.0
		for i in 8:
			var lp := inv * (v.global_transform * bb.get_endpoint(i))
			rmax = maxf(rmax, Vector2(lp.x, lp.z).length())
		if rmax > 4.0:
			print("WIDE ", p.get_path_to(v), " ", v.get_class(), " radius ", rmax)
	await _shot(p, cam, out + "/after.png")
	var lo2 := p.loadout.duplicate()
	lo2["weapon_l"] = "buzz_saw"
	lo2["core"] = "battery_core"
	p.refit(lo2, p.part_instances.duplicate(), {})
	await _frames(3)
	_stats(p, "after putting the old ones back")
	await _shot(p, cam, out + "/back.png")
	get_tree().quit()
