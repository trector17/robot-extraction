extends Node
## Robots on hills (Tyler 12-23: "the back end of the wheels stick up while
## going over a hill"). The body collider no longer holds the whole footprint
## off a slope (the foot is a narrow tapered hull), and RobotAnim pitches and
## rolls the body to the ground normal, so wheels and treads sit on a slope
## going up, down and across it. Legs and hover bots tilt less.
##
## Headless test:  godot --headless --path . res://tests/slope_tilt_test.tscn

const CHASSIS := "brawler_hull"
const LEGS_BY_TYPE := {"wheels": "cartwheel_bogies", "treads": "mudcrawler_treads", "legs": "strider_legs", "hover": "skimmer_skirt", "spider": "tick_rig", "quad": "ox_quad"}
const SLOPE_DEG := 24.0

var failures := 0
var checks := 0
var arena: Node3D
var ground: StaticBody3D


class Arena extends Node3D:
	func log_msg(_t: String) -> void:
		pass

	func spawn_part_pickup(_id: String, _pos: Vector3, _inst: Dictionary = {}) -> void:
		pass


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _make_ground(deg: float, yaw_deg: float) -> void:
	if ground:
		arena.remove_child(ground)
		ground.free()
	ground = StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(300, 1, 300)
	cs.shape = bs
	cs.position.y = -0.5
	ground.add_child(cs)
	arena.add_child(ground)
	# yaw turns the slope about Y; the tilt raises the local -Z side
	ground.basis = Basis(Vector3.UP, deg_to_rad(yaw_deg)) * Basis(Vector3.RIGHT, deg_to_rad(deg))


func _bot(leg_type: String) -> EnemyRobot:
	var lo := {"chassis": CHASSIS, "head": "marksman_eye", "legs": LEGS_BY_TYPE[leg_type], "weapon_l": "scrap_rifle", "weapon_r": "ion_laser", "core": "reactor_core"}
	var r := EnemyRobot.new()
	r.display_name = "Test Bot"
	r.setup(lo, "enemy")
	arena.add_child(r)
	r.brain = null
	return r


## Drops `r` on the ground and drives it along its facing for `secs` at `speed`
## (0 = parked), the way the move code would: gravity, then move_and_slide.
func _drive(r: Robot, speed: float, secs: float, dir: Vector3) -> void:
	var t := 0.0
	var dt := 1.0 / 60.0
	while t < secs:
		await get_tree().physics_frame
		r.robot_tick(dt)
		r.velocity.x = dir.x * speed
		r.velocity.z = dir.z * speed
		r.move_and_slide()
		t += dt
	for i in 30:   # let the eased tilt settle
		await get_tree().physics_frame
		r.robot_tick(dt)
		r.velocity.x = 0.0
		r.velocity.z = 0.0
		r.move_and_slide()
	await get_tree().process_frame
	await get_tree().process_frame


func _plane_gap(p: Vector3, radius: float) -> float:
	var n := ground.global_basis.y
	return (p - ground.global_position).dot(n) - radius


func _slope_dir() -> Vector3:
	# horizontal direction that climbs the slope
	var up := ground.global_basis.y
	return Vector3(-up.x, 0.0, -up.z).normalized()


func _check_bot(leg_type: String, face: Vector3, label: String, speed: float) -> void:
	var r := _bot(leg_type)
	r.global_position = Vector3(0, 1.0, 0)
	r.rotation.y = atan2(-face.x, -face.z)   # -Z faces `face`
	await _drive(r, speed, 2.0 if speed > 0.0 else 1.0, face)
	check(r.is_on_floor(), "%s %s: on the floor" % [leg_type, label])
	var n := ground.global_basis.y
	var anim := r.visual_root.get_node("Anim") as RobotAnim
	var body_up := r.visual_root.global_basis.y
	var tilt_err := rad_to_deg(body_up.angle_to(n))
	var slope := rad_to_deg(Vector3.UP.angle_to(n))
	var origin_gap := (r.global_position - ground.global_position).dot(n)
	check(origin_gap > -0.12 and origin_gap < 0.2, "%s %s: foot rests on the ground (gap %.2f m)" % [leg_type, label, origin_gap])
	var hb_err := 0.0
	for a in r.hitboxes:
		hb_err = maxf(hb_err, rad_to_deg((a as Node3D).global_basis.y.angle_to(body_up)))
	check(r.hitboxes.size() > 0 and hb_err < 0.5, "%s %s: part hitboxes tilt with the body (off by %.1f deg)" % [leg_type, label, hb_err])
	if not anim.wheels.is_empty():
		check(tilt_err < 4.0, "%s %s: body follows the slope (off by %.1f deg of %.1f)" % [leg_type, label, tilt_err, slope])
		var worst := 0.0
		for w in anim.wheels:
			var node := w["node"] as Node3D
			var gap := _plane_gap(node.global_position, float(w["radius"]))
			worst = maxf(worst, absf(gap))
		check(worst < 0.3, "%s %s: every wheel touches the ground (worst gap %.2f m)" % [leg_type, label, worst])
	else:
		check(tilt_err < slope - 3.0, "%s %s: body leans into the slope (off by %.1f deg of %.1f)" % [leg_type, label, tilt_err, slope])
		check(tilt_err > slope * 0.2 or slope < 5.0 or leg_type == "hover", "%s %s: legged body not left level (off by %.1f)" % [leg_type, label, tilt_err])
	r.queue_free()
	await get_tree().process_frame


func _run() -> void:
	arena = Arena.new()
	arena.add_to_group("yard")
	add_child(arena)
	_make_ground(SLOPE_DEG, 0.0)
	var up_dir := _slope_dir()
	var across := up_dir.rotated(Vector3.UP, PI * 0.5)
	for t in ["wheels", "treads"]:
		await _check_bot(t, up_dir, "going up", 3.0)
		await _check_bot(t, -up_dir, "going down", 3.0)
		await _check_bot(t, across, "across", 3.0)
		await _check_bot(t, up_dir, "parked", 0.0)
	for t in ["legs", "hover", "spider", "quad"]:
		await _check_bot(t, up_dir, "going up", 2.0)
	# flat ground: no leftover tilt
	_make_ground(0.0, 0.0)
	var r := _bot("wheels")
	r.global_position = Vector3(0, 1.0, 0)
	await _drive(r, 0.0, 1.0, Vector3(0, 0, -1))
	check(r.visual_root.global_basis.y.angle_to(Vector3.UP) < deg_to_rad(0.5), "flat ground: body stays level")
	# lag: the foot is a capsule, not a convex hull (a convex foot made every
	# bot move_and_slide about twice as slow against the triangle ground)
	var foot := r.get_node_or_null("Foot") as CollisionShape3D
	check(foot != null and foot.shape is CapsuleShape3D, "the standing foot is a cheap capsule shape")
	# a wreck's hitboxes go back upright
	_make_ground(SLOPE_DEG, 0.0)
	var d := _bot("wheels")
	d.global_position = Vector3(0, 1.0, 0)
	await _drive(d, 0.0, 1.0, Vector3(0, 0, -1))
	d.die()
	await get_tree().process_frame
	await get_tree().process_frame
	var up_ok := true
	for a in d.hitboxes:
		up_ok = up_ok and (a as Node3D).basis.is_equal_approx(Basis.IDENTITY)
	check(up_ok, "dead bot: hitboxes are upright again")
	d.queue_free()
	# a slope under a parked bot then flat again: tilt eases back
	_make_ground(SLOPE_DEG, 0.0)
	await _drive(r, 0.0, 0.5, Vector3(0, 0, -1))
	_make_ground(0.0, 0.0)
	r.global_position = Vector3(0, 0.3, 0)
	await _drive(r, 0.0, 1.0, Vector3(0, 0, -1))
	check(r.visual_root.global_basis.y.angle_to(Vector3.UP) < deg_to_rad(1.0), "back on flat ground: tilt eases back to level")
	# the collider still holds the full body against walls: a wall in front stops it
	var wall := StaticBody3D.new()
	var wcs := CollisionShape3D.new()
	var wbs := BoxShape3D.new()
	wbs.size = Vector3(10, 4, 1)
	wcs.shape = wbs
	wall.add_child(wcs)
	arena.add_child(wall)
	wall.global_position = Vector3(0, 2, -6)
	r.global_position = Vector3(0, 0.3, 0)
	r.rotation.y = 0.0
	await _drive(r, 4.0, 3.0, Vector3(0, 0, -1))
	check(r.global_position.z > -6.0 + 0.5 and r.global_position.z < -3.5, "wall still blocks the body (z %.2f)" % r.global_position.z)
	print("slope_tilt_test: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
