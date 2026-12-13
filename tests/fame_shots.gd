extends Node
## Screenshots of the Fame rank (D6) in the hub. Needs a real renderer:
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a godot --path . \
##     --rendering-driver vulkan --resolution 1600x900 res://tests/fame_shots.tscn -- --shot=locker --fame=80 --out=/abs/x.png
## Shots: locker (door: rank plate), card (door open: service card),
## board (Sarge's rank board), broker (Gearhead's shelves), ring (terminal),
## rankup (the rank-up banner; --jump=2 crosses two ranks), extract (raid Fame on the extract screen).


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var shot := "locker"
	var out := "/tmp/fame.png"
	var fame := 80
	var jump := 1  # rankup: ranks crossed at once
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
		elif a.begins_with("--fame="): fame = int(a.trim_prefix("--fame="))
		elif a.begins_with("--jump="): jump = int(a.trim_prefix("--jump="))
	GameState.save_path = "user://fame_shots_save.json"
	LootVault.save_path = "user://fame_shots_loot.json"
	HubState.set("save_path", "user://fame_shots_hub.json")
	GameState.new_game()
	GameState.runs = 23
	GameState.extracts = 14
	HubState.new_game()
	HubState.credits = 4200
	HubState.fame = fame
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Tyler"
	if shot == "extract":
		await _extract_shot(out)
		return
	var hub: Node = load("res://scripts/hub/hub.gd").new()
	add_child(hub)
	await _frames(10)
	var cam := Camera3D.new()
	cam.fov = 55.0
	hub.add_child(cam)
	hub.pilot.controls_enabled = false
	match shot:
		"locker", "card":
			var locker: HubBaseLocker = null
			for n in hub.find_children("*", "Node3D", true, false):
				if n is HubBaseLocker:
					locker = n
			locker.refresh()
			if shot == "card":
				locker.toggle()
				cam.global_position = locker.to_global(Vector3(-0.2, 1.35, 1.4))
				cam.look_at(locker.to_global(Vector3(-0.85, 1.2, 0.5)))
			else:
				cam.global_position = locker.to_global(Vector3(0.15, 1.45, 1.45))
				cam.look_at(locker.to_global(Vector3(0.0, 1.3, 0.3)))
			hub.pilot.global_position = locker.to_global(Vector3(0, 0, 6))
		"board":
			var vend: Node3D = hub.modules["vendors"]
			var xf: Transform3D = vend.shop_xform(vend.shop_index("quartermaster"))
			cam.global_position = xf * Vector3(35.2, 1.7, -0.6)
			cam.look_at(xf * Vector3(40.0, 1.5, -0.6))
			hub.pilot.global_position = vend.use_point("quartermaster")
		"broker":
			var vend: Node3D = hub.modules["vendors"]
			var br: Node3D = vend.broker
			# Pin a day whose stock shows a Legendary/Mystic part (rarer since C10).
			for d in 60:
				var date := "2031-01-%02d" % (d + 1) if d < 31 else "2031-02-%02d" % (d - 30)
				var hi := 0
				for e in VendorLogic.daily_stock(date):
					if int(PartDB.get_part(String(e["id"])).get("tier", 0)) >= 4:
						hi += 1
				if hi >= 1:
					br.set("date", date)
					break
			br.call("restock")
			var xf: Transform3D = vend.shop_xform(vend.shop_index("broker"))
			cam.global_position = xf * Vector3(32.6, 1.75, -0.95)
			cam.look_at(xf * Vector3(34.45, 1.5, -0.95))
			hub.pilot.global_position = vend.use_point("broker")
		"buyback":  # C40: sell two spares, then frame the SOLD TODAY shelf
			var vend: Node3D = hub.modules["vendors"]
			var br: Node3D = vend.broker
			for id in ["brawler_hull", "scrap_rifle"]:
				var uid := GameState.add_part(id)
				VendorLogic.sell_uid(uid)
			br.call("refresh_buyback")
			var xf: Transform3D = vend.shop_xform(vend.shop_index("broker"))
			cam.global_position = xf * Vector3(32.75, 1.85, 1.15)
			cam.look_at(xf * Vector3(34.45, 1.65, 1.15))
			hub.pilot.global_position = vend.use_point("broker")
		"rankup":
			cam.global_position = hub.pilot.global_position + Vector3(0, 2.2, 4.0)
			cam.look_at(hub.pilot.global_position + Vector3(0, 1.2, 0))
		"ring":
			var arena: Node = hub.modules["arena"]
			var term: Node3D = arena.get("terminal")
			term.call("refresh")
			cam.global_transform = term.call("view")
			hub.pilot.global_position = term.global_position + Vector3(0, 0, 4)
	cam.current = true
	await _frames(40)
	if shot == "rankup":  # software rendering is slow: fire it just before the capture
		HubState.change("fame", FameRank.threshold(mini(FameRank.rank() + jump, FameRank.count() - 1)) - HubState.fame, "shot")
		hub._show_rank_up(FameRank.rank())  # skip the 2 s delay
		await _frames(3)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out, " ", img.get_size())
	get_tree().quit(0)


## A Red Yard extract on Smelter Row with a rival and a boss down.
func _extract_shot(out: String) -> void:
	GameState.set_deploy_map("smelter_row")
	GameState.deploying_junk = false
	var w: DeployWorld = load("res://scripts/deploy/deploy_world.gd").new()
	add_child(w)
	await _frames(10)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	HubState.bump_stat("rival_kills")
	HubState.bump_stat("boss_kills")
	for i in 7:
		HubState.bump_stat("bots_destroyed")
	w.player.global_position = w.player.global_position + Vector3(0, 0, -400)  # deep in the Red Yard
	if w.run_zone(w.player.global_position) != "red":
		for z in range(-600, 600, 40):
			w.player.global_position.z = z
			if w.run_zone(w.player.global_position) == "red":
				break
	w.end_run(true)
	await _frames(30)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out, " ", img.get_size(), " fame paid ", w.raid_fame_paid)
	get_tree().quit(0)
