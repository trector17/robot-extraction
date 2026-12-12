extends Node
## Screenshots of the content expansion (Smelter Row, bosses, new
## containers, full map). Needs a real renderer, e.g.:
##   xvfb-run -a godot --path . --rendering-method gl_compatibility --resolution 1600x900 \
##     res://tests/content_shots.tscn -- --shot=titan --out=/abs/titan.png
## Shots: titan, matron, containers, fullmap, spawn. Optional --map=, --weather=, --hour=.

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _run() -> void:
	var shot := "titan"
	var out := "/tmp/shot.png"
	var map := "smelter_row"
	var wx := "clear"
	var hour := 13.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
		elif a.begins_with("--map="): map = a.trim_prefix("--map=")
		elif a.begins_with("--weather="): wx = a.trim_prefix("--weather=")
		elif a.begins_with("--hour="): hour = float(a.trim_prefix("--hour="))
	GameState.save_path = "user://content_shots_save.json"
	LootVault.save_path = "user://content_shots_loot.json"
	HubState.set("save_path", "user://content_shots_hub.json")
	GameState.new_game()
	GameState.extracts = 5
	if shot == "quartermaster" or shot == "vendor_row":
		await _hub_shot(shot, out)
		return
	GameState.set_deploy_map(map)
	GameState.deploying_junk = false
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(8)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	if wx != "":
		w.weather.force(wx)
	w.weather.hour = hour
	var cam := Camera3D.new()
	cam.fov = 60.0
	cam.far = 900.0
	w.add_child(cam)
	match shot:
		"titan", "matron":
			var want := "The Slag Titan" if shot == "titan" else "The Crucible Matron"
			for r in get_tree().get_nodes_in_group("enemies"):
				if (r as EnemyRobot).display_name == want:
					var b: Node3D = r
					var dir := Vector3(0.7, 0, 1).normalized()
					cam.global_position = b.global_position + dir * 15.0 + Vector3(0, 5.5, 0)
					cam.look_at(b.global_position + Vector3(0, 1.6, 0))
					w.player.global_position = b.global_position + dir * 22.0
					break
			cam.current = true
		"containers":
			var base := w.player.global_position + Vector3(0, 0, -14)
			var kinds := ["weapon_locker", "parts_bin", "cash_register", "courier_case", "red_cache", "slag_cart", "foundry_strongbox"]
			for i in kinds.size():
				var c := LootContainer.create(kinds[i], map, "outer", 7 + i)
				w.add_child(c)
				c.global_position = base + Vector3((i - 3) * 2.6, 0, 0)
			for t in [1, 2, 3]:
				var k := LockedCrate.create(t)
				w.add_child(k)
				k.global_position = base + Vector3((t - 2) * 3.0, 0, 5.0)
			cam.global_position = base + Vector3(0, 3.5, 9.5)
			cam.look_at(base + Vector3(0, 0.6, 0))
			cam.current = true
		"fullmap":
			w.minimap.set_full_open(true)
		"spawn":
			pass
	await _frames(45)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out, " ", img.get_size())
	get_tree().quit(0)


## Vendor Row with the new Quartermaster stall, or its panel open.
func _hub_shot(shot: String, out: String) -> void:
	HubState.new_game()
	HubState.credits = 4200
	HubState.profile["created"] = true
	var hub: Node = load("res://scripts/hub/hub.gd").new()
	add_child(hub)
	await _frames(10)
	var vend: Node3D = hub.modules["vendors"]
	var cam := Camera3D.new()
	cam.fov = 62.0
	hub.add_child(cam)
	# Vendor Row is a street of separate shops running east along z = -18.
	var qi: int = vend.shop_index("quartermaster")
	var xf: Transform3D = vend.shop_xform(qi)
	var up: Vector3 = vend.use_point("quartermaster")
	if shot == "vendor_row":
		cam.global_position = Vector3(17.0, 2.4, -18.0)
		cam.look_at(Vector3(32.0, 2.4, -18.0))
	else:
		cam.global_position = xf * Vector3(28.6, 2.2, 1.2)
		cam.look_at(xf * Vector3(33.5, 1.6, 0.0))
	cam.current = true
	hub.pilot.global_position = up
	hub.pilot.controls_enabled = false
	if shot == "quartermaster":
		vend.open_quartermaster()
	await _frames(40)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out, " ", img.get_size())
	get_tree().quit(0)
