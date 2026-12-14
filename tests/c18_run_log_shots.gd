extends Node
## C18 run log screenshots: colour-coded log lines wrapping clear of the
## ability widget and the controls hint, the hold-L history panel, and two
## centre banners shown one after the other instead of the second cutting
## the first short.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c18_run_log_shots.tscn -- --dir=/tmp/c18

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var w: DeployWorld
var dir := "/tmp/c18"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("c18-%s.png" % name))
	print("saved ", dir.path_join("c18-%s.png" % name), " ", img.get_size())


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c18_shots_save.json"
	GameState.new_game()
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	w = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	add_child(w)
	await _frames(20)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	w.events.auto_schedule = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.weather.force("clear")
	w.hud.boot_t = 0.0
	var hud: Hud = w.hud
	for c in hud.log_box.get_children():
		c.free()
	var lines := [
		"Weather: Acid Rain. Exposed parts corrode faster.",
		"Scrapper has spotted you!",
		"+ Buzz Saw [Uncommon] stowed (6/18 cells)",
		"Scrapper is down. Wreck can be stripped.",
		"Supply drop inbound over Cinder Yard. Rogue bots and rival pilots will want it too.",
		"Red Yard gate: one way in. Lifts inside must be called in (60 s) and every pilot sees the flare. Death here: lose equipped parts.",
		"+ 14 Scrap salvaged from Scrapper",
		"Lightning strike! Chassis fried.",
	]
	for l in lines:
		hud.log_msg(l)
	await _frames(12)
	await _save("log-categories")

	# Hold L: the run's history, colour-coded and time-stamped.
	for l in ["Link established. Outer Yard, Rustfield.", "Rival pilot Vex linked in", "Alert 40%: reinforcements inbound",
			"Dug up a buried cache.", "The magnetic storm is passing. Scanner restored.", "You opened fire: drop-zone cover is off."]:
		hud.log_msg(l)
	Input.action_press(Hud.LOG_ACTION)
	await _frames(10)
	await _save("log-history")
	Input.action_release(Hud.LOG_ACTION)
	await _frames(4)

	# Banner queue: the second banner waits for the first.
	w.banner_timer = 0.0
	hud.center_text = ""
	w._banner("GATE SCAN\nPosition revealed for 20s", 1.0)
	w._banner("REINFORCEMENTS INBOUND", 30.0)
	await _frames(6)
	await _save("banner-queue-1")
	var t := Time.get_ticks_msec()
	while hud.center_text.begins_with("GATE SCAN") and Time.get_ticks_msec() - t < 20000:
		await get_tree().process_frame
	await _frames(6)
	await _save("banner-queue-2")
	get_tree().quit(0)
