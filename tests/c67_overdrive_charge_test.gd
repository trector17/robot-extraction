extends Node
## C67: Overdrive charges from combat, and starter cores get a combat
## ability. Checks the data (Junk Cell -> weak Shock Pulse, tier-0
## fallback is a combat ability, Scrap Magnet stays on the scavenger core),
## that dealing and taking damage shave the cooldown (taken counts more,
## per-hit cap, no charge while ready or active, friendly hits and AI bots
## don't charge), that charging to zero flags it ready, and that the HUD
## widget shows the charge tick.
##
## Run headless:  godot --headless --path . res://tests/c67_overdrive_charge_test.tscn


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
var enemy: EnemyRobot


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
		await get_tree().process_frame


func _run() -> void:
	print("== C67 Overdrive charge test ==")
	GameState.save_path = "user://c67_test_save.json"
	HubState.save_path = "user://c67_test_hub.json"
	GameState.new_game()
	HubState.new_game()
	AbilityDB.reload()
	_test_data()
	await _make_arena()
	_test_charge()
	await _test_widget()
	_test_ai()
	for p in [GameState.save_path, HubState.save_path]:
		SafeSave.remove_all(p)
	print("== %d checks, %d failed ==" % [checks, failures])
	print("C67 OVERDRIVE CHARGE TEST: ", "PASS" if failures == 0 else "FAIL")
	get_tree().quit(1 if failures > 0 else 0)


func _test_data() -> void:
	var junk := AbilityDB.for_core("junk_cell")
	check(junk == "shock_pulse", "Junk Cell grants a combat ability (%s)" % junk)
	check(absf(AbilityDB.core_power("junk_cell") - 0.6) < 0.001, "Junk Cell's ability runs at 60%% power (%.2f)" % AbilityDB.core_power("junk_cell"))
	check(AbilityDB.param("shock_pulse", "impulse", AbilityDB.core_power("junk_cell")) < AbilityDB.raw("shock_pulse", "impulse"), "junk Shock Pulse is weaker than full")
	check(AbilityDB.for_core(String(PartDB.junkyard_loadout.get("core", ""))) != "magnet_lure", "Junkyard Bot's core is not Scrap Magnet")
	check(AbilityDB.for_core(String(PartDB.starter_loadout.get("core", ""))) != "magnet_lure", "starter loadout's core is not Scrap Magnet")
	check(String(AbilityDB.data()["by_tier"][0]) != "magnet_lure", "tier-0 fallback is a combat ability")
	check(AbilityDB.for_core("scrapheap_generator") == "magnet_lure", "Scrap Magnet stays on the scavenger core")
	for id in AbilityDB.ids():
		check(AbilityDB.charge_per_damage(String(id)) > 0.0, "%s has charge_per_damage" % id)
	var cfg := AbilityDB.charge_cfg()
	check(float(cfg.get("taken_mult", 0.0)) > 1.0 and float(cfg.get("max_hit_frac", 0.0)) > 0.0, "charge config loads")


func _make_arena() -> void:
	arena = YardStub.new()
	add_child(arena)
	player = PlayerRobot.new()
	player.health_mult = 20.0
	player.setup(PartDB.starter_loadout, "player")
	player.position = Vector3(0, 0.3, 0)
	arena.add_child(player)
	player.controls_enabled = false
	player.set_physics_process(false)
	var t: Dictionary = PartDB.enemy_types["scav"]
	enemy = EnemyRobot.new()
	enemy.health_mult = 20.0
	enemy.damage_mult = 0.0
	enemy.setup(t["loadout"], "enemy", false)
	enemy.position = Vector3(0, 0.3, -8)
	arena.add_child(enemy)
	enemy.set_physics_process(false)
	await _frames(3)


func _start_cd(a: CoreAbility) -> float:
	var cd := a.full_cooldown(a.ability_id)
	a.cooldowns[a.ability_id] = cd
	a.cooldown_total[a.ability_id] = cd
	return cd


func _test_charge() -> void:
	var a := CoreAbility.attach(player)
	var id := a.ability_id
	var per := AbilityDB.charge_per_damage(id)
	var cfg := AbilityDB.charge_cfg()

	# Ready: hits don't bank anything.
	a.cooldowns[id] = 0.0
	enemy.take_hit("chassis", 10.0, "kinetic", player)
	check(a.charge_total == 0.0, "no charge while the ability is ready")

	# Dealing damage shaves the cooldown.
	var cd := _start_cd(a)
	var hp0 := float(enemy.parts["chassis"]["hp"])
	enemy.take_hit("chassis", 10.0, "kinetic", player)
	var dealt := hp0 - float(enemy.parts["chassis"]["hp"])
	var expect := dealt * per
	check(dealt > 0.0 and absf((cd - a.cooldown_left()) - expect) < 0.01, "dealing %.1f damage shaved %.2fs (expected %.2fs)" % [dealt, cd - a.cooldown_left(), expect])
	check(a.charge_flash > 0.0 and absf(a.last_charge - expect) < 0.01, "charge flash + last_charge set for the HUD")

	# Taking damage counts taken_mult times as much.
	var before := _start_cd(a)
	hp0 = float(player.parts["chassis"]["hp"])
	player.take_hit("chassis", 10.0, "kinetic", enemy)
	var taken := hp0 - float(player.parts["chassis"]["hp"])
	var shaved := before - a.cooldown_left()
	check(taken > 0.0 and absf(shaved - taken * per * float(cfg["taken_mult"])) < 0.01, "taking %.1f damage shaved %.2fs (x%.1f)" % [taken, shaved, float(cfg["taken_mult"])])
	check(shaved / taken > expect / dealt, "taking a hit charges more per point than dealing one")

	# One huge hit is capped.
	before = _start_cd(a)
	enemy.take_hit("chassis", 400.0, "kinetic", player)
	shaved = before - a.cooldown_left()
	check(shaved <= before * float(cfg["max_hit_frac"]) + 0.001 and shaved > 0.0, "one big hit is capped at %d%% of the cooldown (%.2fs)" % [int(float(cfg["max_hit_frac"]) * 100), shaved])

	# Friendly hits don't charge the attacker.
	var ally := EnemyRobot.new()
	ally.health_mult = 20.0
	ally.setup(PartDB.enemy_types["scav"]["loadout"], "player", false)
	arena.add_child(ally)
	ally.set_physics_process(false)
	before = _start_cd(a)
	ally.take_hit("chassis", 10.0, "kinetic", player)
	check(absf(before - a.cooldown_left()) < 0.0001, "hitting a friendly bot doesn't charge")
	ally.queue_free()

	# No charge while the effect is running.
	_start_cd(a)
	a.active[id] = 1.0
	var t0 := a.charge_total
	enemy.take_hit("chassis", 10.0, "kinetic", player)
	check(a.charge_total == t0, "no charge while the ability is active")
	a.active.erase(id)

	# Charging all the way flags it ready (bloom ring + signal).
	_start_cd(a)
	a.cooldowns[id] = 0.2
	a.ready_flash = 0.0
	var got := [false]
	a.ready_again.connect(func(_k: String) -> void: got[0] = true, CONNECT_ONE_SHOT)
	enemy.take_hit("chassis", 20.0, "kinetic", player)
	check(a.is_ready() and a.ready_flash > 0.0 and got[0], "combat charge to zero makes it READY with the bloom")
	check(a.last_message.find("Ready") >= 0, "pilot log says it charged in combat")


func _test_widget() -> void:
	var a := CoreAbility.of(player)
	var w := AbilityWidget.create(player)
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(w)
	_start_cd(a)
	enemy.take_hit("chassis", 10.0, "kinetic", player)
	await _frames(2)
	check(w.visible and w.ability == a, "Overdrive widget finds the ability")
	check(a.charge_flash > 0.0, "widget has a charge flash to draw")
	layer.queue_free()


func _test_ai() -> void:
	var b := CoreAbility.attach(enemy, "bulwark", 1.0)
	var cd := b.full_cooldown("bulwark")
	b.cooldowns["bulwark"] = cd
	b.cooldown_total["bulwark"] = cd
	player.take_hit("chassis", 10.0, "kinetic", enemy)
	enemy.take_hit("chassis", 10.0, "kinetic", player)
	check(absf(b.cooldown_left() - cd) < 0.0001, "AI bots keep time-only cooldowns (charge.ai = false)")
