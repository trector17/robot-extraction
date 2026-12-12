extends Node
## Combat systems test: weapon behaviours, knockback/stagger, venting,
## location damage. Builds a flat test arena and drives robots directly.
##
## Run headless:  godot --headless --path . res://tests/combat_test.tscn

const DummyScript := preload("res://tests/combat_dummy.gd")
const ProjectileScript := preload("res://scripts/combat/projectile.gd")

const PATROL := {"chassis": "brawler_hull", "legs": "walker_legs", "weapon_l": "scrap_rifle", "weapon_r": "ion_laser", "core": "reactor_core"}
const BRUTE := {"chassis": "brawler_hull", "legs": "heavy_treads", "weapon_l": "buzz_saw", "weapon_r": "power_fist", "core": "reactor_core"}
const SENTINEL := {"chassis": "siege_body", "legs": "heavy_treads", "weapon_l": "slug_cannon", "weapon_r": "ion_laser", "core": "overclock_core"}
const LIGHT := {"chassis": "light_frame", "legs": "scout_wheels", "weapon_l": "scrap_rifle", "weapon_r": "buzz_saw", "core": "battery_core"}
const FLAMER := {"id": "test_flamer", "name": "Test Flamer", "slot": "weapon", "kind": "ranged", "model": "flamer",
	"dmg_type": "energy", "damage": 4, "fire_rate": 10.0, "range": 8, "heat": 1.5, "spread": 12, "health": 50}
const BLADE := {"id": "test_blade", "name": "Test Blade", "slot": "weapon", "kind": "melee", "model": "blade",
	"dmg_type": "cutting", "damage": 12, "fire_rate": 3.0, "range": 3.0, "heat": 3, "spread": 0, "health": 60}

var failures: int = 0
var checks: int = 0
var arena: Node3D
var fired_count: int = 0


class Arena extends Node3D:
	func log_msg(_t: String) -> void:
		pass

	func spawn_part_pickup(_id: String, _pos: Vector3) -> void:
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


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _total_hp(r: Robot) -> float:
	var t := 0.0
	for slot in r.parts:
		t += float(r.parts[slot]["hp"])
	return t


func _bot(lo: Dictionary, team: String, pos: Vector3, rot_y: float = 0.0) -> Robot:
	var r: Robot = DummyScript.new()
	r.display_name = "%s bot" % team
	r.setup(lo, team, false)
	r.position = pos
	r.rotation.y = rot_y
	arena.add_child(r)
	return r


func _clear() -> void:
	for c in arena.get_children():
		if c is Robot or c is Node3D and c.get_script() == ProjectileScript:
			c.queue_free()
	await _frames(3)


func _aim(r: Robot, slot: String = "chassis") -> Vector3:
	return (r.pivots[slot] as Node3D).global_position


func _run() -> void:
	print("== Scrapline combat test ==")
	GameState.save_path = "user://combat_test_save.json"
	GameState.new_game()
	arena = Arena.new()
	arena.add_to_group("yard")
	add_child(arena)
	var ground := StaticBody3D.new()
	ground.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(120, 1, 120)
	cs.shape = bs
	cs.position = Vector3(0, -0.5, 0)
	ground.add_child(cs)
	arena.add_child(ground)

	await _test_beam()
	await _test_cannon()
	await _test_charge()
	await _test_ai_charge()
	await _test_knockback_stagger()
	await _test_vent()
	await _test_flamer()
	await _test_blade()
	await _test_backstab()
	await _test_damaged_parts()
	await _test_hitscan_bloom()

	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


# ------------------------------------------------------------------ beam
func _test_beam() -> void:
	var a := _bot(PATROL, "player", Vector3(0, 0.3, 0))
	var t := _bot(LIGHT, "enemy", Vector3(0.9, 0.3, -12))
	await _frames(3)
	fired_count = 0
	var cb := func(_s: String, _f: Vector3, _to: Vector3) -> void: fired_count += 1
	a.weapon_fired.connect(cb)
	var hp0 := _total_hp(t)
	var max_heat := 0.0
	var hp_mid := 0.0
	for i in 60:
		a.fire_weapon("weapon_r", _aim(t))
		await _frames(1)
		max_heat = maxf(max_heat, t.heat)
		if i == 5:
			hp_mid = _total_hp(t)
	var hp1 := _total_hp(t)
	check(hp_mid < hp0 and hp1 < hp_mid, "laser beam damages over time (%.0f -> %.0f -> %.0f)" % [hp0, hp_mid, hp1])
	check(max_heat > 0.0, "energy beam heats the target robot (peak %.1f)" % max_heat)
	check(fired_count >= 7 and fired_count <= 13, "beam weapon_fired throttled to ~10 Hz (%d in 1 s)" % fired_count)
	var beam: MeshInstance3D = a.weapons.state["weapon_r"]["beam"]
	check(beam != null and beam.visible, "beam mesh visible while firing")
	a.release_weapon("weapon_r", _aim(t))
	await _frames(2)
	check(not beam.visible, "beam hidden after release")
	await _clear()


# ---------------------------------------------------------------- cannon
func _test_cannon() -> void:
	var a := _bot(SENTINEL, "player", Vector3(0, 0.3, 0))
	var t1 := _bot(LIGHT, "enemy", Vector3(-1.2, 0.3, -18))
	var t2 := _bot(LIGHT, "enemy", Vector3(1.6, 0.3, -18))
	await _frames(3)
	var h1 := _total_hp(t1)
	var h2 := _total_hp(t2)
	var p2 := t2.global_position
	a.fire_weapon("weapon_l", _aim(t1))
	await _frames(2)
	var proj: Array = arena.get_children().filter(func(c: Node) -> bool: return c.get_script() == ProjectileScript)
	check(proj.size() == 1, "cannon spawns a physical projectile")
	check(_total_hp(t1) == h1, "projectile has travel time (no instant damage)")
	await _frames(40)
	check(_total_hp(t1) < h1, "slug hit the aimed bot (%.0f -> %.0f)" % [h1, _total_hp(t1)])
	check(_total_hp(t2) < h2, "splash damaged the second nearby bot (%.0f -> %.0f)" % [h2, _total_hp(t2)])
	check((h1 - _total_hp(t1)) > (h2 - _total_hp(t2)), "splash falls off (direct %.0f > splash %.0f)" % [h1 - _total_hp(t1), h2 - _total_hp(t2)])
	check(t2.global_position.distance_to(p2) > 0.05, "splash knocked the second bot back")
	await _clear()


# ---------------------------------------------------------------- charge
func _swing_damage(hold_frames: int) -> Array:
	var a := _bot(BRUTE, "player", Vector3(0, 0.3, 0))
	# Big target facing the attacker, so the swing lands on its front.
	var t := _bot(SENTINEL, "enemy", Vector3(0.9, 0.3, -3.0), PI)
	await _frames(3)
	var hp0 := _total_hp(t)
	for i in hold_frames:
		a.fire_weapon("weapon_r", _aim(t))
		await _frames(1)
	var charge := a.get_charge("weapon_r")
	a.release_weapon("weapon_r", _aim(t))
	var staggered := t.stagger_timer > 0.0 and not t.can_act()
	var dealt := hp0 - _total_hp(t)
	await _clear()
	return [dealt, staggered, charge]


func _test_charge() -> void:
	var tap: Array = await _swing_damage(1)
	var full: Array = await _swing_damage(65)
	check(float(tap[0]) > 0.0, "quick tap still lands a light hit (%.1f)" % tap[0])
	check(float(full[2]) >= 0.99, "holding fire charges to full (get_charge %.2f)" % full[2])
	check(float(full[0]) > float(tap[0]) * 1.6, "charged swing beats a tap (%.1f vs %.1f)" % [full[0], tap[0]])
	check(not bool(tap[1]) and bool(full[1]), "full charge staggers, tap does not")


func _test_ai_charge() -> void:
	var a := _bot(BRUTE, "enemy", Vector3(0, 0.3, 0))
	var t := _bot(LIGHT, "player", Vector3(0.9, 0.3, -2.6))
	await _frames(3)
	var hp0 := _total_hp(t)
	for i in 70:
		a.fire_weapon("weapon_r", _aim(t))
		await _frames(1)
	check(_total_hp(t) < hp0, "AI holding fire on a charge weapon auto-releases and hits")
	await _clear()


# ------------------------------------------------------ knockback/stagger
func _test_knockback_stagger() -> void:
	var light := _bot(LIGHT, "enemy", Vector3(-5, 0.3, 0))
	var heavy := _bot(SENTINEL, "enemy", Vector3(5, 0.3, 0))
	await _frames(3)
	var l0 := light.global_position
	var h0 := heavy.global_position
	light.apply_knockback(Vector3(0, 0, -10))
	heavy.apply_knockback(Vector3(0, 0, -10))
	await _frames(40)
	var ld := light.global_position.distance_to(l0)
	var hd := heavy.global_position.distance_to(h0)
	check(ld > 0.5, "knockback moves the target (%.2f m)" % ld)
	check(hd < ld, "heavier robot resists knockback (%.2f < %.2f m)" % [hd, ld])
	check(light.knock_velocity.length() < 1.0, "knockback decays")
	var d1 := light.stagger()
	check(d1 >= 0.3 and d1 <= 0.6 and not light.can_act(), "stagger blocks can_act (%.2f s)" % d1)
	var d2 := light.stagger()
	var d3 := light.stagger()
	var d4 := light.stagger()
	check(d2 < d1 and d3 < d2, "stagger has diminishing returns (%.2f, %.2f, %.2f)" % [d1, d2, d3])
	check(d4 == 0.0, "4th quick stagger is shrugged off (no stunlock)")
	await _frames(45)
	check(light.can_act(), "robot recovers from stagger")
	await _clear()


# ------------------------------------------------------------------ vent
func _test_vent() -> void:
	var a := _bot(LIGHT, "player", Vector3(0, 0.3, 0))
	var t := _bot(LIGHT, "enemy", Vector3(0.9, 0.3, -10))
	await _frames(3)
	a.heat = 80.0
	check(a.vent() and a.is_venting(), "vent() starts venting")
	fired_count = 0
	var cb := func(_s: String, _f: Vector3, _to: Vector3) -> void: fired_count += 1
	a.weapon_fired.connect(cb)
	a.fire_weapon("weapon_l", _aim(t))
	check(fired_count == 0, "cannot fire while venting")
	var legs0 := float(a.parts["legs"]["hp"])
	a.take_hit("legs", 10.0, "kinetic", t)
	# Chassis/head armor (robot builder tradeoffs) scales every hit.
	check(is_equal_approx(legs0 - float(a.parts["legs"]["hp"]), 12.5 * float(a.stats.get("armor_mult", 1.0))), "venting exposes radiators: +25%% damage taken (%.1f)" % (legs0 - float(a.parts["legs"]["hp"])))
	await _frames(70)
	check(a.heat < 20.0, "vent dumped heat (80 -> %.1f)" % a.heat)
	check(not a.is_venting(), "venting ends after ~1 s")
	a.fire_weapon("weapon_l", _aim(t))
	check(fired_count == 1, "can fire again after venting")
	await _clear()


# ---------------------------------------------------------------- flamer
func _test_flamer() -> void:
	var a := _bot(PATROL, "player", Vector3(0, 0.3, 0))
	a.parts["weapon_r"]["data"] = FLAMER
	var front := _bot(LIGHT, "enemy", Vector3(1.5, 0.3, -5))
	var behind := _bot(LIGHT, "enemy", Vector3(1.0, 0.3, 5))
	await _frames(3)
	var f0 := _total_hp(front)
	var b0 := _total_hp(behind)
	for i in 30:
		a.fire_weapon("weapon_r", _aim(front))
		await _frames(1)
	check(_total_hp(front) < f0, "flamer cone burns a target inside the cone (%.0f -> %.0f)" % [f0, _total_hp(front)])
	check(front.is_burning(), "flamer sets the target burning")
	check(_total_hp(behind) == b0, "flamer does not hit a bot behind the attacker")
	var flame: CPUParticles3D = a.weapons.state["weapon_r"]["flame"]
	check(flame != null and flame.emitting, "flame particles emit while firing")
	a.release_weapon("weapon_r", _aim(front))
	var f1 := _total_hp(front)
	await _frames(40)
	check(_total_hp(front) < f1, "burning keeps dealing damage after the flamer stops")
	await _clear()


# ----------------------------------------------------------------- blade
func _test_blade() -> void:
	var a := _bot(BRUTE, "player", Vector3(0, 0.3, 0))
	a.parts["weapon_r"]["data"] = BLADE
	var t := _bot(SENTINEL, "enemy", Vector3(1.0, 0.3, -3.0))
	await _frames(3)
	var dealt: Array[float] = []
	var cb := func(_t: Robot, _s: String, amount: float, _b: bool) -> void: dealt.append(amount)
	a.hit_landed.connect(cb)
	for i in 3:
		a.cooldowns["weapon_r"] = 0.0
		a.fire_weapon("weapon_r", _aim(t))
		await _frames(2)
	check(dealt.size() == 3, "blade landed 3 combo hits (%d)" % dealt.size())
	if dealt.size() == 3:
		check(dealt[2] > dealt[0] * 1.5, "3rd blade hit is a bonus finisher (%.1f vs %.1f)" % [dealt[2], dealt[0]])
	await _clear()


# -------------------------------------------------------------- backstab
func _test_backstab() -> void:
	var t := _bot(SENTINEL, "enemy", Vector3(0, 0.3, 0))
	var front := _bot(LIGHT, "player", Vector3(0, 0.3, -6))
	var back := _bot(LIGHT, "player", Vector3(0, 0.3, 6))
	await _frames(3)
	var c0 := float(t.parts["core"]["hp"])
	t.take_hit("core", 10.0, "kinetic", front)
	var c1 := float(t.parts["core"]["hp"])
	t.take_hit("core", 10.0, "kinetic", back)
	var c2 := float(t.parts["core"]["hp"])
	check(is_equal_approx(c0 - c1, 10.0 * float(t.stats.get("armor_mult", 1.0))), "core hit from the front: no bonus (%.1f)" % (c0 - c1))
	check((c1 - c2) > (c0 - c1) * 1.3, "core hit from behind: backstab bonus (%.1f)" % (c1 - c2))
	await _clear()


# --------------------------------------------------------- damaged parts
func _test_damaged_parts() -> void:
	var a := _bot(LIGHT, "player", Vector3(0, 0.3, 0))
	await _frames(3)
	var b0 := a.get_bloom("weapon_l")
	a.fire_weapon("weapon_l", Vector3(0, 1, -20))
	var cd0 := float(a.cooldowns["weapon_l"])
	a.parts["weapon_l"]["hp"] = float(a.parts["weapon_l"]["max_hp"]) * 0.1
	a.weapons.state["weapon_l"]["bloom"] = 0.0
	var b1 := a.get_bloom("weapon_l")
	a.cooldowns["weapon_l"] = 0.0
	a.fire_weapon("weapon_l", Vector3(0, 1, -20))
	var cd1 := float(a.cooldowns["weapon_l"])
	check(b1 > b0 + 3.0, "damaged arm loses accuracy (spread %.1f -> %.1f deg)" % [b0, b1])
	check(cd1 > cd0 * 1.2, "damaged arm fires slower (cooldown %.3f -> %.3f)" % [cd0, cd1])
	var s0 := a.move_speed()
	a.parts["legs"]["hp"] = float(a.parts["legs"]["max_hp"]) * 0.25
	var s1 := a.move_speed()
	a.parts["legs"]["hp"] = float(a.parts["legs"]["max_hp"]) * 0.05
	var s2 := a.move_speed()
	check(s1 < s0 and s2 < s1, "damaged locomotion slows progressively (%.1f, %.1f, %.1f)" % [s0, s1, s2])
	check(s2 > s0 * Robot.LEGS_DESTROYED_SPEED, "damaged legs still faster than destroyed ones")
	await _clear()


func _test_hitscan_bloom() -> void:
	var a := _bot(LIGHT, "player", Vector3(0, 0.3, 0))
	await _frames(3)
	var b0 := a.get_bloom("weapon_l")
	for i in 8:
		a.cooldowns["weapon_l"] = 0.0
		a.fire_weapon("weapon_l", Vector3(0, 1, -20))
	var b1 := a.get_bloom("weapon_l")
	check(b1 > b0 + 2.0, "sustained gunfire blooms spread (%.1f -> %.1f deg)" % [b0, b1])
	await _frames(40)
	check(a.get_bloom("weapon_l") < b1 * 0.5, "bloom recovers when you stop firing")
	a.heat = 90.0
	var t := _bot(LIGHT, "enemy", Vector3(0.9, 0.3, -6), PI)
	await _frames(3)
	var got: Array[float] = []
	var cb := func(_t: Robot, _s: String, amount: float, _b: bool) -> void: got.append(amount)
	a.hit_landed.connect(cb)
	a.heat = 90.0
	a.weapons.state["weapon_l"]["bloom"] = 0.0
	a.cooldowns["weapon_l"] = 0.0
	a.fire_weapon("weapon_l", _aim(t))
	# Rifle 9 dmg x kinetic-vs-chassis 1.2 = 10.8 normally; redline adds 15%.
	check(got.size() == 1 and got[0] > 9.0 * 1.2 * 1.1, "redline (>85%% heat) boosts weapon damage (%s)" % [got])
	await _clear()
