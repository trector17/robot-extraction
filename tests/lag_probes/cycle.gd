extends Node
## Throwaway leak probe: hub -> raid -> hub -> raid ... , reports memory/object/node counts after each unload.
const HubScript := preload("res://scripts/hub/hub.gd")
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
var lines: PackedStringArray = []
func _ready() -> void:
	_run.call_deferred()
func _p(s: String) -> void:
	lines.append(s); print(s)
func _mon(m: int) -> float:
	return Performance.get_monitor(m)
func _stat(label: String) -> void:
	_p("%-26s static %6.0f MB  objects %7d  resources %6d  nodes %6d  orphans %4d" % [label, _mon(Performance.MEMORY_STATIC) / 1048576.0,
		int(_mon(Performance.OBJECT_COUNT)), int(_mon(Performance.OBJECT_RESOURCE_COUNT)), int(_mon(Performance.OBJECT_NODE_COUNT)), int(_mon(Performance.OBJECT_ORPHAN_NODE_COUNT))])
func _frames(n: int) -> void:
	for i in n: await get_tree().process_frame
func _run() -> void:
	var out := ""; var map_id := "rustfield"; var rounds := 4
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): out = a.trim_prefix("--out=")
		elif a.begins_with("--map="): map_id = a.trim_prefix("--map=")
		elif a.begins_with("--rounds="): rounds = int(a.trim_prefix("--rounds="))
	GameState.save_path = "user://probe_save.json"; HubState.save_path = "user://probe_hub.json"; LootVault.save_path = "user://probe_loot.json"
	GameState.new_game(); HubState.new_game(); LootVault.new_game(); HubState.profile["created"] = true
	GameState.extracts = 99
	if ResourceLoader.exists("res://scripts/missions/missions.gd"):
		var M = load("res://scripts/missions/missions.gd")
		for mid in MapDB.map_ids(): (M.state()["codes"] as Array).append(mid)
	await _frames(10)
	_stat("start (autoloads only)")
	for r in rounds:
		var hub = HubScript.new(); add_child(hub)
		await _frames(120)
		_stat("round %d hub loaded" % (r + 1))
		hub.queue_free()
		await _frames(30)
		_stat("round %d hub freed" % (r + 1))
		GameState.deploy_map = map_id; GameState.deploying_junk = false
		var w = DeployWorldScript.new(); add_child(w)
		await _frames(300)
		_stat("round %d raid loaded" % (r + 1))
		w.queue_free()
		await _frames(30)
		_stat("round %d raid freed" % (r + 1))
	if out != "":
		var f := FileAccess.open(out, FileAccess.WRITE); f.store_string("\n".join(lines) + "\n"); f.close()
	get_tree().quit(0)
