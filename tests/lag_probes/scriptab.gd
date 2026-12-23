extends Node
## Times each processing node's _process / _physics_process callback directly (mean of 40 calls,
## by script). Headless frame-time monitors are dominated by a ~6.5 ms loop floor and are not usable,
## so this is the reliable per-frame script cost. Run: godot --headless --path . res://tests/lag_probes/scriptab.tscn
const HubScript := preload("res://scripts/hub/hub.gd")
func _ready() -> void:
	_run.call_deferred()
func _mean(a: Array) -> float:
	var s := 0.0
	for v in a: s += v
	return s / a.size() / 1000.0


func _run() -> void:
	GameState.save_path = "user://probe_save.json"; HubState.save_path = "user://probe_hub.json"; LootVault.save_path = "user://probe_loot.json"
	GameState.new_game(); HubState.new_game(); LootVault.new_game(); HubState.profile["created"] = true
	var hub = HubScript.new(); add_child(hub)
	Engine.max_fps = 60
	for i in 300: await get_tree().process_frame
	var all := [hub]
	all.append_array(hub.find_children("*", "", true, false))
	var rows: Array = []
	var total := 0.0
	var ptotal := 0.0
	for n in all:
		var s = n.get_script()
		if s == null: continue
		var key: String = s.resource_path.get_file()
		if n.is_processing() and n.has_method("_process"):
			var ts: Array = []
			for i in 40:
				var t0 := Time.get_ticks_usec()
				n.call("_process", 0.016)
				ts.append(Time.get_ticks_usec() - t0)
			ts.sort()
			var m := _mean(ts)
			total += m
			rows.append([key + " (" + n.name + ")", m, "proc"])
		if n.is_physics_processing() and n.has_method("_physics_process"):
			var ts2: Array = []
			for i in 40:
				var t0 := Time.get_ticks_usec()
				n.call("_physics_process", 0.016)
				ts2.append(Time.get_ticks_usec() - t0)
			ts2.sort()
			var m2 := _mean(ts2)
			ptotal += m2
			rows.append([key + " (" + n.name + ")", m2, "phys"])
	rows.sort_custom(func(a, b): return a[1] > b[1])
	print("SUM _process %.3f ms, SUM _physics_process %.3f ms (pilot at %s)" % [total, ptotal, str(hub.pilot.global_position) if hub.pilot else "?"])
	for i in mini(18, rows.size()):
		print("  %-50s %s %.3f ms" % [rows[i][0], rows[i][2], rows[i][1]])
	get_tree().quit(0)
