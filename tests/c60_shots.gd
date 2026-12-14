extends Node
## C60 screenshots: the lift drone lowering the bot into the drop zone, the
## hoist on extract, and the mech bay wake-up with the haul cart rolling in.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . res://tests/c60_shots.tscn -- --dir=/tmp/c60

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const GarageScript := preload("res://scripts/garage/garage.gd")

var dir := "/tmp/c60"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("c60-%s.png" % name))
	print("saved ", dir.path_join("c60-%s.png" % name), " ", img.get_size())


func _freeze(s: LinkSequence, at: float) -> void:
	s.process_mode = Node.PROCESS_MODE_DISABLED
	s.t = at
	match s.kind:
		"drop": s._tick_drop()
		"hoist": s._tick_hoist()
		"wake": s._tick_wake()
	await _frames(8)


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	DisplayServer.window_set_size(Vector2i(1600, 900))
	GameState.save_path = "user://c60_shots_save.json"
	GameState.new_game()
	GameState.extracts = 99
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	RunEndScreen.hold_in_headless = true
	LinkSequence.force = true
	var w: DeployWorld = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	add_child(w)
	await _frames(3)
	w.weather.force("clear")
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	if w.raid_clock:
		w.raid_clock.running = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	var drop := w.get_node("LinkDropIn") as LinkSequence
	await _freeze(drop, 1.15)
	await _frames(20)
	await _save("drop-in")
	drop.skip()
	await _frames(10)
	w.player.cargo_scrap = 30
	w.end_run(true)
	await _frames(2)
	var hoist := w.get_node("LinkHoist") as LinkSequence
	await _freeze(hoist, 1.55)
	await _frames(6)
	await _save("hoist")
	hoist.skip()
	await _frames(4)
	w.queue_free()
	await _frames(4)

	var ids: Array = []
	for t in [1, 2, 3, 4]:
		for id in PartDB.parts:
			if int(PartDB.get_part(id).get("tier", 1)) == t and not ids.has(id):
				ids.append(id)
				break
	LinkSequence.pending_wake = {"extracted": true, "parts": ids.map(func(i: String) -> Array: return [i, int(PartDB.get_part(i).get("tier", 1))]), "scrap": 30, "crate": "Locked Crate"}
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(6)
	var wake := g.get_node("LinkWake") as LinkSequence
	await _freeze(wake, 1.55)
	await _save("wake")
	await _freeze(wake, 2.5)
	await _save("haul-cart")
	LinkSequence.force = false
	get_tree().quit()
