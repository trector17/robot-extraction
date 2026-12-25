extends RefCounted
## All-at-once Rustfield visual layer. The game and the review
## use the same resolver and the same measured, floor-pivot GLBs.

const Sites := preload("res://scripts/deploy/rustfield_sites.gd")
const Bundled := preload("res://scripts/visual/district_model.gd")
const Art := preload("res://scripts/deploy/rustfield_art.gd")
const Dressing := preload("res://scripts/deploy/rustfield_fittings.gd")
const Clearance := preload("res://scripts/deploy/rustfield_clearance.gd")
const Palette := preload("res://scripts/deploy/rustfield_palette.gd")
const Colliders := preload("res://scripts/deploy/rustfield_colliders.gd")
const ASSETS := Art.ASSETS
const FLAG := "--rustfield-art="

var root: Node3D
var sites := {}
var art := Art.new()
var palette := Palette.new()


static func requested(map_id: String, args: PackedStringArray) -> String:
	if map_id == "rustfield":
		for arg in args:
			if arg.begins_with(FLAG):
				return arg.trim_prefix(FLAG)
		return Bundled.RUSTFIELD
	return ""


func attach(stage: Node3D, info: Dictionary, models: String, keep_clear: Array, pilot: PlayerRobot = null) -> Error:
	if stage.has_node("DistrictAssets"):
		return ERR_ALREADY_IN_USE
	var err := art.prepare(models)
	if err != OK:
		return err
	return install(stage, info, keep_clear, pilot)


func install(stage: Node3D, info: Dictionary, keep_clear: Array, pilot: PlayerRobot = null) -> Error:
	var protected := keep_clear.duplicate()
	var routes := []
	var cargo: Array[StaticBody3D] = []
	# Live actors can be offset from their authored spawn spots. Include
	# them and interaction areas already in the raid without moving any.
	for obj in stage.find_children("*", "CollisionObject3D", true, false):
		if obj is CharacterBody3D or obj is Area3D:
			protected.append({"pos": obj.global_position, "radius": 2.8})
		# A rotated or relocated crate may still protrude into the service
		# aisle even when its centre clears the equipment reservation.
		if obj is StaticBody3D and obj.collision_layer & Robot.MOVE_MASK:
			var item := obj.get_parent()
			if (item is LootContainer or item is LockedCrate) and not item.is_queued_for_deletion():
				cargo.append(obj)
		if obj is EnemyRobot:
			routes.append(obj.patrol_route)
	for group in ["loot_containers", "locked_crates", "event_interactables", "dig_sites"]:
		for item in stage.get_tree().get_nodes_in_group(group):
			if item is Node3D and stage.is_ancestor_of(item):
				protected.append({"pos": item.global_position, "radius": 3.5})
	sites = Sites.new().resolve(stage.get_node("WorldGen"), info, protected, routes, cargo)
	if sites.is_empty():
		return ERR_UNAVAILABLE
	root = Node3D.new()
	root.name = "DistrictAssets"
	root.set_meta("draw_lod", false)
	# Construct off-tree so a bad pack has no effect on the loaded world.
	var layouts := {}
	var vault: VaultRoom
	var strips: PackedVector3Array = stage.get_node("WorldGen").get_meta("yard_windrows", PackedVector3Array())
	for key in sites:
		var id := "old_foundry" if key == "annex" else String(key)
		var site: Dictionary = sites[key]
		var group := Node3D.new()
		group.name = key
		group.transform = site.frame
		group.set_meta("service_lane", site.lane)
		root.add_child(group)
		var entries := placements(key, site.bounds)
		layouts[key] = entries
		for stem in entries:
			var box: AABB = art.parts[stem].box
			for pose in entries[stem]:
				var hull: AABB = pose * box
				var plan := Rect2(hull.position.x, hull.position.z, hull.size.x, hull.size.z)
				if not site.bounds.encloses(plan):
					push_warning("Out-of-bounds Rustfield art: %s / %s %s" % [key, stem, plan])
					root.free()
					return ERR_INVALID_DATA
			if stem == "vault_lock" and site.bounds == Sites.VAULT:
				# The vault that opens: its own building, keypad and loot.
				vault = VaultRoom.build(group, site.frame, art.parts[stem], "rustfield")
				site.open_vault = true
				continue
			if stem == "freight" and ShippingContainers.available():
				# One of the ten liveries, unlike the boxes stacked around it.
				var others: Array = stage.get_node("WorldGen").get_meta("shipping_containers", [])
				for pose in entries[stem]:
					ShippingContainers.place_prop(group, id, stem, pose, site.frame * pose.origin, others)
				Colliders.add(group, stem, entries[stem])
				continue
			# Keep plants batched. A live pilot can drive into either scrap
			# pile independently, so each needs its own transparency.
			if pilot and stem != "dock_weeds" and entries[stem].size() > 1:
				for pose in entries[stem]:
					art.place(group, id, stem, [pose])
			else:
				art.place(group, id, stem, entries[stem])
			# Big props are solid. Poses already sit inside the reserved plot.
			Colliders.add(group, stem, entries[stem])
		if key != "annex":
			Dressing.build(group, key, entries, strips)
	Dressing.landmarks(root, info.landmarks)
	stage.add_child(root)
	# Civil work belongs to the ground, even with equipment hidden.
	# Only install it after the complete art pack and all bays passed.
	var aprons := Dressing.aprons(stage.get_node("WorldGen"), sites, info, layouts)
	var areas: Array[Rect2] = []
	for bay in aprons.get_children():
		var site: Dictionary = sites[String(bay.name)]
		areas.append(Sites.rect(site.frame, site.bounds).merge(site.lane))
	WorldGen.Streets.reserve(stage.get_node("WorldGen"), aprons, areas)
	var sky := stage.get_node_or_null("Weather") as Weather
	if sky:
		preload("res://scripts/deploy/rustfield_service_lights.gd").new().install(aprons, sites, sky)
	root.tree_exiting.connect(aprons.queue_free)
	palette.configure(OS.get_cmdline_user_args())
	palette.apply(root, palette.active)
	if vault:
		vault.paint(palette, palette.selection("vault_works", "vault_lock"))
	if pilot:
		Clearance.new().watch(root, pilot, aprons)
	return OK


func set_visible(enabled: bool) -> void:
	if is_instance_valid(root):
		root.visible = enabled
		Colliders.set_enabled(root, enabled)


static func _pose(x: float, z: float, degrees: float = 0.0, size: float = 1.0) -> Transform3D:
	var basis := Basis(Vector3.UP, deg_to_rad(degrees)).scaled(Vector3.ONE * size)
	return Transform3D(basis, Vector3(x, 0, z))


static func placements(id: String, bounds: Rect2) -> Dictionary:
	# The gantry and hall use the original studies' local layouts rotated
	# through 180 degrees so all districts face the same local +Z aisle.
	if id == "annex":
		return {"foundry_annex": [Transform3D.IDENTITY]}
	var parts := {}
	match id:
		"container_port":
			var lift := _pose(1.89, 1.16, -48)
			parts.yard_lift = [lift]
			parts.salvage_pallet = [lift.translated_local(Vector3.BACK * 1.8)]
			parts.freight = [_pose(-3.75, -0.45, -11)]
			parts.breakers_heap = [_pose(-0.24, -2.39, 12)]
		"old_foundry":
			parts.yard_wreck = [_pose(1.98, 0.62 if bounds == Sites.HALL else 0.43, -47)]
			parts.pipe_skid = [_pose(-2.78, -1.05, -13)]
		"rust_town":
			parts.town_substation = [_pose(0.0, -0.41)]
			parts.breakers_heap = [_pose(-3.81, -0.53, 83)]
			parts.salvage_pallet = [_pose(3.63, 0.68, -11)]
		"pike_street":
			parts.pike_filter = [_pose(-0.36, -0.42)]
			parts.pipe_skid = [_pose(3.45, -0.38, -81)]
		"scrap_hills":
			parts.scrap_winch = [_pose(0.12, -0.25, 6)]
			parts.breakers_heap = [_pose(-3.62, 0.47, -73), _pose(3.72, -1.16, 83)]
			parts.salvage_pallet = [_pose(3.61, 1.5, -25)]
		"crusher_heap":
			parts.crusher_rolls = [_pose(-0.15, -0.52, -4)]
			parts.breakers_heap = [_pose(3.66, 0.56, 74), _pose(-3.74, -0.8, -85)]
		"redline_row":
			parts.redline_checkpoint = [_pose(-0.61, -0.44)]
			parts.salvage_pallet = [_pose(-3.92, 0.82, 15)]
		"vault_works":
			parts.vault_lock = [VaultRoom.lock_pose() if bounds == Sites.VAULT else _pose(0.0, -0.16)]
			parts.pipe_skid = [_pose(-3.94, -0.09, 90)]
	parts.dock_weeds = _weeds(id, bounds)
	return parts


static func _weeds(id: String, bounds: Rect2) -> Array:
	# Small broken clusters at the slab joints. Integer indexing is stable
	# across platforms and never advances the scene's random stream.
	var clumps := []
	var offset := int(id.length()) % 3
	var n := 4 if id in ["crusher_heap", "scrap_hills"] else 3
	for i in n:
		var sign_x := 1.0 if i % 2 == 0 else -1.0
		var x := sign_x * (minf(bounds.end.x, -bounds.position.x) - 0.65)
		var z := 2.04 - floorf(i / 2.0) * 3.93 - 0.17 * offset
		if id == "pike_street":
			# Keep the sump and interceptor clear. Small plants survive
			# next to the skid and along the broken rear slab joints.
			z = [1.22, -2.277, -2.12][i]
		elif id == "old_foundry":
			z = [-1.73, 1.80, 2.02][i]
		elif id == "container_port":
			# Keep the existing nine clumps beside the rail joints and
			# the container corner, clear of the fork and pallet paths.
			z = [2.847, 3.093, -2.78][i]
		elif bounds == Sites.VAULT:
			z = [2.33, 2.04, 1.12][i]   # the strongroom stands where the third grew
		for j in 3:
			clumps.append(_pose(x - sign_x * 0.27 * j, z + 0.18 * (j % 2),
				79 * i + j * 52 + offset * 40, 0.92 - 0.23 * j))
	return clumps
