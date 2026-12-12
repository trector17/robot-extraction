extends Node
## Screenshots of chassis holds (nested storage).
##   godot --path . --resolution 1600x900 res://tests/visual/holds_shots.tscn -- --out=/tmp/holds
## Writes hold-1-bag.png (chassis tiles with HOLD badges), hold-2-open.png
## (double-clicked hold window), hold-3-drag.png (dragging loot into it),
## hold-4-details.png (worn bag vs carried hold sizes), hold-5-stash.png.

const YardScript := preload("res://scripts/yard/yard.gd")

var out := "/tmp/holds"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _icons() -> void:
	for i in 400:
		await get_tree().process_frame
		if ItemIcons.pending() == 0 and i > 6:
			break
	await _frames(4)


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [out, name])
	print("saved ", name, " ", img.get_size())


func _key(p: PlayerRobot, id: String) -> String:
	for e in p.cargo_entries():
		if String(e["id"]) == id:
			return String(e["key"])
	return ""


func _run() -> void:
	GameState.save_path = "user://holds_shots_save.json"
	LootVault.save_path = "user://holds_shots_loot.json"
	GameState.new_game()
	LootVault.new_game()
	LootVault.run_reset()
	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
	var player: PlayerRobot = yard.player
	player.cargo_capacity = 14
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	player.add_cargo("siege_body", Loot.make_instance("siege_body", rng))
	player.add_cargo("wasp_frame", Loot.make_instance("wasp_frame", rng))
	player.add_cargo("scrap_rifle")
	player.add_cargo("buzz_saw")
	LootVault.run_add_item("copper_coil", 4)
	LootVault.run_add_item("golden_gear", 1)
	player.add_cargo_attachment(Attachments.make("hunter_optic"))
	# Pre-pack the Siege Body with a few things.
	var body: Dictionary = CargoOps.entry(player, _key(player, "siege_body"))["ref"]
	Holds.put(body, {"kind": "part", "id": "ion_laser", "ref": Loot.make_instance("ion_laser", rng), "size": InvItems.part_size("ion_laser")}, Vector2i(0, 0), false)
	Holds.put(body, {"kind": "item", "id": "fusion_cell", "count": 1, "size": Vector2i.ONE}, Vector2i(1, 0), false)
	Holds.put(body, {"kind": "item", "id": "data_shard", "count": 2, "size": Vector2i.ONE}, Vector2i(2, 0), false)
	Holds.put(body, {"kind": "attachment", "id": "drum_feeder", "ref": Attachments.make("drum_feeder"), "size": Vector2i.ONE}, Vector2i(1, 1), false)
	var hud: Hud = yard.hud
	hud.open_inventory()
	await _icons()
	var scr: InventoryScreen = hud.inventory_screen
	await _shot("hold-1-bag")
	# Double-click the Siege Body
	scr._on_cell_double_clicked(Vector2i.ZERO, _key(player, "siege_body"))
	await _icons()
	await _frames(3)
	await _shot("hold-2-open")
	# Drag the coils over the hold
	var coil := ""
	for e in player.cargo_entries():
		if String(e["id"]) == "copper_coil":
			coil = String(e["key"])
	scr.pick_up(coil)
	scr.hold_grid.hover_cell = Vector2i(3, 1)
	scr.hold_grid.queue_redraw()
	await _frames(3)
	await _shot("hold-3-drag")
	scr.place_held(Vector2i(3, 1), "hold")
	# Details on the Wasp Frame: worn bag vs carried hold
	scr.hover_key = _key(player, "wasp_frame")
	scr._refresh_details()
	await _frames(3)
	await _shot("hold-4-details")
	hud.close_inventory()
	await _frames(3)
	# Loot window: the Siege Body's hold open beside a container
	var box := LootContainer.create("crate")
	box.display_name = "Supply Locker"
	box.prefill([
		{"kind": "part", "instance": Loot.make_instance("longsight_rifle", rng)},
		{"kind": "item", "id": "radio_valve", "amount": 1},
		{"kind": "item", "id": "matron_eye", "amount": 1},
		{"kind": "attachment", "instance": Attachments.make("steady_gyro")},
	])
	yard.add_child(box)
	box.global_position = player.global_position + Vector3(1.5, 0, 0)
	player.loot_interact.open_container(box)
	hud.open_loot(box)
	await _icons()
	var ls: LootScreen = hud.loot_screen
	ls._on_bag_double_clicked(Vector2i.ZERO, _key(player, "siege_body"))
	await _icons()
	await _frames(3)
	await _shot("hold-6-loot-window")
	var lr := ""
	for e in ls.source_entries():
		if String(e["id"]) == "longsight_rifle":
			lr = String(e["key"])
	ls.pick_up("loot", lr)
	ls.hold_grid.hover_cell = Vector2i(2, 1)
	ls.hold_grid.queue_redraw()
	await _frames(3)
	await _shot("hold-7-loot-drag")
	ls.place_held("hold", Vector2i(2, 1))
	await _frames(3)
	await _shot("hold-8-loot-after")
	hud.close_loot()
	yard.queue_free()
	await _frames(3)
	# Garage: a stashed chassis opened next to the stash
	var uid := GameState.add_part("bastion_hull")
	var inst := GameState.get_instance(uid)
	Holds.put(inst, {"kind": "item", "id": "golden_gear", "count": 2, "size": Vector2i.ONE})
	Holds.put(inst, {"kind": "part", "id": "buzz_saw", "ref": GameState.make_instance("buzz_saw"), "size": InvItems.part_size("buzz_saw")})
	for id in ["kiln_hull", "longsight_rifle", "spider_legs"]:
		if not PartDB.get_part(id).is_empty():
			GameState.add_part(id)
	LootVault.items["copper_coil"] = 6
	var layer := CanvasLayer.new()
	add_child(layer)
	var inv := InventoryScreen.new().setup_garage()
	layer.add_child(inv)
	await _icons()
	inv.open_hold(uid)
	await _icons()
	await _frames(3)
	await _shot("hold-5-stash")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameState.save_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(LootVault.save_path))
	get_tree().quit(0)
