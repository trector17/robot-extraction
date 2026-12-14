extends Node
## C19 control-hint screenshots: the HUD controls line beside a wreck with
## gadgets and a ready ability, on keyboard (default and rebound keys) and on
## a gamepad, and while carrying a crate.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c19_hint_shots.tscn -- --dir=/tmp/c19

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var w: DeployWorld
var dir := "/tmp/c19"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("c19-%s.png" % name))
	var h := w.hud.get_node_or_null("ControlsHint") as Label
	print("saved c19-%s.png  hint: %s" % [name, (h.text if h else "?").replace("\n", " | ")])


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	Settings.save_path = "user://c19_shots_settings.json"
	Settings.reset_binds()
	GameState.save_path = "user://c19_shots_save.json"
	GameState.new_game()
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	w = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	add_child(w)
	await _frames(20)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	w.events.auto_schedule = false
	var enemy: Robot = null
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
			if enemy == null and r is Robot and r.is_in_group("enemies"):
				enemy = r
	w.weather.force("clear")
	w.hud.boot_t = 0.0
	var hint := w.hud.get_node_or_null("ControlsHint") as ControlHints
	if enemy != null:
		enemy.process_mode = Node.PROCESS_MODE_INHERIT
		enemy.global_position = w.player.global_position + Vector3(0, 0, -2.0)
		enemy.die()
		await _frames(4)
		enemy.salvage = [{"slot": "chassis", "id": "light_frame"}, {"slot": "core", "id": "battery_core"}]

	hint.force_pad = false
	await _frames(8)
	await _save("keyboard-wreck")

	# Rebound keys: interact on T, boost on Ctrl.
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_T
	Settings.rebind("interact", ev)
	var ev2 := InputEventKey.new()
	ev2.physical_keycode = KEY_CTRL
	Settings.rebind("boost", ev2)
	await _frames(4)
	await _save("keyboard-rebound")
	Settings.reset_binds()

	hint.force_pad = true
	await _frames(4)
	await _save("gamepad-wreck")

	# Carrying a crate, away from the wreck.
	if enemy != null:
		enemy.salvage = []
	var crate := LockedCrate.create(2)
	w.add_child(crate)
	crate.global_position = w.player.global_position + Vector3(0, -30, 0)
	crate.carried = true
	w.player.carried_crate = crate
	hint.force_pad = false
	await _frames(4)
	await _save("keyboard-carrying")

	# Tab inventory open: the line is gone.
	w.player.carried_crate = null
	w.hud.open_inventory()
	await _frames(6)
	await _save("hidden-under-inventory")
	SafeSave.remove_all(Settings.save_path)
	get_tree().quit(0)
