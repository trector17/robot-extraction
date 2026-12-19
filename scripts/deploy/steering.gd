class_name Steering
extends RefCounted
## Navmesh-free obstacle avoidance shared by rogue bots on patrol and rival
## pilots. A forward ray plus fanned side probes against the world layer
## (layer 1): if straight ahead is blocked, the first clear direction
## closest to the desired one wins, so robots slide around buildings,
## containers and walls. StuckWatch flags a robot that barely moved for a
## few seconds while trying to, so the caller can pick a new waypoint.

const PROBE_HEIGHT := 0.7
const PROBE_LEN := 4.5
const WALKABLE_NORMAL_Y := 0.7   # ~45 deg: CharacterBody3D floor_max_angle default
const ANGLES: Array[float] = [25.0, -25.0, 50.0, -50.0, 80.0, -80.0, 115.0, -115.0, 150.0, -150.0]


## Returns a unit direction (XZ) that avoids obstacles near `desired`.
static func steer(body: Node3D, desired: Vector3, probe_len: float = PROBE_LEN) -> Vector3:
	desired.y = 0.0
	if desired.length() < 0.001:
		return Vector3.ZERO
	desired = desired.normalized()
	var space := body.get_world_3d().direct_space_state
	var origin := body.global_position + Vector3(0, PROBE_HEIGHT, 0)
	var excl: Array[RID] = []
	if body is Robot:
		excl = (body as Robot).exclude_rids
	if _clear(space, origin, desired, probe_len, excl):
		# Keep a little clearance from walls brushing our flanks.
		var side_push := Vector3.ZERO
		var right := desired.cross(Vector3.UP)
		if not _clear(space, origin, (desired + right).normalized(), probe_len * 0.5, excl):
			side_push -= right * 0.35
		if not _clear(space, origin, (desired - right).normalized(), probe_len * 0.5, excl):
			side_push += right * 0.35
		return (desired + side_push).normalized()
	# Prefer turning toward whichever side the robot already leans.
	var flip := 1.0
	if body.has_meta("steer_side"):
		flip = float(body.get_meta("steer_side"))
	for a in ANGLES:
		var d := desired.rotated(Vector3.UP, deg_to_rad(a * flip))
		if _clear(space, origin, d, probe_len, excl):
			body.set_meta("steer_side", signf(a * flip))
			return d
	return -desired


static func _clear(space: PhysicsDirectSpaceState3D, origin: Vector3, dir: Vector3, length: float, excl: Array[RID]) -> bool:
	var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * length, Robot.MOVE_MASK, excl)   # walls + water barriers
	var hit := space.intersect_ray(q)
	# 12-18 relief: a slope or ramp you can drive up is not an obstacle
	return hit.is_empty() or (hit["normal"] as Vector3).y >= WALKABLE_NORMAL_Y


## True if `a` can see `b` (world layer only).
static func line_clear(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3, excl: Array[RID] = []) -> bool:
	var q := PhysicsRayQueryParameters3D.create(a, b, 1, excl)
	return space.intersect_ray(q).is_empty()


class StuckWatch:
	extends RefCounted
	var seconds: float = 3.0
	var min_move: float = 1.0
	var _t: float = 0.0
	var _ref: Vector3 = Vector3.INF

	## Feed every physics frame. Returns true once when stuck.
	func update(pos: Vector3, delta: float, wants_move: bool) -> bool:
		if not wants_move:
			_t = 0.0
			_ref = pos
			return false
		if _ref == Vector3.INF:
			_ref = pos
		_t += delta
		if Vector2(pos.x - _ref.x, pos.z - _ref.z).length() > min_move:
			_t = 0.0
			_ref = pos
			return false
		if _t >= seconds:
			_t = 0.0
			_ref = pos
			return true
		return false
