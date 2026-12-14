extends Node
## C47 screenshots: the special exits (hack terminal, toll meter, crate
## chute) and the full map listing this run's live exits.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c47_exit_shots.tscn -- --dir=/tmp/c47

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var w: DeployWorld
var cam: Camera3D
var dir := "/tmp/c47"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir.path_join(name))
	print("saved ", dir.path_join(name))


func _point(id: String) -> ExtractPoint:
	for p in w.extract_points:
		if p.id == id:
			return p
	return null


## Player on the pad edge, camera behind looking at the beacon + its prop.
func _on_pad(p: ExtractPoint) -> void:
	var stand := p.global_position + Vector3(-1.5, 0, 2.0)
	w.player.global_position = stand + Vector3(0, 0.4, 0)
	w.player.velocity = Vector3.ZERO
	w.player.rotation.y = atan2(-(p.global_position.x + 4.0 - stand.x), -(p.global_position.z - stand.z))
	await _frames(4)
	cam.global_position = stand + Vector3(-5.0, 4.5, 9.0)
	cam.look_at(p.global_position + Vector3(3.0, 2.0, 0), Vector3.UP)
	cam.fov = 62.0
	cam.current = true
	await _frames(6)


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c47_shots_save.json"
	GameState.new_game()
	GameState.extracts = 99
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	w = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	w.set_meta("exits", ["port_beacon", "signal_relay", "toll_gantry", "cargo_chute"])
	add_child(w)
	await _frames(10)
	w.weather.force("clear")
	w.weather.hour = 16.5
	w.weather.day_length_seconds = 1e9
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	if w.events:
		w.events.auto_schedule = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.safe_timer = 0.0
	cam = Camera3D.new()
	cam.far = 900.0
	w.add_child(cam)
	w.raid_clock.advance(60.0)

	await _on_pad(_point("signal_relay"))
	ExitPlan.hack_tick(w, _point("signal_relay"), 3.0)
	await _frames(4)
	await _save("c47-hack-exit.png")

	await _on_pad(_point("toll_gantry"))
	await _save("c47-toll-exit.png")

	var crate := _point("cargo_chute")
	var lc := LockedCrate.create(3)
	w.add_child(lc)
	lc.attach_to(w.player, w.player.chest_height + 0.9)
	w.player.carried_crate = lc
	await _on_pad(crate)
	await _frames(6)
	await _save("c47-crate-exit-open.png")
	w.player.carried_crate = null
	lc.queue_free()

	w.player.global_position = Vector3(0, 0.4, 120)
	await _frames(4)
	w.minimap.set_full_open(true)
	await _frames(8)
	await _save("c47-map-live-exits.png")
	get_tree().quit(0)
