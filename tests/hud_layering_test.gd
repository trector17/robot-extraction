extends Node
## HUD layering test (C16, playtest P M-2, M-3, M-5): the corner minimap
## hides under the Tab inventory and the loot window, it stays clear of the
## objective + cargo block however far raid-event lines grow it, and a long Red Yard
## gate banner wraps inside the screen without covering the minimap.
## Run headless:  godot --headless --path . res://tests/hud_layering_test.tscn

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
	print("== HUD layering test ==")
	# Own save files for every persisted autoload: a leftover hub save (e.g. a
	# tracked Job Board job from an earlier suite) adds HUD lines to the
	# top-right block and moves the corner map. Restored at the end.
	var old_paths := [GameState.save_path, HubState.save_path, LootVault.save_path]
	GameState.save_path = "user://hud_layering_test_save.json"
	HubState.save_path = "user://hud_layering_test_hub.json"
	LootVault.save_path = "user://hud_layering_test_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	GameState.deploying_junk = false
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	for i in 10:
		await get_tree().physics_frame
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.hud.boot_t = 0.0
	await _frames(3)
	var hud: Hud = w.hud
	var mm: Minimap = w.minimap
	var corner: Control = mm.get_node("Corner")
	var vp := mm.get_viewport_rect()

	# 1. M-3: the corner map (bottom-left) never meets the objective + cargo block.
	check(corner.visible, "corner map shown in the field")
	var tr := hud.top_right_box.get_global_rect()
	var home := corner.get_global_rect()
	check(not home.intersects(tr), "corner map clear of the objective block (%s, %s)" % [home, tr])
	w.set_process(false)  # hold the objective text we write below
	var lines: Array[String] = ["SLAG FLATS · Heat Haze 19:30", "POSITION REVEALED: 30s", "DROP ZONE COVER 43s (outside)",
		"Alert 40% · Rogue bots 47 · Rivals 2", "SUPPLY DROP INBOUND: Cinder Yard (180m)",
		"SCRAP HAULER: Workers' Row to Cinder Yard, 40% of route", "Lift Beacon terminal: free lift call (90m)",
		"Nearest exit: Tap Gate: OPEN, closes in 0:44 (196m)"]
	hud.objective_text = "\n".join(lines)
	await _frames(4)
	tr = hud.top_right_box.get_global_rect()
	var cr := corner.get_global_rect()
	check(tr.end.y > 200.0, "8 objective lines grow the block (%d)" % tr.end.y)
	check(not cr.intersects(tr), "map still clear: Nearest exit and Cargo stay visible (%s, %s)" % [cr, tr])
	check(not cr.intersects(hud.cargo_label.get_global_rect()), "cargo line not under the map")
	check(cr.end.y <= vp.end.y, "map still on screen (%d <= %d)" % [cr.end.y, vp.end.y])
	hud.objective_text = lines[0]
	await _frames(4)
	check(corner.get_global_rect() == home, "map keeps its corner whatever the block does")
	w.set_process(true)

	# 2. M-2: inventory and loot windows are never covered by the map.
	check(hud.open_inventory(), "Tab inventory opens")
	await _frames(3)
	check(not corner.visible, "corner map hidden under the Tab inventory")
	Input.action_press("toggle_map")
	await _frames(2)
	Input.action_release("toggle_map")
	await _frames(2)
	check(not mm.full_open, "M can't throw the full map over the inventory")
	hud.close_inventory()
	await _frames(3)
	check(corner.visible, "corner map back after closing the inventory")
	var src: Node3D = null
	for c in get_tree().get_nodes_in_group("loot_containers"):
		if c is Node3D:
			src = c
			break
	if src != null:
		w.player.global_position = src.global_position + Vector3(1.2, 0.4, 0)  # within reach
		w.player.velocity = Vector3.ZERO
		await _frames(2)
		check(hud.open_loot(src), "loot window opens on %s" % src.name)
		await _frames(3)
		check(hud.loot_screen != null, "loot window still up")
		check(not corner.visible, "corner map hidden under the loot window")
		hud.close_loot()
		await _frames(3)
		check(corner.visible, "corner map back after closing the loot window")
	else:
		check(false, "found a loot container to open")

	# 3. M-5: the Red Yard gate banner wraps inside the screen.
	var gate := "POINT OF NO RETURN\nPast this gate you can only extract from the Red Yard\nDeath here: lose equipped parts · 2 Recall Tags (Left Arm, Core)"
	w._banner(gate, 4.5)
	await _frames(3)
	check(hud.center_label.text == "POINT OF NO RETURN", "headline on the big line")
	check(hud.center_sub_label.text.find("from the Red Yard") >= 0, "detail lines on the smaller line")
	for l in [hud.center_label, hud.center_sub_label]:
		var r: Rect2 = (l as Control).get_global_rect()
		check(r.position.x >= 0.0 and r.end.x <= vp.end.x, "%s inside the screen (%s)" % [l.name if l.name != "" else "banner", r])
		var f: Font = l.get_theme_font("font")
		var fs: int = l.get_theme_font_size("font_size")
		var widest := 0.0
		for ln in String(l.text).split("\n"):
			widest = maxf(widest, f.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
		check(widest <= r.size.x + 1.0 or l.get_line_count() > String(l.text).split("\n").size(),
			"long lines wrap instead of running off (%d px text in %d px)" % [widest, r.size.x])
		check(not r.intersects(corner.get_global_rect()), "banner clear of the corner map")
	check(not hud.boot_label.visible, "LINK ESTABLISHED never draws over a banner")
	# Tyler 12/19: raid alerts never sit in the middle of the view (the reticle zone).
	w._clock_banner("30 SECONDS LEFT\nLink drops at 0:00 · Left Alt shows the clock", 3.5)
	w._banner("30 SECONDS LEFT\nLink drops at 0:00 · Left Alt shows the clock", 3.5, 3)
	await _frames(3)
	var mid := Rect2(vp.size * Vector2(0.3, 0.3), vp.size * Vector2(0.4, 0.4))
	for l in [hud.center_label, hud.center_sub_label]:
		var lr: Rect2 = (l as Control).get_global_rect()
		check(not lr.intersects(mid), "raid alert %s stays out of the screen centre (%s)" % [l.text.left(12), lr])

	w.queue_free()
	await _frames(5)
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(p)
	GameState.save_path = old_paths[0]
	HubState.save_path = old_paths[1]
	LootVault.save_path = old_paths[2]
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
