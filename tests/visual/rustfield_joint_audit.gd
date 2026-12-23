extends "res://tests/visual/rustfield_placement_audit.gd"
## Replay the accepted sightline report with all proposals present at once.
## Triangle proxies exist only in this disposable world on private layers.

const LAYERS := {"port": 1 << 24, "yard": 1 << 25, "annex": 1 << 26}
const ALL := (1 << 24) | (1 << 25) | (1 << 26)
const STATIONS := {"approach": -10.0, "entrance": -4.0, "middle": 0.0, "rear": 4.0, "exit": 7.5}
const BODIES := {"brawler": ["brawler_hull", "walker_legs"], "siege": ["siege_body", "heavy_treads"]}
const STEP := 0.5
var input_rows := {}
var sizes := {}
var proxies := {}
var selected := {}
var world_node: Node3D
var current_seed: int


func _run() -> void:
	var path := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--poses="):
			path = arg.trim_prefix("--poses=")
	if not path.is_absolute_path() or not FileAccess.file_exists(path):
		push_error("Supply --poses=/absolute/path/to/a/--sightlines/report.json")
		get_tree().quit(1)
		return
	var dataset: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not dataset is Dictionary or not dataset.get("samples") is Array:
		push_error("Invalid sightline report")
		get_tree().quit(1)
		return
	for row in dataset.samples:
		if not row is Dictionary or not row.get("search") is Dictionary or not row.has("seed"):
			_require(false, "Expected one --sightlines search per map")
			break
		_require(not input_rows.has(int(row.seed)), "Duplicate input seed")
		input_rows[int(row.seed)] = row
	sightlines_enabled = true
	report.poses_sha256 = FileAccess.get_sha256(path)
	report.envelopes = {}
	for key in BODIES:
		var loadout := Port.STARTER.duplicate()
		loadout.chassis = BODIES[key][0]
		loadout.legs = BODIES[key][1]
		var bot := Node3D.new()
		add_child(bot)
		sizes[key] = RobotBuilder.build(bot, loadout, "player").body_size
		bot.free()
	await super._run()


func _prepare(seed_id: int, world: Node3D) -> Weather:
	current_seed = seed_id
	world_node = world
	selected = {}
	return super._prepare(seed_id, world)


func _sites() -> Dictionary:
	var marks := super._sites()
	if not templates.is_empty():
		_attach(marks)
	return marks


func _measure(root: Node3D, models: Node3D) -> Dictionary:
	var item := super._measure(root, models)
	var f: PackedVector3Array = item.faces
	# Same low sill allowance as the straight-lane audit. Keep the inside,
	# jambs, doors and machinery as triangles rather than a solid envelope.
	if item.key == "foundry_annex":
		var shell := PackedVector3Array()
		for i in range(0, f.size(), 3):
			if maxf(f[i].y, maxf(f[i + 1].y, f[i + 2].y)) >= 0.245:
				shell.append(f[i])
				shell.append(f[i + 1])
				shell.append(f[i + 2])
		f = shell
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(f)
	proxies[item.key] = shape
	return item


func _template(kind: String, stage, folder: String, weather: Weather, anchors: Dictionary) -> void:
	super._template(kind, stage, folder, weather, anchors)
	if kind == "annex" and not failures:
		sizes.starter = body
		for key in sizes:
			var size: Vector3 = sizes[key]
			report.envelopes[key] = {"body": _xyz(size), "turn_diameter": snappedf(Vector2(size.x, size.z).length(), 0.001)}
		_attach(anchors)


func _vec(values: Array) -> Vector3:
	return Vector3(values[0], values[1], values[2])


func _attach(anchors: Dictionary) -> void:
	if not input_rows.has(current_seed):
		_require(false, "Missing sightline row %d" % current_seed)
		return
	var row: Dictionary = input_rows[current_seed]
	for kind in LAYERS:
		var take: Dictionary = row.search.get(kind, {})
		if take.get("status") in ["missing", "exhausted"]:
			continue
		if not take.get("status") in ["fixed", "candidate"] or not anchors.has(kind) or take.get("sightlines", {}).get("blocked") != 0:
			_require(false, "Need a valid --sightlines selection for " + kind)
			continue
		var mark: Vector3 = anchors[kind]
		var yaw := 0
		var approved: Dictionary = row[kind]
		var offset := Vector3.ZERO
		if take.status == "candidate":
			if not anchors.has(take.source) or not (take.source == kind or (kind == "port" and take.source == "port2")):
				_require(false, "Incorrect source for " + kind)
				continue
			mark = anchors[take.source]
			if kind == "yard":
				mark -= Yard.HALL_OFFSET
			elif kind == "annex":
				mark -= Annex.DISTRICT_OFFSET
			offset = _vec(take.offset)
			yaw = int(take.yaw_degrees)
			approved = take.candidate
		var frame := Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), mark + offset)
		var match_anchor := frame.origin.distance_to(_vec(approved.anchor)) < 0.001
		if not match_anchor or not yaw in [0, 90, -90, 180] or not approved.exclusions.is_empty():
			_require(false, "Stale selection for " + kind)
			continue
		var actor := StaticBody3D.new()
		actor.collision_layer = LAYERS[kind]
		actor.collision_mask = 0
		actor.transform = frame
		for item in templates[kind].items:
			var part := CollisionShape3D.new()
			part.shape = proxies[item.key]
			actor.add_child(part)
		world_node.add_child(actor)
		selected[kind] = {"frame": frame, "mark": mark, "yaw": yaw, "x": approved.after.x}


func _blocked_shape(shape: Shape3D, pose: Transform3D, mask: int) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = pose
	query.collision_mask = mask
	return not space.intersect_shape(query, 1).is_empty()


func _masks(kind: String) -> Dictionary:
	return {"world": Robot.MOVE_MASK, "study": LAYERS[kind], "peer": ALL ^ LAYERS[kind]}


func _reasons(kind: String, shape: Shape3D, pose: Transform3D) -> Array:
	var blocked := []
	var masks := _masks(kind)
	for key in masks:
		if _blocked_shape(shape, pose, masks[key]):
			blocked.append(key)
	return blocked


func _cells(box: AABB, cells: Dictionary) -> void:
	var nav: Dictionary = info.nav
	for i in range(floori((box.position.x + nav.half) / nav.cell), floori((box.end.x + nav.half) / nav.cell) + 1):
		for j in range(floori((box.position.z + nav.half) / nav.cell), floori((box.end.z + nav.half) / nav.cell) + 1):
			cells[Vector2i(i, j)] = true


func _claims(kind: String, result: Dictionary) -> Dictionary:
	var slot: Dictionary = selected[kind]
	var frame: Transform3D = slot.frame
	var solids := {}
	var lanes := {}
	for item in templates[kind].items:
		var pose: Transform3D = frame * item.pose
		var box := BoxShape3D.new()
		box.size = item.box.size
		var centre := pose.translated_local(item.box.get_center())
		_require(_blocked_shape(box, centre, LAYERS[kind]), "Missing triangle proxy " + item.key)
		if _blocked_shape(box, centre, ALL ^ LAYERS[kind]):
			result.peer_hits.append(item.key)
		_cells(pose * item.box, solids)
	var start := Vector3(slot.x - body.x * 0.5, 0, NEAR - body.z * 0.5)
	_cells(frame * AABB(start, Vector3(body.x, body.y, FAR - NEAR + body.z)), lanes)
	_cells(frame * AABB(templates[kind].pilot - body * 0.5, body), lanes)
	if kind == "annex":
		# Include the 4 m entrance and exit windows as shared access space.
		_cells(frame * AABB(Vector3(-2, 0, -6), Vector3(4, body.y, 12)), lanes)
	return {"solid": solids, "lane": lanes}


func _shared(a: Dictionary, b: Dictionary) -> int:
	var count := 0
	for cell in a:
		if b.has(cell):
			count += 1
	return count


func _sweep(kind: String, size: Vector3, x: float) -> Array:
	var frame: Transform3D = selected[kind].frame
	var shape := BoxShape3D.new()
	var height := size.y + (0.20 if kind == "annex" else 0.0)
	shape.size = Vector3(size.x, height - 0.04, size.z + FAR - NEAR)
	var centre := frame.translated_local(Vector3(x, height * 0.5 + 0.02, (NEAR + FAR) * 0.5))
	var blocked := _reasons(kind, shape, centre)
	if blocked.is_empty():
		for side in [-0.5, 0.0, 0.5]:
			for i in range(floori((NEAR - size.z * 0.5) / STEP), ceili((FAR + size.z * 0.5) / STEP) + 1):
				if not _supported(frame * Vector3(x + side * size.x, 0, i * STEP)):
					return ["floor"]
	return blocked


func _turn(kind: String, size: Vector3, x: float, z: float) -> Array:
	# The exact union of an upright rectangle over a centred half turn is
	# a disk with half the diagonal as its radius. Test height separately.
	var frame: Transform3D = selected[kind].frame
	var shape := CylinderShape3D.new()
	shape.radius = Vector2(size.x, size.z).length() * 0.5
	var height := size.y + (0.2 if kind == "annex" and absf(z) < 4.3 + shape.radius else 0.0)
	shape.height = height - 0.04
	var centre := frame.translated_local(Vector3(x, 0, z))
	var blocked := _reasons(kind, shape, centre.translated(Vector3.UP * (height * 0.5 + 0.02)))
	if not _supported(centre.origin):
		blocked.append("floor")
		return blocked
	for i in 12:
		var a := i * TAU / 12.0
		if not _supported(centre * Vector3(cos(a) * shape.radius, 0, sin(a) * shape.radius)):
			blocked.append("floor")
			break
	return blocked


func _mobility(kind: String, size: Vector3) -> Dictionary:
	var chosen: float = selected[kind].x
	var blocked := _sweep(kind, size, chosen)
	var result := {"original_blockers": blocked, "lane_x": null}
	# Keep the art fixed. Only try alternate driving lines in the study window.
	for step in range(1, ceili(2 * templates[kind].half / WIDTH) + 1):
		if blocked.is_empty():
			break
		for direction in [-1, 1]:
			var x: float = selected[kind].x + step * WIDTH * direction
			if absf(x) + size.x * 0.5 > templates[kind].half + 0.001:
				continue
			if _sweep(kind, size, x).is_empty():
				chosen = x
				blocked = []
				break
	var pilot: Vector3 = templates[kind].pilot
	result.pilot_turn = _turn(kind, size, pilot.x, pilot.z)
	if not blocked.is_empty():
		return result
	result.lane_x = snappedf(chosen, 0.001)
	result.turn_blockers = {}
	result.pivot_stops = 0
	result.sampled = 0
	result.nearest_middle_turn = null
	for i in range(roundi(NEAR / STEP), roundi(FAR / STEP) + 1):
		var z := i * STEP
		var reasons := _turn(kind, size, chosen, z)
		for name in STATIONS:
			if STATIONS[name] == z:
				result.turn_blockers[name] = reasons
		result.sampled += 1
		if reasons.is_empty():
			result.pivot_stops += 1
			if result.nearest_middle_turn == null or absf(z) < absf(result.nearest_middle_turn):
				result.nearest_middle_turn = z
	return result


func _ray_blocked(a: Vector3, b: Vector3, mask: int) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(a, b, mask)
	ray.hit_from_inside = true
	return not space.intersect_ray(ray).is_empty()


func _occluded(kind: String, eye: Vector3, include_robot: bool, check_world: bool) -> int:
	var mask: int = ALL ^ LAYERS[kind]
	if check_world:
		mask |= 1
	var hits := 0
	for key in templates[kind].targets:
		if key == "robot" and not include_robot:
			continue
		for point in templates[kind].targets[key]:
			if _ray_blocked(eye, selected[kind].frame * point, mask):
				hits += 1
	return hits


func _shared_camera() -> Dictionary:
	if not selected.has("yard") or not selected.has("annex"):
		return {}
	var yard: Transform3D = selected.yard.frame
	var annex: Transform3D = selected.annex.frame
	if yard.origin.distance_to(annex.origin) > 45.0:
		return {}
	var target := (yard.origin + annex.origin) * 0.5 + Vector3.UP * 2.42
	var best := {}
	var score := INF
	for distance in [24, 30, 36, 42]:
		for high in [6, 9, 12, 15]:
			for i in 36:
				var angle := i * TAU / 36
				var eye := target + Vector3(distance * sin(angle), high - target.y, distance * cos(angle))
				if (yard.basis * Vector3.FORWARD).dot(eye - yard.origin) < 3.0:
					continue
				if (annex.basis * Vector3.FORWARD).dot(eye - annex.origin) < 4.0:
					continue
				var view := Transform3D(Basis.looking_at(target - eye), eye).affine_inverse()
				var span := 0.0
				for kind in ["yard", "annex"]:
					for item in templates[kind].items:
						for j in 8:
							var p: Vector3 = view * selected[kind].frame * item.pose * item.box.get_endpoint(j)
							span = maxf(span, maxf(absf(p.x)*9.0/16.0, absf(p.y)) / maxf(0.01, -p.z))
				var fov := maxf(24.0, ceilf(rad_to_deg(2 * atan(span / 0.86))))
				if fov > 52.0:
					continue
				if _occluded("yard", eye, false, true) or _occluded("annex", eye, false, true):
					continue
				# Prefer a readable vehicle and a low angle with both approaches.
				var rank: float = eye.distance_to(yard.origin) * tan(deg_to_rad(fov * 0.5)) + high * 0.25
				if rank < score:
					score = rank
					best = {"eye": _xyz(eye), "target": _xyz(target), "vertical_fov": fov}
	return best


func _sample(seed_id: int, _anchors: Dictionary) -> void:
	var row := {"seed": seed_id, "sites": {}, "pairs": [], "skipped": {}}
	var claims := {}
	for kind in LAYERS:
		if not selected.has(kind):
			if input_rows.has(seed_id):
				row.skipped[kind] = input_rows[seed_id].search.get(kind, {}).get("status", "invalid")
			continue
		var slot: Dictionary = selected[kind]
		var frame: Transform3D = slot.frame
		var pose := _evaluate(kind, frame, slot.mark)
		_require(pose.exclusions.is_empty() and is_equal_approx(pose.after.x, slot.x), "Physical replay changed in " + kind)
		_require(_sightlines(kind, frame).blocked == 0, "Sightline replay changed in " + kind)
		var site := {"anchor": _xyz(frame.origin), "yaw_degrees": slot.yaw, "approved_x": slot.x,
			"peer_hits": [], "peer_rays": {}, "mobility": {}}
		claims[kind] = _claims(kind, site)
		for view in ["hero", "pilot"]:
			site.peer_rays[view] = _occluded(kind, frame * templates[kind].cameras[view], view == "pilot", false)
		for name in sizes:
			site.mobility[name] = _mobility(kind, sizes[name])
		row.sites[kind] = site
		for other in row.sites:
			if other == kind:
				continue
			row.pairs.append({"a": other, "b": kind, "solid_cells": _shared(claims[kind].solid, claims[other].solid),
				"lane_cells": _shared(claims[kind].lane, claims[other].lane),
				"solid_lane_cells": _shared(claims[kind].solid, claims[other].lane) + _shared(claims[other].solid, claims[kind].lane)})
	row.camera = _shared_camera()
	report.samples.append(row)
	print("Joint seed ", seed_id, " sites ", row.sites.keys(), " skipped ", row.skipped, " camera ", row.camera)
