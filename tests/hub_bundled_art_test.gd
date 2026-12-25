extends Node
## Start the real hub without an art override, then try an incomplete pack.

const Art := preload("res://scripts/hub/visual/hub_district_art.gd")
var failures := 0


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		printerr("  FAIL  ", label)
		failures += 1


func _run() -> void:
	GameState.save_path = "user://hub_art_test_game.json"
	HubState.save_path = "user://hub_art_test_hub.json"
	LootVault.save_path = "user://hub_art_test_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile.created = true
	var hub := Hub.new()
	add_child(hub)
	await get_tree().process_frame
	await get_tree().process_frame
	var layer := hub.get_node_or_null("DistrictAssets") as Art
	_check(layer != null and layer.is_visible_in_tree(), "hub installs its art by default")
	if layer:
		_check_models(layer)
		var truck := hub.module("districts").get_node("FoodTruck") as Node3D
		_check(not truck.visible, "the new truck replaces the old one")
		layer.free()
		_check(truck.visible, "removing the layer restores the old truck")
		_check_missing_texture(hub, truck)
	hub.queue_free()
	await get_tree().process_frame
	for path in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(path)
	print("Hub bundled art: %d failure(s)" % failures)
	get_tree().quit(1 if failures else 0)


func _check_models(layer: Art) -> void:
	var seen := {}
	var zones := {}
	for model in layer.find_children("*", "Node3D", true, false):
		if not model.has_meta("review_asset"):
			continue
		var stem: String = model.get_meta("review_asset")
		seen[stem] = true
		zones[model.get_meta("district_id")] = true
		# The player's pilot is dressed from pieces at run time; count the model's own meshes.
		var parts := model.find_children("*", "MeshInstance3D", true, false).filter(func(m: Node) -> bool: return not m.has_meta("pilot_piece"))
		_check(parts.size() == 3, "three levels on " + stem)
		for i in parts.size():
			var part := parts[i] as MeshInstance3D
			_check(part.mesh != null and part.get_meta("review_lod", -1) == i, "mesh at %s level %d" % [stem, i])
			if stem == "food_truck" and part.mesh:
				var mat := part.get_active_material(0) as BaseMaterial3D
				_check(mat != null and mat.albedo_texture != null, "food truck has a painted surface")
	for stem in Art.Models.ASSETS:
		_check(seen.has(stem), "placed " + stem)
	_check(seen.size() == 17 and zones.size() == 12, "17 models in 11 hub areas, plus the player's pilot")
	_check(layer.find_children("*", "CollisionObject3D", true, false).is_empty(), "no added collisions")


func _check_missing_texture(hub: Hub, truck: Node3D) -> void:
	# Copy all three GLBs without their shared atlas. Leave the checkout alone.
	var tmp := DirAccess.create_temp("hub_art_test")
	if not tmp:
		_check(false, "create test directory")
		return
	var folder := tmp.get_current_dir()
	for suffix in Art.Models.SUFFIXES:
		var file := "food_truck%s.glb" % suffix
		_check(DirAccess.copy_absolute("res://art/hub/" + file, folder.path_join(file)) == OK, "copy " + file)
	var partial := Art.new()
	hub.add_child(partial)
	_check(partial.install(hub, folder, true) == OK, "incomplete pack is handled")
	_check(truck.is_visible_in_tree() and partial.get_child_count() == 0, "missing texture leaves original scenery visible")
