extends Node
## C35 screenshot: the hub toast after a damaged save is restored from .bak.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c35_save_shots.tscn -- --out=/abs/x.png


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "/tmp/c35_restore_toast.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	GameState.save_path = "user://c35_shots_save.json"
	LootVault.save_path = "user://c35_shots_loot.json"
	HubState.set("save_path", "user://c35_shots_hub.json")
	for p in [GameState.save_path, LootVault.save_path, HubState.save_path]:
		SafeSave.remove_all(p)
	GameState.new_game()
	GameState.save_game()  # second write: the .bak now holds a good save
	HubState.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Tyler"
	HubState.save_game()
	LootVault.new_game()
	# Simulate a crash mid-write: the pilot save is torn.
	var f := FileAccess.open(GameState.save_path, FileAccess.WRITE)
	f.store_string("{\"version\": 3, \"inventory\": [ {\"id\": \"chas")
	f.close()
	SafeSave.take_notices()
	GameState.load_game()
	var hub: Node = load("res://scripts/hub/hub.gd").new()
	add_child(hub)
	await _frames(20)
	hub.pilot.controls_enabled = false
	await get_tree().create_timer(1.0).timeout
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out)
	for p in [GameState.save_path, LootVault.save_path, HubState.save_path]:
		SafeSave.remove_all(p)
	get_tree().quit(0)
