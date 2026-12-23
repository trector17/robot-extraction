extends "res://tests/visual/rustfield_joint_audit.gd"
## Isolated steering tolerance and connected escape paths for approved studies.
## Each trial keeps the placed meshes, access line endpoints and world intact.

const DRIFT := 0.10
const HEADING := 5.0
const GRID := 0.10
const OUTER_LIMIT := 10.0


# The extrema occur at the largest absolute yaw for these three aspect ratios.
# The resulting box encloses every intermediate yaw, including at the end caps.
func _envelope(size: Vector3, drift: float, degrees: float) -> Vector3:
	var a := deg_to_rad(degrees)
	return Vector3(size.x * cos(a) + size.z * sin(a) + 2 * drift,
		size.y, size.z * cos(a) + size.x * sin(a))


func _pivot_size(size: Vector3) -> Vector3:
	# The inherited turn query uses half the diagonal. Expand by one radial
	# drift allowance, preserving the real height and the same centre.
	var k := 1.0 + 2 * DRIFT / Vector2(size.x, size.z).length()
	return Vector3(size.x * k, size.y, size.z * k)


func _inside(kind: String, frame: Transform3D, start: Vector2, finish: Vector2, half: Vector2) -> bool:
	var plot: Rect2 = districts["Container Port" if kind == "port" else "Old Foundry"]
	for x in [minf(start.x, finish.x) - half.x, maxf(start.x, finish.x) + half.x]:
		for z in [minf(start.y, finish.y) - half.y, maxf(start.y, finish.y) + half.y]:
			var p := frame * Vector3(x, 0, z)
			if not plot.has_point(Vector2(p.x, p.z)):
				return false
	return true


# A single swept prism per leg. Keep facing along the study's local Z even
# while strafing. The larger corner box contains both adjacent sweeps.
func _leg(kind: String, padded: Vector3, start: Vector2, finish: Vector2) -> Array:
	var frame: Transform3D = selected[kind].frame
	var delta := (finish - start).abs()
	if delta.x > 0.0001 and delta.y > 0.0001:
		return ["diagonal"]
	var sideways := delta.x > 0.0001
	var depth := padded.z + (2 * DRIFT if sideways else 0.0)
	var middle := (start + finish) * 0.5
	var height := padded.y + (0.2 if kind == "annex" else 0.0)
	var shape := BoxShape3D.new()
	shape.size = Vector3(padded.x + delta.x, height - 0.04, depth + delta.y)
	var centre := frame.translated_local(Vector3(middle.x, height * 0.5 + 0.02, middle.y))
	var blockers := _reasons(kind, shape, centre)
	if not blockers.is_empty():
		return blockers
	if not _inside(kind, frame, start, finish, Vector2(padded.x, depth) * 0.5):
		return ["district"]
	# Floor support at both edges and the centre, including both end caps.
	var length := shape.size.x if sideways else shape.size.z
	var steps := ceili(length / STEP)
	for i in range(steps + 1):
		var u := float(i) / steps - 0.5
		for v in [-0.5, 0.0, 0.5]:
			var x: float = middle.x + shape.size.x * (u if sideways else v)
			var z: float = middle.y + shape.size.z * (v if sideways else u)
			if not _supported(frame * Vector3(x, 0, z)):
				return ["floor"]
	return []


func _route(kind: String, padded: Vector3, points: Array) -> bool:
	for i in range(1, points.size()):
		if not _leg(kind, padded, points[i - 1], points[i]).is_empty():
			return false
	return true


func _coords(points: Array) -> Array:
	var out := []
	for p in points:
		out.append([snappedf(p.x, 0.001), snappedf(p.y, 0.001)])
	return out


func _limits(kind: String) -> AABB:
	var bounds := AABB()
	for item in templates[kind].items:
		var b: AABB = item.pose * item.box
		bounds = b if not bounds.has_volume() else bounds.merge(b)
	return bounds


func _detour(kind: String, padded: Vector3, x: float, bounds: AABB) -> Dictionary:
	# A blocked start or finish cannot be rescued by shifting to a detached lane.
	var a := Vector2(x, NEAR)
	var b := Vector2(x, FAR)
	var at_entry := _leg(kind, padded, a, a)
	var at_exit := _leg(kind, padded, b, b)
	var trial := {"entry": at_entry, "exit": at_exit, "tested": 0}
	if not at_entry.is_empty() or not at_exit.is_empty():
		return trial
	var half: float = templates[kind].half
	var limit := half if kind == "port" else OUTER_LIMIT
	for n in range(1, ceili((absf(x) + limit) / GRID) + 1):
		for sign_x in [-1.0, 1.0]:
			var side: float = x + n * GRID * sign_x
			var edge := absf(side) + padded.x * 0.5
			if edge > limit + 0.0001:
				continue
			# Outside the pump-house opening, a bypass must clear the entire
			# measured shell. A clear slit through missing cladding is not a door.
			var outside := side + padded.x * 0.5 <= bounds.position.x or side - padded.x * 0.5 >= bounds.end.x
			if kind == "annex" and not outside and edge > half:
				continue
			trial.tested += 1
			var near := Vector2(side, NEAR)
			var far := Vector2(side, FAR)
			# Reject blocked long legs early, then recheck the ordered route.
			if not _leg(kind, padded, near, far).is_empty():
				continue
			var points := [a, near, far, b]
			if _route(kind, padded, points):
				trial.path = _coords(points)
				trial.type = "bypass" if kind == "annex" and outside else "shift"
				return trial
	return trial


func _retreat(kind: String, size: Vector3, padded: Vector3, x: float, bounds: AABB) -> Dictionary:
	var pivot := _pivot_size(size)
	var radius := Vector2(pivot.x, pivot.z).length() * 0.5
	var start := Vector2(x, NEAR)
	var frame: Transform3D = selected[kind].frame
	# Stop outside the closest rigid prop, with a further 10 cm of clearance.
	var end_z := floorf((bounds.position.z - radius - DRIFT) / STEP) * STEP
	if not _leg(kind, padded, start, start).is_empty():
		return {}
	for i in range(0, 7):
		for direction in ([1] if i == 0 else [-1, 1]):
			var side: float = x + i * STEP * direction
			if absf(side) + radius > OUTER_LIMIT:
				continue
			var z := end_z
			while z >= NEAR + 1.0:
				var stop := Vector2(side, z)
				if _inside(kind, frame, stop, stop, Vector2.ONE * radius) and _turn(kind, pivot, side, z).is_empty():
					var route := [start, stop] if not i else [start, Vector2(side, NEAR), stop]
					if _route(kind, padded, route):
						var back := route.duplicate()
						back.reverse()
						return {"out": _coords(route), "return": _coords(back),
							"stop": _xyz(frame * Vector3(side, 0, z))}
				z -= STEP
	return {}


func _traffic(kind: String, size: Vector3, original: Array, bounds: AABB) -> Dictionary:
	var x: float = selected[kind].x
	var padded := _envelope(size, DRIFT, HEADING)
	var start := Vector2(x, NEAR)
	var finish := Vector2(x, FAR)
	var tests := {"nominal": original,
		"lateral": _leg(kind, _envelope(size, DRIFT, 0.0), start, finish),
		"yaw": _leg(kind, _envelope(size, 0.0, HEADING), start, finish),
		"combined": _leg(kind, padded, start, finish)}
	var outcome := {"approved_line": tests, "policy": "through", "path": _coords([start, finish])}
	if tests.combined.is_empty():
		_require(original.is_empty() and tests.lateral.is_empty() and tests.yaw.is_empty(), "Non-monotone clearance")
		return outcome
	outcome.path = []
	var alternative := _detour(kind, padded, x, bounds)
	if alternative.has("path"):
		outcome.path = alternative.path
		outcome.policy = alternative.type
	else:
		outcome.policy = "blocked"
	outcome.detour_trials = alternative.tested
	outcome.entry = alternative.entry
	outcome.exit = alternative.exit
	outcome.turnback = _retreat(kind, size, padded, x, bounds)
	if outcome.policy == "blocked" and not outcome.turnback.is_empty():
		outcome.policy = "turnback"
	return outcome


# Re-test the rounded waypoints a reader actually gets. A clear but detached
# lane, missing strafe, or unverified return must never count as a solution.
func _verify(kind: String, size: Vector3, result: Dictionary) -> void:
	var x: float = selected[kind].x
	var start := Vector2(x, NEAR)
	var finish := Vector2(x, FAR)
	var padded := _envelope(size, DRIFT, HEADING)
	var retreat: Dictionary = result.get("turnback", {})
	var legs := {"path": result.path}
	if not retreat.is_empty():
		legs.out = retreat.out
		legs.back = retreat["return"]
	var through: bool = result.policy in ["through", "shift", "bypass"]
	_require(through == (not result.path.is_empty()), "Wrong transit classification")
	_require((result.policy == "blocked") == (not through and retreat.is_empty()), "Wrong fallback")
	var stop := Vector2.ZERO
	for key in legs:
		if key == "path" and not through:
			continue
		var points := []
		for p in legs[key]:
			points.append(Vector2(p[0], p[1]))
		_require(points.size() >= 2 and _route(kind, padded, points), "Unsafe reported " + key)
		if key == "out":
			stop = points.back()
			_require(stop.y >= NEAR + 1.0 and _turn(kind, _pivot_size(size), stop.x, stop.y).is_empty(), "Unsafe pivot")
		var a := stop if key == "back" else start
		var b := finish if key == "path" else (stop if key == "out" else start)
		_require(points.front().is_equal_approx(a) and points.back().is_equal_approx(b), "Disconnected " + key)


func _controls() -> void:
	for key in sizes:
		var size: Vector3 = sizes[key]
		var padded := _envelope(size, DRIFT, HEADING)
		for i in range(-10, 11):
			var a := deg_to_rad(i * 0.5)
			var w := size.x * cos(a) + size.z * absf(sin(a)) + 2 * DRIFT
			var d := size.z * cos(a) + size.x * absf(sin(a))
			_require(w <= padded.x + 0.00001 and d <= padded.z + 0.00001, "Uncovered yaw")
		report.envelopes[key].steering_box = _xyz(padded)
		report.envelopes[key].pivot_diameter_with_drift = snappedf(Vector2(size.x, size.z).length() + 2 * DRIFT, 0.001)
	# A long segment must catch the actual pier even with both endpoints free.
	if not selected.has("port") or not selected.has("annex"):
		_require(false, "Missing reference sites for steering controls")
		return
	var p := Vector2(10.0, -6.0)
	var q := Vector2(10.0, -3.0)
	# These caps can touch SOLID navigation cells around the post. Check
	# the actual physical endpoints independently of the sampled floor.
	var cap := BoxShape3D.new()
	cap.size = body - Vector3.UP * 0.04
	for point in [p, q]:
		var centre := Vector3(point.x, body.y * 0.5 + 0.02, point.y)
		_require(_reasons("port", cap, selected.port.frame.translated_local(centre)).is_empty(), "Control caps blocked")
	_require("world" in _leg("port", body, p, q), "Missed intervening pier")
	_require(not _route("port", body, [Vector2.ZERO, Vector2.ONE]), "Diagonal shortcut")
	_require("study" in _leg("annex", _envelope(sizes.siege, DRIFT, HEADING),
		Vector2(-0.2, NEAR), Vector2(-0.2, FAR)), "Expected a tight door for the Siege Body")


func _sample(seed_id: int, anchors: Dictionary) -> void:
	super._sample(seed_id, anchors)
	if seed_id == DEFAULTS[0]:
		report.tolerance = {"drift_m": DRIFT, "heading_deg": HEADING, "lane_step_m": GRID}
		_controls()
	var row: Dictionary = report.samples.back()
	var summary := {}
	for kind in selected:
		var bounds := _limits(kind)
		var site: Dictionary = row.sites[kind]
		site.steering = {}
		summary[kind] = {}
		for key in sizes:
			var outcome := _traffic(kind, sizes[key], site.mobility[key].original_blockers, bounds)
			_verify(kind, sizes[key], outcome)
			site.steering[key] = outcome
			summary[kind][key] = outcome.policy
	print("Steering ", seed_id, " ", JSON.stringify(summary))
