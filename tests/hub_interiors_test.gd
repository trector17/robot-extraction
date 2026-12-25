extends Node
## Validate the five secondary interiors in a populated hub, including the
## active art switch. Run with a fresh, isolated user directory.

var failures := 0
var checks := 0


func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", message)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	GameState.save_path = "user://room_test_game.json"
	HubState.save_path = "user://room_test_hub.json"
	LootVault.save_path = "user://room_test_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	GameState.companion = {"enabled": false}
	var hub := Hub.new()
	add_child(hub)
	for i in 5:
		await get_tree().physics_frame

	var totals := {"ServiceWall": 1, "GantryLights": 1, "GalleryPanels": 5,
			"CeilingLouvres": 1, "ArcadeServiceWall": 1, "CabinetEndCaps": 7,
			"StallServices": 6, "PodLampShades": 1, "PodFloorWear": 1}
	var surfaces := 0
	var triangles := 0
	for key in totals:
		var nodes := hub.find_children(key, "MeshInstance3D", true, false)
		_check(nodes.size() == totals[key], "%s count %d expected %d" % [key, nodes.size(), totals[key]])
		for node: MeshInstance3D in nodes:
			var faces := node.mesh.get_faces()
			_check(not faces.is_empty() and node.mesh.get_surface_count() <= 4, key + " has batched geometry")
			_check(node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, key + " soft shadow budget")
			_check(node.get_child_count() == 0, key + " has no new colliders or light nodes")
			var valid := true
			for point in faces:
				if not point.is_finite() or not _clear(key, point):
					valid = false
					printerr("Out of bounds ", node.get_path(), " ", point)
					break
			_check(valid, key + " avoids occupied space")
			surfaces += node.mesh.get_surface_count()
			triangles += faces.size() / 3
	_lighting(hub)
	var arcade = hub.module("arcade")
	if arcade:
		_check(arcade.cabinets.size() == 3 and arcade.all_cabinets.size() == 7,
				"three playable and four decorative cabinets")
		for cab in arcade.all_cabinets:
			_check(cab.has_node("CabinetEndCaps"), "trim follows each cabinet, including visibility changes")
	var art := hub.get_node_or_null("DistrictAssets")
	_check(art != null, "district art loaded")
	if art:
		art.set_proposed(false)
		_check(not art.visible, "art layer hidden for inspection")
		art.set_proposed(true)
		_check(art.visible, "art layer restored")
	print("Hub interior checks ", checks, " failures ", failures, " surfaces ", surfaces, " triangles ", triangles)
	hub.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit(1 if failures else 0)


func _lighting(hub: Hub) -> void:
	var casino := hub.module("casino")
	var roof := casino.get_node_or_null("HallCeiling") as MeshInstance3D
	var lining := roof.material_override as StandardMaterial3D if roof else null
	_check(lining != null and lining.metallic_specular < 0.1 and lining.roughness > 0.9 and
			not lining.clearcoat_enabled, "ceiling scatters the casino chandelier reflections")
	var bulbs: Array = casino.get("_chandelier_bulbs")
	_check(bulbs.size() == 24, "eight twinkling bulbs over each casino table")
	var vendors := hub.module("vendors")
	var tags: Array = vendors.get("tags")
	var dimmed := not tags.is_empty()
	for tag: StandardMaterial3D in tags:
		dimmed = dimmed and tag.emission_enabled and tag.emission_energy_multiplier > 0.5 and \
				tag.emission_energy_multiplier < 1.0 and tag.metallic_specular < 0.1
	_check(dimmed, "festoon animation keeps shop bulbs warm and below full output")
	var board := vendors.get_node("Shop_board")
	var lights := board.find_children("*", "OmniLight3D", false, false)
	_check(lights.size() == 1 and lights[0].light_energy > 1.0 and lights[0].light_specular < 0.1,
			"job board retains a soft reading light")
	var notes: Array = vendors.get("board").get("notes")
	_check(not notes.is_empty(), "job board has notes to read")
	for note in notes:
		var page := note.mat as StandardMaterial3D
		_check(page.albedo_texture != null and page.albedo_color.v < 1.0 and page.metallic_specular < 0.1,
				"matte paper preserves ink contrast")


func _clear(key: String, p: Vector3) -> bool:
	match key:
		"GantryLights":
			return p.y > 6.3 and p.y < 6.49
		"ServiceWall":
			return p.y < 0.05 or p.z > 35.3 or p.z < 12.6
		"GalleryPanels":
			return p.y >= 1.0 and p.z < 0.30
		"CeilingLouvres":
			return p.y > 5.6
		"ArcadeServiceWall":
			return p.z < -3.33 or p.z > 7.4
		"CabinetEndCaps":
			return absf(p.x) >= 0.46 and p.y < 0.55
		"StallServices":
			return p.y < 0.07 or absf(p.z) > 2.4
		"PodLampShades":
			return p.y > 2.8 and p.y < 3.0
		"PodFloorWear":
			return p.y < 0.02 and p.z > 34.0 and p.z < 36.31
	return false
