extends Node
## C73: shoulder ram when both arms are gone. With arms, fire works as
## before and no ram exists. With both arms destroyed, fire starts a charge
## (heat, cooldown) that moves the bot forward, hits the first hostile in
## front (chassis damage, shove, stagger) and stops; the cooldown blocks a
## second ram; a whiff ends after the charge time; teammates are ignored;
## the HUD plate shows and the warning line is logged once.
##
## Run headless:  godot --headless --path . res://tests/shoulder_ram_test.tscn

const DummyScript := preload("res://tests/combat_dummy.gd")
const ShoulderRam := preload("res://scripts/combat/shoulder_ram.gd")
const RamHint := preload("res://scripts/ui/ram_hint.gd")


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


class HudStub extends Node:
	var player: Robot
	var logs: Array = []

	func log_msg(text: String, _cat: String = "") -> void:
		logs.append(text)

	func modal_open() -> bool:
		return false


var failures: int = 0
var checks: int = 0
var arena: YardStub
var player: PlayerRobot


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
	await get_tree().process_frame
	await get_tree().process_frame


func _hp(r: Robot) -> float:
	var t := 0.0
	for slot in r.parts:
		t += float(r.parts[slot]["hp"])
	return t


func _run() -> void:
	print("== C73 shoulder ram test ==")
	GameState.save_path = "user://c73_test_save.json"
	HubState.save_path = "user://c73_test_hub.json"
	GameState.new_game()
	HubState.new_game()
	arena = YardStub.new()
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

	player = PlayerRobot.new()
	player.health_mult = 20.0
	player.setup(PartDB.starter_loadout, "player")
	player.position = Vector3(0, 0.3, 0)
	arena.add_child(player)
	player.controls_enabled = false  # no input; robot_tick + knockback still run
	await _frames(3)

	_test_data()
	await _test_with_arms()
	await _test_ram_hits()
	await _test_whiff_and_team()
	await _test_wall_blocks()
	await _test_vent_cancels()
	await _test_hint()

	for p in [GameState.save_path, HubState.save_path]:
		SafeSave.remove_all(p)
	print("== %d checks, %d failed ==" % [checks, failures])
	print("C73 SHOULDER RAM TEST: ", "PASS" if failures == 0 else "FAIL")
	get_tree().quit(1 if failures > 0 else 0)


func _enemy(pos: Vector3, team: String = "enemy") -> Robot:
	var r: Robot = DummyScript.new()
	r.display_name = "%s dummy" % team
	r.health_mult = 10.0
	r.setup(PartDB.enemy_types["scav"]["loadout"], team, false)
	r.position = pos
	arena.add_child(r)
	return r


func _test_data() -> void:
	for k in ["damage", "knockback", "speed", "duration", "cooldown", "heat", "hit_range"]:
		check(ShoulderRam.num(k, -1.0) > 0.0, "weapons.json shoulder_ram.%s is set (%.2f)" % [k, ShoulderRam.num(k, -1.0)])


func _test_with_arms() -> void:
	check(not ShoulderRam.arms_gone(player), "starter bot has arms: no ram")
	player.fire_weapon("weapon_l", player.global_position + Vector3(0, 1, -10))
	await _frames(1)
	check(player._shoulder_ram == null, "firing with arms never makes a ram")
	player.release_all_weapons()
	player._destroy_part("weapon_l", "kinetic")
	check(not ShoulderRam.arms_gone(player), "one arm left: still no ram")
	player._destroy_part("weapon_r", "kinetic")
	check(ShoulderRam.arms_gone(player), "both arms destroyed: arms_gone")
	await _frames(int(Engine.physics_ticks_per_second))  # let the gun cooldown / heat settle


func _test_ram_hits() -> void:
	player.heat = 0.0
	player.global_position = Vector3(0, 0.3, 0)
	var foe := _enemy(Vector3(0, 0.3, -4.0))
	await _frames(3)
	var hp0 := _hp(foe)
	var chassis0 := float(foe.parts["chassis"]["hp"])
	var z0 := player.global_position.z
	var hits: Array = []
	var ram: Node = player.shoulder_ram()
	ram.connect("rammed", func(t: Robot, amt: float) -> void: hits.append([t, amt]))
	player.fire_weapon("weapon_r", foe.chest_point())
	check(ram.is_charging(), "fire with no arms starts a charge")
	check(player.heat > 0.0, "ram costs heat (%.1f)" % player.heat)
	check(float(ram.cooldown_left) > 0.0, "ram goes on cooldown")
	var stag := false
	for i in 30:
		await get_tree().physics_frame
		stag = stag or foe.stagger_timer > 0.0
		if not hits.is_empty():
			break
	await _frames(2)
	check(hits.size() == 1 and hits[0][0] == foe, "ram connects with the hostile ahead (%d hits)" % hits.size())
	check(player.global_position.z < z0 - 0.8, "rammer charged forward (%.2f -> %.2f)" % [z0, player.global_position.z])
	check(_hp(foe) < hp0, "target took damage (%.0f -> %.0f)" % [hp0, _hp(foe)])
	check(float(foe.parts["chassis"]["hp"]) < chassis0, "damage lands on the chassis")
	check(stag or foe.stagger_timer > 0.0, "target staggered")
	check(foe.knock_velocity.z < -0.1 or foe.global_position.z < -4.05, "target shoved away (kv %.2f, z %.2f)" % [foe.knock_velocity.z, foe.global_position.z])
	check(not ram.is_charging(), "charge stops on the first hit")
	check(not ram.call("try_ram", foe.chest_point()), "cooldown blocks an instant second ram")
	check(float(ram.call("ready_ratio")) < 1.0, "ready ratio shows the recharge")
	await _frames(int(ShoulderRam.num("cooldown", 1.4) * Engine.physics_ticks_per_second) + 4)
	check(float(ram.call("ready_ratio")) >= 1.0, "ram recharges after the cooldown")
	# Heavier rammer hits harder (weight factor).
	var light := float(player.stats.get("weight", 50.0))
	player.stats["weight"] = light * 2.0
	var hp1 := _hp(foe)
	player.heat = 0.0
	player.global_position = foe.global_position + Vector3(0, 0, 2.5)
	await _frames(2)
	hits.clear()
	player.fire_weapon("weapon_l", foe.chest_point())
	for i in 30:
		await get_tree().physics_frame
		if not hits.is_empty():
			break
	var heavy_dmg := hp1 - _hp(foe)
	check(hits.size() == 1 and heavy_dmg > (hp0 - hp1) * 1.3,
		"double weight rams harder (%.1f vs %.1f)" % [heavy_dmg, hp0 - hp1])
	player.stats["weight"] = light
	foe.queue_free()
	await _frames(int(ShoulderRam.num("cooldown", 1.4) * Engine.physics_ticks_per_second) + 4)


func _test_whiff_and_team() -> void:
	player.heat = 0.0
	player.global_position = Vector3(10, 0.3, 0)
	var mate := _enemy(Vector3(10, 0.3, -2.0), "player")
	await _frames(3)
	var hp0 := _hp(mate)
	var ram: Node = player.shoulder_ram()
	var hits: Array = []
	ram.connect("rammed", func(t: Robot, _a: float) -> void: hits.append(t))
	check(ram.call("try_ram", mate.chest_point()), "ram starts toward a teammate")
	await _frames(int(ShoulderRam.num("duration", 0.3) * Engine.physics_ticks_per_second) + 3)
	check(hits.is_empty() and is_equal_approx(_hp(mate), hp0), "teammates are never rammed")
	check(not ram.is_charging(), "a whiff ends after the charge time")
	mate.queue_free()
	await _frames(int(ShoulderRam.num("cooldown", 1.4) * Engine.physics_ticks_per_second) + 4)
	player.stagger_timer = 0.5
	check(not ram.call("try_ram", player.global_position + Vector3(0, 1, -5)), "no ram while staggered")
	player.stagger_timer = 0.0


## Review fix: a wall between rammer and target blocks the hit (line of sight).
func _test_wall_blocks() -> void:
	player.heat = 0.0
	player.global_position = Vector3(20, 0.3, 0)
	var foe := _enemy(Vector3(20, 0.3, -1.9))
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(4, 4, 0.2)
	cs.shape = bs
	wall.add_child(cs)
	wall.position = Vector3(20, 2.0, -0.95)
	arena.add_child(wall)
	await _frames(3)
	var hp0 := _hp(foe)
	var ram: Node = player.shoulder_ram()
	var hits: Array = []
	ram.connect("rammed", func(t: Robot, _a: float) -> void: hits.append(t))
	check(ram.call("try_ram", foe.chest_point()), "ram starts toward a foe behind a wall")
	await _frames(int(ShoulderRam.num("duration", 0.3) * Engine.physics_ticks_per_second) + 3)
	check(hits.is_empty() and is_equal_approx(_hp(foe), hp0), "a wall blocks the ram (%d hits)" % hits.size())
	foe.queue_free()
	wall.queue_free()
	await _frames(int(ShoulderRam.num("cooldown", 1.4) * Engine.physics_ticks_per_second) + 4)


## Review fix: venting mid-charge cancels the ram.
func _test_vent_cancels() -> void:
	player.heat = 0.0
	player.stagger_timer = 0.0
	player.global_position = Vector3(30, 0.3, 0)
	var foe := _enemy(Vector3(30, 0.3, -3.2))
	await _frames(3)
	var hp0 := _hp(foe)
	var ram: Node = player.shoulder_ram()
	var hits: Array = []
	ram.connect("rammed", func(t: Robot, _a: float) -> void: hits.append(t))
	check(ram.call("try_ram", foe.chest_point()), "ram starts before venting")
	check(player.vent(), "vent starts during the charge")
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(not ram.is_charging(), "venting cancels the charge")
	await _frames(int(ShoulderRam.num("duration", 0.3) * Engine.physics_ticks_per_second) + 3)
	check(hits.is_empty() and is_equal_approx(_hp(foe), hp0), "a vented charge never hits (%d hits)" % hits.size())
	foe.queue_free()
	await _frames(int(ShoulderRam.num("cooldown", 1.4) * Engine.physics_ticks_per_second) + 4)


func _test_hint() -> void:
	# Fresh bot with arms: plate hidden, no log; lose both: plate + one log line.
	var bot: PlayerRobot = PlayerRobot.new()
	bot.setup(PartDB.starter_loadout, "player")
	bot.position = Vector3(-10, 0.3, 0)
	arena.add_child(bot)
	bot.controls_enabled = false
	var hud := HudStub.new()
	hud.player = bot
	add_child(hud)
	var hint: Control = RamHint.attach(hud)
	hint.force_pad = false
	await _frames(2)
	check(not hint.shown and hud.logs.is_empty(), "hint hidden while an arm works")
	bot._destroy_part("weapon_l", "kinetic")
	bot._destroy_part("weapon_r", "kinetic")
	await _frames(2)
	check(hint.shown and hint.plate.visible, "hint plate shows once both arms are gone")
	check(hud.logs.size() == 1 and String(hud.logs[0]).find("ram") >= 0, "one log line explains the ram (%s)" % str(hud.logs))
	check(String(hint.keys.text).find("[") >= 0 and String(hint.keys.text).find("ram") >= 0, "hint names the fire keys (%s)" % hint.keys.text)
	await _frames(2)
	check(hud.logs.size() == 1, "log line is not repeated")
	bot.die()
	await _frames(2)
	check(not hint.shown, "hint hides when the bot is down")
	hud.queue_free()
	bot.queue_free()
	await _frames(2)
