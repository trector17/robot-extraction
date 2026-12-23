extends Node
## Hub build time by stage. Headless: godot --headless --path . res://tests/lag_probes/hubbuild.tscn
const HubScript := preload("res://scripts/hub/hub.gd")
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	GameState.save_path = "user://probe_save.json"; HubState.save_path = "user://probe_hub.json"; LootVault.save_path = "user://probe_loot.json"
	GameState.new_game(); HubState.new_game(); LootVault.new_game(); HubState.profile["created"] = true
	var t0 := Time.get_ticks_usec()
	var hub = HubScript.new()
	add_child(hub)
	var total := (Time.get_ticks_usec() - t0) / 1000.0
	var rows: Array = []
	for k in hub.build_ms:
		rows.append([k, hub.build_ms[k]])
	rows.sort_custom(func(a, b): return a[1] > b[1])
	print("hub build total ms: %.0f" % total)
	for i in mini(25, rows.size()):
		print("  %-32s %7.0f ms" % [rows[i][0], rows[i][1]])
	var n := hub.find_children("*", "", true, false).size()
	var meshes := hub.find_children("*", "MeshInstance3D", true, false).size()
	print("nodes=%d meshes=%d" % [n, meshes])
	get_tree().quit(0)
