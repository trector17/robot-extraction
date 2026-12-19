extends Node
## Tyler 12/18 #6: "Companion bot should not be able to die and enemies
## should not attack it." The player's companion in a raid:
##   - ignores every kind of damage (direct hits, lethal hits, splash, burn,
##     zone / storm energy hits with no attacker, knockback, stagger);
##   - has no live hitboxes, so weapon rays and projectiles pass through;
##   - is never chosen as a target: enemy target / player_target /
##     last_attacker, hearing, rival picks, the boss (robot.target), gadget
##     sentries, melee magnet / flame cones all skip it or redirect to the
##     pilot it serves;
##   - an ordinary companion (not the player's) is still a normal robot.
##
## Run headless:  godot --headless --path . res://tests/raid_companion_test.tscn
## Uses its own save file, so your real save is untouched.

const YardScript := preload("res://scripts/yard/yard.gd")
const ProjectileScript := preload("res://scripts/combat/projectile.gd")
const SentryScript := preload("res://scripts/gadgets/sentry_pod.gd")

var checks := 0
var failures := 0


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


func _secs(t: float) -> void:
	await get_tree().create_timer(t).timeout


func _total_hp(r: Robot) -> float:
	var t := 0.0
	for slot in r.parts:
		t += float(r.parts[slot]["hp"])
	return t


func _run() -> void:
	print("== Raid companion test ==")
	GameState.save_path = "user://raid_companion_test_save.json"
	GameState.new_game()
	await _test_raid()
	_test_ordinary_companion()
	SafeSave.remove_all(GameState.save_path)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_raid() -> void:
	GameState.deploying_junk = false
	GameState.companion = {}
	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	var player: PlayerRobot = yard.player
	player.controls_enabled = false
	var comps := get_tree().get_nodes_in_group("companions")
	check(comps.size() == 1, "one companion spawned")
	if comps.is_empty():
		yard.queue_free()
		return
	var bot: CompanionRobot = comps[0]
	check(bot.untouchable and bot.is_in_group(Robot.PLAYER_COMPANION_GROUP) and Robot.is_untouchable(bot),
		"the player's companion is flagged untouchable")
	check(not Robot.is_untouchable(player), "the pilot is not untouchable")
	var foe: EnemyRobot = null
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
		if foe == null:
			foe = e
		else:
			(e as Node3D).global_position.y = -60.0
	# Player far away, foe right next to the companion.
	player.global_position += Vector3(40, 0, 40)
	bot.set_physics_process(false)
	bot.global_position = Vector3(0, 0.3, 0)
	foe.global_position = Vector3(0, 0.3, -4)
	await _frames(3)
	var hp0 := _total_hp(bot)

	# ------------------------------------------------------------- damage
	bot.take_hit("core", 9999.0, "kinetic", foe)
	bot.take_hit("chassis", 9999.0, "cutting", foe)
	check(not bot.dead and is_equal_approx(_total_hp(bot), hp0), "lethal direct hits do nothing")
	bot.take_hit("chassis", 9999.0, "energy", null)
	check(not bot.dead and is_equal_approx(_total_hp(bot), hp0), "storm / zone / lightning energy hits (no attacker) do nothing")
	bot.ignite(5.0, 50.0, 10.0, foe)
	await _secs(0.6)
	check(not bot.is_burning() and is_equal_approx(_total_hp(bot), hp0), "burn never sticks")
	bot.apply_knockback(Vector3(30, 0, 0))
	check(bot.stagger(0.6) == 0.0 and bot.stagger_timer <= 0.0, "no stagger")
	check(bot.knock_velocity.length() < 0.01, "no knockback")
	for s in bot.parts:
		check(not bool(bot.parts[s]["destroyed"]), "part %s intact" % s)

	# Weapon rays pass through: a ray through the companion's chest hits no hitbox of it.
	var from: Vector3 = bot.chest_point() + Vector3(0, 0, -2.5)
	var to: Vector3 = bot.chest_point() + Vector3(0, 0, 2.5)
	var q := PhysicsRayQueryParameters3D.create(from, to, Robot.RAY_MASK, [])
	q.collide_with_areas = true
	q.collide_with_bodies = true
	var hit := bot.get_world_3d().direct_space_state.intersect_ray(q)
	var hit_bot: bool = not hit.is_empty() and hit["collider"] is Area3D and (hit["collider"] as Area3D).get_meta("robot", null) == bot
	check(not hit_bot, "weapon rays (hitscan / beams / projectiles) pass through the companion")
	var r: Dictionary = foe.weapons._ray(from, to)
	check(r["robot"] != bot, "enemy WeaponSystem ray never reports the companion")
	for a in bot.hitboxes:
		check(a.collision_layer == 0, "hitbox %s off the hitbox layer" % a.name)

	# Splash: an enemy shell bursting at the companion's feet.
	var shell: Node3D = ProjectileScript.new()
	yard.add_child(shell)
	shell.setup(foe, "weapon_l", bot.global_position + Vector3(0, 1.5, -1.0), Vector3(0, -30, 10),
		{"splash_radius": 6.0, "splash_mult": 1.0, "gravity": 0.0}, 500.0, "kinetic", 50.0)
	await _frames(10)
	check(not bot.dead and is_equal_approx(_total_hp(bot), hp0), "splash damage does nothing")

	# Flame cones, gadget explosions, melee magnet, shoulder rams.
	var cone: Array = foe.weapons.cone_targets(foe.chest_point(), (bot.chest_point() - foe.chest_point()).normalized(), 10.0, 60.0)
	check(cone.all(func(e: Dictionary) -> bool: return e["robot"] != bot), "flame / purge cones skip the companion")
	check(not GadgetEffects.is_hostile(foe, bot), "enemy gadgets don't treat the companion as hostile")
	check(not foe.weapons._hostile(bot), "enemy weapons don't treat the companion as hostile")

	# ------------------------------------------------------------ targeting
	foe.target = bot
	check(foe.target == player, "assigning the companion as a target redirects to the pilot")
	foe.player_target = bot
	check(foe.player_target == player, "player_target never holds the companion")
	foe.target = null
	foe._on_damaged("chassis", bot)
	check(foe.last_attacker != bot and foe.target != bot, "a companion shot never makes the enemy target it")
	check(foe.target == player, "...it turns on the companion's pilot instead")
	if foe.brain:
		foe.target = null
		foe.brain.hear_enemy(bot, bot.global_position, 4.0)
		check(foe.target != bot, "hearing the companion fire doesn't target it")
	check(Robot.aggro_redirect(bot) == player and Robot.aggro_redirect(player) == player and Robot.aggro_redirect(null) == null,
		"aggro_redirect: companion -> pilot, others unchanged")

	# Rival pilots never pick the companion.
	var rival := RivalRobot.new()
	check(not rival.is_hostile(bot), "rivals don't count the companion as hostile")
	check(rival.is_hostile(player), "rivals still count the pilot as hostile")
	rival.free()

	# Enemy-owned sentry pod near the companion, pilot far away.
	var sentry: Node3D = SentryScript.new()
	sentry.setup(foe, "sentry_pod")
	yard.add_child(sentry)
	sentry.global_position = bot.global_position + Vector3(3, 0, 0)
	await _frames(2)
	check(sentry._pick_target() != bot, "enemy sentries never pick the companion")
	sentry.queue_free()

	# Live AI for a few seconds: enemy awake next to the companion, pilot far.
	foe.set_physics_process(true)
	if foe.brain:
		foe.target = bot
		foe.brain.alert(false)
	var ever := false
	for _i in 120:
		await get_tree().physics_frame
		if foe.target == bot or foe.last_attacker == bot or foe.player_target == bot:
			ever = true
	check(not ever, "an aware enemy next to the companion never targets it (2 s)")
	check(not bot.dead and is_equal_approx(_total_hp(bot), hp0), "companion still at full health after the fight")
	check(not yard.run_over, "run continues")
	yard.queue_free()
	await _frames(3)


## A companion that isn't the player's (e.g. a future enemy-owned one) is an
## ordinary robot: it takes damage and can be targeted.
func _test_ordinary_companion() -> void:
	var other := CompanionRobot.new()
	other.configure(CompanionData.default_companion())
	add_child(other)
	check(not other.untouchable and not other.is_in_group(Robot.PLAYER_COMPANION_GROUP), "a plain CompanionRobot is not untouchable")
	var hp := _total_hp(other)
	other.take_hit("chassis", 5.0, "kinetic", null)
	check(_total_hp(other) < hp, "a plain CompanionRobot still takes damage")
	check(Robot.aggro_redirect(other) == other, "a plain CompanionRobot can still be targeted")
	other.queue_free()
