extends Node
## HUD + minimap per-frame cost probe. Builds a raid, then times the pieces by
## calling them directly, N times each. Headless:
##   godot --headless --path . res://tests/lag_probes/hudprobe.tscn -- --scene=rustfield --n=300
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
var scene_name := "rustfield"
var n := 300

func _collect_items(n: Node, out: Array) -> void:
	for c in n.get_children():
		if c is CanvasLayer or c is Control:
			if c is CanvasItem:
				out.append(c)
			_collect_items(c, out)
		elif c is Node3D or c is Node:
			if not (c is Node3D):
				_collect_items(c, out)

func _time(label: String, f: Callable) -> void:
	var t0 := Time.get_ticks_usec()
	for i in n:
		f.call()
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0 / n
	print("%-34s %.3f ms/call" % [label, ms])

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scene="): scene_name = a.trim_prefix("--scene=")
		elif a.begins_with("--n="): n = int(a.trim_prefix("--n="))
	GameState.save_path = "user://probe_save.json"
	HubState.save_path = "user://probe_hub.json"
	LootVault.save_path = "user://probe_loot.json"
	GameState.new_game(); HubState.new_game(); LootVault.new_game()
	HubState.profile["created"] = true
	GameState.extracts = 99
	GameState.deploy_map = scene_name
	GameState.deploying_junk = false
	var w = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	add_child(w)
	for i in 240:
		await get_tree().process_frame
	var hud: Hud = w.hud
	var mm: Minimap = w.minimap
	print("## ", scene_name, " groups: containers=", get_tree().get_nodes_in_group("loot_containers").size(),
		" enemies=", get_tree().get_nodes_in_group("enemies").size(), " pickups=", get_tree().get_nodes_in_group("pickups").size())
	_time("hud._process", func(): hud._process(0.016))
	_time("hud._update_reticle", func(): hud._update_reticle(0.016))
	_time("hud._aim_probe", func(): hud._aim_probe(hud._camera()))
	_time("minimap._process", func(): mm._process(0.016))
	_time("minimap._blips(corner)", func(): mm._blips(false))
	_time("minimap._extracts", func(): mm._extracts())
	_time("minimap._scanner_mult", func(): mm._scanner_mult())
	# Drawing is only legal inside a draw signal: time it there, over real frames.
	var probe := Control.new()
	probe.custom_minimum_size = mm._corner.size
	probe.size = mm._corner.size
	mm.add_child(probe)
	var acc := [0, 0]
	probe.draw.connect(func():
		var t0 := Time.get_ticks_usec()
		mm._draw_corner(probe)
		acc[0] += Time.get_ticks_usec() - t0
		acc[1] += 1)
	for i in n:
		probe.queue_redraw()
		await get_tree().process_frame
	print("%-34s %.3f ms/call (n=%d)" % ["minimap._draw_corner (in draw)", float(acc[0]) / 1000.0 / maxi(1, acc[1]), acc[1]])
	# Who redraws, and how often (every CanvasItem under the raid UI layers)
	var counts := {}
	var nodes: Array = []
	_collect_items(w, nodes)
	for it in nodes:
		counts[it] = 0
		(it as CanvasItem).draw.connect(func(): counts[it] += 1)
	for i in 120:
		await get_tree().process_frame
	var rows: Array = []
	for it in nodes:
		if counts[it] > 0:
			rows.append([counts[it], "%s (%s) %s" % [it.name, (it.get_script().resource_path.get_file() if it.get_script() else it.get_class()), str(it.get_path()).right(60)]])
	rows.sort_custom(func(a, b): return a[0] > b[0])
	print("redraws in 120 frames:")
	for r in rows.slice(0, 30):
		print("  %3d  %s" % [r[0], r[1]])
	# per-node _process cost (scripted UI nodes)
	var prow: Array = []
	for it in nodes:
		if it.get_script() != null and it.has_method("_process") and it.is_processing() and it != hud and it != mm:
			var t0 := Time.get_ticks_usec()
			for i in 100:
				it._process(0.016)
			prow.append([float(Time.get_ticks_usec() - t0) / 100000.0, str(it.name) + " " + it.get_script().resource_path.get_file()])
	prow.sort_custom(func(a, b): return a[0] > b[0])
	print("_process ms/call (UI nodes):")
	for r in prow.slice(0, 15):
		print("  %.3f  %s" % [r[0], r[1]])
	# Freeze the 3D world (bots, physics, director) so only the UI is left to cost time.
	var ui_nodes: Array = [hud, mm.get_parent()]
	for c in w.get_children():
		if not (c in ui_nodes) and not (c is CanvasLayer):
			c.process_mode = Node.PROCESS_MODE_DISABLED
	# Whole-frame ablation (wall ms per frame, uncapped, includes layout/draw flush).
	Engine.max_fps = 0
	var cases := {
		"all on": [true, true],
		"hud off": [false, true],
		"minimap off": [true, false],
		"both off": [false, false],
	}
	for round in 3:
		for k in cases:
			var on: Array = cases[k]
			hud.visible = on[0]
			hud.process_mode = Node.PROCESS_MODE_INHERIT if on[0] else Node.PROCESS_MODE_DISABLED
			mm.get_parent().visible = on[1]
			mm.process_mode = Node.PROCESS_MODE_INHERIT if on[1] else Node.PROCESS_MODE_DISABLED
			for i in 30:
				await get_tree().process_frame
			var sum := 0.0
			for i in 300:
				await get_tree().process_frame
				sum += Performance.get_monitor(Performance.TIME_PROCESS)
			print("UI-only process ms/frame  %-14s %.3f" % [k, sum * 1000.0 / 300.0])
	get_tree().quit()
