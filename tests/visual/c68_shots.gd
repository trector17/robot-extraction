extends Node
## C68 screenshots: nemeses that came back adapted to how you killed them.
##   1. two returning pilots in the Red Yard: armour plating vs guns and
##      heat tiles vs energy, welded scars, the radio bark in a speech
##      bubble and the [RADIO] log line
##   2. close-up: spike collar (keeps distance vs melee) + blast skirts,
##      with welded scars on the arm and hull
## Needs a real renderer, e.g.:
##   xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --rendering-driver opengl3 \
##     res://tests/visual/c68_shots.tscn -- --dir=/tmp/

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


func _face(r: Node3D, at: Vector3) -> void:
	r.look_at(Vector3(at.x, r.global_position.y, at.z), Vector3.UP)


func _pilot(trait_id: String, kills: Array) -> Dictionary:
	var p := NemesisRoster.new_pilot(trait_id)
	p["rank"] = 3
	p["build"] = NemesisRoster.build_for(p)
	for k in kills:
		NemesisAdapt.record(p, k)
	p["grudge"] = 1
	p["grudge_kind"] = "revenge"
	p["defeats"] = kills.size()
	return p


func _spawn(w: DeployWorld, p: Dictionary, pos: Vector3) -> RivalRobot:
	w.nemesis.promised_id = String(p["id"])
	var r: RivalRobot = w.director.spawn_rival(-1, pos)
	r.process_mode = Node.PROCESS_MODE_DISABLED
	return r


func _run() -> void:
	var dir := "/tmp/"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	GameState.save_path = "user://c68_shot_save.json"
	HubState.save_path = "user://c68_shot_hub.json"
	LootVault.save_path = "user://c68_shot_loot.json"
	GameState.new_game()
	HubState.new_game()
	GameState.deploying_junk = false
	NemesisRoster.reset()
	NemesisRoster.salt = 6868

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
	w.weather.hour = 16.0
	var red := MapDB.zone(w.map_id, "red")
	var gate: Array = red["gates"][0]
	var gz := float((red["bounds"]["z"] as Array)[1])
	var spot := Vector3(float(gate[0]), 0, gz - 26)
	w.player.global_position = spot + Vector3(0, 0.4, 0)
	w.player.rotation.y = 0.0
	for slot in w.player.parts:
		w.player.parts[slot]["hp"] = 1e6
	await _frames(10)
	for e in get_tree().get_nodes_in_group("enemies"):
		if (e as Node3D).global_position.distance_to(spot) < 45.0:
			(e as Node).queue_free()

	var gunned := _pilot("hunter", [{"kind": "ballistic", "slot": "chassis"}])
	var lasered := _pilot("ambusher", [{"kind": "energy", "slot": "weapon_r"}])
	var a := _spawn(w, gunned, spot + Vector3(-2.6, 0, -8.5))
	await _frames(3)
	var b := _spawn(w, lasered, spot + Vector3(2.8, 0, -9.5))
	await _frames(3)
	_face(a, w.player.global_position)
	_face(b, w.player.global_position)
	var cam := Camera3D.new()
	w.add_child(cam)
	cam.global_position = spot + Vector3(0.4, 3.0, -0.5)
	cam.look_at(spot + Vector3(0, 2.2, -9.0), Vector3.UP)
	cam.fov = 55
	cam.current = true
	await get_tree().create_timer(13.0).timeout  # both link-in banners fade
	# Replay Tilde's link-in bark (the log line and bubble have timed out).
	w.log_msg("[RADIO] " + NemesisAdapt.bark(gunned))
	NemesisAdapt.say(a, NemesisAdapt.bark(gunned), 30.0)
	await _frames(8)
	await _shot(dir + "c68-adapted-nemeses-bark.png")

	# Close-up of the hull plating and the welded hull scar.
	b.visible = false
	cam.global_position = a.global_position + Vector3(1.4, 2.3, 2.6)
	cam.look_at(a.global_position + Vector3(0, a.chest_height, 0), Vector3.UP)
	cam.fov = 50
	var bub := a.get_node_or_null("SpeechBubble")
	if bub:
		bub.queue_free()
	await _frames(8)
	await _shot(dir + "c68-plating-scar-closeup.png")
	a.visible = false

	# Spike collar + blast skirts, scars on the arm and hull.
	var bladed := _pilot("hunter", [{"kind": "explosive", "slot": "chassis"}, {"kind": "melee", "slot": "weapon_l"}])
	var c := _spawn(w, bladed, spot + Vector3(0, 0, -7.0))
	await _frames(4)
	_face(c, w.player.global_position + Vector3(-3, 0, 0))
	cam.global_position = c.global_position + Vector3(-2.0, 2.6, 4.4)
	cam.look_at(c.global_position + Vector3(0, c.chest_height + 0.2, 0), Vector3.UP)
	cam.fov = 55
	await get_tree().create_timer(4.5).timeout
	NemesisAdapt.say(c, NemesisAdapt.bark(bladed), 30.0)
	await _frames(8)
	await _shot(dir + "c68-spike-collar-skirts.png")

	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(p)
	get_tree().quit()
