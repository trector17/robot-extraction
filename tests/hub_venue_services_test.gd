extends Node
## Use the populated hub. Check each static assembly in its own coordinates
## so dummy-renderer culling and generated asset visibility do not affect
## the measurements. Run with an isolated test profile.

var checks := 0
var failures := 0
var triangles := 0
var surfaces := 0


func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL: ", msg)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	GameState.save_path = "user://test_venue_game.json"
	HubState.save_path = "user://test_venue_hub.json"
	LootVault.save_path = "user://test_venue_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	GameState.companion = {"enabled": false}
	var hub := Hub.new()
	add_child(hub)
	for i in 5:
		await get_tree().physics_frame
	var streets := hub.module("districts") as Node3D
	_check(streets != null, "districts loaded")
	if streets:
		_streets(streets)
	_arena(hub)
	_hangar(hub)
	_vendors(hub)
	_bench(hub)
	_check(triangles <= 11800 and surfaces <= 48, "seven venues together meet the geometry budget")
	print("Venue services: %d triangles, %d surfaces" % [triangles, surfaces])
	hub.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	print("Hub venue checks: %d, failures: %d" % [checks, failures])
	get_tree().quit(1 if failures else 0)


func _batch(parent: Node, label: String, limit: int) -> PackedVector3Array:
	var part := parent.get_node_or_null(NodePath(label)) as MeshInstance3D
	_check(part != null and part.mesh != null, label + " exists")
	if not part or not part.mesh:
		return PackedVector3Array()
	_check(part.visible and part.get_child_count() == 0 and part.get_meta("no_auto_surface", false)
		and part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		label + " is a static, visible batch without nested lights or obstacles")
	var faces := part.transform * part.mesh.get_faces()
	var count := part.mesh.get_surface_count()
	_check(count <= 5 and faces.size() > 0 and faces.size() <= limit * 3,
		"%s budget, %d triangles in %d surfaces" % [label, faces.size() / 3, count])
	triangles += faces.size() / 3
	surfaces += count
	return faces


## Conservative per-triangle overlap, including long leads whose centre
## or endpoints alone could miss an encroachment into the walking lane.
func _hits(faces: PackedVector3Array, lo: Vector3, hi: Vector3) -> bool:
	var area := AABB(lo, hi - lo)
	for i in range(0, faces.size(), 3):
		var box := AABB(faces[i], Vector3.ZERO).expand(faces[i + 1]).expand(faces[i + 2])
		if area.intersects(box):
			return true
	return false


func _streets(streets: Node3D) -> void:
	var truck := _batch(streets, "TruckService", 1100)
	_check(not _hits(truck, Vector3(18, 0, -8.6), Vector3(62, 4, -4.44)), "green and amber approaches clear")
	_check(_hits(truck, Vector3(36.4, 0.04, -4.42), Vector3(38.5, 0.05, -4.1)), "counter standing strip")
	_check(_hits(truck, Vector3(42, 1.2, -1.38), Vector3(42.5, 2.6, -0.98)) and
		_hits(truck, Vector3(40.91, 0.64, -2.5), Vector3(41.06, 0.92, -2.23)), "M3 wall meter and cab coupling")
	var grill := _batch(streets, "SkewerService", 1200)
	_check(_hits(grill, Vector3(-45, 2.664, -18.54), Vector3(-43.6, 2.79, -18.21)) and
		_hits(grill, Vector3(-45.15, 3.326, -19.01), Vector3(-44.42, 3.79, -18.81)), "roof and wall contact at extractor")
	_check(_hits(grill, Vector3(-46.5, 1.12, -19), Vector3(-45.86, 1.86, -18.63)), "service hatch")
	_check(_hits(grill, Vector3(-45, 0.034, -15.84), Vector3(-43, 0.05, -14.51)) and
		not _hits(grill, Vector3(-61, 0, -14.16), Vector3(-18, 4, -10)), "queue clears the pink lane")
	var rack := _batch(streets, "LaundryRack", 550)
	_check(_hits(rack, Vector3(-52, 3, -5.16), Vector3(-46, 4, -4.94)) and
		not _hits(rack, Vector3(-52, 0, -10), Vector3(-46, 2.69, -4)), "drying rack is wall mounted and clear of heads")
	var lamps := streets.get_node_or_null("MM_lamp_head_shaded") as MultiMeshInstance3D
	_check(lamps != null and lamps.multimesh.instance_count == 2, "only the two close diffusers use the shaded batch")
	var soft := 0
	for lamp in streets.get_children():
		if lamp is OmniLight3D and (lamp.position.is_equal_approx(Vector3(-48, 4.3, -18))
				or lamp.position.is_equal_approx(Vector3(26.3, 4.3, -2))):
			if lamp.light_specular <= 0.03 and lamp.light_energy < 1.8:
				soft += 1
	_check(soft == 2, "both counter lamps keep soft highlights")
	var stage := _batch(streets, "RingTV/SpeakerHarness", 2100)
	_check(not _hits(stage, Vector3(-4.2, 1.52, -0.06), Vector3(4.2, 8.3, 4)), "ticker, header and screen clear")
	for side in [-1, 1]:
		var x: float = side * 4.3
		_check(_hits(stage, Vector3(x - 0.51, 0.59, 2.2), Vector3(x + 0.51, 0.686, 3.1)),
			"stack anchored to deck at " + str(x))
		x = side * 2.84
		for z in [0.51, 1.05, 1.67, 2.12]:
			_check(_hits(stage, Vector3(x - 0.19, 0.602, z - 0.062), Vector3(x + 0.19, 1.29, z + 0.062)),
				"lead reaches equipment bank at " + str(Vector2(x, z)))
	var queue := _batch(streets, "ScreenQueue", 160)
	_check(_hits(queue, Vector3(8, 0.028, -59.5), Vector3(11, 0.053, -57.22)) and
		not _hits(queue, Vector3(-3, 0, -83), Vector3(3, 1, -23)), "red route clear of the stall queue")
	var mast := _batch(streets, "BroadcastAerial", 620)
	_check(_hits(mast, Vector3(16, 9.3, -50), Vector3(17, 9.35, -49)) and
		not _hits(mast, Vector3(15, 0, -62), Vector3(21, 9, -45)), "relay planted on the roof")


func _arena(hub: Hub) -> void:
	var arena := hub.module("arena") as Node3D
	var thresh := arena.find_child("RingThreshold", true, false)
	var bays := _batch(thresh.get_parent(), "BadgeBays", 1600)
	_check(not _hits(bays, Vector3(-3, 0.078, -10.5), Vector3(3, 6, 2)), "front aisle clear")
	_check(_hits(bays, Vector3(-2.8, 0.048, 0.368), Vector3(2.8, 0.061, 0.41)), "inset step lights")
	for s in [-1, 1]:
		var x: float = s * 7.1
		_check(not _hits(bays, Vector3(x - 1.607, 1.559, 0.214), Vector3(x + 1.552, 4.827, 0.823)),
			"emblem face and lettering clear " + str(s))
		_check(_hits(bays, Vector3(x + 0.43, 1.557, 0.688), Vector3(x + 0.58, 1.559, 0.705)), "badge foot meets sill")
		_check(_hits(bays, Vector3(x - 0.28, 1.61, 0.188), Vector3(x + 0.28, 4.73, 0.213)), "badge backing")
		x = s * 9.99
		_check(_hits(bays, Vector3(x - 0.32, 1.3, 0.204), Vector3(x + 0.32, 2.41, 0.502)), "PA return")
	var c := Hub.zone_center("arena").z - 1.0
	var ends := _batch(arena, "TierEnds", 900)
	_check(not _hits(ends, Vector3(-18, 0.01, c - 10.5), Vector3(18, 2.2, c + 12.5)),
		"tier ends clear all seats, gates and combat floor")
	var fore := hub.module("districts").get_node("Paving_ring_forecourt") as MeshInstance3D
	var mat := fore.material_override as ShaderMaterial
	_check(float(mat.get_shader_parameter("rough_base")) >= 0.6 and float(mat.get_shader_parameter("metal_base")) == 0.0, "forecourt stripe reflection softened")


func _hangar(hub: Hub) -> void:
	var room := hub.get_node("BaseRoom/Hangar")
	var power := _batch(room, "CraneSupply", 1500)
	for id in HomeHangar.BAYS:
		var bay: Dictionary = HomeHangar.BAYS[id]
		var half: Vector3 = bay.size * 0.5
		half.y = 0
		_check(not _hits(power, bay.pos - half, bay.pos + half + Vector3.UP * bay.size.y),
			"feed outside " + str(id))
	_check(not _hits(power, Vector3(-32.7, 2, 13), Vector3(-15.52, 6.57, 35.6)), "bridge and trolley clearance")
	_check(_hits(power, Vector3(-15.02, 5.6, 30.24), Vector3(-14.82, 5.75, 30.89)) and
		_hits(power, Vector3(-14.57, 1.3, 30.13), Vector3(-14.38, 2.1, 30.57)),
		"east rail and parked control by service door")
	var lamps := room.get_node("GantryLights") as MeshInstance3D
	_check(not _hits(lamps.mesh.get_faces(), Vector3(-33, 6.21, 29.95), Vector3(-15, 6.48, 31.25)),
		"no ceiling lenses over the parked bridge")


func _vendors(hub: Hub) -> void:
	var row := hub.module("vendors")
	var glass := preload("res://scripts/hub/vendors/vendor_art.gd").display_glass()
	_check(glass.albedo_color.a < 0.09 and glass.metallic_specular < 0.1 and not glass.rim_enabled, "muted glazing")
	var pane_count := 0
	for shop in row.shop_roots.values():
		var trim := _batch(shop, "DisplayEdging", 190)
		_check(not _hits(trim, Vector3(30, 0, -1.79), Vector3(32, 3.11, 1.79)), "shop door open")
		for card in ["WindowCardL", "WindowCardR"]:
			var hanger := shop.get_node(NodePath(card)) as Node3D
			_check(hanger.position.x > 31.17 and hanger.position.y < 2.15 and hanger.position.y > 2.07,
				"window card behind glass and above merchandise")
		for part in shop.find_children("*", "MeshInstance3D", true, false):
			if part.material_override == glass:
				pane_count += 1
	_check(pane_count == 12, "all twelve shop windows coated")
	var cases := 0
	for part in row.get_children():
		if part is MeshInstance3D and part.mesh and part.name.contains("TransitCase"):
			cases += 1
			_batch(row, part.name, 220)
	_check(cases == 3, "three fitted cases among the wooden deliveries")


func _bench(hub: Hub) -> void:
	var f := _batch(hub.module("pilot_bay"), "BenchFeed", 1000)
	_check(not _hits(f, Vector3(39, 0, 17), Vector3(48, 8.1, 26.39)), "crane apron clear")
	_check(not _hits(f, Vector3(41.8, 0.036, 26.44), Vector3(46.79, 2.72, 31.55)),
		"technician, bench, radio and passage clear above the floor pickup")
	_check(_hits(f, Vector3(45.615, 0.017, 27.15), Vector3(45.896, 0.03, 27.474)),
		"pickup reaches the tool chest")
	_check(_hits(f, Vector3(47.02, 0.6, 29.41), Vector3(47.27, 1.161, 30.197)) and
		not _hits(f, Vector3(46.3, 1.3, 27.41), Vector3(48.1, 4.02, 30.98)), "spares clear of trim and sign")
