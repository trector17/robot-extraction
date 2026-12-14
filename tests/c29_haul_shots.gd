extends Node
## C29 screenshots: "Haul ~N Cr" in the HUD cargo block, the loot window's
## value per cell + better/worse marks, and the Red Yard gate's "At stake".
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c29_haul_shots.tscn -- --dir=/tmp/c29

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var w: DeployWorld
var dir := "/tmp/c29"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("c29-%s.png" % name))
	print("saved ", dir.path_join("c29-%s.png" % name), " ", img.get_size())


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DisplayServer.window_set_size(Vector2i(1600, 900))
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c29_shots_save.json"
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
	var rng := RandomNumberGenerator.new()
	rng.seed = 29
	w.player.add_cargo("ion_laser", Loot.make_instance("ion_laser", rng))
	LootVault.run_add_item("gold_contacts", 3)

	# Loot window: a crate with a better weapon, a worn one, valuables.
	var box := LootContainer.create("crate")
	var worn := Loot.make_instance("scrap_rifle", rng)
	worn["condition"] = 0.32
	box.prefill([
		{"kind": "part", "instance": Loot.make_instance("slug_cannon", rng)},
		{"kind": "part", "instance": worn},
		{"kind": "part", "instance": Loot.make_instance("scout_wheels", rng)},
		{"kind": "item", "id": "data_shard", "amount": 2},
		{"kind": "item", "id": "copper_coil", "amount": 4},
	])
	w.add_child(box)
	box.global_position = w.player.global_position + Vector3(1.5, 0, 0)
	w.player.loot_interact.open_container(box)
	await _frames(4)
	w.hud.open_loot(box)
	await _frames(8)
	var ls := w.hud.loot_screen
	for e in ls.source_entries():
		if String(e["id"]) == "slug_cannon":
			ls.hover_side = "loot"
			ls.hover_key = String(e["key"])
			ls._refresh_details()
	await _frames(2)
	await _save("loot-values")
	w.hud.close_loot()
	await _frames(6)
	await _save("hud-haul")

	# Red Yard gate: stand in its approach, facing the shutter and sign.
	if not w.red_gates.is_empty():
		var g: RedGate = w.red_gates[0]
		w.player.global_position = Vector3(g.gate_x + 3.0, w.player.global_position.y + 0.5, g.wall_z + 12.0)
		w.player.velocity = Vector3.ZERO
		w.player.rotation.y = 0.0
		await _frames(30)
		await _save("gate-at-stake")
		# The roadside warning sign, lettered with the same stake.
		var sp := g.global_position + Vector3(g.width * 0.5 + 4.5, 0, 16.0)
		w.player.global_position = Vector3(sp.x, w.player.global_position.y, sp.z + 6.5)
		w.player.velocity = Vector3.ZERO
		await _frames(20)
		w.hud.center_text = ""
		await _frames(2)
		await _save("gate-sign")
	get_tree().quit()
