extends RefCounted
## Dynamic cover search with physics queries against layer 1 (world).
## No navmesh or map knowledge: samples points in a ring around an origin
## and keeps those that are (a) hidden from the threat's chest by world
## geometry at our chest height, (b) reachable by a straight-line move,
## (c) standing on ground. Works on any map with StaticBody3D cover.

const WORLD_MASK := 1
## Reachability sweeps also stop at water barriers (bots can't wade); the
## hidden-from-threat checks use WORLD_MASK only, since shots cross water.
const MOVE_MASK := Robot.MOVE_MASK
const HALF_WIDTH := 0.5   # sweep half-width for reachability checks


## Returns {"ok": bool, "point": Vector3}.
## prefer_away: weight points farther from the threat (retreats).
## keep_range: if > 0, prefer points about that far from the threat.
static func find(body: Robot, threat_chest: Vector3, origin: Vector3, min_r: float, max_r: float,
		samples: int, prefer_away: bool, keep_range: float = 0.0, cfg: Dictionary = {}) -> Dictionary:
	var space := body.get_world_3d().direct_space_state
	var ch := body.chest_height
	var min_gap := float(cfg.get("min_wall_gap", 0.6))
	var max_wall := float(cfg.get("max_wall_dist", 6.0))
	var away := origin - threat_chest
	away.y = 0.0
	var base_ang := atan2(away.x, away.z) if away.length() > 0.1 else randf() * TAU
	var best := Vector3.ZERO
	var best_score := INF
	var best_via := Vector3.INF
	var found := 0
	var cur_threat_dist := Vector2(origin.x - threat_chest.x, origin.z - threat_chest.z).length()
	var cands: Array[Vector3] = []
	# 1) Wall probes: rays from the threat fanned around our bearing; just
	#    behind whatever they hit is shadowed by construction.
	var probes := maxi(4, int(samples / 2.0))
	var reach := cur_threat_dist + max_r
	for i in probes:
		var k := int((i + 1) / 2.0)
		var side := 1.0 if i % 2 == 0 else -1.0
		var ang := base_ang + side * float(k) * deg_to_rad(150.0 / float(probes)) + randf_range(-0.05, 0.05)
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		var q0 := PhysicsRayQueryParameters3D.create(threat_chest, threat_chest + dir * reach, WORLD_MASK, body.exclude_rids)
		var h0 := space.intersect_ray(q0)
		if h0.is_empty():
			continue
		var c := (h0["position"] as Vector3) + dir * 2.3
		c.y = origin.y
		var od := Vector2(c.x - origin.x, c.z - origin.z).length()
		if od <= max_r + 2.0:
			cands.append(c)
	# 2) Ring samples, fanned out from the "away from threat" direction.
	for i in samples:
		var k := int((i + 1) / 2.0)
		var side := 1.0 if i % 2 == 0 else -1.0
		var ang := base_ang + side * float(k) * (TAU / float(samples)) + randf_range(-0.15, 0.15)
		var r := lerpf(min_r, max_r, float((i * 7) % samples) / float(maxi(1, samples - 1)))
		cands.append(origin + Vector3(sin(ang), 0.0, cos(ang)) * r)
	for p in cands:
		# (a) hidden from the threat at chest height
		var chest := p + Vector3(0, ch, 0)
		var q := PhysicsRayQueryParameters3D.create(threat_chest, chest, WORLD_MASK, body.exclude_rids)
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			continue
		var wall_d := (hit["position"] as Vector3).distance_to(chest)
		if wall_d < min_gap or wall_d > max_wall:
			continue
		# Still hidden half a body-width to either side (not on a shadow edge).
		var lat := (chest - threat_chest).cross(Vector3.UP).normalized() * 0.7
		var edge := false
		for o in [lat, -lat]:
			q = PhysicsRayQueryParameters3D.create(threat_chest, chest + o, WORLD_MASK, body.exclude_rids)
			if space.intersect_ray(q).is_empty():
				edge = true
				break
		if edge:
			continue
		# (b) reachable: straight line, or one dog-leg around the blocking wall
		var block := _thick_ray(space, body, origin, p)
		var via := Vector3.INF
		if not block.is_empty():
			via = _dogleg(space, body, origin, p, block)
			if via == Vector3.INF:
				continue
		# (c) ground under the point
		q = PhysicsRayQueryParameters3D.create(p + Vector3(0, 2.0, 0), p + Vector3(0, -3.0, 0), WORLD_MASK, body.exclude_rids)
		var g := space.intersect_ray(q)
		if g.is_empty():
			continue
		p.y = (g["position"] as Vector3).y
		var td := Vector2(p.x - threat_chest.x, p.z - threat_chest.z).length()
		var score := origin.distance_to(p) + wall_d * 0.3
		if prefer_away:
			score -= td * 0.6
			if td < cur_threat_dist - 2.0:
				score += 10.0
		if keep_range > 0.0:
			score += absf(td - keep_range) * 0.3
		if via != Vector3.INF:
			score += 3.0
		if score < best_score:
			best_score = score
			best = p
			best_via = via
		found += 1
		if found >= 3:
			break
	return {"ok": found > 0, "point": best, "has_via": best_via != Vector3.INF, "via": best_via}


## Finds a waypoint beside the wall that blocks origin->p so that both legs
## are clear. Returns Vector3.INF if none.
static func _dogleg(space: PhysicsDirectSpaceState3D, body: Robot, origin: Vector3, p: Vector3, block: Dictionary) -> Vector3:
	var hp: Vector3 = block["position"]
	var n: Vector3 = block["normal"]
	n.y = 0.0
	if n.length() < 0.1:
		return Vector3.INF
	n = n.normalized()
	var tangent := n.cross(Vector3.UP)
	var tries: Array[Vector3] = []
	for off in [2.5, -2.5, 4.5, -4.5, 7.0, -7.0]:
		tries.append(hp + n * 1.5 + tangent * float(off))   # beside the wall, our side
		tries.append(p + tangent * float(off))              # beside the spot, far side
	for w in tries:
		w.y = origin.y
		if _thick_ray(space, body, origin, w).is_empty() and _thick_ray(space, body, w, p).is_empty():
			return w
	return Vector3.INF


## Body-width sweep approximated by three parallel knee-height rays.
## Returns the first hit (empty if clear).
static func _thick_ray(space: PhysicsDirectSpaceState3D, body: Robot, a: Vector3, b: Vector3) -> Dictionary:
	var knee := Vector3(0, 0.5, 0)
	var d := b - a
	d.y = 0.0
	var side := Vector3.ZERO
	if d.length() > 0.01:
		side = d.normalized().cross(Vector3.UP) * HALF_WIDTH
	for o in [Vector3.ZERO, side, -side]:
		var q := PhysicsRayQueryParameters3D.create(a + knee + o, b + knee + o, MOVE_MASK, body.exclude_rids)
		var h := space.intersect_ray(q)
		if not h.is_empty():
			return h
	return {}


## True if a straight move at knee height from a to b is clear of world geometry.
static func clear_path(body: Robot, a: Vector3, b: Vector3) -> bool:
	var knee := Vector3(0, 0.6, 0)
	var q := PhysicsRayQueryParameters3D.create(a + knee, b + knee, MOVE_MASK, body.exclude_rids)
	var hit := body.get_world_3d().direct_space_state.intersect_ray(q)
	return hit.is_empty() or (hit["normal"] as Vector3).y >= Steering.WALKABLE_NORMAL_Y  # 12-18: slopes / ramps are drivable


## True if `point` (feet) is visible at chest height from `eye`.
static func visible_from(body: Robot, eye: Vector3, point: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(eye, point + Vector3(0, body.chest_height, 0), WORLD_MASK, body.exclude_rids)
	return body.get_world_3d().direct_space_state.intersect_ray(q).is_empty()
