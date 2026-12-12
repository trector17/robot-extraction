extends Node
## Screenshots of the inventory art, the scaled cargo bag and the loot window.
##   godot --path . --resolution 1600x900 res://tests/visual/inventory_shots.tscn -- --out=/tmp/inv
## Writes <out>/inv-bag.png, inv-loot.png, inv-loot-drag.png, inv-wreck.png, inv-stash.png.

const YardScript := preload("res://scripts/yard/yard.gd")
const GarageStyle := preload("res://scripts/garage/garage_style.gd")

var out := "/tmp/inv"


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


func _run() -> void:
	GameState.save_path = "user://inv_shots_save.json"
	GameState.new_game()
	LootVault.new_game()
	LootVault.run_reset()
	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
	var player: PlayerRobot = yard.player
	player.cargo_capacity = 12
	# A haul: parts, valuables, mods.
	player.add_cargo("scrap_rifle")
	player.add_cargo("light_frame")
	player.add_cargo("buzz_saw")
	LootVault.run_add_item("golden_gear", 1)
	LootVault.run_add_item("copper_coil", 4)
	LootVault.run_add_item("fusion_cell", 1)
	LootVault.run_add_item("pilot_dogtag", 2)
	player.add_cargo_attachment(Attachments.make("hunter_optic"))
	var hud: Hud = yard.hud

	# 1) Cargo bag (Tab)
	hud.open_inventory()
	await _icons()
	await _shot("inv-bag")
	hud.close_inventory()
	await _frames(3)

	# 2) Loot window on a container
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var box := LootContainer.create("crate")
	box.display_name = "Supply Locker"
	box.prefill([
		{"kind": "part", "instance": Loot.make_instance("longsight_rifle", rng)},
		{"kind": "part", "instance": Loot.make_instance("kiln_hull", rng)},
		{"kind": "item", "id": "radio_valve", "amount": 1},
		{"kind": "item", "id": "data_shard", "amount": 2},
		{"kind": "item", "id": "matron_eye", "amount": 1},
		{"kind": "item", "id": "watch_chrono_pilot", "amount": 1},
		{"kind": "item", "id": "tmap_rustfield_4", "amount": 1},
		{"kind": "attachment", "instance": Attachments.make("drum_feeder")},
		{"kind": "scrap", "amount": 14},
	])
	yard.add_child(box)
	box.global_position = player.global_position + Vector3(1.5, 0, 0)
	player.loot_interact.open_container(box)
	hud.open_loot(box)
	await _icons()
	await _shot("inv-loot")
	# Mid-drag: the rifle held over the bag.
	var ls: LootScreen = hud.loot_screen
	var rifle_key := ""
	for e in ls.source_entries():
		if String(e["id"]) == "longsight_rifle":
			rifle_key = String(e["key"])
	ls.pick_up("loot", rifle_key)
	ls.bag_grid.hover_cell = Vector2i(5, 2)
	ls.bag_grid.queue_redraw()
	await _frames(3)
	await _shot("inv-loot-drag")
	ls._clear_held()
	ls.take(rifle_key, Vector2i(5, 2), false)
	ls.refresh()
	await _frames(3)
	await _shot("inv-loot-after")
	hud.close_loot()
	await _frames(3)

	# 3) A fallen robot
	var enemy: Robot = null
	for e in get_tree().get_nodes_in_group("enemies"):
		enemy = e as Robot
		break
	if enemy != null:
		enemy.global_position = player.global_position + Vector3(0, 0, -2.5)
		enemy.die()
		await _frames(2)
		hud.open_loot(enemy)
		await _icons()
		var wl: LootScreen = hud.loot_screen
		var first: Dictionary = wl.source_entries()[0]
		wl.take(String(first["key"]))
		wl.strip_job["t"] = wl.strip_time() * 0.55
		wl._sync_progress()
		await _frames(2)
		await _shot("inv-wreck")
		hud.close_loot()

	# 4) Garage stash
	for id in ["kiln_hull", "longsight_rifle", "buzz_saw", "spider_legs", "crucible_heart", "ion_laser", "hailstorm_pod"]:
		if not PartDB.get_part(id).is_empty():
			GameState.add_part(id)
	for id in ["spall_liner", "titan_plating", "ghostlight_scope"]:
		GameState.add_attachment(Attachments.make(id))
	for id in ["golden_gear", "gem_kiln_sapphire", "fig_headset_queen", "poster_last_signal", "rust_key"]:
		LootVault.items[id] = int(LootVault.items.get(id, 0)) + 2
	yard.queue_free()
	await _frames(3)
	var layer := CanvasLayer.new()
	add_child(layer)
	var inv := InventoryScreen.new().setup_garage()
	layer.add_child(inv)
	await _icons()
	await _shot("inv-stash")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameState.save_path))
	get_tree().quit(0)
