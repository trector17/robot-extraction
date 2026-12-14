extends Node
## C98 screenshots: nemeses and Ring rivals walking the Plaza. Boots the
## real hub with two nemeses (one holding your Scrap Rifle, one scarred and
## plated after you shot it down) and a Ring rival, then captures: a nemesis
## barking at you as you pass, the dossier card from "Size up", and the
## scarred revenge pilot's C68 brag next to the Ring rival.
## Run: xvfb-run -a -s "-screen 0 1920x1080x24" godot --rendering-driver opengl3 --path . res://tests/visual/c98_shots.tscn -- --out=/tmp/c98

const TestScript := preload("res://tests/c98_plaza_rivals_test.gd")
const HubScript := preload("res://scripts/hub/hub.gd")

var out_dir := "/tmp/c98"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.substr(6)
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_dir.path_join(name + ".png"))
	print("shot ", name)


func _hold(crowd: PlazaCrowd, node: Node3D, at: Vector3, look: Vector3) -> void:
	for w in crowd.walkers:
		if w.node == node:
			w.pause = 999.0
			w.vel = Vector3.ZERO
	node.position = at
	var to := look - at
	node.rotation.y = atan2(-to.x, -to.z)


func _aim(hub: Hub, from: Vector3, at: Vector3, pitch: float = -0.12) -> void:
	hub.pilot.global_position = from
	hub.pilot.velocity = Vector3.ZERO
	var d := at - from
	hub.pilot.yaw = atan2(-d.x, -d.z)
	hub.pilot.pitch = pitch
	hub.pilot.model_root.rotation.y = hub.pilot.yaw


func _run() -> void:
	get_window().size = Vector2i(1600, 900)
	GameState.save_path = "user://c98_shots_game.json"
	GameState.new_game()
	HubState.save_path = "user://c98_shots_hub.json"
	HubState.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	HubState.flags.erase("pending_rank_up")
	HubState.flags.erase("pending_rank_from")
	var seeded: Dictionary = TestScript.seed_rivals()
	var hub: Hub = HubScript.new()
	add_child(hub)
	await frames(10)
	var m: Node3D = hub.module("plaza_life")
	var rivals: PlazaRivals = m.get("rivals")
	var crowd: PlazaCrowd = m.get("crowd")
	var r_kill := rivals.rival(String(seeded["killer"]["id"]))
	var r_rev := rivals.rival(String(seeded["avenger"]["id"]))
	var r_ring := rivals.rival("r3")
	var cam := Camera3D.new()
	cam.fov = 60
	add_child(cam)
	cam.current = true
	var pilot_at := Vector3(-0.4, 0, 4.2)
	var kill_at := Vector3(-3.0, 0, 0.6)
	_hold(crowd, r_kill["node"], kill_at, pilot_at)
	_hold(crowd, r_ring["node"], Vector3(-6.4, 0, -0.6), pilot_at)
	_hold(crowd, r_rev["node"], Vector3(0.6, 0, -0.8), pilot_at)
	_aim(hub, pilot_at, kill_at)
	cam.look_at_from_position(Vector3(-2.8, 2.4, 7.4), Vector3(-2.8, 1.7, 0.4))
	await frames(8)
	rivals.bark(r_kill)
	rivals.bark(r_ring)
	await frames(8)
	await shot("c98-nemesis-taunt")
	_aim(hub, Vector3(-1.9, 0, 3.0), kill_at)
	cam.look_at_from_position(Vector3(-3.5, 2.0, 4.6), Vector3(-3.6, 1.6, 0.6))
	await frames(2)
	rivals.show_card(String(r_kill["id"]))
	await frames(8)
	await shot("c98-rival-card")
	rivals.close_card()
	for r in [r_kill, r_ring]:
		var b := (r["node"] as Node3D).get_node_or_null("SpeechBubble")
		if b:
			b.queue_free()
	var e: Dictionary = r_rev["entry"]
	rivals.barks = 0 if int(e.get("seed", 0)) % 2 == 0 else 1   # the C68 brag
	rivals.bark(r_rev)
	cam.look_at_from_position(Vector3(1.6, 2.1, 2.8), Vector3(0.5, 1.95, -0.8))
	await frames(8)
	await shot("c98-scarred-nemesis")
	get_tree().quit()
