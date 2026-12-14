extends Node
## C27 screenshots: the run-end debrief over the yard. Needs a renderer:
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" godot --path . \
##     --rendering-driver opengl3 --resolution 1600x900 res://tests/c27_debrief_shots.tscn -- --shot=death --out=/abs/x.png
## Shots: death (killed by a rogue bot, belt and haul lost), extract (haul
## reveal at the end of its count-up), reveal (extract mid count-up).


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var shot := "death"
	var out := "/tmp/c27.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
	GameState.save_path = "user://c27_shots_save.json"
	LootVault.save_path = "user://c27_shots_loot.json"
	HubState.set("save_path", "user://c27_shots_hub.json")
	GameState.new_game()
	GameState.deploying_junk = false
	var w: DeployWorld = load("res://scripts/deploy/deploy_world.gd").new()
	w.set_meta("seed", 7)
	add_child(w)
	await _frames(10)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	var rt := RunTracker.find(w)
	if rt:
		rt.elapsed = 412.0
		rt.kills["normal"] = 3
		rt.strips = 2
	if shot == "death":
		w.player.add_cargo("needle_rail")
		w.player.add_cargo("mule_carbine")
		w.player.cargo_scrap = 46
		LootVault.run_add_item("gold_contacts", 2)
		var killer: EnemyRobot = null
		for e in get_tree().get_nodes_in_group("enemies"):
			if e is EnemyRobot and not (e is RivalRobot) and not e.has_meta("boss") and (e as Robot).parts.has("weapon_r"):
				killer = e
				break
		killer.last_fired_slot = "weapon_r"
		w.player.take_hit("chassis", 5.0, "kinetic", killer)
		w.player.take_hit("core", 99999.0, "kinetic", killer)
	else:
		for id in ["bunkerbuster", "needle_rail", "flock_pod", "brass_hornet", "ion_laser"]:
			w.player.add_cargo(id)
		w.player.cargo_scrap = 64
		LootVault.run_add_item("gold_contacts", 2)
		LootVault.run_add_item("data_shard", 1)
		LootVault.run_add_crate(2)
		w.end_run(true)
	var s: RunEndScreen = null
	for i in 400:
		await get_tree().process_frame
		var found := w.find_children("RunEndScreen", "", true, false)
		if found.size() > 0:
			s = found[0]
			break
	if shot == "reveal":
		while not (s.tiles.size() > 0 and s.tiles[-1].modulate.a > 0.9):
			await get_tree().process_frame
	else:
		await _frames(2)
		s.finish_now()
	await _frames(6)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out, " ", img.get_size())
	get_tree().quit(0)
