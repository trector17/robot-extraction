extends Node
## C69 melee magnetism: in the headset view a melee swing bends toward a
## hostile in a short cone, lunges to close the gap, soft-snaps the view and
## brackets the target; the drone cam, AI swingers, targets outside the cone
## and targets behind a wall get the plain swing.
## Run headless:  godot --headless --path . res://tests/melee_magnet_test.tscn

const DummyScript := preload("res://tests/combat_dummy.gd")
const Magnet := preload("res://scripts/combat/melee_magnet.gd")
const PilotCameraScript := preload("res://scripts/input/pilot_camera.gd")

const BLADE := {"id": "test_blade", "name": "Test Blade", "slot": "weapon", "kind": "melee", "model": "blade",
	"dmg_type": "cutting", "damage": 12, "fire_rate": 3.0, "range": 3.0, "heat": 3, "spread": 0, "health": 60}
const SAW := {"id": "test_saw", "name": "Test Saw", "slot": "weapon", "kind": "melee", "model": "saw",
	"dmg_type": "cutting", "damage": 20, "fire_rate": 5.0, "range": 3.0, "heat": 2, "spread": 0, "health": 60}
const TARGET := {"chassis": "siege_body", "legs": "heavy_treads", "weapon_l": "slug_cannon", "weapon_r": "ion_laser", "core": "overclock_core"}
const BRUTE := {"chassis": "brawler_hull", "legs": "heavy_treads", "weapon_l": "buzz_saw", "weapon_r": "power_fist", "core": "reactor_core"}


class YardStub extends Node3D:
	var run_over := false

	func _ready() -> void:
		add_to_group("yard")

	func log_msg(_text: String) -> void:
		pass

	func spawn_part_pickup(_id: String, _pos: Vector3) -> void:
		pass


var failures: int = 0
var checks: int = 0
var arena: YardStub


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _box(size: Vector3, pos: Vector3) -> void:
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	sb.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	sb.add_child(cs)
	sb.position = pos
	arena.add_child(sb)


func _setup() -> void:
	if arena:
		arena.queue_free()
		await _frames(3)
	arena = YardStub.new()
	add_child(arena)
	_box(Vector3(200, 1, 200), Vector3(0, -0.5, 0))


func _player() -> PlayerRobot:
	var p := PlayerRobot.new()
	p.health_mult = 50.0
	p.setup(PartDB.starter_loadout, "player")
	p.position = Vector3(0, 0.3, 0)
	arena.add_child(p)
	p.parts["weapon_r"]["data"] = BLADE
	p.weapons.state.clear()
	return p


func _enemy(dist: float, ang_deg: float) -> Robot:
	var r: Robot = DummyScript.new()
	r.display_name = "target"
	r.setup(TARGET, "enemy", false)
	var a := deg_to_rad(ang_deg)
	# + angle = to the player's left (yaw grows toward it).
	r.position = Vector3(-sin(a) * dist, 0.3, -cos(a) * dist)
	r.rotation.y = PI
	r.add_to_group("enemies")
	arena.add_child(r)
	return r


func _ahead(p: Robot) -> Vector3:
	return p.chest_point() + Vector3(0, 0, -10)


## One blade swing straight ahead. Returns [hits landed, player].
func _swing(p: PlayerRobot) -> int:
	var hits := [0]
	var cb := func(_t: Robot, _s: String, _a: float, _b: bool) -> void: hits[0] += 1
	p.hit_landed.connect(cb)
	p.cooldowns["weapon_r"] = 0.0
	p.fire_weapon("weapon_r", _ahead(p))
	p.hit_landed.disconnect(cb)
	return int(hits[0])


func _run() -> void:
	print("== C69 melee magnet test ==")
	GameState.save_path = "user://melee_magnet_test_save.json"
	GameState.new_game()
	PilotCameraScript.drone_view = false

	await _test_headset_pull()
	await _test_drone_cam()
	await _test_cone_and_wall()
	await _test_range_required()
	await _test_saw_range()
	await _test_ai_untouched()
	await _test_rival_target()

	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_headset_pull() -> void:
	await _setup()
	var p := _player()
	var t := _enemy(4.4, 20.0)
	await _frames(3)
	check(p.melee_magnet_active(), "headset view opts the player into melee magnetism")
	var d0 := Vector2(p.global_position.x - t.global_position.x, p.global_position.z - t.global_position.z).length()
	var yaw0 := p.yaw
	var hits := _swing(p)
	check(hits == 1, "blade swing at a target 4.4 m out, 20 deg left, connects (%d hit)" % hits)
	check(p.magnet_target == t and p.magnet_time > 0.0, "swing brackets the magnet target on the reticle")
	await _frames(20)
	var d1 := Vector2(p.global_position.x - t.global_position.x, p.global_position.z - t.global_position.z).length()
	check(d0 - d1 > 0.8, "lunge pulls the robot toward the target (%.2f -> %.2f m)" % [d0, d1])
	var turned := p.yaw - yaw0
	var snap := deg_to_rad(20.0) * Magnet.num("aim_snap", 0.5)
	check(turned > snap * 0.6 and turned < deg_to_rad(20.0), "view soft-snaps part way toward the target (%.1f deg)" % rad_to_deg(turned))
	await _frames(40)
	check(p.magnet_target == null, "bracket clears after bracket_time")
	p.queue_free()


func _test_drone_cam() -> void:
	await _setup()
	var p := _player()
	var t := _enemy(4.4, 20.0)
	await _frames(3)
	PilotCameraScript.drone_view = true
	check(not p.melee_magnet_active(), "drone cam turns melee magnetism off")
	var yaw0 := p.yaw
	var hits := _swing(p)
	check(hits == 1, "drone cam: the plain swing still lands on a target in reach (%d hits)" % hits)
	check(p.magnet_target == null and is_equal_approx(p.yaw, yaw0), "drone cam: no bracket, no view snap")
	PilotCameraScript.drone_view = false
	t.queue_free()
	p.queue_free()


func _test_cone_and_wall() -> void:
	await _setup()
	var p := _player()
	var wide := _enemy(3.5, 50.0)
	var far := _enemy(8.0, 0.0)
	await _frames(3)
	var fwd := Vector3.FORWARD
	check(Magnet.find_target(p, fwd, 4.5, 85.0).is_empty(), "targets outside the cone (50 deg) or past reach + half-depth (8 m) are ignored")
	wide.queue_free()
	far.queue_free()
	var t := _enemy(5.0, -10.0)
	await _frames(3)
	var found := Magnet.find_target(p, fwd, 4.5, 85.0)
	check(not found.is_empty() and found["robot"] == t and float(found["angle"]) < 0.0, "a target 10 deg right is picked with a negative (rightward) angle")
	check(absf(Magnet.bend(_fake_target(deg_to_rad(28.0)))) <= deg_to_rad(25.0) + 0.001, "bend is capped at max_bend_deg")
	_box(Vector3(4, 4, 0.4), Vector3(-0.8, 2.0, -2.6))
	await _frames(2)
	check(Magnet.find_target(p, fwd, 4.5, 85.0).is_empty(), "a wall between you and the target blocks the magnet")
	p.queue_free()


## Tyler 12/23: a swing needs the target within the weapon's reach as well as
## under the crosshair. Neither the headset magnet nor a crosshair on a far
## enemy may stretch it.
func _test_range_required() -> void:
	for headset in [true, false]:
		PilotCameraScript.drone_view = not headset
		var tag := "headset" if headset else "drone"
		await _setup()
		var p := _player()
		var near := _enemy(4.0, 0.0)
		await _frames(3)
		check(_swing(p) == 1, "%s: enemy 4.0 m dead ahead is inside blade reach and is hit" % tag)
		near.queue_free()
		p.queue_free()
		await _setup()
		p = _player()
		var out := _enemy(6.0, 0.0)
		await _frames(3)
		check(_swing(p) == 0, "%s: enemy 6.0 m dead ahead (crosshair on it) is out of reach and is not hit" % tag)
		out.queue_free()
		p.queue_free()
		await _setup()
		p = _player()
		var off := _enemy(6.0, 20.0)
		await _frames(3)
		check(_swing(p) == 0, "%s: enemy 6.0 m out, 20 deg off, is not pulled into reach by the swing" % tag)
		off.queue_free()
		p.queue_free()
		await _setup()
		p = _player()
		var far := _enemy(15.0, 0.0)
		await _frames(3)
		p.cooldowns["weapon_r"] = 0.0
		p.fire_weapon("weapon_r", far.chest_point())
		check(far.parts["chassis"]["hp"] >= far.parts["chassis"]["max_hp"] - 0.01, "%s: crosshair on an enemy 15 m away does no melee damage" % tag)
		far.queue_free()
		p.queue_free()
	PilotCameraScript.drone_view = false


func _total_hp(r: Robot) -> float:
	var sum := 0.0
	for slot in r.parts:
		sum += float(r.parts[slot]["hp"])
	return sum


## The Buzz Saw (held-fire grind sweep) obeys the same rule: Tyler's 12/23
## recording showed saw hits with the crosshair on a crate well out of reach.
func _test_saw_range() -> void:
	for case in [[3.0, true], [6.0, false], [12.0, false]]:
		await _setup()
		var p := _player()
		p.parts["weapon_r"]["data"] = SAW
		p.weapons.state.clear()
		var t := _enemy(float(case[0]), 0.0)
		await _frames(3)
		var hp0 := _total_hp(t)
		for i in 30:
			p.fire_weapon("weapon_r", _ahead(p))
			await _frames(1)
		var hurt := _total_hp(t) < hp0 - 0.01
		check(hurt == bool(case[1]), "saw held on an enemy %.0f m dead ahead %s (crosshair on it)" % [float(case[0]), "damages it" if bool(case[1]) else "does nothing"])
		t.queue_free()
		p.queue_free()


func _fake_target(angle: float) -> Dictionary:
	return {"robot": null, "angle": angle, "dist": 3.0}


func _test_ai_untouched() -> void:
	await _setup()
	var ai: Robot = DummyScript.new()
	ai.setup(BRUTE, "player", false)
	arena.add_child(ai)
	await _frames(2)
	check(not Magnet.active_for(ai), "robots without the opt-in (AI, dummies) never get the assist")
	ai.queue_free()


## Red Yard rivals leave "enemies" for "rivals"; the magnet still finds them.
func _test_rival_target() -> void:
	await _setup()
	var p := _player()
	var r := _enemy(4.6, 10.0)
	r.remove_from_group("enemies")
	r.add_to_group("rivals")
	r.team = "rival_test"
	await _frames(3)
	var found := Magnet.find_target(p, Vector3.FORWARD, 4.5, 85.0)
	check(not found.is_empty() and found["robot"] == r, "a rival (in \"rivals\", not \"enemies\") is a magnet target")
	var mate := _enemy(3.0, -25.0)
	mate.team = "player"
	await _frames(2)
	found = Magnet.find_target(p, Vector3.FORWARD, 4.5, 85.0)
	check(not found.is_empty() and found["robot"] == r, "a same-team robot is never a magnet target")
	p.queue_free()
