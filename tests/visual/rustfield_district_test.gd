extends Node
## Targeted, headless checks for the optional Rustfield art pack.

const Colliders := preload("res://scripts/deploy/rustfield_colliders.gd")
const Scene := preload("res://tests/visual/rustfield_district_review.gd")
const Overlay := Scene.Districts
const DEFAULTS := [20417, 0, 1, 42, 9137, 20416, 20418, 65537, 310313, 13371337, 987654321, 2147483647]
var failures := 0
var records := []
var space: PhysicsDirectSpaceState3D


## Gameplay bodies only. The art's own Colliders bodies are checked separately.
func _bodies(node: Node) -> Array:
	return node.find_children("*", "CollisionObject3D", true, false).filter(
		func(b): return not Colliders.is_collider(b))


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", why)


func _query(shape: Shape3D, pose: Transform3D) -> PhysicsShapeQueryParameters3D:
	var q := PhysicsShapeQueryParameters3D.new()
	q.collision_mask = Robot.MOVE_MASK
	q.transform = pose
	q.shape = shape
	return q


func _physical(why: String, pose: Transform3D, bounds: AABB) -> void:
	var shape := BoxShape3D.new()
	shape.size = bounds.size - Vector3.UP * 0.04
	var mid := pose.translated_local(bounds.get_center() + Vector3.UP * 0.02)
	_check(space.intersect_shape(_query(shape, mid), 1).is_empty(), why + " intersects scenery")
	for i in 3:
		for j in 3:
			var base := pose * (bounds.position + bounds.size * Vector3(i * 0.5, 0, j * 0.5))
			var ray := PhysicsRayQueryParameters3D.create(base + Vector3.UP * 0.12, base - Vector3.UP * 0.12, 1)
			var hit := space.intersect_ray(ray)
			_check(not hit.is_empty() and absf(hit.position.y - base.y) < 0.025, why + " unsupported")


func _check_site(id: String, site: Dictionary, layer) -> void:
	var parts := Overlay.placements(id, site.bounds)
	var rigid := []
	for stem in parts:
		var box: AABB = layer.art.parts[stem].box
		for pose in parts[stem]:
			_physical(id + " " + stem, site.frame * pose, box)
			if stem == "dock_weeds":
				continue
			for prior in rigid:
				# Fork tips sit inside the pallet pockets by design.
				if prior.stem == "yard_lift" and stem == "salvage_pallet":
					continue
				_check(not prior.box.intersects(pose * box), id + " overlapping " + prior.stem + " and " + stem)
			rigid.append({"stem": stem, "box": pose * box})
	var lane: Rect2 = site.lane
	var clearance := AABB(Vector3(lane.position.x, 0, lane.position.y), Vector3(lane.size.x, 2.75, lane.size.y))
	_physical(id + " approach", Transform3D.IDENTITY, clearance)


func _check_shots(area: Dictionary) -> void:
	var sphere := SphereShape3D.new()
	sphere.radius = 0.12
	var views: Array = area.views
	for i in views.size():
		var t: Transform3D = views[i].transform
		var q := _query(sphere, t)
		_check(space.intersect_shape(q, 1).is_empty(), area.id + " obstructed lens " + str(i))
		var ray := PhysicsRayQueryParameters3D.create(t.origin, views[i].focus, 1)
		_check(space.intersect_ray(ray).is_empty(), area.id + " obstructed focus " + str(i))
		if i == 0:
			q.motion = views[1].transform.origin - t.origin
			var cast := space.cast_motion(q)
			_check(cast.size() and cast[0] >= 1.0, area.id + " blocked camera move")


func _check_palette(stage: Scene) -> void:
	var previous := stage.palette
	var expected := PackedStringArray(["district", "oxide", "sand", "slate", "sage", "source"])
	_check(stage.palette_ids() == expected, "Unexpected viewer finish order")
	_check(not stage.set_palette("sky") and stage.palette == previous, "Invalid viewer selection changed state")
	var totals := [0, 0, 0]
	for choice in ["oxide", "source"]:
		_check(stage.set_palette(choice), "Cannot select " + choice)
		for site in stage.districts.root.get_children():
			for placement in site.get_children():
				if not placement.has_meta("review_asset"):
					continue
				var stem: String = placement.get_meta("review_asset")
				for level in placement.get_children():
					var batch := level as MultiMeshInstance3D
					var mesh: Mesh = batch.multimesh.mesh if batch else level.mesh
					var changed := false
					for index in mesh.get_surface_count():
						var original := mesh.surface_get_material(index) as BaseMaterial3D
						var active: Material = batch.material_override if batch else level.get_surface_override_material(index)
						var paint := original.resource_name in Overlay.Palette.SHEETS
						if choice == "source" or not paint:
							_check(active == null, "Unexpected override on " + original.resource_name)
							continue
						_check(active is ShaderMaterial, "Missing paint on " + stem)
						if active is ShaderMaterial:
							changed = true
							totals[level.get_index()] += 1
							_check(active.get_shader_parameter("enamel") == original.albedo_texture, "Albedo copy")
							_check(active.get_shader_parameter("orm") == original.roughness_texture, "Roughness copy")
					_check(changed == (stem != "dock_weeds" and choice != "source"), "Paint coverage " + stem)
	_check(stage.set_palette(previous), "Could not restore initial finish")
	print("Painted surfaces by tier ", totals)


func _render_data(stage: Scene) -> void:
	_check_palette(stage)
	var root := stage.districts.root
	_check(not root.has_node("PilotClearance"), "Viewer should keep the original presentation")
	_check(_bodies(root).is_empty(), "Art must be visual only")
	var stems := {}
	var shared := {}
	var totals := [0, 0, 0]
	var batches := 0
	var copies := 0
	for site in root.get_children():
		for placement in site.get_children():
			if placement.name == "SiteWorks":
				continue
			var asset: String = placement.get_meta("review_asset", "")
			_check(asset in Scene.ASSETS and placement.has_meta("district_id"), "Missing placement labels")
			stems[asset] = true
			_check(placement.get_child_count() == 3, asset + " missing LODs")
			var prior := 0.0
			var prior_faces := INF
			for item in placement.get_children():
				var key := asset + str(item.get_index())
				_check(item.get_meta("review_lod") == item.get_index(), "Misordered tiers")
				_check(item.visibility_range_begin == prior and item.visibility_range_end > prior, "Gap in ranges")
				prior = item.visibility_range_end
				var mesh := (item.mesh if item is MeshInstance3D else item.multimesh.mesh) as ArrayMesh
				_check(mesh == shared.get(key, mesh), "Unshared mesh " + key)
				shared[key] = mesh
				var faces := 0
				for surface in mesh.get_surface_count():
					faces += int(mesh.surface_get_array_index_len(surface) / 3.0)
				_check(faces > 0 and faces < prior_faces, "Expected decreasing triangles " + key)
				prior_faces = faces
				var instances := 1
				if item is MultiMeshInstance3D:
					instances = item.multimesh.instance_count
				if item.get_index() == 0:
					batches += 1
					copies += instances
				totals[item.get_index()] += instances * faces
	print("GLB placements ", copies, " groups ", batches, " triangles at each level ", totals)
	_check(shared.size() == Scene.ASSETS.size() * 3, "Incomplete mesh library")
	_check(stems.size() == Scene.ASSETS.size(), "Incomplete reference pack")
	stage.set_proposed(false)
	_check(not root.visible and stage.get_node("WorldGen").visible, "Baseline hid original scenery")
	stage.set_proposed(true)
	stage.set_night(true)
	_check(root.visible and stage.weather.is_night(), "Night unavailable")
	stage.set_night(false)


func _check_cargo(stage: Scene) -> void:
	# Seed 1438807565 once put the outer edge of the Port aisle 10 cm
	# short of a supply crate's centre. Its rotated body still blocked
	# the aisle. Reproduce that geometry on the stable reference map.
	var layer := stage.districts
	var first: Dictionary = layer.sites.container_port
	var place: Transform3D = first.frame * Transform3D(Basis(Vector3.UP, 0.24),
		Vector3(0, 0, first.bounds.end.y + 3.90))
	for item: Node3D in [LootContainer.create("crate", Scene.MAP, "outer", 73), LockedCrate.create(1)]:
		layer.root.free()
		item.transform = place
		stage.add_child(item)
		var before := item.global_transform
		var count := _bodies(stage).size()
		seed(515)
		var expected := randi()
		seed(515)
		var err := layer.install(stage, stage.info, stage.keep)
		_check(randi() == expected, "Cargo protection changed RNG state")
		_check(item.global_transform == before, "Moved the crate instead of the art")
		_check(_bodies(stage).size() == count, "Changed cargo collision")
		_check(err == OK and layer.sites.has("container_port"), "Lost Port instead of moving to a clear bay")
		if err != OK or not layer.sites.has("container_port"):
			item.free()
			return
		_check(layer.sites.container_port.frame != first.frame, "Crate protrudes into Port aisle")
		await get_tree().physics_frame
		await get_tree().physics_frame
		_sweep_raid(layer.root)
		item.free()


func _replay(dir: String, values: Array, populated: bool) -> void:
	var art := Overlay.Art.new()
	var bad := Scene.new()
	add_child(bad)
	_check(bad.districts.attach(bad, {}, dir.path_join("missing"), []) != OK and not bad.has_node("DistrictAssets"), "Missing pack installed")
	bad.free()
	seed(9421)
	var expected := randi()
	seed(9421)
	var err := art.prepare(dir)
	_check(randi() == expected, "Art loading changed global random sequence")
	if err != OK:
		_check(false, "Cannot read district pack " + error_string(err))
		return
	for value in values:
		if populated:
			await _deployment("population", value, art)
			WorldGen.live_info = {}
			await get_tree().process_frame
			continue
		var stage := Scene.new()
		add_child(stage)
		stage.build_map(value)
		_check(stage.get_node("Skyline").half == stage.info.nav.half, "Backdrop intrudes into the map")
		stage.districts.art = art
		var original := hash(stage.info.nav.grid)
		var count := _bodies(stage).size()
		seed(9421)
		err = stage.districts.install(stage, stage.info, stage.keep)
		_check(randi() == expected, "Placement changed global random sequence")
		if err != OK:
			_check(false, "No art on map " + str(value))
			stage.free()
			return
		_check(hash(stage.info.nav.grid) == original, "Navigation changed")
		_check(_bodies(stage).size() == count, "Collision changed")
		await get_tree().physics_frame
		await get_tree().physics_frame
		stage.prepare_views()
		space = stage.get_world_3d().direct_space_state
		var result := {"seed": value, "sites": {}, "areas": stage.areas.size()}
		for id in stage.districts.sites:
			var site: Dictionary = stage.districts.sites[id]
			var frame: Transform3D = site.frame
			result.sites[id] = {"source": site.source, "x": frame.origin.x, "z": frame.origin.z,
				"yaw": roundi(rad_to_deg(frame.basis.get_euler().y))}
			_check_site(id, site, stage.districts)
		for area in stage.areas:
			_check_shots(area)
		if value == Scene.MAP_SEED:
			_render_data(stage)
			var again := Overlay.Sites.new().resolve(stage.get_node("WorldGen"), stage.info, stage.keep)
			_check(again == stage.districts.sites, "Non-repeatable reference layout")
			await _check_cargo(stage)
		_check(stage.areas.size() == 8, "Incomplete district pass " + str(value))
		print("Sites ", value, " ", stage.districts.sites.size(), " cumulative failures ", failures)
		records.append(result)
		stage.free()
		WorldGen.live_info = {}
		await get_tree().process_frame


func _check_pack(folder: String) -> void:
	var pack := Overlay.Art.Pack.new()
	for path in ["", "relative", "res://data", "user://data", "//server/share", folder + "/../outside"]:
		_check(pack.open(path) != OK, "Accepted non-local folder " + path)
	_check(pack.open(folder) == OK, "Cannot open the test pack")
	var data := FileAccess.get_file_as_bytes(folder.path_join("town_substation.glb"))
	var doc := pack.declaration(data)
	_check(not doc.is_empty(), "Invalid reference envelope")
	if doc.is_empty():
		return
	_check(pack.declaration(data.slice(0, 21)).is_empty(), "Accepted truncated glTF")
	for index in [0, 4, 8, 12, 16, 20 + data.decode_u32(12), 24 + data.decode_u32(12)]:
		var copy := data.duplicate()
		copy.encode_u32(index, 0xffffffff)
		_check(pack.declaration(copy).is_empty(), "Accepted broken GLB header " + str(index))
	var key := "a".repeat(64) + ".png"
	for uri in ["Textures/../" + key, "../Textures/" + key, "Textures/../../data", "https://example.invalid/" + key,
			"file:///tmp/" + key, "Textures/bad.png", "Textures/" + key, "Textures\\" + key]:
		var image := {"uri": uri, "mimeType": "image/png"}
		_check(pack._image_id(image, [], data).is_empty(), "Accepted external, missing or invalid map")
	_check(not pack._valid_mesh({"meshes": [{"primitives": []}]}, 10), "Accepted empty primitives")
	doc.bufferViews[0].byteLength = data.size() + 1
	_check(not pack._valid_mesh(doc, data.size()), "Accepted out-of-range buffer")
	_check(pack.read_mesh("../town_substation.glb") == null, "Accepted traversal")


func _check_clearance(run: DeployWorld, root: Node3D) -> void:
	var guard := root.get_node_or_null("PilotClearance") as Overlay.Clearance
	_check(guard != null, "Missing live camera protection")
	if not guard:
		return
	var pilot := run.player
	var orig := pilot.global_transform
	var camera := pilot.camera
	var view := camera.global_transform
	var plant := root.get_node("rust_town/town_substation")
	var tiers := plant.get_children()
	var equipment: Transform3D = tiers[0].global_transform
	var first: Mesh = tiers[0].mesh
	var surface := first.surface_get_material(0)
	var anchor := equipment * Vector3(0, 1.43, 4.6)
	var clear := equipment * Vector3(0, 0, 3.2)
	camera.global_position = anchor
	pilot.global_position = equipment.origin
	guard._process(1.0 / 60)
	_check(tiers[0].transparency > 0.0 and tiers[0].transparency < 0.7, "No transition as equipment blocks the view")
	guard._process(0.2)
	for part in tiers:
		_check(part.visible and part.transparency >= 0.69, "Player hidden behind opaque geometry")
	pilot.global_position = clear
	guard._process(0.2)
	_check(tiers[0].visible and tiers[0].transparency == 0, "Equipment next to the robot is not solid to the eye")
	camera.global_position = equipment * Vector3(0, 1.63, 0)
	guard._process(0.001)
	_check(not tiers[0].visible, "Camera embedded after cut")
	camera.global_position = anchor
	guard._process(0.2)
	pilot.global_position = equipment * Vector3(0, 0, -4.2)
	guard._process(0.2)
	_check(tiers[0].visible and tiers[0].transparency >= 0.69, "Spring arm does not see through machinery")
	_check(first.surface_get_material(0) == surface, "Material replaced during fade")
	var piles := []
	for item in root.get_node("scrap_hills").get_children():
		if item.get_meta("review_asset", "") == "breakers_heap":
			piles.append(item.get_child(0))
	_check(piles.size() == 2, "Scrap piles must fade independently")
	if piles.size() == 2:
		camera.global_position = piles[0].global_position + Vector3.UP * 0.52
		guard._process(0.2)
		_check(not piles[0].visible and piles[1].visible and tiers[0].visible, "Neighbour faded with obstructing pile")
		_check(piles[0].mesh == piles[1].mesh, "Fade duplicated geometry")
	var annex := root.get_node("annex/foundry_annex").get_child(0) as MeshInstance3D
	pilot.global_position = annex.global_position
	camera.global_position = annex.global_transform * Vector3(0, 1.67, 6.0)
	guard._process(0.2)
	_check(annex.visible and annex.transparency == 0, "Open pump room vanished in the doorway")
	camera.global_position = annex.global_transform * Vector3(-7, 1.68, 0.6)
	guard._process(0.2)
	_check(annex.visible and annex.transparency >= 0.69, "Pump room side wall obstructs the active view")
	var start := Time.get_ticks_usec()
	for i in 1000:
		guard._process(1.0 / 60)
	print("Obstructed camera mean microseconds ", float(Time.get_ticks_usec() - start) / 1000.0)
	run.set_rustfield_art_visible(false)
	guard._process(0.1)
	_check(annex.visible and annex.transparency == 0, "Hidden overlay kept stale camera state")
	run.set_rustfield_art_visible(true)
	pilot.global_transform = orig
	camera.global_transform = view
	guard._process(0.2)
	_check(run.get_viewport().get_camera_3d() == camera, "Protection replaced the actual camera")


func _sweep_raid(root: Node3D) -> void:
	space = root.get_world_3d().direct_space_state
	for group in root.get_children():
		if not group.has_meta("service_lane"):
			continue
		var lane: Rect2 = group.get_meta("service_lane")
		var pose: Transform3D = group.global_transform
		var mid := lane.get_center()
		var travel := maxf(lane.size.x, lane.size.y) - 2.33
		var box := BoxShape3D.new()
		box.size = Vector3(2.33, 2.51, 3.08)
		pose.origin = Vector3(mid.x, 1.295, mid.y) - pose.basis.x * travel * 0.5
		var q := _query(box, pose)
		var start_clear := space.intersect_shape(q, 1).is_empty()
		q.motion = pose.basis.x * travel
		var hit := space.cast_motion(q)
		_check(start_clear and hit.size() == 2 and hit[0] >= 1.0, "Siege approach blocked at " + group.name)


func _profile() -> void:
	for i in 30:
		await get_tree().process_frame
	var times := []
	var start := Time.get_ticks_usec()
	for i in 120:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		times.append(float(now - start) * 0.001)
		start = now
	times.sort()
	print("Headless simulation (no rendering) median ms ", times[59], " p95 ", times[113],
		" static MiB ", snappedf(OS.get_static_memory_usage() / 1048576.0, 0.01))


func _deployment(mode: String, value: int, art = null) -> void:
	GameState.new_game()
	GameState.deploying_junk = false
	var run := DeployWorld.new()
	run.set_meta("seed", value)
	seed(value)
	add_child(run)
	# Keep collision owners active for the following physics checks.
	var layer := Overlay.new()
	if mode == "population":
		# Use the exact same post-spawn installation as the CLI, reusing
		# the external mesh library across all the populated maps.
		layer.art = art
		var count := _bodies(run).size()
		var original := hash(run.world_info.nav.grid)
		var err := layer.install(run, run.world_info, Scene.keep_clear())
		_check(err == OK, "No art on populated map " + str(value))
		_check(hash(run.world_info.nav.grid) == original, "Changed raid navigation")
		_check(_bodies(run).size() == count, "Changed raid colliders")
	var root := run.get_node_or_null("DistrictAssets") as Node3D
	_check((root != null) == (mode in ["on", "population"]), "Wrong raid art mode")
	if root:
		run.set_rustfield_art_visible(false)
		_check(not root.visible, "Cannot hide raid art")
		run.set_rustfield_art_visible(true)
		var spots := {}
		for group in root.get_children():
			if group.has_meta("service_lane"):
				spots[group.name] = [group.position.x, group.position.z]
		_check(root.visible, "Cannot restore raid art")
		for key in Overlay.Sites.AREAS:
			_check(spots.has(key), "Missing %s on raid %d" % [key, value])
		if value in DEFAULTS:
			_check(spots.has("annex"), "Missing pump house on reference raid " + str(value))
		print("Visible raid sites ", value, " ", spots)
		if mode == "population":
			records.append({"seed": value, "sites": spots, "actors": run.director.robots().size()})
			await get_tree().physics_frame
			await get_tree().physics_frame
			_sweep_raid(root)
			for key in layer.sites:
				_check_site(key, layer.sites[key], layer)
			run.free()
			return
	var robots := []
	var loot := []
	for actor in run.director.robots():
		robots.append([actor.position, actor.loadout, actor.patrol_route if actor is EnemyRobot else []])
	for item in get_tree().get_nodes_in_group("loot_containers"):
		loot.append([item.global_position, item.kind, item.loot_seed])
	for item in get_tree().get_nodes_in_group("locked_crates"):
		loot.append([item.global_position, item.tier])
	_check(not robots.is_empty() and not loot.is_empty(), "Missing test occupants")
	var result := {"map": run.map_id, "nav": hash(run.world_info.nav.grid), "actors": robots.size(),
		"routes": hash(robots), "loot_count": loot.size(), "loot": hash(loot),
		"colliders": _bodies(run).size(),
		"raid_rng": str(run.rng.state), "next_global": randi()}
	records.append(result)
	print("Raid ", mode, " ", JSON.stringify(result))
	await get_tree().physics_frame
	await get_tree().physics_frame
	if root:
		_sweep_raid(root)
	if "--profile" in OS.get_cmdline_user_args():
		await _profile()
	if mode == "on" and root:
		_check_clearance(run, root)
		_check_pack(Overlay.requested(run.map_id, OS.get_cmdline_user_args()))
	run.free()


func _run() -> void:
	GameState.save_path = "user://unused_district_test.json"
	var args := {}
	for arg in OS.get_cmdline_user_args():
		var kv := arg.trim_prefix("--").split("=", true, 1)
		if kv.size() == 2:
			args[kv[0]] = kv[1]
	var out := String(args.get("out", ""))
	if (DisplayServer.get_name() != "headless" or not out.is_absolute_path() or FileAccess.file_exists(out)
			or ProjectSettings.localize_path(out).begins_with("res://")):
		printerr("Use a fresh external --out=/path/results.json in headless mode.")
		get_tree().quit(1)
		return
	var flag := PackedStringArray(["--rustfield-art=/pack"])
	_check(Overlay.requested("rustfield", []) == "" and Overlay.requested("other", flag) == ""
		and Overlay.requested("rustfield", flag) == "/pack", "Unexpected opt-in")
	if args.has("raid") and args.raid != "population":
		await _deployment(args.raid, Scene.MAP_SEED)
	else:
		var values := DEFAULTS.duplicate()
		if args.has("seeds"):
			values = [Scene.MAP_SEED]
			for raw in args.seeds.split(",", false):
				if raw.to_int() not in values:
					values.append(raw.to_int())
		await _replay(String(args.get("models", "")), values, args.has("raid"))
	var file := FileAccess.open(out, FileAccess.WRITE)
	_check(file != null, "Cannot write report")
	if file:
		file.store_string(JSON.stringify({"failures": failures, "maps": records}, "  ") + "\n")
		file.close()
	print("District checks ", records.size(), " failures ", failures)
	get_tree().quit(1 if failures else 0)
