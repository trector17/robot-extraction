extends Node
## C65 screenshots: the map ladder on the mech bay map card, and the two new
## ladder maps in a raid (Static Docks under its static squall, The Crucible).
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/visual/c65_shots.tscn -- --shot=bay --out=/abs/dir
## --shot= bay | docks | crucible

const GarageScript := preload("res://scripts/garage/garage.gd")
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var out := "/tmp/c65"
var shot := "bay"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): out = a.trim_prefix("--out=")
		elif a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/c65-%s.png" % [out, name])
	print("saved ", name)


func _run() -> void:
	GameState.save_path = "user://c65s_save.json"
	HubState.save_path = "user://c65s_hub.json"
	LootVault.save_path = "user://c65s_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	Progression.reset()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	HubState.credits = 1450
	match shot:
		"bay":
			# Mid-ladder pilot: Smelter Row open, Docks half way there.
			GameState.extracts = 5
			HubState.fame = FameRank.threshold(1)
			Progression.xp = Progression.xp_for_level(4)
			HubState.stats["extracts_smelter_row"] = 2
			GameState.set_deploy_map("smelter_row")
			var g = GarageScript.new()
			add_child(g)
			await _frames(30)
			g.refresh_all()
			await _frames(6)
			print(MapCard.ladder_text("smelter_row"))
			await _save("mech-bay-ladder")
		"docks", "crucible":
			var mid := "static_docks" if shot == "docks" else "the_crucible"
			GameState.extracts = 20
			HubState.fame = FameRank.threshold(2)
			Progression.xp = Progression.xp_for_level(12)
			HubState.stats["extracts_smelter_row"] = 3
			HubState.stats["extracts_static_docks"] = 3
			HubState.stats["boss_kills_static_docks"] = 1
			print("set map: ", GameState.set_deploy_map(mid))
			GameState.deploying_junk = false
			var w: DeployWorld = DeployWorldScript.new()
			w.set_meta("seed", 4242)
			add_child(w)
			await _frames(20)
			w.director.process_mode = Node.PROCESS_MODE_DISABLED
			w.events.auto_schedule = false
			for r in get_tree().get_nodes_in_group(Robot.GROUP):
				if r != w.player:
					(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
			w.weather.force("static_squall" if shot == "docks" else "heat_haze")
			w.hud.boot_t = 0.0
			w.weather.hour = 13.0 if shot == "docks" else 15.5
			if w.player.is_first_person():
				w.player.toggle_camera()
			print("map ", w.map_id, " weather ", w.weather.current)
			var bridges: Array = w.world_info.get("bridges", [])
			var b: Dictionary = bridges[1] if bridges.size() > 1 else bridges[0]
			var tan: Vector3 = b.get("dir", Vector3.FORWARD)
			w.player.global_position = (b["pos"] as Vector3) - tan * (float(b.get("length", 20.0)) * 0.5 + 10.0) + Vector3(0, 1.0, 0)
			if shot == "crucible":  # the Pour Falls ladle at the head of the slag canal
				var head := Vector3(-60, 0, 100)
				w.player.global_position = Vector3(-28, 1.0, 128)
				tan = ((head - w.player.global_position) * Vector3(1, 0, 1)).normalized()
			w.player.yaw = atan2(-tan.x, -tan.z)
			w.player.velocity = Vector3.ZERO
			print("bridge ", b.get("name", "?"), " at ", b["pos"])
			var t0 := Time.get_ticks_msec()
			while Time.get_ticks_msec() - t0 < 4000:
				await get_tree().physics_frame
			for n in w.find_children("*", "", true, false):
				var sc: Script = n.get_script()
				if sc and sc.resource_path.ends_with("ui/tips.gd"):
					(n.get("_card") as Control).visible = false
			if shot == "docks":
				w.weather.strike_at(w.player.global_position + tan * 30.0 + Vector3(8, 0, 0))
				await _frames(2)
			await _save("%s-raid" % mid.replace("_", "-"))
	get_tree().quit(0)
