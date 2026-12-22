extends Node
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
func _ready() -> void:
	_run.call_deferred()
func _tris(m: Mesh) -> int:
	var t := 0
	if m == null: return 0
	for s in m.get_surface_count():
		var arr := m.surface_get_arrays(s)
		if arr[Mesh.ARRAY_INDEX] != null: t += (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		elif arr[Mesh.ARRAY_VERTEX] != null: t += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return t
func _run() -> void:
	var map_id := "rustfield"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--map="): map_id = a.trim_prefix("--map=")
	GameState.save_path = "user://probe_save.json"; HubState.save_path = "user://probe_hub.json"; LootVault.save_path = "user://probe_loot.json"
	GameState.new_game(); HubState.new_game(); LootVault.new_game(); HubState.profile["created"] = true
	GameState.deploy_map = map_id
	var w = DeployWorldScript.new(); w.set_meta("seed", 4242); add_child(w)
	for i in 30: await get_tree().process_frame
	var rows := {}
	for c in w.get_children():
		var key: String = c.name.rstrip("0123456789@").replace("@", "") + " [" + c.get_class() + "]"
		var scr = c.get_script()
		if scr: key += " " + String(scr.resource_path).get_file()
		var e: Dictionary = rows.get(key, {"top": 0, "mi": 0, "tris": 0, "mm": 0, "mmi": 0})
		e["top"] += 1
		var all := c.find_children("*", "", true, false); all.append(c)
		for n in all:
			if n is MeshInstance3D:
				e["mi"] += 1; e["tris"] += _tris((n as MeshInstance3D).mesh)
			elif n is MultiMeshInstance3D and (n as MultiMeshInstance3D).multimesh:
				e["mm"] += 1; e["mmi"] += (n as MultiMeshInstance3D).multimesh.instance_count
		rows[key] = e
	var keys: Array = rows.keys()
	keys.sort_custom(func(a, b): return rows[a]["mi"] > rows[b]["mi"])
	print("== ", map_id, " top-level children of world, grouped by name; mesh instances / tris / multimeshes (instances)")
	for k in keys.slice(0, 22):
		var e: Dictionary = rows[k]
		print("%-60s top=%-4d meshes=%-6d tris=%-8d mm=%d(%d inst)" % [k, e["top"], e["mi"], e["tris"], e["mm"], e["mmi"]])
	get_tree().quit(0)
