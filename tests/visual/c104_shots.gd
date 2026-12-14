extends Node
## C104 screenshots: rare-drop fanfare in a yard. A Legendary find in a
## searched locker, then a Mystic one (taller beam, two rings, motes).
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --path . --rendering-driver opengl3 \
##     res://tests/visual/c104_shots.tscn -- --dir=/tmp/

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


func _part_of_tier(t: int) -> String:
	for id in PartDB.parts:
		if Loot.part_tier(String(id)) == t and not PartDB.is_boss_only(String(id)):
			return String(id)
	return ""


func _find(w: DeployWorld, t: int, dist: float, side: float) -> void:
	var fwd := -w.player.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP)
	var c := LootContainer.create("locker", "", "", 4242 + t)
	c.prefill([{"kind": "part", "instance": LootInteract.plain_instance(_part_of_tier(t))}])
	w.add_child(c)
	c.global_position = w.player.global_position + fwd * dist + right * side
	c.global_position.y = 0.0
	c.look_at(w.player.global_position, Vector3.UP)
	await _frames(2)
	c.complete_search()


func _run() -> void:
	var dir := "/tmp/"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	GameState.save_path = "user://c104_shot_save.json"
	HubState.save_path = "user://c104_shot_hub.json"
	LootVault.save_path = "user://c104_shot_loot.json"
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
	w.weather.hour = 19.2
	for slot in w.player.parts:
		w.player.parts[slot]["hp"] = 1e6
	await get_tree().create_timer(4.5).timeout  # link-in banner fades

	await _find(w, 4, 9.0, -1.5)
	await get_tree().create_timer(0.7).timeout
	await _shot(dir + "c104-legendary-pillar.png")
	await get_tree().create_timer(4.5).timeout
	RareFanfare._last_ms = -100000
	await _find(w, 5, 11.0, 2.0)
	await get_tree().create_timer(0.9).timeout
	await _shot(dir + "c104-mystic-pillar.png")

	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(p)
	get_tree().quit()
