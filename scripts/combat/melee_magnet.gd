extends RefCounted
## C69 melee magnetism. When a melee swing goes out (charge release or a
## combo hit), pick the best hostile in a short forward cone and bend the
## swing toward it: the lunge turns up to `max_bend_deg` toward the target,
## an extra pull closes the gap (up to `max_pull_m`), and the robot's owner
## may soft-snap its view (PlayerRobot does, in the headset only by default).
## The assist only aims: the sweep keeps the weapon's own reach, so a target
## out of range is never hit (Tyler 12/23). Tunables: data/mechanics/weapons.json
## "melee_magnet". Access via the preload const (no class_name).
##
## Only robots that answer `melee_magnet_active() -> true` get the assist,
## so AI swings are untouched.

const Cfg := preload("res://scripts/combat/combat_config.gd")


static func cfg() -> Dictionary:
	return Cfg.section("melee_magnet")


static func num(key: String, default: float) -> float:
	return Cfg.num("melee_magnet", key, default)


## True when `robot` wants the assist on this swing.
static func active_for(robot: Robot) -> bool:
	if not bool(cfg().get("enabled", true)):
		return false
	return robot.has_method("melee_magnet_active") and bool(robot.call("melee_magnet_active"))


## Best target for a swing from `robot` facing flat direction `fwd`.
## `reach` is the weapon's melee reach (chest to the target's near edge); a
## target counts while its centre is within `range_bonus` (its half-depth) of
## that. `arc_deg` is the weapon's sweep arc: the search cone is the
## narrower of it and `cone_deg`. Returns {} or
## {robot, angle (signed yaw, radians, + = left), dist (flat metres)}.
static func find_target(robot: Robot, fwd: Vector3, reach: float, arc_deg: float) -> Dictionary:
	if not robot.is_inside_tree():
		return {}
	var flat := Vector3(fwd.x, 0.0, fwd.z)
	if flat.length() < 0.01:
		flat = -robot.global_transform.basis.z
		flat.y = 0.0
	flat = flat.normalized()
	var half := deg_to_rad(minf(arc_deg, num("cone_deg", 60.0)) * 0.5)
	var max_d := reach + num("range_bonus", 0.9)
	var from := robot.chest_point()
	var best: Dictionary = {}
	var best_score := INF
	for n in robot.get_tree().get_nodes_in_group(Robot.GROUP):
		# Every combat robot, not just "enemies": Red Yard rivals leave that
		# group for "rivals". Hostility is the team check below.
		var t := n as Robot
		if t == null or t == robot or t.dead or t.team == robot.team or t.untouchable:
			continue
		var to := t.global_position - robot.global_position
		to.y = 0.0
		var d := to.length()
		if d > max_d or d < 0.05:
			continue
		var ang := flat.signed_angle_to(to / d, Vector3.UP)
		if absf(ang) > half:
			continue
		if not _clear_line(robot, from, t):
			continue
		# Centre of the cone matters more than distance.
		var score := absf(ang) / maxf(0.01, half) + 0.5 * d / maxf(0.1, max_d)
		if score < best_score:
			best_score = score
			best = {"robot": t, "angle": ang, "dist": d}
	return best


## No wall between the swinger's chest and the target.
static func _clear_line(robot: Robot, from: Vector3, t: Robot) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from, t.chest_point(), 1, robot.exclude_rids)
	q.collide_with_areas = false
	q.collide_with_bodies = true
	var hit := robot.get_world_3d().direct_space_state.intersect_ray(q)
	return hit.is_empty() or hit["collider"] == t


## Signed yaw (radians) the swing bends by: the angle to the target,
## clamped to `max_bend_deg`.
static func bend(target: Dictionary) -> float:
	var m := deg_to_rad(num("max_bend_deg", 25.0))
	return clampf(float(target["angle"]), -m, m)


## Extra lunge distance (metres) toward the target: how far it is past
## `stop_dist_m`, capped by `max_pull_m`.
static func pull(target: Dictionary) -> float:
	return clampf(float(target["dist"]) - num("stop_dist_m", 1.8), 0.0, num("max_pull_m", 2.0))
