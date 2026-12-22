extends Node
const HubScript := preload("res://scripts/hub/hub.gd")
func _ready() -> void:
	_run.call_deferred()
func _avg(n: int) -> float:
	var a: Array = []
	for i in n:
		await get_tree().process_frame
		a.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
	a.sort()
	var s := 0.0
	for i in int(n * 0.8): s += a[i]
	return s / int(n * 0.8)
func _run() -> void:
	GameState.save_path = "user://probe_save.json"; HubState.save_path = "user://probe_hub.json"; LootVault.save_path = "user://probe_loot.json"
	GameState.new_game(); HubState.new_game(); LootVault.new_game(); HubState.profile["created"] = true
	var hub = HubScript.new(); add_child(hub)
	Engine.max_fps = 60
	for i in 400: await get_tree().process_frame
	var base := await _avg(60)
	print("hub steady process ms: %.2f" % base)
	var rows: Array = []
	for c in hub.get_children():
		var all := c.find_children("*", "", true, false)
		if c is Node3D and all.size() < 5 and not (c is SubViewport): continue
		var old := c.process_mode
		var b0 := await _avg(40)
		c.process_mode = Node.PROCESS_MODE_DISABLED
		var r := await _avg(40)
		c.process_mode = old
		rows.append([c.name, c.get_class(), all.size(), b0 - r])
	rows.sort_custom(func(a, b): return a[3] > b[3])
	for i in mini(12, rows.size()):
		print("  %-34s %-18s descendants=%-6d saves %+.2f ms" % [rows[i][0], rows[i][1], rows[i][2], rows[i][3]])
	get_tree().quit(0)
