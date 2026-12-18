extends Node
## C30 step 1: every weapon part's model has its own behaviour in
## data/mechanics/weapons.json (no silent hitscan / club fallback), part data
## (`splash_radius`, `special`) reaches the shot, and rocket pods, the tesla
## Arc Caster, plasma and stagger shotguns actually fire that way in a fight.
##
## Run headless:  godot --headless --path . res://tests/weapon_models_test.tscn

const Cfg := preload("res://scripts/combat/combat_config.gd")
const DummyScript := preload("res://tests/combat_dummy.gd")
const ProjectileScript := preload("res://scripts/combat/projectile.gd")
const Fx := preload("res://scripts/combat/combat_fx.gd")
const Visuals := preload("res://scripts/combat/shot_visuals.gd")
const Tracer := preload("res://scripts/yard/tracer.gd")
const ReticleStyles := preload("res://scripts/fx/reticle_styles.gd")

const BEHAVIOURS := ["hitscan", "beam", "projectile", "flame", "grind", "charge", "combo"]
const BASE := {"chassis": "siege_body", "legs": "heavy_treads", "core": "reactor_core"}
const TARGET := {"chassis": "light_frame", "legs": "scout_wheels", "weapon_l": "scrap_rifle", "weapon_r": "buzz_saw", "core": "battery_core"}

var failures: int = 0
var checks: int = 0
var arena: Node3D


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


## Physics frames in TIMEOUT_S seconds: the most any poll below will wait.
const TIMEOUT_S := 5.0


func _timeout_frames() -> int:
	return int(ceil(TIMEOUT_S * Engine.physics_ticks_per_second))


## Awaits physics frames until `cond` is true or the timeout runs out.
## Returns whether it came true. Replaces fixed frame counts, which raced
## projectile flight / physics registration on slow or loaded machines.
func _poll(cond: Callable) -> bool:
	for i in _timeout_frames():
		if cond.call():
			return true
		await get_tree().physics_frame
	return bool(cond.call())


## Waits until every bot has landed on the ground and stopped moving, so the
## aim point read before firing is where the target still is on impact.
func _settle(bots: Array) -> void:
	var last: Array = []
	for b in bots:
		last.append((b as Node3D).global_position)
	var still := 0
	for i in _timeout_frames():
		await get_tree().physics_frame
		var moved := false
		for k in bots.size():
			var b: Robot = bots[k]
			if not b.is_on_floor() or b.global_position.distance_to(last[k]) > 0.001:
				moved = true
			last[k] = b.global_position
		still = 0 if moved else still + 1
		if still >= 3:
			return
	printerr("  WARN  bots never settled within %.0f s" % TIMEOUT_S)


func _total_hp(r: Robot) -> float:
	var t := 0.0
	for slot in r.parts:
		t += float(r.parts[slot]["hp"])
	return t


## `hp_mult` scales part health and only counts before setup(). Targets get
## TARGET_HP_MULT so no single shot can break their 50 hp core and kill them:
## a dead robot ignores specials (stagger/burn), and an aimed shot that
## happened to reach the core used to fail the stagger check at random.
const TARGET_HP_MULT := 10.0


func _bot(lo: Dictionary, team: String, pos: Vector3, hp_mult: float = TARGET_HP_MULT) -> Robot:
	var r: Robot = DummyScript.new()
	r.display_name = "%s bot" % team
	r.health_mult = hp_mult
	r.setup(lo, team, false)
	r.position = pos
	arena.add_child(r)
	return r


func _shooter(weapon_id: String) -> Robot:
	var lo := BASE.duplicate()
	lo["weapon_r"] = weapon_id
	var a := _bot(lo, "player", Vector3(0, 0.3, 0), 100.0)
	# These checks are about HOW each weapon model delivers damage, not
	# accuracy: zero the shooter's random spread cone (aim_mult scales base
	# spread, bloom and damaged-arm wobble) so every shot flies at its aim
	# point. Random spread was the main source of misses (an 8 deg shotgun
	# cone at 6 m, a 2.5 deg rocket cone at 16 m).
	a.stats["spread_mult"] = 0.0
	return a


func _clear() -> void:
	for c in arena.get_children():
		if c is Robot or c is Node3D and c.get_script() == ProjectileScript:
			c.queue_free()
	await _frames(3)


func _aim(r: Robot) -> Vector3:
	return (r.pivots["chassis"] as Node3D).global_position


func _run() -> void:
	print("== Scrapline weapon models test (C30) ==")
	GameState.save_path = "user://weapon_models_test_save.json"
	GameState.new_game()
	_test_data()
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
	_test_visual_paths()
	await _test_rocket_splash()
	await _test_arc_caster()
	await _test_plasma_burn()
	await _test_stagger_shotgun()
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


# ------------------------------------------------------------------ data
func _test_data() -> void:
	var weapons := 0
	var unmapped: Array = []
	var bad_beh: Array = []
	var no_family: Array = []
	var no_visual: Array = []
	var fams: Dictionary = ReticleStyles.data().get("families", {})
	for id in PartDB.parts:
		var p: Dictionary = PartDB.parts[id]
		if String(p.get("slot", "")) != "weapon":
			continue
		weapons += 1
		if p.get("kind") == "ranged" and not Visuals.MODELS.has(p.get("model")):
			no_visual.append(id)
		if not Cfg.has_model(p):
			unmapped.append("%s(%s)" % [id, p.get("model", "?")])
		var beh := String(Cfg.profile(p).get("behaviour", ""))
		if not beh in BEHAVIOURS:
			bad_beh.append("%s:%s" % [id, beh])
		if not fams.has(String(p.get("model", ""))):
			no_family.append(id)
	check(weapons >= 60, "parts catalog has the weapon parts (%d)" % weapons)
	check(unmapped.is_empty(), "every weapon part's model has its own behaviour, no fallback %s" % [unmapped])
	check(bad_beh.is_empty(), "every profile names a real behaviour %s" % [bad_beh])
	check(no_family.is_empty(), "every weapon model has a crosshair family %s" % [no_family])

	check(no_visual.is_empty(), "every ranged weapon model has a shot style %s" % [no_visual])

	var flock := Cfg.profile(PartDB.parts["flock_pod"])
	check(String(flock["behaviour"]) == "projectile", "Flock Rocket Pod is a projectile")
	check(is_equal_approx(float(flock["splash_radius"]), 2.5), "Flock Pod blast uses the part's own splash_radius (2.5 m)")
	check(float(flock.get("gravity", 1.0)) <= 0.5, "rockets fly straight (no shell drop)")
	check(is_equal_approx(float(Cfg.profile(PartDB.parts["bunkerbuster"])["splash_radius"]), 3.0), "Bunkerbuster uses its own 3.0 m splash")
	check(float(Cfg.profile(PartDB.parts["bunkerbuster"]).get("gravity", 0.0)) > 0.5, "howitzer shells still drop (ladder stays)")
	check(String(Cfg.profile(PartDB.parts["arc_caster"])["behaviour"]) == "beam", "tesla Arc Caster is an arcing beam")
	check(String(Cfg.profile(PartDB.parts["plasma_spitter"])["special"]) == "burn", "part special rides on the profile")
	check(String(Cfg.profile(PartDB.parts["ripsaw_bar"])["behaviour"]) == "grind", "chainsaw grinds")
	check(String(Cfg.profile(PartDB.parts["piston_ram"])["behaviour"]) == "charge", "ram charges")
	check(String(Cfg.profile(PartDB.parts["shock_prod"])["behaviour"]) == "combo", "prod combos")
	# The shared model entry must not be mutated by part overrides.
	check(not (Cfg.section("models")["plasma"] as Dictionary).has("special"), "overrides don't leak into the model entry")


# ---------------------------------------------------------------- live
func _test_visual_paths() -> void:
	var shifted := Node3D.new()
	shifted.position = Vector3(14.0, 3.0, -7.0)
	shifted.rotation.y = 0.65
	shifted.scale = Vector3(1.5, 0.9, 1.2)
	arena.add_child(shifted)
	var from := Vector3(11.0, 6.0, 6.0)
	var to := Vector3(21.0, 10.0, -14.0)
	var shot := Tracer.new()
	shot.setup(from, to, Color.GOLD, 0.08, "rifle")
	shifted.add_child(shot)
	check(shot.global_position.is_equal_approx(from), "travel tracer starts at the actual muzzle under a transformed parent")
	shot._process(0.05)
	check((shot.global_position - from).normalized().is_equal_approx((to - from).normalized()), "travelling tracer follows the resolved aim ray")

	var laser := Fx.make_beam(shifted, PartDB.get_part("ion_laser"), 0.1)
	Fx.update_beam(laser, from, to, 0.1)
	var line := laser.get_child(0) as MeshInstance3D
	check(line.to_global(Vector3(0, 0, 0.5)).is_equal_approx(from) and line.to_global(Vector3(0, 0, -0.5)).is_equal_approx(to),
		"pitched and yawed laser starts at the muzzle and ends at the hit")
	var tempest := PartDB.get_part("tempest_coil")
	var lightning := Fx.make_beam(shifted, tempest, 0.05)
	Fx.update_beam(lightning, from, to, 0.4)
	var first := lightning.get_child(0) as MeshInstance3D
	var last := lightning.get_child(lightning.get_child_count() - 1) as MeshInstance3D
	check(lightning.get_child_count() > 1 and not (-first.global_basis.z).normalized().is_equal_approx((to - from).normalized()),
		"Tempest Coil draws a jagged lightning bolt")
	check(first.to_global(Vector3(0, 0, 0.5)).is_equal_approx(from) and last.to_global(Vector3(0, 0, -0.5)).is_equal_approx(to),
		"lightning stays anchored at both ends")

	var rig := Node3D.new()
	shifted.add_child(rig)
	var loadout := BASE.duplicate()
	loadout["weapon_l"] = "gutter_scattergun"
	loadout["weapon_r"] = "hailstorm_pod"
	var build := RobotBuilder.build(rig, loadout, "player")
	var barrels: Dictionary = build["muzzles"]
	check((barrels["weapon_l"] as Node3D).position.is_equal_approx(Vector3(0.08, 0.03, -1.32)), "scattergun fires from one of its two barrels")
	check((barrels["weapon_r"] as Node3D).position.is_equal_approx(Vector3(-0.19, 0.61, -0.18)), "Hailstorm fires from an open launch tube")
	shifted.queue_free()


func _test_rocket_splash() -> void:
	var a := _shooter("flock_pod")
	var t1 := _bot(TARGET, "enemy", Vector3(-0.8, 0.3, -16))
	var t2 := _bot(TARGET, "enemy", Vector3(1.1, 0.3, -16))
	await _settle([a, t1, t2])
	var h1 := _total_hp(t1)
	var h2 := _total_hp(t2)
	var muzzle := (a.muzzles["weapon_r"] as Node3D).global_position
	a.fire_weapon("weapon_r", _aim(t1))
	var proj: Array = arena.get_children().filter(func(c: Node) -> bool: return c.get_script() == ProjectileScript)
	check(proj.size() == 1, "rocket pod launches a rocket (not hitscan)")
	if proj.size() == 1:
		check((proj[0] as Node3D).global_position.is_equal_approx(muzzle), "rocket starts at its launch tube before taking its first physics step")
	check(_total_hp(t1) == h1, "rocket has travel time")
	await _poll(func() -> bool: return _total_hp(t1) < h1 and _total_hp(t2) < h2)
	check(_total_hp(t1) < h1, "rocket hit the aimed bot (%.0f -> %.0f)" % [h1, _total_hp(t1)])
	check(_total_hp(t2) < h2, "rocket splash hit the bot beside it (%.0f -> %.0f)" % [h2, _total_hp(t2)])
	await _clear()


func _test_arc_caster() -> void:
	var a := _shooter("arc_caster")
	var t := _bot(TARGET, "enemy", Vector3(0.4, 0.3, -10))
	await _settle([a, t])
	var hp0 := _total_hp(t)
	var max_heat := 0.0
	for i in 30:
		a.fire_weapon("weapon_r", _aim(t))
		await _frames(1)
		max_heat = maxf(max_heat, t.heat)
	var beam: Node3D = a.weapons.state["weapon_r"]["beam"]
	check(beam != null and beam.visible, "Arc Caster draws its arc while held")
	check(_total_hp(t) < hp0, "Arc Caster arc damages (%.0f -> %.0f)" % [hp0, _total_hp(t)])
	check(max_heat > 0.0, "energy arc heats the target (%.1f)" % max_heat)
	await _clear()


func _test_plasma_burn() -> void:
	var a := _shooter("plasma_spitter")
	var t := _bot(TARGET, "enemy", Vector3(0.0, 0.3, -12))
	await _settle([a, t])
	a.fire_weapon("weapon_r", _aim(t))
	var burned: bool = await _poll(t.is_burning)
	check(burned, "Plasma Spitter's `burn` special ignites what it hits")
	await _clear()


func _test_stagger_shotgun() -> void:
	var a := _shooter("doublewide_breacher")
	var t := _bot(TARGET, "enemy", Vector3(0.0, 0.3, -6))
	await _settle([a, t])
	a.weapons.state.erase("weapon_r")
	var hp0 := _total_hp(t)
	a.fire_weapon("weapon_r", _aim(t))
	var staggered: bool = await _poll(func() -> bool: return t.stagger_timer > 0.0)
	check(_total_hp(t) < hp0, "Doublewide Breacher shot hits (%.0f -> %.0f)" % [hp0, _total_hp(t)])
	check(staggered, "Doublewide Breacher's `stagger` special staggers on hit")
	await _clear()
