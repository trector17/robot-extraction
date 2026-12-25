extends Node
## Robots on hills (Tyler 12-23: "the back end of the wheels stick up while
## going over a hill"). The body collider no longer holds the whole footprint
## off a slope (the foot is a narrow tapered hull), and RobotAnim pitches and
## rolls the body to the ground normal, so wheels and treads sit on a slope
## going up, down and across it. Legs and hover bots tilt less.
## Tyler 12-24: enemies too. A wreck lies on the slope it fell on (it used to
## snap upright, one track in the air), and a bot that is far away or asleep
## stands on its hill as well.
##
## Headless test:  godot --headless --path . res://tests/slope_tilt_test.tscn

const CHASSIS := "brawler_hull"
const UNRIGGED := ["grasshopper_jacks", "kick_jets", "seraph_jets"]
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
	return _bot_on(LEGS_BY_TYPE[leg_type])


func _bot_on(legs: String) -> EnemyRobot:
	var lo := {"chassis": CHASSIS, "head": "marksman_eye", "legs": legs, "weapon_l": "scrap_rifle", "weapon_r": "ion_laser", "core": "reactor_core"}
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


## Kills a bot parked on the slope and checks the settled wreck lies on it.
func _check_wreck(legs: String, on_its_gear: bool, face: Vector3) -> void:
	var r := _bot_on(legs)
	r.global_position = Vector3(0, 1.0, 0)
	r.rotation.y = atan2(-face.x, -face.z)
	await _drive(r, 0.0, 0.6, face)
	var anim := r.visual_root.get_node("Anim") as RobotAnim
	r.die()
	var t := 0.0
	while t < 4.0 and not anim._topple_done:   # the bot's own _physics_process drops the wreck
		await get_tree().process_frame
		t += get_process_delta_time()
	for i in 40:
		await get_tree().physics_frame
	var n := ground.global_basis.y
	var lean := rad_to_deg(r.visual_root.global_basis.y.angle_to(n))
	var gap := (r.global_position - ground.global_position).dot(n)
	check(anim._topple_done, "%s wreck: settled" % legs)
	check(absf(gap) < 0.15, "%s wreck: rests on the slope (gap %.2f m)" % [legs, gap])
	if on_its_gear:
		check(lean < 9.0, "%s wreck: slumped flat on the slope (off by %.1f deg)" % [legs, lean])
	else:
		check(lean > 70.0 and lean < 95.0, "%s wreck: toppled over along the slope (off by %.1f deg)" % [legs, lean])
	var cs := anim._body_shape()
	var low := INF
	var half := (cs.shape as BoxShape3D).size * 0.5
	for i in 8:
		var corner := Vector3(half.x if i & 1 else -half.x, half.y if i & 2 else -half.y, half.z if i & 4 else -half.z)
		low = minf(low, _plane_gap(cs.global_transform * corner, 0.0))
	check(absf(low) < 0.15, "%s wreck: collider touches the slope (%.2f m)" % [legs, low])
	var hb := 0.0
	for a in r.hitboxes:
		hb = maxf(hb, rad_to_deg((a as Node3D).global_basis.y.angle_to(n)))
	check(hb < 0.5, "%s wreck: part hitboxes lie on the slope too (off by %.1f deg)" % [legs, hb])
	r.queue_free()
	await get_tree().process_frame


## Jacks and jets have no wheels, hips or hover pads in their rig: they still tilt.
func _check_unrigged(legs: String, face: Vector3) -> void:
	var r := _bot_on(legs)
	r.global_position = Vector3(0, 1.0, 0)
	r.rotation.y = atan2(-face.x, -face.z)
	await _drive(r, 0.0, 0.6, face)
	var off := rad_to_deg(r.visual_root.global_basis.y.angle_to(ground.global_basis.y))
	check(off < SLOPE_DEG * 0.5, "%s: leans into the slope (off by %.1f deg of %.1f)" % [legs, off, SLOPE_DEG])
	r.queue_free()
	await get_tree().process_frame


## A bot past RobotAnim.FAR is not posed every frame and a sleeping one not at
## all, but both must still stand on their hill.
func _check_far_and_asleep() -> void:
	var cam := Camera3D.new()
	add_child(cam)
	cam.global_position = Vector3(0, 5, RobotAnim.FAR + 30.0)
	cam.make_current()
	var r := _bot("treads")
	r.global_position = Vector3(0, 1.0, 0)
	await _drive(r, 0.0, 1.0, Vector3(0, 0, -1))
	var n := ground.global_basis.y
	var off := rad_to_deg(r.visual_root.global_basis.y.angle_to(n))
	check(off < 4.0, "far bot: stands on the slope (off by %.1f deg)" % off)
	r.queue_free()
	var s := _bot("treads")
	s.global_position = Vector3(0, 0.3, 0)
	s.set_physics_process(false)
	s.sync_extras(false, n)
	await get_tree().process_frame
	off = rad_to_deg(s.visual_root.global_basis.y.angle_to(n))
	check(off < 0.5 and not s.visual_root.get_node("Anim").is_processing(), "sleeping bot: laid on the slope once, then costs nothing (off by %.1f deg)" % off)
	s.sync_extras(true)
	cam.free()
	s.queue_free()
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
	r.queue_free()   # out of the way of the bots dropped on the same spot
	_make_ground(SLOPE_DEG, 0.0)
	for t in LEGS_BY_TYPE:
		await _check_wreck(LEGS_BY_TYPE[t], t in ["wheels", "treads", "spider"], up_dir)
	await _check_wreck("heavy_treads", true, across)   # the Brute Tyler saw
	for id in UNRIGGED:
		await _check_unrigged(id, up_dir)
	await _check_far_and_asleep()
	# a slope under a parked bot then flat again: tilt eases back
	_make_ground(SLOPE_DEG, 0.0)
	r = _bot("wheels")
	r.global_position = Vector3(0, 1.0, 0)
	await _drive(r, 0.0, 1.0, Vector3(0, 0, -1))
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
