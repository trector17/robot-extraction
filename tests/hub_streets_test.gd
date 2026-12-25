extends Node
## Headless regression check for the six Phase 7 priority areas in the hub.
## Run with an isolated profile. The geometry checks use the real hub plus
## the actual triangle bounds, independent of the camera and art toggle.

const Districts := preload("res://scripts/hub/modules/districts.gd")
const Wayfinding := preload("res://scripts/hub/modules/wayfinding.gd")
const Furniture := preload("res://scripts/hub/districts/street_furniture.gd")
const Finish := preload("res://scripts/hub/visual/hub_finish.gd")
const Shop := preload("res://scripts/hub/districts/shop_windows.gd")

var failures := 0
var checks := 0


func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL: ", msg)
		failures += 1


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	GameState.save_path = "user://test_street_game.json"
	HubState.save_path = "user://test_street_hub.json"
	LootVault.save_path = "user://test_street_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	GameState.companion = {"enabled": false}
	_batch()
	var hub := Hub.new()
	add_child(hub)
	for i in 5:
		await get_tree().physics_frame
	var streets := hub.module("districts") as Node3D
	var arena := hub.module("arena") as Node3D
	_check(streets != null and arena != null, "street and arena modules loaded")
	if streets and arena:
		_furniture(hub, streets)
		_measure(hub, streets)
		_shops(streets)
		_routes(hub)
		_venues(hub, arena)
	hub.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	print("Hub environment checks: %d, failures: %d" % [checks, failures])
	get_tree().quit(1 if failures else 0)


func _batch() -> void:
	var f := Finish.new()
	f.box(Vector3.ONE, Vector3.ZERO, Color.WHITE)
	f.box(Vector3.ONE, Vector3(0, 2, 0), Color.WHITE)
	f.cyl(0.1, 0.2, Vector3.ZERO, Color.WHITE)
	f.beam(Vector3.LEFT, Vector3.RIGHT, 0.1, Color.WHITE)
	f.paving(Rect2(0, 0, 1, 1), 0.1, Color.WHITE)
	f.box(Vector3.ONE, Vector3.UP, Color.WHITE, Vector3.ZERO, "lamp")
	var mesh := f.bake()
	_check(mesh.get_surface_count() <= 4, "detail batches share materials")
	_check(mesh.get_aabb().size.y == 3.0, "local assembly has expected height")


func _furniture(hub: Hub, streets: Node3D) -> void:
	# Godot's dummy renderer does not retain instance transforms.
	# Read the real builders' inputs just before the GPU upload and
	# check the uploaded counts on the populated street as well.
	var setup := Districts.new()
	setup._props_body = StaticBody3D.new()
	setup.add_child(setup._props_body)
	for b in Districts.BENCHES:
		setup._bench(b[0], float(b[1]))
	for p in Districts.PLANTERS:
		setup._planter(p)
	for p in Districts.BINS:
		setup._bin(p)
	var seen := 0
	for key in ["bench", "bin", "planter", "shrub0", "shrub1", "shrub2"]:
		var row := streets.get_node_or_null(NodePath("MM_" + key)) as MultiMeshInstance3D
		_check(row != null, "furniture batch " + key)
		if row == null:
			continue
		var mm := row.multimesh
		var mesh := mm.mesh
		var box := mesh.get_aabb()
		_check(row.material_override == null and mesh.get_surface_count() <= 4 and
				row.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, key + " material and shadow budget")
		if key.begins_with("shrub"):
			seen += mm.instance_count
			_check(box.position.y > 0.60 and box.end.y < 1.64 and box.size.y > 0.36, "plants sit inside the rim")
			_check(mesh.get_faces().size() <= 3 * 220, "fixed foliage triangle budget")
		else:
			var positions: Array = {"bench": Districts.BENCHES, "bin": Districts.BINS, "planter": Districts.PLANTERS}[key]
			_check(mm.instance_count == positions.size(), key + " count")
			var placed := true
			for i in mini(mm.instance_count, positions.size()):
				var p: Vector2 = positions[i][0] if key == "bench" else positions[i]
				var t: Transform3D = setup._mm[key].xforms[i]
				if DisplayServer.get_name() != "headless":
					placed = placed and t.is_equal_approx(mm.get_instance_transform(i))
				placed = placed and t.origin.is_equal_approx(Vector3(p.x, 0, p.y))
				if key == "bench":
					placed = placed and t.basis.is_equal_approx(Basis(Vector3.UP, positions[i][1]))
			_check(placed, key + " pivots and orientations")
			if key == "bench":
				var hit := false
				var faces := mesh.get_faces()
				for j in range(0, faces.size(), 3):
					var p: Variant = Geometry3D.segment_intersects_triangle(Vector3(0, 0.71, 0.06),
						Vector3(0, 0.21, 0.06), faces[j], faces[j + 1], faces[j + 2])
					if p is Vector3 and is_equal_approx(p.y, 0.495):
						hit = true
				_check(hit, "seat top at pilot height")
	setup.free()
	_check(seen == Districts.PLANTERS.size(), "each planter has one crown")
	_check(hub.find_children("PlazaGarden", "MeshInstance3D", true, false).size() == 5, "five plaza planters")
	_check(hub.find_children("PlazaSlats", "MeshInstance3D", true, false).size() == 4, "four usable plaza benches")
	var stream := RandomNumberGenerator.new()
	stream.seed = 9031
	var control := RandomNumberGenerator.new()
	control.seed = stream.seed
	for i in 3:
		Furniture.plants(i, stream)
		for j in 12:
			control.randf()
	_check(stream.state == control.state, "plaza decoration stream preserved")


## Report generated static geometry separately from the existing block
## cores, fitted sign lettering and shared window MultiMeshes.
func _measure(hub: Hub, streets: Node3D) -> void:
	var details := hub.find_children("ShopInterior", "MeshInstance3D", true, false)
	for block in streets.find_children("Block_*", "StaticBody3D", false, false):
		for child in block.get_children():
			if child is MeshInstance3D and child != block.get_child(1):
				details.append(child)
	for id in ["MarketWalk", "NeonWalk", "ScreenSquarePaving", "ScreenFrame", "CommonsPaving",
			"PlinthDiffusers", "RingThreshold", "StandRails", "ArenaApron", "NoticeSurround",
			"WorkshopServiceBay", "WorkshopMat", "WorkshopCourses", "TerminalPanels"]:
		var batch := hub.find_child(id, true, false) as MeshInstance3D
		_check(batch != null, id + " assembly exists")
		if batch:
			details.append(batch)
	var surfaces := 0
	var triangles := 0
	for part: MeshInstance3D in details:
		var count := part.mesh.get_surface_count()
		_check(count > 0 and count <= 6 and part.get_child_count() == 0 and
			part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			String(part.name) + " batched without extra lights, shadows or bodies")
		surfaces += count
		triangles += part.mesh.get_faces().size() / 3
	print("Street and venue detail batches ", details.size(), " surfaces ", surfaces, " triangles ", triangles)


func _shops(streets: Node3D) -> void:
	for shop in Districts.SHOPFRONTS:
		var key := String(shop.name).replace(" ", "").replace("&", "").replace("-", "")
		var root := streets.get_node_or_null("Shop_" + key) as Node3D
		_check(root != null, key + " storefront exists")
		if not root:
			continue
		var bay := root.get_node_or_null("ShopInterior") as MeshInstance3D
		_check(bay != null and bay.get_aabb().position.z < -0.75 and bay.get_aabb().end.z > 0.55, key + " display recess and awning")
		var glass := root.get_node_or_null("InsetGlass") as MeshInstance3D
		if shop.name in Shop.FOOD:
			_check(glass == null, key + " serving window open")
		else:
			_check(glass != null and glass.position.z < -0.05, key + " glass inside opening")
		var body := streets.get_node("Block_" + String(shop.block)) as StaticBody3D
		var occ := body.get_node_or_null("CoreOccluder") as OccluderInstance3D
		var shape := (body.get_child(0) as CollisionShape3D).shape as BoxShape3D
		var normal := root.transform.basis.z.abs()
		var face := Districts.face_point(shop.block, shop.face, shop.at)
		_check(root.position.is_equal_approx(face), key + " unchanged wall position")
		_check(is_equal_approx(shape.size.dot(normal) * 0.5, absf((body.position - face).dot(normal))), key + " original collision footprint")
		_check(occ != null and occ.transform == Transform3D.IDENTITY and
			(occ.occluder as BoxOccluder3D).size.dot(normal) < shape.size.dot(normal) - 1.8, key + " culling stays behind shelves")
		_check(root.find_children("*", "CollisionObject3D", true, false).is_empty(), key + " no added obstacles")
	var panes := streets.get_node("MM_win_room") as MultiMeshInstance3D
	var rooms := panes.material_override as ShaderMaterial
	_check(rooms != null and rooms.shader.resource_path.ends_with("window_room.gdshader"), "upper windows look into rooms")
	_check(panes.multimesh.instance_count > 200, "upper windows drawn as one MultiMesh")
	var frames := streets.get_node("MM_win_frame") as MultiMeshInstance3D
	_check(frames.multimesh.instance_count > 200, "repeated upper trim drawn as one MultiMesh")
	var board := streets.get_node("SwapBoard") as Node3D
	var occupied := AABB(board.position + Vector3(-1.2, 2.34, 0.05), Vector3(2.4, 0.93, 0.27))
	for wall in streets.get_node("Block_M1").find_children("*", "MeshInstance3D", false, false):
		_clear(wall, [occupied], "chalkboard free of shutters and vents")


## Conservative world-space triangle bounds catch decorative pieces that
## would pass through signs or equipment without registering in physics.
func _clear(mi: MeshInstance3D, volumes: Array, description: String) -> void:
	_check(mi != null, description + " (built)")
	if not mi:
		return
	var faces := mi.mesh.get_faces()
	var xf := mi.global_transform
	for i in range(0, faces.size(), 3):
		var box := AABB(xf * faces[i], Vector3.ZERO)
		box = box.expand(xf * faces[i + 1]).expand(xf * faces[i + 2]).grow(0.0001)
		for volume in volumes:
			if box.intersects(volume):
				_check(false, "%s: %s intersects %s" % [description, box, volume])
				return
	_check(true, description)


func _routes(hub: Hub) -> void:
	var lines := []
	for route in Wayfinding.ROUTES:
		var pts: Array = route.pts
		for i in pts.size() - 1:
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var r := Rect2(a, b - a).abs().grow(Wayfinding.LINE_W * 0.5)
			lines.append(AABB(Vector3(r.position.x, Wayfinding.LINE_Y, r.position.y),
				Vector3(r.size.x, 0.6, r.size.y)))
	# Include wide end arrows. Read the actual arm transforms before
	# instancing, so a headless run works even without GPU buffers.
	var guide := Wayfinding.new()
	for route in Wayfinding.ROUTES:
		guide._build_line(route)
		var root := hub.module("wayfinding") as Node3D
		var arrows := root.get_node(NodePath("GuideLine_" + route.id + "/Chevrons")) as MultiMeshInstance3D
		var mm := arrows.multimesh
		_check(mm.instance_count == guide._chev.size(), "all floor arrows built for " + route.id)
		for pose in guide._chev:
			var box := (arrows.global_transform * pose) * mm.mesh.get_aabb()
			box.size.y += 0.6
			lines.append(box)
	guide.free()
	for id in ["MarketWalk", "NeonWalk", "ScreenSquarePaving", "CommonsPaving", "RingThreshold"]:
		_clear(hub.find_child(id, true, false), lines, id + " stays clear of floor guides")


func _venues(hub: Hub, arena: Node3D) -> void:
	var tv := hub.module("districts").get_node("RingTV") as Node3D
	var face := AABB(Vector3(-4.2, 1.52, -0.06), Vector3(8.4, 6.8, 4))
	_clear(tv.get_node_or_null("ScreenFrame"), [tv.global_transform * face], "feed, ticker and header remain visible")
	var feed := tv.get_node("Feed/FeedViewport/FeedCamera") as Camera3D
	var city := hub.get_world_3d().environment
	_check(feed.environment != null and feed.environment != city and not feed.environment.glow_enabled and
			city.glow_enabled, "only the live feed skips the extra bloom pass")
	var screen := tv.get_node("Feed/Screen") as MeshInstance3D
	var display := screen.material_override as StandardMaterial3D
	_check(display.albedo_texture is ViewportTexture and display.albedo_color.v < 1.0 and
			display.albedo_color.v > 0.75, "Ring TV retains a bright live picture with highlight headroom")
	var seats := []
	for item in Districts.BENCHES:
		var pos: Vector2 = item[0]
		if pos.y > -60.0 and pos.y < -46.0:
			seats.append(AABB(Vector3(pos.x - 0.19, 0.48, pos.y - 0.95), Vector3(0.67, 1.12, 1.9)))
	_clear(hub.find_child("ScreenSquarePaving", true, false), seats, "bench trim stays behind the seat")
	var threshold := arena.find_child("RingThreshold", true, false) as MeshInstance3D
	_clear(threshold, [AABB(Vector3(-3, 0.08, -85), Vector3(6, 5.3, 10))], "full-width entrance")
	var center_z := Hub.zone_center("arena").z - 1.0
	_clear(arena.find_child("StandRails", true, false),
		[AABB(Vector3(-11, 0.05, center_z - 2.0), Vector3(22, 3.5, 4))], "gate centres and fighting floor")
	var base := hub.get_node("BaseRoom")
	_clear(base.get_node_or_null("NoticeSurround"),
		[AABB(Vector3(-3.8, 0.8, 35.36), Vector3(7.6, 4.08, 0.45))], "new trim outside the full notice area")
	# Keep the full tool recess clear even when the imported case is hidden.
	# hub_placement_test checks each installed mesh against the same frame.
	var mount := HubBaseRoom.WorkshopBay.CASE_MOUNT
	_clear(base.get_node_or_null("WorkshopServiceBay"),
		[AABB(mount - Vector3(1.3915, 0, 0.229), Vector3(2.783, 1.732, 0.229))], "service bay opening")
	var mat := base.get_node_or_null("WorkshopMat") as MeshInstance3D
	_check(mat != null and mat.get_aabb().position.z > 32 and mat.get_aabb().end.y < 0.06, "flush mat away from the rig")
	var board_lights := hub.module("wanted_board").find_children("*", "OmniLight3D", false, false)
	_check(board_lights.size() == 1 and board_lights[0].light_specular < 0.1 and board_lights[0].light_energy > 2.0, "soft highlights and original reading light")
	var floor_mesh := hub.get_tree().get_first_node_in_group("base_floor") as MeshInstance3D
	var surface := floor_mesh.material_override as StandardMaterial3D if floor_mesh else null
	_check(surface != null and surface.metallic_specular < 0.2, "theme-aware floor with matte finish")
	var decor := hub.module("plaza_life").get("decor") as PlazaDecor
	if decor:
		var lights := decor.plinth_lights.find_children("*", "OmniLight3D", false, false)
		_check(lights.size() == 2, "paired bronze statue lights retained")
		for light in lights:
			_check(light.light_specular < 0.1 and light.light_energy > 0.0 and
				light.light_color in [HubUI.ACCENT, HubUI.CYAN], "lit plinth without a hot reflection")
	else:
		_check(false, "plaza decor loaded")
