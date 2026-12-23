extends Node3D
## Headless diagnostics only. Nothing here creates, removes or reserves a map slot.
## Use each study's setup once to read poses directly, then move only the queries.
const DEFAULTS := [20417, 0, 1, 42, 9137, 20416, 20418, 65537, 310313, 13371337, 987654321, 2147483647]
const MAP := "rustfield"
const LABELS := ["free", "solid", "road", "reserved", "bridge", "slope"]
const WIDTH := 0.2
const NEAR := -10.0
const GATE := -4.5
const FAR := 7.5
const SPOTS := {"spawn_spots": 2.5, "container_spots": 1.2, "crate_spots": 2.0, "patrol_points": 1.5}
const NEIGHBORS := [Vector2(0, 8), Vector2(0, -8), Vector2(8, 0), Vector2(-8, 0),
	Vector2(8, 8), Vector2(8, -8), Vector2(-8, 8), Vector2(-8, -8)]

# These adapters receive the same already-built reference world, without
# rebuilding or superimposing three maps and their physics bodies.
class Port extends "res://tests/visual/port_ground.gd":
	func build_map(_hour: float) -> void:
		pass

class Yard extends "res://tests/visual/foundry_field_review.gd":
	func build_map(_hour: float) -> void:
		pass

class Annex extends "res://tests/visual/annex_field_review.gd":
	func build_map(_hour: float) -> void:
		pass

var templates := {}
var keep := []
var districts := {}
var info: Dictionary
var body: Vector3
var failures := 0
var search_enabled := false
var sightlines_enabled := false
var space: PhysicsDirectSpaceState3D
var report := {"studies": {}, "samples": []}


func _ready() -> void:
	_run.call_deferred()


func _require(ok: bool, note: String) -> void:
	if not ok:
		failures += 1
		push_error(note)


func _prepare(seed_id: int, world: Node3D) -> Weather:
	seed(seed_id)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_id
	var weather := Weather.new()
	world.add_child(weather)
	weather.setup(MAP, rng)
	weather.process_mode = Node.PROCESS_MODE_DISABLED
	var cfg := MapDB.get_map(MAP)
	# Match _rand_in's unwarped generation plots, not the noisy display edges.
	for district in WorldGen.config(MAP).districts:
		if district.name in ["Container Port", "Old Foundry"]:
			var centre := Vector2(district.center[0], district.center[1])
			var size := Vector2(district.size[0], district.size[1])
			districts[district.name] = Rect2(centre - size * 0.5, size)
	keep = [{"pos": MapDB.v3(cfg.spawn), "radius": 18.0}]
	for e in MapDB.extracts(MAP):
		keep.append({"pos": MapDB.v3(e.pos), "radius": MapDB.extract_radius() + 8.0})
	for zone in cfg.zones.values():
		for entry in zone.get("roster", []):
			if entry.get("at") is Array:
				keep.append({"pos": MapDB.v3(entry.at), "radius": 9.0})
	info = WorldGen.build(world, MAP, rng, keep)
	weather.hour = 15.25
	weather.force("clear")
	return weather


func _sites() -> Dictionary:
	var anchors := {}
	for mark in info.landmarks:
		if String(mark.name).begins_with("Container Port Gantry"):
			anchors["port2" if anchors.has("port") else "port"] = mark.pos
		elif mark.name == "Old Foundry Hall":
			anchors["yard"] = mark.pos + Yard.HALL_OFFSET
		elif mark.name == "Old Foundry":
			anchors["annex"] = mark.pos + Annex.DISTRICT_OFFSET
	return anchors


func _measure(root: Node3D, models: Node3D) -> Dictionary:
	var faces := PackedVector3Array()
	for mesh in root.find_children("*", "MeshInstance3D", true, false):
		var local: Transform3D = root.global_transform.affine_inverse() * mesh.global_transform
		faces.append_array(local * mesh.mesh.get_faces())
	var box := AABB()
	if not faces.is_empty():
		box = AABB(faces[0], Vector3.ZERO)
		for v in faces:
			box = box.expand(v)
	var pose := models.global_transform.affine_inverse() * root.global_transform
	var key := String(root.get_meta("review_asset"))
	_require(box.has_volume() and absf(box.position.y + pose.origin.y) < 0.01, key + " requires a ground pivot")
	return {"key": key, "box": box, "pose": pose, "faces": pose * faces}


# An overlap between two enclosing boxes isn't proof of clipping. In particular
# both fork blades should sit inside the stillage pockets, clear of their walls.
func _crossings(a: Dictionary, b: Dictionary) -> bool:
	var bounds: AABB = b.pose * b.box
	var tree := TriangleMesh.new()
	if not tree.create_from_faces(b.faces):
		return true
	var f: PackedVector3Array = a.faces
	for i in range(0, f.size(), 3):
		for j in 3:
			var p := f[i + j]
			var q := f[i + (j + 1) % 3]
			if bounds.intersects_segment(p, q) and not tree.intersect_segment(p, q).is_empty():
				return true
	return false


# Mark entire projected X intervals of triangles touching the robot height band.
# This retains the open annex doorways. The slab and rails are below the aisle.
func _projection(items: Array, half: float, raised: bool, end: float) -> PackedByteArray:
	var blocked := PackedByteArray()
	blocked.resize(roundi(2 * half / WIDTH))
	var floor_y := 0.245 if raised else 0.04
	var top := body.y + (0.20 if raised else 0.0)
	for item in items:
		var f: PackedVector3Array = item.faces
		for i in range(0, f.size(), 3):
			var a := f[i]
			var b := f[i + 1]
			var c := f[i + 2]
			if minf(a.z, minf(b.z, c.z)) > end + body.z * 0.5:
				continue
			if maxf(a.z, maxf(b.z, c.z)) < NEAR - body.z * 0.5:
				continue
			if maxf(a.y, maxf(b.y, c.y)) < floor_y or minf(a.y, minf(b.y, c.y)) > top:
				continue
			var lo := floori((minf(a.x, minf(b.x, c.x)) + half) / WIDTH)
			var hi := floori((maxf(a.x, maxf(b.x, c.x)) + half) / WIDTH)
			for x in range(maxi(0, lo), mini(blocked.size(), hi + 1)):
				blocked[x] = 1
	return blocked


func _template(kind: String, stage, folder: String, weather: Weather, anchors: Dictionary) -> void:
	add_child(stage)
	stage.info = info
	stage.weather = weather
	stage.gantries.append(anchors.port)
	if not stage.setup(folder):
		_require(false, "Cannot load " + kind + " study")
		stage.free()
		return
	_require(stage.anchor.distance_to(anchors[kind]) < 0.01, "Landmark mismatch in " + kind)
	var items := []
	var sizes := {}
	for node in stage.models.find_children("*", "Node3D", true, false):
		if node.has_meta("review_asset") and not node is MultiMeshInstance3D:
			var item := _measure(node, stage.models)
			items.append(item)
			sizes[item.key] = _xyz(item.box.size)
	_require(items.size() == {"port": 4, "yard": 2, "annex": 1}[kind], "Unexpected model count " + kind)
	var pairs := []
	for i in items.size():
		for j in i:
			var a: Dictionary = items[i]
			var b: Dictionary = items[j]
			var bounds: AABB = a.pose * a.box
			if bounds.intersects(b.pose * b.box):
				if _crossings(a, b) or _crossings(b, a):
					pairs.append(a.key + "/" + b.key)
	var half := 8.0 if kind == "port" else (7.0 if kind == "yard" else 2.0)
	var projected := _projection(items, half, kind == "annex", FAR)
	var entry := _projection(items, half, kind == "annex", GATE)
	for item in items:
		item.erase("faces")
	var pilot: Vector3 = stage.robot.position - stage.anchor
	var pilot_box := AABB(pilot - Vector3(body.x, 0, body.z) * 0.5, body)
	var pilot_boxes := []
	for item in items:
		if pilot_box.intersects(item.pose * item.box):
			pilot_boxes.append(item.key)
	templates[kind] = {"items": items, "half": half, "blocked": projected, "entry": entry, "pilot": pilot}
	report.studies[kind] = {"metres": sizes, "surface_crossings": pairs,
		"pilot": _xyz(pilot), "pilot_boxes": pilot_boxes}
	if sightlines_enabled:
		var cameras := {}
		var targets := {"robot": _targets(Transform3D.IDENTITY, pilot_box)}
		report.studies[kind].cameras = {}
		for view in ["hero", "pilot"]:
			stage.set_view(view)
			var eye: Vector3 = stage.camera.global_position - stage.anchor
			cameras[view] = eye
			report.studies[kind].cameras[view] = _xyz(eye)
		for item in items:
			targets[item.key] = _targets(item.pose, item.box)
		templates[kind].cameras = cameras
		templates[kind].targets = targets
	if kind == "port":
		templates.port.weeds = stage.CLUMPS
		templates.port.apron = stage.ground.get_child(0).mesh.size
	print("MODEL ", kind, " ", JSON.stringify(report.studies[kind]))
	stage.free()


func _xyz(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]


func _overlaps(pose: Transform3D, bounds: AABB) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	var shape := BoxShape3D.new()
	shape.size = bounds.size - Vector3.UP * 0.04
	query.shape = shape
	query.transform = pose.translated_local(bounds.get_center() + Vector3.UP * 0.02)
	query.collision_mask = Robot.MOVE_MASK
	return not space.intersect_shape(query, 1).is_empty()


func _supported(p: Vector3) -> bool:
	if not WorldGen.is_walkable(info, p, 0) or absf(WorldGen.ground_height(info, p) - p.y) > 0.02:
		return false
	var ray := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.12, p - Vector3.UP * 0.12, 1)
	var hit := space.intersect_ray(ray)
	return not hit.is_empty() and absf(hit.position.y - p.y) <= 0.02


# Mirror WorldGen._Gen.rect_ok's inclusive cell range, with a separate
# classification for a gantry's own reserved rectangle. ROAD is not FREE.
func _checks(kind: String, frame: Transform3D, crane: Rect2, item: Dictionary, result: Dictionary, quick: bool) -> void:
	var pose: Transform3D = frame * item.pose
	var bounds: AABB = item.box
	var outline := pose * bounds
	var district: Rect2 = districts["Container Port" if kind == "port" else "Old Foundry"]
	var plot := Rect2(outline.position.x, outline.position.z, outline.size.x, outline.size.z)
	if not district.encloses(plot) and "district" not in result.exclusions:
		result.exclusions.append("district")
	if kind == "port" and not crane.encloses(plot) and "gantry_bounds" not in result.exclusions:
		result.exclusions.append("gantry_bounds")
	var nav: Dictionary = info.nav
	for x in range(floori((outline.position.x + nav.half) / nav.cell), floori((outline.end.x + nav.half) / nav.cell) + 1):
		for z in range(floori((outline.position.z + nav.half) / nav.cell), floori((outline.end.z + nav.half) / nav.cell) + 1):
			var code: int = nav.grid[z * nav.nc + x]
			if code == WorldGen.FREE:
				continue
			var label: String = LABELS[code]
			if code == WorldGen.RESERVED and kind == "port" and crane.encloses(plot):
				label = "gantry"
			if label not in result.cells:
				result.cells.append(label)
	# The fast path can only reject. Every accepted pose runs every check.
	if quick and (not result.exclusions.is_empty() or result.cells not in [[], ["gantry"]]):
		return
	if _overlaps(pose, bounds):
		result.hits.append(item.key)
	var level := true
	for i in 3:
		for j in 3:
			var p := pose * (bounds.position + bounds.size * Vector3(i * 0.5, 0, j * 0.5))
			level = level and _supported(p)
	if not level:
		result.floor.append(item.key)
	var inverse := pose.affine_inverse()
	for rule in keep:
		if _near(inverse * rule.pos, bounds, rule.radius):
			result.conflicts.append("keep_clear")
			break
	for key in SPOTS:
		if key in result.conflicts:
			continue
		for spot in info[key]:
			var p: Vector3 = spot.pos
			if p.distance_squared_to(pose.origin) < 144 and _near(inverse * p, bounds, SPOTS[key]):
				result.conflicts.append(key)
				break


func _near(p: Vector3, bounds: AABB, radius: float) -> bool:
	var x := clampf(p.x, bounds.position.x, bounds.end.x)
	var z := clampf(p.z, bounds.position.z, bounds.end.z)
	return Vector2(p.x - x, p.z - z).length() <= radius


func _widest(blocked: PackedByteArray, half: float) -> Dictionary:
	var run := 0
	var width := 0
	var end := 0
	for i in blocked.size():
		run = run + 1 if blocked[i] == 0 else 0
		if run > width:
			width = run
			end = i + 1
	return {"width": snappedf(width * WIDTH, 0.01), "x": snappedf((end - width * 0.5) * WIDTH - half, 0.01) if width else null}


# One unbroken strip along local Z, including when the study rotates.
# Boxes sweep the full starter length past both ends of the measured path.
func _routes(kind: String, frame: Transform3D, result: Dictionary) -> void:
	var t: Dictionary = templates[kind]
	var approach := PackedByteArray()
	var entry: PackedByteArray = t.entry.duplicate()
	var before := PackedByteArray()
	var after: PackedByteArray = t.blocked.duplicate()
	for i in after.size():
		var x: float = (i + 0.5) * WIDTH - t.half
		var start := Vector3(x - WIDTH * 0.5, 0, NEAR - body.z * 0.5)
		var near := AABB(start, Vector3(WIDTH, body.y, GATE - NEAR + body.z))
		var full := AABB(start, Vector3(WIDTH, body.y, FAR - NEAR + body.z))
		var front := _overlaps(frame, near)
		var occupied := front or _overlaps(frame, full)
		# A clear box alone is insufficient over a drop, canal or hole.
		if not front:
			for z in range(floori(start.z), ceili(GATE + body.z * 0.5)):
				if not _supported(frame * Vector3(x, 0, z)):
					front = true
					occupied = true
					break
		if not occupied:
			for z in range(ceili(GATE + body.z * 0.5), ceili(FAR + body.z * 0.5) + 1):
				if not _supported(frame * Vector3(x, 0, z)):
					occupied = true
					break
		approach.append(int(front))
		if front:
			entry[i] = 1
		before.append(int(occupied))
		if occupied:
			after[i] = 1
	result.approach = _widest(approach, t.half)
	result.entry = _widest(entry, t.half)
	result.before = _widest(before, t.half)
	result.after = _widest(after, t.half)
	var half_bins := after.size() >> 1
	var open := 0
	for i in half_bins:
		if after[half_bins - i - 1] or after[half_bins + i]:
			break
		open += 1
	result.centered = snappedf(open * WIDTH * 2, 0.01)
	var pilot := frame.translated_local(t.pilot)
	var pilot_box := AABB(Vector3(-body.x * 0.5, 0, -body.z * 0.5), body)
	result.pilot_clear = report.studies[kind].pilot_boxes.is_empty() and _supported(pilot.origin) and not _overlaps(pilot, pilot_box)
	if result.entry.width < body.x or result.after.width < body.x:
		result.exclusions.append("passage")
	if not result.pilot_clear:
		result.exclusions.append("pilot")


func _evaluate(kind: String, frame: Transform3D, landmark: Vector3, quick := false) -> Dictionary:
	# The reservation belongs to the generated gantry, never the trial origin.
	var crane := Rect2(landmark.x - 11, landmark.z - 6, 22, 12)
	var result := {"anchor": _xyz(frame.origin), "hits": [], "floor": [], "cells": [], "conflicts": [], "exclusions": []}
	for item in templates[kind].items:
		_checks(kind, frame, crane, item, result, quick)
	if not report.studies[kind].surface_crossings.is_empty():
		result.exclusions.append("model_contact")
	for key in ["hits", "floor", "conflicts"]:
		if not result[key].is_empty():
			result.exclusions.append(key)
	for label in result.cells:
		if label != "gantry":
			result.exclusions.append(label)
	if quick and not result.exclusions.is_empty():
		return result
	_routes(kind, frame, result)
	if kind == "port":
		var plants := 0
		for clump in templates.port.weeds:
			if not _supported(frame * Vector3(clump.x, 0, clump.y)):
				plants += 1
		result.unsupported_clumps = plants
		var corners := 0
		for i in range(-4, 5):
			for j in range(-4, 5):
				if not _supported(frame * Vector3(i * templates.port.apron.x / 8, 0, j * templates.port.apron.y / 8)):
					corners += 1
		result.apron_misses = corners
		if plants or corners:
			result.exclusions.append("ground_dressing")
	return result


func _slot(key: String, landmark: Vector3, fixed: Vector3, point: Vector3, turns: Array) -> Dictionary:
	return {"key": key, "mark": landmark, "point": point, "d": fixed.distance_squared_to(point), "turns": turns}


# Offline alternatives only. Candidate centres track the actual landmark.
# Distances are measured from the study's original offset, even around a hall.
func _slots(kind: String, anchors: Dictionary) -> Array:
	var slots := []
	var sites: Array = ["port", "port2"] if kind == "port" else [kind]
	for key in sites:
		if not anchors.has(key):
			continue
		var fixed: Vector3 = anchors[key]
		var landmark := fixed
		var limit := Vector2i(4, 2)
		var step := 1
		if kind == "yard":
			landmark -= Yard.HALL_OFFSET
			limit = Vector2i(28, 24)
			step = 2
		elif kind == "annex":
			landmark -= Annex.DISTRICT_OFFSET
			limit = Vector2i(60, 60)
			step = 2
		for x in range(-limit.x, limit.x + 1, step):
			for z in range(-limit.y, limit.y + 1, step):
				# The hall itself is a solid 28–36 by 18–24 m block.
				if kind == "yard" and ((absi(x) <= 16 and absi(z) <= 12) or (absi(x) >= 24 and absi(z) >= 20)):
					continue
				var p := (landmark if kind == "yard" else fixed) + Vector3(x, 0, z)
				if kind == "annex":
					# Keep the nearby 2 m grid. Also centre the shorter 8.63 m
					# axis within a cell so it can fit in five cells.
					if z < limit.y:
						var a := p + Vector3.BACK
						slots.append(_slot(key, landmark, fixed, a, [0, 180]))
					if x < limit.x:
						var b := p + Vector3.RIGHT
						slots.append(_slot(key, landmark, fixed, b, [90, -90]))
					if absi(x) > 24 or absi(z) > 24:
						continue
				slots.append(_slot(key, landmark, fixed, p, [0, 90, -90, 180]))
	# Deterministic ties across gantries and equally distant cardinal offsets.
	slots.sort_custom(func(a, b):
		if a.d != b.d:
			return a.d < b.d
		if a.key != b.key:
			return a.key < b.key
		if a.point.x != b.point.x:
			return a.point.x < b.point.x
		return a.point.z < b.point.z)
	return slots


func _lane_inside(kind: String, frame: Transform3D, result: Dictionary) -> bool:
	var district: Rect2 = districts["Container Port" if kind == "port" else "Old Foundry"]
	for side in [-0.5, 0.5]:
		for z in [NEAR - body.z * 0.5, FAR + body.z * 0.5]:
			var point := frame * Vector3(result.after.x + body.x * side, 0, z)
			if not district.has_point(Vector2(point.x, point.z)):
				return false
	return true


# Composition only. Check seven points distributed through each posed box.
# The isolated studies themselves are absent from the generated physics world.
func _targets(pose: Transform3D, bounds: AABB) -> PackedVector3Array:
	var points := PackedVector3Array([bounds.get_center()])
	for axis in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		for s in [-0.34, 0.34]:
			points.append(bounds.get_center() + bounds.size * axis * s)
	return pose * points


func _blocked(eye: Vector3, point: Vector3) -> bool:
	# Layer 1 is scenery. The invisible water barriers affect movement only.
	var ray := PhysicsRayQueryParameters3D.create(eye, point, 1)
	ray.hit_from_inside = true
	return not space.intersect_ray(ray).is_empty()


func _sightlines(kind: String, frame: Transform3D) -> Dictionary:
	var t: Dictionary = templates[kind]
	var result := {"blocked": 0, "rays": 0}
	for view in ["hero", "pilot"]:
		var eye: Vector3 = frame * t.cameras[view]
		var misses := {}
		for key in t.targets:
			if view == "hero" and key == "robot":
				continue
			misses[key] = 0
			for point in t.targets[key]:
				result.rays += 1
				if _blocked(eye, frame * point):
					misses[key] += 1
					result.blocked += 1
		result[view] = misses
	return result


func _search(kind: String, anchors: Dictionary, fixed: Dictionary) -> Dictionary:
	if not anchors.has(kind):
		return {"status": "missing", "attempts": 0}
	var review := {}
	if fixed.exclusions.is_empty():
		if not sightlines_enabled:
			return {"status": "fixed", "attempts": 0}
		var rays := _sightlines(kind, Transform3D(Basis.IDENTITY, anchors[kind]))
		if rays.blocked == 0:
			return {"status": "fixed", "attempts": 0, "sightlines": rays}
		review.first_obstructed = {"anchor": fixed.anchor, "yaw_degrees": 0, "sightlines": rays}
	var attempts := 0
	var rejected := {}
	for slot in _slots(kind, anchors):
		for yaw in slot.turns:
			if slot.key == kind and slot.d == 0 and yaw == 0:
				continue
			attempts += 1
			var frame := Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), slot.point)
			var trial := _evaluate(kind, frame, slot.mark, true)
			var reason := ""
			if not trial.exclusions.is_empty():
				reason = trial.exclusions.front()
			elif not _lane_inside(kind, frame, trial):
				reason = "lane_edge"
			elif kind == "annex" and trial.centered < body.x:
				reason = "centered"
			if reason == "" and sightlines_enabled:
				var rays := _sightlines(kind, frame)
				if rays.blocked == 0:
					review.sightlines = rays
				else:
					reason = "sightlines"
					if not review.has("first_obstructed"):
						review.first_obstructed = {"anchor": trial.anchor, "yaw_degrees": yaw, "sightlines": rays}
			if reason != "":
				rejected[reason] = rejected.get(reason, 0) + 1
				continue
			# Recheck a passing pose with every diagnostic enabled.
			var candidate := _evaluate(kind, frame, slot.mark)
			_require(candidate == trial and candidate.exclusions.is_empty(), "Search validation failed in " + kind)
			return {"status": "candidate", "attempts": attempts, "rejected": rejected, "source": slot.key,
				"offset": _xyz(slot.point - slot.mark), "yaw_degrees": yaw, "candidate": candidate}.merged(review)
	return {"status": "exhausted", "attempts": attempts, "rejected": rejected}.merged(review)


func _search_controls(anchors: Dictionary) -> void:
	var quarter := Basis(Vector3.UP, PI * 0.5)
	_require((quarter * Vector3.BACK).is_equal_approx(Vector3.RIGHT), "Expected Godot positive yaw")
	var hall: Vector3 = anchors.yard - Yard.HALL_OFFSET
	if sightlines_enabled:
		var eye := hall + Vector3(0, 20, 0)
		_require(_blocked(eye, hall + Vector3.UP), "Ray missed the solid hall")
		_require(not _blocked(eye, eye + Vector3.UP), "Open sky marked blocked")
	var clash := _evaluate("yard", Transform3D(quarter, hall), hall)
	_require(clash.hits.size() == 2 and "solid" in clash.exclusions, "Rotated hall overlap was missed")
	var wrong := _evaluate("port", Transform3D(Basis.IDENTITY, anchors.port), anchors.port + Vector3.RIGHT * 40)
	_require("gantry_bounds" in wrong.exclusions, "A shifted gantry claim must fail")
	_require(_search("yard", {}, {}).status == "missing", "Do not invent a hall")


func _sample(seed_id: int, anchors: Dictionary) -> void:
	# Known occupied ground is the positive control for every new physics space.
	var check := AABB(Vector3(-0.12, 0.5, -0.12), Vector3(0.24, 1.0, 0.24))
	if anchors.has("port"):
		var pier: Vector3 = anchors.port + Vector3(10, 0, -4.5)
		_require(_overlaps(Transform3D(Basis.IDENTITY, pier), check), "Missing gantry pier on %d" % seed_id)
	if anchors.has("yard"):
		var hall: Vector3 = anchors.yard - Yard.HALL_OFFSET
		_require(_overlaps(Transform3D(Basis.IDENTITY, hall), check), "Missing foundry hall on %d" % seed_id)
	var row := {"seed": seed_id}
	for kind in ["port", "yard", "annex"]:
		if not anchors.has(kind):
			row[kind] = {"exclusions": ["missing"]}
			continue
		var origin: Vector3 = anchors[kind]
		var fixed := _evaluate(kind, Transform3D(Basis.IDENTITY, origin), origin)
		row[kind] = fixed
		if seed_id == DEFAULTS[0]:
			_require(fixed.exclusions.is_empty(), "Reference conflict in " + kind)
		if not fixed.exclusions.is_empty():
			var options := []
			if kind == "port":
				if anchors.has("port2"):
					options.append(anchors.port2)
			else:
				for ring in [1, 2]:
					for v in NEIGHBORS:
						options.append(origin + Vector3(v.x, 0, v.y) * ring)
			for next in options:
				var candidate := _evaluate(kind, Transform3D(Basis.IDENTITY, next), next, true)
				if candidate.exclusions.is_empty():
					fixed.alternative = candidate
					break
	if search_enabled:
		if seed_id == DEFAULTS[0]:
			_search_controls(anchors)
		row.search = {}
		for kind in ["port", "yard", "annex"]:
			row.search[kind] = _search(kind, anchors, row[kind])
	report.samples.append(row)
	print("SAMPLE ", JSON.stringify(row))


func _run() -> void:
	var folder := ""
	var output := ""
	var values: Array = DEFAULTS.duplicate()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--models="):
			folder = arg.trim_prefix("--models=")
		elif arg.begins_with("--out="):
			output = arg.trim_prefix("--out=")
		elif arg == "--sightlines":
			search_enabled = true
			sightlines_enabled = true
		elif arg == "--search":
			search_enabled = true
		elif arg.begins_with("--seeds="):
			values = [DEFAULTS[0]]
			for raw in arg.trim_prefix("--seeds=").split(",", false):
				_require(raw.is_valid_int(), "Use decimal seeds")
				if raw.to_int() not in values:
					values.append(raw.to_int())
	_require(folder.is_absolute_path() and output.is_absolute_path(), "Use --models=/abs/folder --out=/abs/results.json")
	for name in ["apron.png", "yard_lift.glb", "salvage_pallet.glb", "freight.glb",
			"breakers_heap.glb", "dock_weeds.glb", "yard_wreck.glb", "pipe_skid.glb", "foundry_annex.glb"]:
		_require(FileAccess.file_exists(folder.path_join(name)), "Missing " + name)
	if failures:
		get_tree().quit(1)
		return
	var starter := Node3D.new()
	add_child(starter)
	body = RobotBuilder.build(starter, Port.STARTER, "player").body_size
	starter.free()
	report.starter = _xyz(body)
	_require(body.x > 0 and body.z > 0 and body.y > 0, "Empty starter body")
	_require(_widest(PackedByteArray([0, 0, 1, 0]), 0.4).width == 0.4, "Only contiguous runs count")
	for id in values:
		var world := Node3D.new()
		add_child(world)
		var weather := _prepare(id, world)
		var anchors := _sites()
		if templates.is_empty():
			_require(anchors.has("port") and anchors.has("yard") and anchors.has("annex"), "Missing reference landmark")
			if not failures:
				_template("port", Port.new(), folder, weather, anchors)
				_template("yard", Yard.new(), folder, weather, anchors)
				_template("annex", Annex.new(), folder, weather, anchors)
			_require(templates.size() == 3, "Incomplete study poses")
			if failures:
				world.free()
				break
		await get_tree().physics_frame
		await get_tree().physics_frame
		space = get_world_3d().direct_space_state
		_sample(id, anchors)
		world.free()
		WorldGen.live_info = {}
		info = {}
		await get_tree().process_frame
	_require(report.samples.size() == values.size(), "Incomplete audit")
	if not report.samples.is_empty():
		var file := FileAccess.open(output, FileAccess.WRITE)
		_require(file != null, "Cannot write report")
		if file:
			file.store_string(JSON.stringify(report, "  ", true) + "\n")
			file.close()
	print("Audited ", report.samples.size(), " maps. Starter body ", body, ". Audit errors ", failures)
	get_tree().quit(1 if failures else 0)
