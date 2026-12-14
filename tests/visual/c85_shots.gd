extends Node
## C85 screenshots: the loot window with BEST VALUE / PACK, the bag after
## "best value that fits", and the Tab inventory sorted by value.
##   xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --rendering-driver opengl3 \
##     res://tests/visual/c85_shots.tscn -- --dir=/tmp/c85

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var w: DeployWorld
var dir := "/tmp/c85"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("c85-%s.png" % name))
	print("saved ", dir.path_join("c85-%s.png" % name), " ", img.get_size())


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	process_mode = Node.PROCESS_MODE_ALWAYS
	GameState.save_path = "user://c85_shots_save.json"
	GameState.new_game()
	LootVault.new_game()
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

	var p := w.player
	var rng := RandomNumberGenerator.new()
	rng.seed = 85
	p.cargo_parts.clear()
	p.cargo_instances.clear()
	p.cargo_attachments.clear()
	p.cargo_layout.clear()
	LootVault.run_items.clear()
	# A messy bag: guns spread out so nothing 2x2 fits.
	var spots := [Vector2i(1, 0), Vector2i(3, 0), Vector2i(5, 1), Vector2i(0, 3)]
	var ids := ["scrap_rifle", "longsight_rifle", "scrap_rifle", "scrap_rifle"]
	for i in ids.size():
		var inst := Loot.make_instance(String(ids[i]), rng)
		p.add_cargo(String(ids[i]), inst)
	var lay := {}
	var ents := p.cargo_entries()
	for i in ids.size():
		lay[String(ents[i]["key"])] = [spots[i].x, spots[i].y, false]
	p.cargo_layout = lay
	print("messy layout ", p.cargo_bag().layout_dict())
	LootVault.run_add_item("copper_coil", 2)
	var att := Attachments.make("drum_feeder")
	p.cargo_attachments.append(att)

	var box := LootContainer.create("crate")
	box.prefill([
		{"kind": "part", "instance": Loot.make_instance("kiln_hull", rng)},
		{"kind": "part", "instance": Loot.make_instance("light_frame", rng)},
		{"kind": "part", "instance": LootInteract.plain_instance("junk_wheels")},
		{"kind": "item", "id": "golden_gear", "amount": 2},
		{"kind": "item", "id": "copper_coil", "amount": 3},
		{"kind": "part", "instance": Loot.make_instance("longsight_rifle", rng)},
	])
	w.add_child(box)
	box.global_position = p.global_position + Vector3(1.4, 0, 0)
	await _frames(2)
	w.hud.open_loot(box)
	await _frames(10)
	var ls: LootScreen = w.hud.loot_screen
	if ls:
		await _frames(20)
		await _save("loot-before")
		ls.take_best()
		await _frames(20)
		await _save("loot-best-value")
		w.hud.close_loot()
		await _frames(6)

	w.hud.open_inventory()
	await _frames(8)
	var inv: InventoryScreen = w.hud.inventory_screen
	if inv:
		inv.sort_grid("value")
		await _frames(30)
		await _save("inventory-sorted")
		w.hud.close_inventory()
	await _frames(4)
	get_tree().quit()
