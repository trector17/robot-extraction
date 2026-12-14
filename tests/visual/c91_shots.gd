extends Node
## C91 screenshots: the Pilot screen past Lv30 (Link Sync badge, bar, next
## Sync unlocks) and the Sync rank toast.
##   xvfb-run -a godot --rendering-driver opengl3 --path . --resolution 1600x900 \
##     res://tests/visual/c91_shots.tscn -- --sync=6 --toast=0 --out=/abs/x.png


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "/tmp/c91.png"
	var sync := 6
	var toast := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): out = a.trim_prefix("--out=")
		elif a.begins_with("--sync="): sync = int(a.trim_prefix("--sync="))
		elif a.begins_with("--toast="): toast = a.trim_prefix("--toast=") == "1"
	GameState.save_path = "user://c91_shots_save.json"
	LootVault.save_path = "user://c91_shots_loot.json"
	HubState.set("save_path", "user://c91_shots_hub.json")
	GameState.new_game()
	HubState.new_game()
	Progression.reset()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Tyler"
	HubState.fame = 140
	Progression.lifetime = {"runs": 212, "extracts": 168, "kills": 3410, "best_run": 4120, "challenges_done": 77}
	Progression.toasts_enabled = toast
	Progression.xp = LinkSync.start_xp() + LinkSync.xp_per_rank() * (sync - 1) + 2600
	Progression.perks = {"reinforced_frame": 3, "field_patch": 3, "quick_thrusters": 2, "wear_guard": 3, "extract_protocol": 3,
		"heat_sinks": 3, "overclocked_trigger": 4, "thermal_baffles": 2, "quick_hands": 4, "soft_touch": 2, "cargo_lattice": 2}
	var s := PilotScreen.new()
	add_child(s)
	await _frames(5)
	Progression.award_xp(LinkSync.xp_per_rank())  # crosses into `sync`
	await _frames(30)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out, " sync ", LinkSync.rank(), " pts ", Progression.points_available())
	for p in ["user://c91_shots_save.json", "user://c91_shots_hub.json", "user://c91_shots_loot.json"]:
		SafeSave.remove_all(p)
	get_tree().quit(0)
