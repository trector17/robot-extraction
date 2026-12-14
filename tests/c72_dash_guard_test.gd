extends Node
## C72: dash graze and melee guard (scripts/combat/dash_guard.gd).
## Checks that the pilot's bot gets a DashGuard and a keyboard Guard
## action; that a dash opens a graze window in which hostile weapon hits do
## no damage, no shove and no stagger, the first graze refunds heat and
## charges Overdrive (once per dash), and hits land again after the window;
## that a cannon slug flies through a grazing bot; that a guard with a melee
## arm blocks the configured share of frontal melee / kinetic hits (not
## energy, not from behind), slows the bot and stops the arms firing; that
## a real melee swing right after raising the guard is parried (no damage,
## attacker staggered, Overdrive charged); that a gun-only build can't
## guard; that enemies are untouched; and that the controls line and HUD
## tag show it.
##
## Run headless:  godot --headless --path . res://tests/c72_dash_guard_test.tscn

const DummyScript := preload("res://tests/combat_dummy.gd")
const ProjectileScript := preload("res://scripts/combat/projectile.gd")
const ControlsConfig := preload("res://scripts/input/controls_config.gd")

const SAW_BOT := {"chassis": "brawler_hull", "legs": "walker_legs", "weapon_l": "scrap_rifle", "weapon_r": "buzz_saw", "core": "reactor_core"}
const GUN_BOT := {"chassis": "light_frame", "legs": "scout_wheels", "weapon_l": "scrap_rifle", "weapon_r": "scrap_rifle", "core": "battery_core"}


class YardStub extends Node3D:
	var run_over: bool = false

	func _ready() -> void:
		add_to_group("yard")

	func log_msg(_text: String) -> void:
		pass

	func spawn_part_pickup(_id: String, _pos: Vector3, _inst: Dictionary = {}) -> void:
		pass

	func add_alert(_amount: float, _reason: String = "") -> void:
		pass


var failures: int = 0
var checks: int = 0
var arena: YardStub
var player: PlayerRobot
var foe: Robot
var tags: Array[String] = []


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _physics(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _run() -> void:
	print("== C72 dash graze + melee guard test ==")
	GameState.save_path = "user://c72_test_save.json"
	HubState.save_path = "user://c72_test_hub.json"
	GameState.new_game()
	HubState.new_game()
	await _make_arena()
	_test_attach()
	await _test_graze()
	await _test_projectile_graze()
	await _test_graze_recast()
	await _test_guard()
	await _test_parry()
	await _test_no_melee()
	_test_hints()
	for p in [GameState.save_path, HubState.save_path]:
		SafeSave.remove_all(p)
	print("== %d checks, %d failed ==" % [checks, failures])
	print("C72 DASH GUARD TEST: ", "PASS" if failures == 0 else "FAIL")
	get_tree().quit(1 if failures > 0 else 0)


func _make_arena() -> void:
	arena = YardStub.new()
	add_child(arena)
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(200, 1, 200)
	cs.shape = bs
	cs.position = Vector3(0, -0.5, 0)
	ground.add_child(cs)
	arena.add_child(ground)
	player = PlayerRobot.new()
	player.health_mult = 20.0
	player.setup(PartDB.starter_loadout, "player")  # starter: scrap rifle + buzz saw
	player.position = Vector3(0, 0.3, 0)
	arena.add_child(player)
	player.controls_enabled = false
	player.set_physics_process(false)
	foe = _bot(SAW_BOT, Vector3(0, 0.3, -2.4), PI)  # in front, facing the player
	await _physics(3)
	var g := DashGuard.of(player)
	if g:
		g.defended.connect(func(kind: String, _a: float) -> void: tags.append(kind))


func _bot(lo: Dictionary, pos: Vector3, rot_y: float) -> Robot:
	var r: Robot = DummyScript.new()
	r.display_name = "Saw bot"
	r.health_mult = 20.0
	r.setup(lo, "enemy", false)
	r.position = pos
	r.rotation.y = rot_y
	arena.add_child(r)
	return r


func _hp(r: Robot) -> float:
	var t := 0.0
	for s in r.parts:
		t += float(r.parts[s]["hp"])
	return t


func _start_cd() -> CoreAbility:
	var a := CoreAbility.of(player)
	var cd := a.full_cooldown(a.ability_id)
	a.cooldowns[a.ability_id] = cd
	a.cooldown_total[a.ability_id] = cd
	a.charge_total = 0.0
	return a


## Damage `foe` deals with a weapon hit from `slot` (sets hit_weapon_slot
## like WeaponSystem does). Returns hp lost.
func _weapon_hit(slot: String, amount: float, dmg_type: String, attacker: Robot = null) -> float:
	var att := attacker if attacker != null else foe
	var hp0 := _hp(player)
	att.hit_weapon_slot = slot
	player.take_hit("chassis", amount, dmg_type, att)
	att.hit_weapon_slot = ""
	return hp0 - _hp(player)


func _reset_player() -> void:
	var g := DashGuard.of(player)
	g.graze_left = 0.0
	g.immune_left = 0.0
	g.force_guard = false
	player.heat = 0.0
	player.stagger_timer = 0.0
	player.knock_velocity = Vector3.ZERO
	player.dash_cooldown_left = 0.0
	foe.stagger_timer = 0.0


# ------------------------------------------------------------------ tests
func _test_attach() -> void:
	var g := DashGuard.of(player)
	check(g != null, "the pilot's bot gets a DashGuard")
	check(DashGuard.of(foe) == null and DashGuard.intercept(foe, "chassis", 10.0, "kinetic", player) == 10.0, "enemy bots have none and take hits unchanged")
	var has_key := false
	for ev in InputMap.action_get_events(DashGuard.ACTION):
		has_key = has_key or ev is InputEventKey
	check(has_key, "Guard action has a keyboard key (%s)" % ControlsConfig.section("guard").get("key", "?"))
	check(ControlsConfig.num("graze", "window", 0.0) > 0.0 and ControlsConfig.num("guard", "parry_window", 0.0) > 0.0, "graze + guard tuning in controls.json")
	check(String((ControlsConfig.section("pad_layout")).get("LT+RT", "")).contains("guard"), "pad layout documents LT+RT guard")


func _test_graze() -> void:
	_reset_player()
	var g := DashGuard.of(player)
	var a := _start_cd()
	player.heat = 50.0
	check(player.try_dash(), "dash fires")
	var heat_after_dash := player.heat
	check(g.graze_left > 0.0 and DashGuard.is_grazing(player), "dash opens the graze window (%.2fs)" % g.graze_left)
	tags.clear()
	var lost := _weapon_hit("weapon_l", 30.0, "kinetic")
	check(lost == 0.0, "hitscan hit inside the window does no damage")
	check(g.grazes == 1 and tags == ["graze"], "graze scored and signalled (%s)" % [tags])
	var refund := ControlsConfig.num("graze", "heat_refund", 10.0)
	check(absf((heat_after_dash - player.heat) - refund) < 0.01, "graze refunds %.0f heat (%.1f -> %.1f)" % [refund, heat_after_dash, player.heat])
	check(a.charge_total > 0.0, "graze charges Overdrive (%.2fs)" % a.charge_total)
	var charged := a.charge_total
	lost = _weapon_hit("weapon_r", 20.0, "cutting")
	check(lost == 0.0 and g.grazes == 2 and a.charge_total == charged and tags.size() == 1, "second graze in the same dash is safe but pays nothing")
	check(player.stagger(0.5) == 0.0 and player.stagger_timer == 0.0, "no stagger while grazing")
	player.apply_knockback(Vector3(10, 0, 0))
	check(player.knock_velocity == Vector3.ZERO, "no knockback while grazing")
	lost = _hp(player)
	player.take_hit("chassis", 5.0, "burn", foe)
	check(_hp(player) < lost, "burn ticks are not grazed")
	await _physics(int(ceil(ControlsConfig.num("graze", "window", 0.12) * 60.0)) + 3)
	check(not DashGuard.is_grazing(player), "graze window closes")
	lost = _weapon_hit("weapon_l", 30.0, "kinetic")
	check(lost > 0.0, "hits land again after the window (%.1f)" % lost)


func _test_projectile_graze() -> void:
	_reset_player()
	var g := DashGuard.of(player)
	g.graze_left = 5.0  # hold the window open for the slug's flight
	g.graze_rewarded = false
	var hp0 := _hp(player)
	var shooter := _bot(SAW_BOT, Vector3(6, 0.3, 0), -PI / 2.0)
	await _physics(2)
	var proj: Node3D = ProjectileScript.new()
	arena.add_child(proj)
	var from := shooter.chest_point() + Vector3(-1.0, 0, 0)
	var vel := (player.chest_point() - from).normalized() * 60.0
	vel.y = 0.0
	proj.call("setup", shooter, "weapon_l", from, vel,
		{"gravity": 0.0, "splash_radius": 0.5, "direct_stagger": true}, 40.0, "kinetic", 40.0)
	var grazes0 := g.grazes
	await _physics(12)
	check(_hp(player) == hp0, "cannon slug does no damage to a grazing bot")
	check(g.grazes > grazes0, "slug counted as a graze")
	check(is_instance_valid(proj) and (proj.global_position.x < player.global_position.x - 0.5 or bool(proj.get("exploded"))), "slug flew on past the bot (x %.1f)" % (proj.global_position.x if is_instance_valid(proj) else -99.0))
	check(player.stagger_timer == 0.0, "no direct-hit stagger from the grazed slug")
	if is_instance_valid(proj):
		proj.queue_free()
	shooter.queue_free()
	g.graze_left = 0.0
	await _physics(2)


## A slug that grazes past the bot still hits a wall right behind it in
## the same physics step (the segment is re-cast without the grazer).
func _test_graze_recast() -> void:
	_reset_player()
	var g := DashGuard.of(player)
	g.graze_left = 5.0
	var wall := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.4, 6, 6)
	cs.shape = bs
	wall.add_child(cs)
	arena.add_child(wall)
	wall.global_position = Vector3(-2.5, 1.5, 0)
	var shooter := _bot(SAW_BOT, Vector3(6, 0.3, 0), -PI / 2.0)
	await _physics(2)
	var proj: Node3D = ProjectileScript.new()
	arena.add_child(proj)
	var from := shooter.chest_point() + Vector3(-1.0, 0, 0)
	var vel := Vector3(-600.0, 0, 0)  # one step spans the bot and the wall
	from.z = player.chest_point().z
	proj.call("setup", shooter, "weapon_l", from, vel,
		{"gravity": 0.0, "splash_radius": 0.5, "direct_stagger": true}, 40.0, "kinetic", 40.0)
	var grazes0 := g.grazes
	var seen := {"exploded": false, "x": 99.0}
	proj.tree_exiting.connect(func() -> void:
		seen["exploded"] = bool(proj.get("exploded"))
		seen["x"] = proj.global_position.x)
	await _physics(2)
	var exploded: bool = seen["exploded"]
	var px: float = seen["x"]
	check(g.grazes > grazes0, "fast slug grazed the bot")
	check(exploded and absf(px - (-2.3)) < 0.15, "slug still hit the wall just behind the grazer (x %.2f)" % px)
	if is_instance_valid(proj):
		proj.queue_free()
	shooter.queue_free()
	wall.queue_free()
	g.graze_left = 0.0
	await _physics(2)


func _test_guard() -> void:
	_reset_player()
	var g := DashGuard.of(player)
	check(g.has_melee_arm() and g.melee_slot() == "weapon_r", "starter build's buzz saw counts as a melee arm")
	var open_melee := _weapon_hit("weapon_r", 20.0, "cutting")
	var open_kin := _weapon_hit("weapon_l", 20.0, "kinetic")
	var open_energy := _weapon_hit("weapon_l", 20.0, "energy")
	var speed0 := player.move_speed()
	g.force_guard = true
	# The fire check runs before the DashGuard child's physics tick: a fresh
	# guard press must block it in the same frame.
	check(not player._fire_input_allowed() and g.guarding, "fresh guard press blocks fire in the same frame")
	await _physics(2)
	check(g.guarding, "holding Guard raises the guard")
	check(DashGuard.blocks_fire(player) and not player._fire_input_allowed(), "arms don't fire with the guard up")
	check(absf(player.move_speed() / speed0 - ControlsConfig.num("guard", "move_mult", 0.65)) < 0.01, "guard slows the bot (x%.2f)" % (player.move_speed() / speed0))
	check(player.heat > 0.0, "holding the guard builds heat")
	var field := player.get_node_or_null("GuardField") as MeshInstance3D
	check(field != null and field.visible, "guard field is shown")
	g.guard_time = 5.0  # past the parry window: plain block
	tags.clear()
	var heat0 := player.heat
	var blocked := _weapon_hit("weapon_r", 20.0, "cutting")
	var share := ControlsConfig.num("guard", "melee_block", 0.6)
	check(absf(blocked - open_melee * (1.0 - share)) < 0.05, "frontal melee hit blocked %.0f%% (%.1f of %.1f)" % [share * 100.0, blocked, open_melee])
	check(tags == ["block"] and g.blocks == 1 and player.heat > heat0, "block signalled and costs heat")
	var kin := _weapon_hit("weapon_l", 20.0, "kinetic")
	var kshare := ControlsConfig.num("guard", "kinetic_block", 0.25)
	check(absf(kin - open_kin * (1.0 - kshare)) < 0.05, "frontal kinetic hit blocked %.0f%% (%.1f of %.1f)" % [kshare * 100.0, kin, open_kin])
	var en := _weapon_hit("weapon_l", 20.0, "energy")
	check(absf(en - open_energy) < 0.05, "energy hits are not blocked (%.1f)" % en)
	foe.global_position = Vector3(0, 0.3, 2.4)  # behind
	var back := _weapon_hit("weapon_r", 20.0, "cutting")
	check(back > blocked + 0.5, "no block from behind (%.1f vs %.1f)" % [back, blocked])
	foe.global_position = Vector3(0, 0.3, -2.4)
	player.vent()
	await _physics(2)
	check(not g.guarding, "no guard while venting")
	player.status.vent_timer = 0.0
	g.force_guard = false
	await _physics(2)
	check(not g.guarding and (field == null or not field.visible or g._flash > 0.0), "guard drops on release")
	check(absf(player.move_speed() - speed0) < 0.01, "speed back to normal")


func _test_parry() -> void:
	_reset_player()
	await _physics(4)
	var g := DashGuard.of(player)
	var a := _start_cd()
	g.force_guard = true
	await _physics(2)
	check(g.guarding and g.guard_time <= ControlsConfig.num("guard", "parry_window", 0.22), "guard just raised (%.2fs)" % g.guard_time)
	tags.clear()
	var hp0 := _hp(player)
	foe.cooldowns["weapon_r"] = 0.0
	foe.fire_weapon("weapon_r", player.chest_point())  # a real saw swing (WeaponSystem sweep)
	check(_hp(player) == hp0, "melee swing right after raising the guard does no damage")
	check(g.parries >= 1 and tags.has("parry"), "parry scored (%s)" % [tags])
	check(foe.stagger_timer > 0.0, "attacker staggered (%.2fs)" % foe.stagger_timer)
	check(a.charge_total > 0.0, "parry charges Overdrive (%.2fs)" % a.charge_total)
	check(DashGuard.immune(player), "brief shove/stagger immunity after a parry")
	g.force_guard = false
	await _physics(2)


func _test_no_melee() -> void:
	var gun: PlayerRobot = PlayerRobot.new()
	gun.setup(GUN_BOT, "player")
	gun.position = Vector3(20, 0.3, 0)
	arena.add_child(gun)
	gun.controls_enabled = false
	gun.set_physics_process(false)
	await _physics(2)
	var g := DashGuard.of(gun)
	g.force_guard = true
	await _physics(2)
	check(not g.has_melee_arm() and not g.guarding, "a gun-only build can't guard")
	check(not DashGuard.blocks_fire(gun), "gun-only build still fires")
	gun.queue_free()


func _test_hints() -> void:
	var st := {"guard": true}
	var kb := ControlHints.build_text(st, false)
	var pad := ControlHints.build_text(st, true)
	check(kb.contains("guard") and kb.contains("Ctrl"), "controls line shows the keyboard guard (%s)" % kb.get_slice("guard", 0).right(14))
	check(pad.contains("LT+RT guard"), "controls line shows the pad chord")
	check(not ControlHints.build_text({}, false).contains("guard"), "no guard hint without a melee arm")
	var hud := Hud.new()
	add_child(hud)
	hud.bind(player)
	hud.on_player_defended("parry", 10.0)
	check(hud.reticle.tag_text == "PARRY" and hud.reticle.tag_t > 0.0, "HUD reticle flashes PARRY")
	hud.on_player_defended("graze", 10.0)
	check(hud.reticle.tag_text == "GRAZE", "HUD reticle flashes GRAZE")
	hud.queue_free()
