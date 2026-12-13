extends Node
## Loot window reacts to damage (C17, playtest P M-7 / REDYARD-5): a hit
## while the loot window or Tab inventory is open flashes red edges and
## "TAKING FIRE" inside the window (who hit which part, chassis %), the
## flash fades, and with Settings "close_window_on_hit" on, a hit closes the
## window instead. The setting defaults to off.
## Run headless:  godot --headless --path . res://tests/loot_hit_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var failures: int = 0
var checks: int = 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _run() -> void:
	print("== Loot window hit test ==")
	Settings.save_path = "user://loot_hit_test_settings.json"
	Settings.reset_all()
	check(not bool(Settings.get_value("close_window_on_hit")), "auto-close defaults to off")
	GameState.save_path = "user://loot_hit_test_save.json"
	GameState.new_game()
	GameState.deploying_junk = false
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	for i in 10:
		await get_tree().physics_frame
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	var enemy: Robot = null
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
			if enemy == null:
				enemy = r
	w.hud.boot_t = 0.0
	await _frames(3)
	var hud: Hud = w.hud
	var p: PlayerRobot = w.player
	check(enemy != null, "an enemy robot to shoot the player")

	var src: Node3D = null
	for c in get_tree().get_nodes_in_group("loot_containers"):
		if c is Node3D:
			src = c
			break
	check(src != null, "found a loot container")
	if src == null or enemy == null:
		_finish(w)
		return
	p.global_position = src.global_position + Vector3(1.2, 0.4, 0)
	p.velocity = Vector3.ZERO
	await _frames(2)

	# 1. Default: the loot window stays open and warns.
	check(hud.open_loot(src), "loot window opens")
	await _frames(2)
	check(hud.window_flash() == null or not hud.window_flash().active(), "no warning before a hit")
	p.damaged.emit("weapon_l", enemy)
	await _frames(1)
	var fl := hud.window_flash()
	check(fl != null and fl.active(), "a hit shows TAKING FIRE inside the loot window")
	if fl:
		check(fl.get_parent() == hud.loot_screen, "flash lives inside the loot window (drawn above its grids)")
		check(fl.title.text == "TAKING FIRE", "banner reads TAKING FIRE")
		check(fl.sub.text.find(enemy.display_name) >= 0, "names the attacker (%s)" % fl.sub.text)
		check(fl.sub.text.find("L ARM") >= 0 and fl.sub.text.find("Chassis") >= 0, "names the part hit and chassis state")
		check(fl.mouse_filter == Control.MOUSE_FILTER_IGNORE, "flash never blocks dragging items")
	check(hud.loot_screen != null, "window stays open with auto-close off")
	if fl:
		fl.t = TakingFireFlash.HOLD_TIME + TakingFireFlash.FADE_TIME + 0.1
		await _frames(2)
		check(not fl.active() and not fl.visible, "warning fades after the hits stop")
		p.damaged.emit("chassis", null)
		await _frames(1)
		check(fl.active() and fl.hits == 2, "a later hit (no attacker) flashes again")
	hud.close_loot()
	await _frames(4)

	# 2. Tab inventory warns the same way.
	check(hud.open_inventory(), "Tab inventory opens")
	await _frames(2)
	p.damaged.emit("legs", enemy)
	await _frames(1)
	var fi := hud.window_flash()
	check(fi != null and fi.active() and fi.get_parent() == hud.inventory_screen, "a hit shows TAKING FIRE inside the Tab inventory")
	hud.close_inventory()
	await _frames(3)

	# 3. Auto-close on: a hit closes the window and logs why.
	Settings.set_value("close_window_on_hit", true)
	check(hud.open_loot(src), "loot window reopens")
	await _frames(2)
	p.damaged.emit("weapon_r", enemy)
	await _frames(2)
	check(hud.loot_screen == null, "auto-close: a hit closes the loot window")
	var logged := false
	for l in hud.log_box.get_children():
		if l is Label and (l as Label).text.begins_with("Window closed: taking fire"):
			logged = true
	check(logged, "log says the window closed because you're taking fire")
	for i in 30:
		if p.controls_enabled:
			break
		await get_tree().physics_frame
	check(p.controls_enabled, "controls come back so you can fight")
	check(hud.open_inventory(), "Tab inventory opens")
	await _frames(2)
	p.damaged.emit("chassis", enemy)
	await _frames(2)
	check(hud.inventory_screen == null, "auto-close: a hit closes the Tab inventory")
	Settings.set_value("close_window_on_hit", false)
	_finish(w)


func _finish(w: Node) -> void:
	w.queue_free()
	await _frames(5)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameState.save_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.save_path))
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
