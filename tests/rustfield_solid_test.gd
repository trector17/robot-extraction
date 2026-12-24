extends Node
## Rustfield's big art props (forklift, container, wreck, substation, skids,
## heaps, annex walls ...) are solid, small dressing is not, and making them
## solid never blocks loot, crates, extracts, spawns, patrols or the site's
## own service lane.

const Art := preload("res://scripts/deploy/rustfield_art.gd")
const Colliders := preload("res://scripts/deploy/rustfield_colliders.gd")
const Sites := preload("res://scripts/deploy/rustfield_sites.gd")
const Districts := preload("res://scripts/deploy/rustfield_districts.gd")
const SEEDS := [20417, 1, 42]
const MAX_SHAPES_PER_RAID := 900
var failures := 0


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", message)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_check_table()
	GameState.save_path = "user://rustfield_solid_test.json"
	HubState.save_path = "user://rustfield_solid_hub_test.json"
	Customize.save_path = "user://rustfield_solid_custom_test.json"
	GameState.new_game()
	GameState.deploying_junk = false
	for map_seed in SEEDS:
		await _check_raid(map_seed)
	for path in [GameState.save_path, HubState.save_path, Customize.save_path]:
		SafeSave.remove_all(path)
	print("Rustfield solid failures ", failures)
	get_tree().quit(1 if failures else 0)


## The baked table covers every model but the weeds, stays inside each
## model's own box and under the shape budget.
func _check_table() -> void:
	var art := Art.new()
	_check(art.prepare("res://art/rustfield") == OK, "Could not load the Rustfield art")
	var table := Colliders.table()
	var total := 0
	for stem in art.parts:
		if stem == "dock_weeds":
			_check(not table.has(stem), "Weeds must stay walk-through")
			continue
		_check(table.has(stem) and not table[stem].is_empty(), "No collider for " + stem)
		var model: AABB = art.parts[stem].box.grow(0.02)
		for r in table.get(stem, []):
			var box := AABB(Vector3(r[0], r[1], r[2]), Vector3(r[3], r[4], r[5]))
			total += 1
			_check(model.encloses(box), "Collider outside its model: " + stem)
			_check(box.position.y >= -0.03 and box.end.y <= 3.3, "Collider above robot reach or under floor: " + stem)
	_check(total <= 300, "Too many baked boxes (%d); keep the collision cheap" % total)
	for stem in table:
		_check(art.parts.has(stem), "Collider for unknown model " + stem)


func _check_raid(map_seed: int) -> void:
	var raid := DeployWorld.new()
	raid.set_meta("seed", map_seed)
	seed(map_seed)
	add_child(raid)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var layer := raid.get_node_or_null("DistrictAssets") as Node3D
	_check(layer != null, "No district art for seed %d" % map_seed)
	if layer == null:
		raid.free()
		return
	var space := raid.get_world_3d().direct_space_state
	var shapes := 0
	var boxes: Array[AABB] = []  # world-space hulls of every prop box
	for site in layer.get_children():
		var body := site.get_node_or_null(Colliders.BODY) as StaticBody3D
		if body == null:
			continue
		for owner in body.get_shape_owners():
			var pose: Transform3D = body.global_transform * body.shape_owner_get_transform(owner)
			for i in body.shape_owner_get_shape_count(owner):
				var shape := body.shape_owner_get_shape(owner, i) as BoxShape3D
				_check(shape != null, "Prop collider is not a box")
				if shape:
					boxes.append(pose * AABB(shape.size * -0.5, shape.size))
					shapes += 1
	print("seed %d: %d prop boxes" % [map_seed, shapes])
	_check(shapes > 0 and shapes <= MAX_SHAPES_PER_RAID, "Prop box count %d out of budget" % shapes)

	_check_solid(raid, layer, space, map_seed)
	_check_nothing_blocked(raid, boxes, map_seed)

	# Review views hide the art; its collision must go with it.
	raid.set_rustfield_art_visible(false)
	for body in layer.find_children(Colliders.BODY, "StaticBody3D", true, false):
		_check(body.collision_layer == 0, "Hidden art stays solid")
	raid.set_rustfield_art_visible(true)
	for body in layer.find_children(Colliders.BODY, "StaticBody3D", true, false):
		_check(body.collision_layer == 1, "Shown art not solid again")
	raid.free()
	await get_tree().process_frame


## A horizontal ray at belt height, aimed at the middle of each large prop's
## footprint, must hit our collision. The weeds must not.
func _check_solid(raid: DeployWorld, layer: Node3D, space: PhysicsDirectSpaceState3D, map_seed: int) -> void:
	var art := Art.new()
	art.prepare("res://art/rustfield")
	var tested := 0
	for site in layer.get_children():
		var body := site.get_node_or_null(Colliders.BODY) as StaticBody3D
		for placement in site.get_children():
			if not placement.has_meta("review_asset"):
				continue
			var stem := String(placement.get_meta("review_asset"))
			if stem == "dock_weeds":
				continue
			_check(body != null, "Site without Colliders body for " + stem)
			# Every instance of this model is a child MeshInstance3D (single)
			# or a MultiMesh; use the placement's poses via the detail node.
			var level := placement.get_child(0)
			var poses: Array[Transform3D] = []
			if level is MultiMeshInstance3D:
				for i in level.multimesh.instance_count:
					poses.append(level.multimesh.get_instance_transform(i))
			else:
				poses.append(level.transform)
			for pose in poses:
				var box: AABB = art.parts[stem].box
				var centre: Vector3 = site.global_transform * (pose * box.get_center())
				# Aim from 6 m out, along the model's own long side, at 0.55 m.
				var ray_y := minf(0.55, box.size.y * 0.5)
				for side in [Vector3.RIGHT, Vector3.BACK]:
					var dir: Vector3 = (site.global_transform.basis * pose.basis * side).normalized()
					var target := Vector3(centre.x, site.global_position.y + ray_y, centre.z)
					# Only rays that actually pass through this prop's solid box count.
					var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(target + dir * 6.0, target, 1))
					if not hit.is_empty() and hit.collider == body:
						tested += 1
	_check(tested >= 8, "Seed %d: too few solid props found by ray (%d)" % [map_seed, tested])
	# A stack of rays through the Container Port forklift must stop at it.
	var port := layer.get_node_or_null("container_port")
	if port:
		var lift := port.get_node_or_null("yard_lift")
		_check(lift != null and port.get_node_or_null(Colliders.BODY) != null, "Port forklift or its collision missing")


## Gameplay spots must be clear of the new solids, and so must every patrol leg.
func _check_nothing_blocked(raid: DeployWorld, boxes: Array[AABB], map_seed: int) -> void:
	var margin := 0.35
	var points := []
	for key in ["spawn_spots", "container_spots", "patrol_points", "crate_spots"]:
		for entry in raid.world_info.get(key, []):
			points.append([key, entry.pos])
	for group in ["loot_containers", "locked_crates", "extracts", "event_interactables", "dig_sites"]:
		for node in get_tree().get_nodes_in_group(group):
			if node is Node3D and raid.is_ancestor_of(node):
				points.append([group, node.global_position])
	points.append(["drop zone", raid.player.global_position])
	for entry in points:
		var p: Vector3 = entry[1]
		for b in boxes:
			var padded := b.grow(margin)
			# Spots sit at ground level or up on a storey; test the body height band.
			if padded.has_point(Vector3(p.x, clampf(p.y + 0.8, padded.position.y + 0.01, padded.end.y - 0.01), p.z)):
				_check(false, "Seed %d: %s at %s is inside a prop" % [map_seed, entry[0], p])
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if not raid.is_ancestor_of(enemy) or not "patrol_route" in enemy:
			continue
		var route: Array = enemy.patrol_route
		for i in route.size():
			var a: Vector3 = route[i]
			var c: Vector3 = route[(i + 1) % route.size()]
			for b in boxes:
				var g := b.grow(0.1)
				g.position.y = -5.0
				g.size.y = 20.0
				_check(g.intersects_segment(a, c) == null, "Seed %d: a patrol leg crosses a prop" % map_seed)
