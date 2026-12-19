extends Node
## Animation polish pass: stride-matched gait with a hip drop that keeps the
## stance foot planted, body bob/lean settling back to rest, weapon kicks
## that recover, arms following the body through WeaponSystem's rest_pos,
## and the NEAR LOD that skips body motion for distant bots. No NaNs.
##
## Headless test:  godot --headless --path . res://tests/anim_polish_test.tscn

const BIPED := {"chassis": "brawler_hull", "head": "marksman_eye", "legs": "strider_legs", "weapon_l": "scrap_rifle", "weapon_r": "ion_laser", "core": "reactor_core"}
const LEGS_BY_TYPE := {"wheels": "cartwheel_bogies", "treads": "mudcrawler_treads", "hover": "skimmer_skirt", "spider": "tick_rig", "quad": "ox_quad", "jets": "kick_jets"}

var failures := 0
var checks := 0
var arena: Arena
var cam: Camera3D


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


func _bot(loadout: Dictionary, pos: Vector3) -> EnemyRobot:
	var r := EnemyRobot.new()
	r.display_name = "Test Bot"
	r.setup(loadout, "enemy")
	arena.add_child(r)
	r.global_position = pos
	r.brain = null
	r.set_physics_process(false)
	return r


func _anim(r: Robot) -> RobotAnim:
	return r.visual_root.get_node("Anim") as RobotAnim


func _finite(n: Node3D) -> bool:
	var t := n.transform
	for v in [t.origin, t.basis.x, t.basis.y, t.basis.z]:
		var w: Vector3 = v
		if is_nan(w.x) or is_nan(w.y) or is_nan(w.z) or is_inf(w.x) or is_inf(w.y) or is_inf(w.z):
			return false
	return true


func _all_finite(n: Node) -> bool:
	if n is Node3D and not _finite(n as Node3D):
		return false
	for c in n.get_children():
		if not _all_finite(c):
			return false
	return true


func _feet(anim: RobotAnim) -> Array:
	var out := []
	for h in anim.hips:
		if h.get("foot") is Node3D:
			out.append(h["foot"])
	return out


## Moves `r` forward at `speed` for `secs`, calling `each` every frame.
func _walk(r: Robot, speed: float, secs: float, each: Callable = Callable()) -> void:
	var t := 0.0
	while t < secs:
		await get_tree().process_frame
		var d := get_process_delta_time()
		t += d
		r.global_position += -r.global_transform.basis.z * speed * d
		cam.global_position = r.global_position + Vector3(0, 3, 8)
		if each.is_valid():
			each.call()


func _idle(secs: float) -> void:
	await get_tree().create_timer(secs).timeout


func _run() -> void:
	arena = Arena.new()
	arena.add_to_group("yard")
	add_child(arena)
	cam = Camera3D.new()
	arena.add_child(cam)
	cam.current = true
	await _test_biped()
	await _test_kicks()
	await _test_far_skip()
	await _test_all_types()
	print("anim_polish_test: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_biped() -> void:
	print("biped gait")
	var r := _bot(BIPED, Vector3.ZERO)
	cam.global_position = Vector3(0, 3, 8)
	await _idle(0.2)
	var anim := _anim(r)
	var legs: Node3D = r.visual_root.get_node("legs")
	var legs_rest := legs.position
	var feet := _feet(anim)
	check(feet.size() == 2, "biped has two feet")
	var rest_low := INF
	for f in feet:
		rest_low = minf(rest_low, (f as Node3D).global_position.y - r.global_position.y)
	var st := {"min_legs": INF, "worst_foot": 0.0, "nan": false, "chassis_dy": 0.0, "max_lean": 0.0}
	var ch: Node3D = r.pivots["chassis"]
	var ch_rest: Vector3 = anim._rest_pos[ch]
	var probe := func() -> void:
		st["min_legs"] = minf(float(st["min_legs"]), legs.position.y)
		var low := INF
		for f in feet:
			low = minf(low, (f as Node3D).global_position.y - r.global_position.y)
		if anim._speed > 4.0:
			st["worst_foot"] = maxf(float(st["worst_foot"]), absf(low - rest_low))
		st["chassis_dy"] = maxf(float(st["chassis_dy"]), absf(ch.position.y - ch_rest.y))
		st["max_lean"] = maxf(float(st["max_lean"]), absf(ch.rotation.x))
		if not _all_finite(r.visual_root):
			st["nan"] = true
	await _walk(r, 6.0, 1.6, probe)
	check(not st["nan"], "no NaN/inf transforms while walking")
	check(float(st["min_legs"]) < legs_rest.y - 0.02, "hips dip as the legs spread (%.3f)" % (legs_rest.y - float(st["min_legs"])))
	check(float(st["worst_foot"]) < 0.07, "stance foot stays planted at the ground line (off by %.3f m)" % float(st["worst_foot"]))
	check(float(st["chassis_dy"]) > 0.015, "torso bobs with the stride (%.3f)" % float(st["chassis_dy"]))
	check(float(st["max_lean"]) > 0.03, "torso leans into the run (%.3f)" % float(st["max_lean"]))
	var arm: Node3D = r.pivots["weapon_l"]
	check(arm.position.is_equal_approx(arm.get_meta("rest_pos")), "idle arm rides its moving rest_pos")
	await _idle(1.6)
	var hip: Node3D = anim.hips[0]["hip"]
	check(absf(hip.rotation.x) < 0.03, "legs return to rest after stopping (%.3f)" % hip.rotation.x)
	check(absf(legs.position.y - legs_rest.y) < 0.01, "hips return to rest height (%.3f)" % absf(legs.position.y - legs_rest.y))
	check(ch.position.distance_to(ch_rest) < 0.03, "torso settles near rest (breathing only) (%.3f)" % ch.position.distance_to(ch_rest))
	check(absf(ch.rotation.x) < 0.02, "lean settles (%.3f)" % ch.rotation.x)
	r.queue_free()
	await _idle(0.1)


func _test_kicks() -> void:
	print("weapon kicks")
	var r := _bot(BIPED, Vector3.ZERO)
	cam.global_position = Vector3(0, 3, 8)
	await _idle(0.3)
	var anim := _anim(r)
	var arm: Node3D = r.pivots["weapon_r"]
	var before := arm.rotation.x
	anim.weapon_kick("weapon_r", 0.3, false)
	await _idle(0.08)
	check(arm.rotation.x - before > 0.05, "gun kick climbs the arm (%.3f)" % (arm.rotation.x - before))
	await _idle(1.0)
	check(absf(arm.rotation.x - before) < 0.02, "gun kick settles (%.3f)" % (arm.rotation.x - before))
	var yaws := []
	anim.weapon_kick("weapon_r", 0.5, true)
	var t := 0.0
	while t < 0.5:
		await get_tree().process_frame
		t += get_process_delta_time()
		yaws.append(arm.rotation.y)
	var lo: float = yaws.min()
	var hi: float = yaws.max()
	check(lo < -0.1 and hi > 0.1, "melee swing sweeps the arm across (%.2f .. %.2f)" % [lo, hi])
	await _idle(1.2)
	check(absf(arm.rotation.y) < 0.03 and absf(anim._twist) < 0.01, "swing and torso twist settle")
	check(_all_finite(r.visual_root), "no NaN after kicks")
	r.queue_free()
	await _idle(0.1)


func _test_far_skip() -> void:
	print("LOD")
	var r := _bot(BIPED, Vector3.ZERO)
	await _idle(0.1)
	var legs: Node3D = r.visual_root.get_node("legs")
	var rest := legs.position
	var anim := _anim(r)
	var t := 0.0
	var worst := 0.0
	while t < 1.0:
		await get_tree().process_frame
		var d := get_process_delta_time()
		t += d
		r.global_position += Vector3(0, 0, -6.0 * d)
		cam.global_position = r.global_position + Vector3(0, 3, RobotAnim.NEAR + 8.0)
		worst = maxf(worst, absf(legs.position.y - rest.y))
	check(not anim._near, "a bot past NEAR is marked far")
	check(worst < 0.0001, "no hip drop / body motion past NEAR (%.4f)" % worst)
	anim.weapon_kick("weapon_r", 0.3, false)
	check(anim._kick_pv.y == 0.0, "no weapon kick past NEAR")
	r.queue_free()
	await _idle(0.1)


func _test_all_types() -> void:
	print("every locomotion type")
	var bots := []
	var i := 0
	for kind in LEGS_BY_TYPE:
		var lo := BIPED.duplicate()
		lo["legs"] = LEGS_BY_TYPE[kind]
		var r := _bot(lo, Vector3(i * 4.0 - 10.0, 0, 0))
		r.set_meta("kind", kind)
		bots.append(r)
		i += 1
	var t := 0.0
	while t < 1.2:
		await get_tree().process_frame
		var d := get_process_delta_time()
		t += d
		for r in bots:
			(r as Node3D).global_position += Vector3(0, 0, -5.0 * d)
			(r as Node3D).rotation.y += 1.2 * d   # turning: banks
		cam.global_position = Vector3(0, 6, (bots[0] as Node3D).global_position.z + 12.0)
	for r in bots:
		check(_all_finite((r as Robot).visual_root), "%s: no NaN while moving and turning" % String((r as Node).get_meta("kind")))
	await _idle(1.5)
	for r in bots:
		var ch: Node3D = (r as Robot).pivots["chassis"]
		check(absf(ch.rotation.x) < 0.03 and absf(ch.rotation.z) < 0.03, "%s: lean settles after stopping" % String((r as Node).get_meta("kind")))
