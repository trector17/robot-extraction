extends Node3D
## The real hub, one picture of each kind of NPC at work.
## tests/visual/npc_hub_shots.tscn -- --dir=/tmp/npc_hub [--only=plaza,dealer]

const Blackjack := preload("res://scripts/hub/casino/blackjack_table.gd")
const HubScript := preload("res://scripts/hub/hub.gd")

var hub: Hub
var cam: Camera3D
var dir := "/tmp/npc_hub"
var only: PackedStringArray = []


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--dir="):
			dir = arg.trim_prefix("--dir=")
		elif arg == "--old":
			NpcPilot._ok = 0   # the figures from before, to compare
		elif arg.begins_with("--only="):
			only = arg.trim_prefix("--only=").split(",")
	DirAccess.make_dir_recursive_absolute(dir)
	HubState.profile["created"] = true
	hub = HubScript.new()
	add_child(hub)
	cam = Camera3D.new()
	cam.fov = 45
	cam.far = 14.0
	hub.add_child(cam)
	print("hub ready ", Time.get_ticks_msec())
	for i in 6:
		await get_tree().process_frame
		print("frame ", i, " ", Time.get_ticks_msec())
	hub.pilot.visible = false
	# A software renderer draws this: no shadows, screens or far scenery.
	for n in hub.find_children("*", "Light3D", true, false):
		(n as Light3D).shadow_enabled = false
	for n in hub.find_children("*", "SubViewport", true, false):
		(n as SubViewport).render_target_update_mode = SubViewport.UPDATE_DISABLED
	print("frames ", Time.get_ticks_msec())
	print("hub: ", hub.find_children("*", "", true, false).size(), " nodes, ", hub.find_children("*", "MeshInstance3D", true, false).size(), " mesh instances")
	var casino := hub.module("casino")
	var arena := hub.module("arena")
	var arcade := hub.module("arcade")
	var life := hub.module("plaza_life")
	var crowd: PlazaCrowd = life.crowd
	if not crowd.walkers.is_empty():
		cam.far = 60.0
		var near: Vector3 = crowd.chatters[0].node.global_position
		await _snap("plaza", Transform3D(Basis(), near + Vector3(4, 1.7, 6)), near + Vector3(0, 1, -6))
		cam.far = 14.0
	for c in crowd.chatters.slice(0, 1):
		await _at("chat", c.node, Vector3(1.6, 1.5, 1.8), 1.1)
	for kind: String in ["ramen", "chips"]:
		for w in crowd.walkers:
			if w.carry == kind:
				await _at("carry_" + kind, w.node, Vector3(1.0, 1.5, -1.5), 1.1)
				break
	for t: Dictionary in life.talkers.slice(0, 5):
		await _at("talker_%s" % String(t.get("name", "")).to_snake_case(), t["fig"], Vector3(0.7, 1.5, -2.0), 1.1)
	for n: Dictionary in casino._npcs:
		var kind := String(n["kind"])
		if not FileAccess.file_exists("%s/casino_%s.jpg" % [dir, kind]):
			await _at("casino_" + kind, n["root"], Vector3(1.3, 1.6, -1.7) if kind != "slotter" else Vector3(1.6, 1.6, 0.9), 1.1)
	for table in casino.find_children("*", "", true, false):
		if not is_instance_valid(table):
			continue
		if table.get_script() == Blackjack and not _done("blackjack"):
			var bj: Node3D = table
			await _at("dealer", bj.dealer_root, Vector3(0.6, 1.7, -1.9), 1.2)
			for s: Dictionary in bj.seats:
				if bool(s.get("npc", false)):
					await _at("blackjack", s["root"], Vector3(1.9, 1.5, -0.5), 1.0)
					await _at("blackjack_back", s["root"], Vector3(1.2, 1.5, 1.8), 1.0)
					break
		elif table is RouletteTable and not _done("croupier"):
			var rt := table as RouletteTable
			await _at("croupier", rt.croupier, Vector3(1.0, 1.7, -2.2), 1.1)
			await _at("roulette_guest", rt.npcs[0], Vector3(1.6, 1.6, 1.4), 1.1)
	await _at("announcer", arena.announcer, Vector3(0.5, 1.6, -2.0), 1.2)
	await _at("bookie", arena.booth.bookie, Vector3(0.4, 1.65, -1.9), 1.25)
	await _at("stands", (arena.crowd[0] as Dictionary)["node"], Vector3(1.0, 2.2, -2.6), 0.9)
	for n: Dictionary in arcade._npcs:
		if not _done("arcade_" + String(n["mode"])):
			await _at("arcade_" + String(n["mode"]), (n["parts"]["torso"] as Node3D).get_parent(), Vector3(1.6, 1.6, 0.9), 1.1)
	await _at("arcade_clerk", arcade.prizes.clerk, Vector3(0.5, 1.6, -2.0), 1.1)
	await _at("noodle_cook", life.decor.cook, Vector3(0.4, 1.6, -2.2), 1.2)
	var fame := hub.module("fame_hub")
	if fame and fame.get("lounge"):
		await _at("bouncer", fame.lounge.bouncer, Vector3(0.6, 1.6, -2.0), 1.1)
	for pod in hub.find_children("*", "", true, false):
		if not is_instance_valid(pod):
			continue
		if pod is BayPod and pod.figure != null and not _done("pod"):
			await _at("pod", pod, Vector3(1.8, 1.5, -1.0), 0.9)
		elif pod is BayCounter and not _done("bay_clerk"):
			await _at("bay_clerk", pod.clerk, Vector3(0.6, 1.6, -2.0), 1.1)
	get_tree().quit(0)


func _done(shot: String) -> bool:
	return FileAccess.file_exists("%s/%s.jpg" % [dir, shot])


## Camera placed relative to a figure (which faces its own -Z).
func _at(shot: String, node: Node3D, offset: Vector3, look_y: float) -> void:
	if node == null:
		print("no figure for ", shot)
		return
	await _snap(shot, Transform3D(), Vector3.UP * look_y, node, offset)


func _snap(shot: String, at: Transform3D, look: Vector3, follow: Node3D = null, offset := Vector3.ZERO) -> void:
	if not only.is_empty() and not only.has(shot):
		return
	hub.pilot.set_physics_process(false)
	for n in hub.find_children("*", "CanvasLayer", true, false):
		(n as CanvasLayer).visible = false
	cam.make_current()
	for i in 7:
		var from := at.origin
		var to := look
		if follow:
			from = Transform3D(Basis(Vector3.UP, follow.global_rotation.y), follow.global_position) * offset
			to = follow.global_position + look
		cam.global_position = from
		cam.look_at(to)
		# Modules sleep when the pilot is far away: stand behind the camera.
		hub.pilot.global_position = Vector3(from.x, 0, from.z) + (from - to).slide(Vector3.UP).normalized() * 0.8
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_jpg("%s/%s.jpg" % [dir, shot], 0.85)
	print("saved ", shot, " ", Time.get_ticks_msec() / 1000, " s, ",
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), " draw calls, ",
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), " triangles")
