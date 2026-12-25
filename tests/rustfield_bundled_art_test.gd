extends Node
## Exercise the normal raid startup without an external model pack.

const Districts := preload("res://scripts/deploy/rustfield_districts.gd")
const Colliders := preload("res://scripts/deploy/rustfield_colliders.gd")
const MAP_SEED := 20417  # The reference layout has room for the optional annex.
var failures := 0


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", message)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	GameState.save_path = "user://rustfield_bundled_art_test.json"
	HubState.save_path = "user://rustfield_bundled_art_hub_test.json"
	Customize.save_path = "user://rustfield_bundled_art_custom_test.json"
	GameState.new_game()
	GameState.deploying_junk = false
	_check(Districts.requested("rustfield", []) == "res://art/rustfield", "Wrong default model directory")
	_check(Districts.requested("other", []).is_empty(), "Rustfield scenery enabled on another map")
	var raid := DeployWorld.new()
	raid.set_meta("seed", MAP_SEED)
	seed(MAP_SEED)
	add_child(raid)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var layer := raid.get_node_or_null("DistrictAssets") as Node3D
	_check(layer != null and layer.is_visible_in_tree(), "No district art on a normal deployment")
	if layer:
		_check_placements(layer)
		layer.free()

	# Use an existing directory without the requested GLBs. Never move game files.
	var scenery := raid.get_node("WorldGen") as Node3D
	var empty_pack := ProjectSettings.globalize_path("res://art")
	var err := Districts.new().attach(raid, raid.world_info, empty_pack, [], raid.player)
	_check(err == ERR_FILE_NOT_FOUND and not raid.has_node("DistrictAssets"), "Installed incomplete art")
	_check(scenery.is_visible_in_tree() and scenery.get_child_count() > 0, "Missing original scenery")
	raid.free()
	for path in [GameState.save_path, HubState.save_path, Customize.save_path]:
		SafeSave.remove_all(path)
	print("Rustfield bundled art failures ", failures)
	get_tree().quit(1 if failures else 0)


func _check_placements(layer: Node3D) -> void:
	# The meshes carry no physics. Only the baked prop boxes (one "Colliders"
	# body per site, see rustfield_colliders.gd) may be solid. The vault that
	# opens (VaultRoom) stands in for vault_lock and brings its own walls.
	var vaults := layer.find_children("VaultRoom", "VaultRoom", true, false)
	_check(vaults.size() == 1, "Expected one vault that opens, found %d" % vaults.size())
	for body in layer.find_children("*", "CollisionObject3D", true, false):
		if vaults.size() == 1 and vaults[0].is_ancestor_of(body):
			_check(body is StaticBody3D and body.collision_layer == 1, "Vault wall on a wrong layer " + str(body.get_path()))
			continue
		_check(Colliders.is_collider(body) and body.collision_layer == 1 and body.collision_mask == 0, "Art added unexpected collision " + str(body.get_path()))
	var seen := {}
	for site in layer.get_children():
		for placement in site.get_children():
			if not placement.has_meta("review_asset"):
				continue
			var stem := String(placement.get_meta("review_asset"))
			seen[stem] = true
			_check(placement.get_child_count() == 3, "Incomplete LODs for " + stem)
			var distance := 0.0
			var previous := INF
			for level in placement.get_children():
				_check(level.visibility_range_begin == distance and level.visibility_range_end > distance,
					"Gap in visibility ranges for " + stem)
				distance = level.visibility_range_end
				var mesh := (level.multimesh.mesh if level is MultiMeshInstance3D else level.mesh) as ArrayMesh
				if not mesh or mesh.get_surface_count() == 0:
					_check(false, "Empty mesh for " + stem)
					continue
				if stem == "town_substation":
					var paint := mesh.surface_get_material(0) as BaseMaterial3D
					_check(paint != null and paint.albedo_texture != null, "Missing substation texture")
				var indices := 0
				for surface in mesh.get_surface_count():
					indices += mesh.surface_get_array_index_len(surface)
				_check(indices > 0 and indices < previous, "Expected progressively simpler meshes for " + stem)
				previous = indices
	if vaults.size() == 1:
		seen["vault_lock"] = true
		for part in ["VaultFrame", "VaultRing", "Door/VaultDoor", "Door/VaultBolts"]:
			var reach := 0.0
			for i in 3:
				var level := vaults[0].get_node_or_null(part + str(i)) as MeshInstance3D
				_check(level != null and level.mesh != null and level.visibility_range_begin == reach, "Vault piece %s, level %d" % [part, i])
				reach = level.visibility_range_end if level else 0.0
	_check(seen.size() == 14, "Expected 14 distinct Rustfield models, found %d" % seen.size())
	for stem in Districts.ASSETS:
		_check(seen.has(stem), "Missing placement for " + stem)
