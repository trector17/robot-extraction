extends Node
## C42 screenshots: map difficulty on the mech bay map card, the Intel Table
## and Smelter Row's heat hazard.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c42_shots.tscn -- --shot=bay --out=/abs/dir
## --shot= bay (Smelter picked, under-built, short of the fee) | intel | heat

const GarageScript := preload("res://scripts/garage/garage.gd")
const HubScript := preload("res://scripts/hub/hub.gd")
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var out := "/tmp/c42"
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
	get_viewport().get_texture().get_image().save_png("%s/c42-%s.png" % [out, name])
	print("saved ", name)


func _run() -> void:
	GameState.save_path = "user://c42s_save.json"
	HubState.save_path = "user://c42s_hub.json"
	LootVault.save_path = "user://c42s_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	GameState.extracts = 2
	GameState.set_deploy_map("smelter_row")
	match shot:
		"bay":
			HubState.credits = 80
			var g = GarageScript.new()
			add_child(g)
			await _frames(30)
			g.refresh_all()
			await _frames(6)
			await _save("mech-bay-smelter")
			HubState.credits = 1450
			g._on_cycle_map(1)  # back to Rustfield: rating green, free
			await _frames(10)
			await _save("mech-bay-rustfield")
		"intel":
			HubState.credits = 1450
			HomeBase.debug_unlock_all()
			var hub: Hub = HubScript.new()
			add_child(hub)
			await _frames(20)
			var tables := hub.find_children("*", "HomeIntelTable", true, false)
			if tables.is_empty():
				print("no intel table")
			else:
				var t: HomeIntelTable = tables[0]
				t.refresh()
				hub.focus_view(t, Hub.view(t.to_global(Vector3(0, 2.2, 2.1)), t.to_global(Vector3(0, HomeIntelTable.PLATE_Y + 0.2, -0.3))), "", Callable(), 0.0)
				await _frames(40)
				print("intel label: ", t.rating_label.text)
				await _save("intel-table")
		"heat":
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
			w.weather.force("clear")
			w.hud.boot_t = 0.0
			var hh := w.find_child("HeatHazard", false, false) as HeatHazard
			print("heat hazard attached: ", hh != null, " segments ", hh.segments.size() if hh else 0)
			var bridges: Array = w.world_info.get("bridges", [])
			var b: Dictionary = bridges[1] if bridges.size() > 1 else bridges[0]
			w.player.global_position = (b["pos"] as Vector3) + Vector3(0, 1.0, 0)
			w.player.velocity = Vector3.ZERO
			w.player.heat = 0.0
			var t0 := Time.get_ticks_msec()
			while Time.get_ticks_msec() - t0 < 6000:
				await get_tree().physics_frame
			print("on %s: rate %.1f/s heat now %.1f hot=%s" % [b.get("name", "?"), hh.heat_rate_at(w.player.global_position) if hh else 0.0, w.player.heat, hh.player_hot if hh else false])
			await _frames(4)
			await _save("smelter-heat")
	get_tree().quit(0)
