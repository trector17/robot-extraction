extends Node
## C99 screenshots: the pre-deploy briefing on the pod visor (a normal run
## with a tracked job and a promised nemesis, and a junk-bot run on a yard
## condition).
##   xvfb-run -a -s "-screen 0 1600x900x24" godot --rendering-driver opengl3 \
##     --path . res://tests/c99_shots.tscn -- --dir=/tmp/c99

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var dir := "/tmp/c99"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("c99-%s.png" % name))
	print("saved ", dir.path_join("c99-%s.png" % name), " ", img.get_size())


func _shot(name: String, junk: bool, cond: String, map: String) -> void:
	GameState.deploying_junk = junk
	GameState.deploy_map = map
	var w: DeployWorld = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	if cond != "":
		w.set_meta("condition", cond)
	add_child(w)
	await _frames(3)
	var b := w.get_node("DeployBriefing") as DeployBriefing
	b.process_mode = Node.PROCESS_MODE_DISABLED
	b.t = 2.4
	b.revealed = true
	b._tick()
	await _frames(12)
	await _save(name)
	b.process_mode = Node.PROCESS_MODE_ALWAYS
	b.finish()
	w.queue_free()
	await _frames(4)


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	DisplayServer.window_set_size(Vector2i(1600, 900))
	GameState.save_path = "user://c99_shots_save.json"
	GameState.new_game()
	GameState.extracts = 99
	RunEndScreen.hold_in_headless = true
	JobBoard.starters_override = 0
	NemesisRoster.reset()
	var taken := 0
	for id in JobBoard.offers():
		if taken < 2 and JobBoard.take(String(id)):
			taken += 1
	var p := NemesisRoster.new_pilot("ambusher")
	p["grudge"] = 2
	p["rank"] = 2
	NemesisRun.force_seed = 1   # the grudge pilot wins the early roll
	DeployBriefing.force = true
	await _shot("visor", false, "", "rustfield")
	var conds: Array = YardConditions.conditions().keys().filter(func(k: String) -> bool: return k != "quiet")
	await _shot("junk-condition", true, String(conds[0]) if not conds.is_empty() else "", "rustfield")
	DeployBriefing.force = false
	get_tree().quit()
