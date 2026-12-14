extends Node
## C62 screenshots: the yard turns into a HOT ZONE at high alert (banner,
## HUD tag beside the raid clock, boosted Scrap in the log), then the tag on
## its own while the player loots, then the debrief's HOT ZONE bonus line.
## Needs a real renderer, e.g.:
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --path . --rendering-driver opengl3 \
##     res://tests/visual/c62_shots.tscn -- --dir=/tmp/

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)


func _run() -> void:
	var dir := "/tmp/"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	GameState.save_path = "user://c62_shot_save.json"
	HubState.save_path = "user://c62_shot_hub.json"
	LootVault.save_path = "user://c62_shot_loot.json"
	GameState.new_game()
	HubState.new_game()
	GameState.deploying_junk = false

	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(15)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for i in w.director.wave_armed.size():
		w.director.wave_armed[i] = false
	if w.events:
		w.events.auto_schedule = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.weather.force("clear")
	w.weather.hour = 16.5
	for slot in w.player.parts:
		w.player.parts[slot]["hp"] = 1e6
	await get_tree().create_timer(4.5).timeout  # link-in banner fades

	# Cold meter first (alert climbing), then over the line.
	w.director.add_alert(42.0, "")
	await _frames(20)
	await _shot(dir + "c62-alert-meter-cold.png")
	w.director.add_alert(20.0, "gunfight")
	var rt := RunTracker.find(w)
	if rt:
		rt.note_kill("normal")
		rt.note_kill("normal")
		rt.note("search", "locker")
	LootInteract.give_drops(w.player, [{"kind": "scrap", "amount": 24}], null)
	await _frames(3)
	await _shot(dir + "c62-hot-zone-banner.png")
	await get_tree().create_timer(4.0).timeout  # banner fades
	LootInteract.give_drops(w.player, [{"kind": "scrap", "amount": 40}], null)
	await _frames(6)
	await _shot(dir + "c62-hot-zone-tag.png")

	print("debrief: ", RunTracker.compute_breakdown(rt.counts(true), true) if rt else {})
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(p)
	get_tree().quit()
