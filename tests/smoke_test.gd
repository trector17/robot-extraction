extends Node
## Automated smoke test for the core loop. Runs the real yard scene and
## checks: part data loads, budgets validate, location damage works,
## cutting detaches parts intact, wrecks can be stripped, extraction banks
## the haul, and death ("link severed") loses it.
##
## Run headless:  godot --headless --path . res://tests/smoke_test.tscn
## Or open tests/smoke_test.tscn in the editor and press F6.
## Uses a separate save file, so your real save is untouched.

const YardScript := preload("res://scripts/yard/yard.gd")

var failures: int = 0
var checks: int = 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _total_hp(r: Robot) -> float:
	var t := 0.0
	for slot in r.parts:
		t += float(r.parts[slot]["hp"])
	return t


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _run() -> void:
	print("== Scrapline smoke test ==")
	GameState.save_path = "user://smoke_test_save.json"
	GameState.new_game()

	# 1. Data and budgets
	check(PartDB.parts.size() >= 15, "part data loaded (%d parts)" % PartDB.parts.size())
	var s := GameState.compute_stats(GameState.loadout)
	check((s["errors"] as Array).is_empty(), "starter build passes budgets %s" % [s["errors"]])
	var js := GameState.compute_stats(PartDB.junkyard_loadout)
	check((js["errors"] as Array).is_empty(), "junkyard build passes budgets")
	for t in PartDB.enemy_types:
		var es := GameState.compute_stats(PartDB.enemy_types[t]["loadout"])
		check((es["errors"] as Array).is_empty(), "enemy '%s' build passes budgets %s" % [t, es["errors"]])
	var over := GameState.loadout.duplicate()
	over["core"] = ""
	check(not (GameState.compute_stats(over)["errors"] as Array).is_empty(), "build without a core is blocked")

	# 2. Extraction run
	var before_rifles := GameState.owned("ion_laser")
	GameState.deploying_junk = false
	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	var player: PlayerRobot = yard.player
	check(player != null, "player robot spawned")
	var enemies := get_tree().get_nodes_in_group("enemies")
	check(enemies.size() == 8, "8 rogue bots spawned (got %d)" % enemies.size())

	# Pick a patrol bot (has an ion laser) and saw off its left arm.
	var target: EnemyRobot = null
	for e in enemies:
		if (e as EnemyRobot).display_name == "Patrol Bot":
			target = e
			break
	check(target != null, "found a Patrol Bot")
	# Freeze AI so it can't kill the player during the test.
	for e in enemies:
		(e as Node).set_physics_process(false)
	target.take_hit("weapon_r", 9999.0, "cutting", player)
	check(target.parts["weapon_r"]["destroyed"], "cutting destroyed the Ion Laser arm (location damage)")
	check(not target.dead, "losing an arm does not kill the bot")
	await _frames(2)
	var pickups := get_tree().get_nodes_in_group("pickups")
	check(pickups.size() == 1, "detached arm dropped intact as a ground pickup")

	target.take_hit("legs", 9999.0, "kinetic", player)
	check(target.move_speed() < float(target.stats["speed"]), "destroyed locomotion slows the bot")
	target.take_hit("core", 9999.0, "energy", player)
	check(target.dead, "destroying the core kills the bot")
	check(target.is_in_group("wrecks"), "dead bot becomes a wreck")
	var surviving := target.salvage.filter(func(e: Dictionary) -> bool: return e["slot"] != "pocket" and not bool(e.get("wrecked", false)))  # pocket loot and the 40% worn drops of destroyed parts are random
	check(surviving.size() == 2, "wreck holds surviving parts: chassis + left arm (got %d)" % surviving.size())

	# Pick up the laser and strip the wreck using the real input path.
	# Tap E like a player would, retrying a few taps: on a slow first run
	# (fresh import) a single 2-frame tap can land between pickup checks.
	for _try in 5:
		if player.cargo_parts.has("ion_laser") or not is_instance_valid(pickups[0]):
			break
		player.global_position = (pickups[0] as Node3D).global_position + Vector3(0.5, -0.3, 0)
		await _frames(3)
		Input.action_press("interact")
		await _frames(2)
		Input.action_release("interact")
		await _frames(2)
	check(player.cargo_parts.has("ion_laser"), "picked up the Ion Laser")

	player.global_position = target.global_position + Vector3(2.0, 0, 0)
	await _frames(3)
	check(player.cargo_scrap > 0, "auto-collected scrap from the wreck (%d)" % player.cargo_scrap)
	Input.action_press("interact")
	# Strip progress advances by physics delta, so a slow headless run needs
	# more wall time than STRIP_TIME. Poll (up to 3 s extra) instead of a
	# fixed timer.
	var strip_deadline := Time.get_ticks_msec() + int((PlayerRobot.STRIP_TIME + 3.0) * 1000.0)
	while player.cargo_parts.size() < 2 and Time.get_ticks_msec() < strip_deadline:
		await get_tree().physics_frame
	Input.action_release("interact")
	check(player.cargo_parts.size() == 2, "stripped one part from the wreck (cargo %s)" % [player.cargo_parts])

	# Walk onto the extract pad (teleport) and wait for the timer.
	var ex: Vector3 = YardScript.EXTRACT_POINTS[0]
	player.global_position = ex + Vector3(0, 0.3, 0)
	await get_tree().create_timer(YardScript.EXTRACT_TIME + 0.5).timeout
	check(yard.run_over, "extraction completed after holding the pad")
	check(GameState.owned("ion_laser") == before_rifles + 1, "extracted Ion Laser is now in the stash")
	check(GameState.scrap > 0, "extracted Scrap was banked (%d)" % GameState.scrap)
	check(GameState.extracts == 1, "extract counter incremented")
	yard.queue_free()
	await _frames(3)

	# 3. Death run: haul is lost, equipped parts kept.
	var stash_before := GameState.inventory.duplicate(true)
	var slug_before := GameState.owned("slug_cannon")
	var scrap_before := GameState.scrap
	yard = YardScript.new()
	add_child(yard)
	await _frames(10)
	player = yard.player
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
	# A cutting hit on the player's own arm must not drop a pickup (dupe exploit).
	var pickups_before := get_tree().get_nodes_in_group("pickups").size()
	player.take_hit("weapon_l", 9999.0, "cutting", null)
	await _frames(2)
	check(get_tree().get_nodes_in_group("pickups").size() == pickups_before, "player's own cut-off arm does not drop a salvage pickup")
	player.cargo_parts.append("slug_cannon")
	player.cargo_scrap = 50
	player.take_hit("core", 9999.0, "kinetic", null)
	await _frames(2)
	check(player.dead and yard.run_over, "core destroyed -> link severed, run over")
	check(GameState.owned("slug_cannon") == slug_before, "lost haul was not banked")
	check(GameState.scrap == scrap_before, "lost Scrap was not banked")
	check(GameState.inventory.size() == stash_before.size(), "equipped parts kept after death (Outer Yard rule)")
	check(GameState.last_report.begins_with("LINK SEVERED"), "garage report says LINK SEVERED")
	yard.queue_free()
	await _frames(3)

	# 4. Live combat: AI shoots back, player weapons hit real hitboxes.
	GameState.deploying_junk = false
	yard = YardScript.new()
	add_child(yard)
	await _frames(10)
	player = yard.player
	player.controls_enabled = false
	var foe: EnemyRobot = null
	for e in get_tree().get_nodes_in_group("enemies"):
		if (e as EnemyRobot).display_name == "Scav Drone" and foe == null:
			foe = e
		else:
			(e as Node).set_physics_process(false)
			(e as Node3D).global_position += Vector3(0, -50, 0)  # move other bots out of the way
	# Fight on an empty test platform high above the yard, so random
	# obstacles and loot can't block line of sight.
	var deck := StaticBody3D.new()
	var deck_shape := CollisionShape3D.new()
	var deck_box := BoxShape3D.new()
	deck_box.size = Vector3(40, 1, 40)
	deck_shape.shape = deck_box
	deck.add_child(deck_shape)
	yard.add_child(deck)
	deck.global_position = Vector3(0, 199.5, 0)
	foe.global_position = Vector3(0, 200.3, 0)
	foe.home = foe.global_position
	player.global_position = Vector3(0, 200.3, 12)
	await _frames(5)
	foe.alert(false)
	foe.target = player
	await get_tree().create_timer(4.0).timeout
	var hp_lost := 0.0
	for slot in player.parts:
		hp_lost += float(player.parts[slot]["max_hp"]) - float(player.parts[slot]["hp"])
	check(hp_lost > 0.0, "rogue bot engaged and damaged the player (%.0f part HP lost)" % hp_lost)
	foe.set_physics_process(false)
	# Face the foe toward the player so its own arm can't randomly sit in
	# the rifle's line of fire (6 rifle hits would destroy the arm before
	# the saw check; this made the saw check flaky even on the base commit).
	foe.rotation.y = PI
	# Player rifle at the foe's chassis, then saw at its arm from close range.
	player.global_position = foe.global_position + Vector3(0, 0.2, 5)
	await _frames(3)
	var chassis_before := _total_hp(foe)
	for i in 6:
		player.cooldowns["weapon_l"] = 0.0
		player.heat = 0.0
		player.fire_weapon("weapon_l", (foe.pivots["chassis"] as Node3D).global_position)
		await _frames(1)
	check(_total_hp(foe) < chassis_before, "player rifle hitscan damages the targeted bot")
	# Stand off the arm's outer side so the frame isn't in the way.
	var arm_pos := (foe.pivots["weapon_l"] as Node3D).global_position
	var out_dir := arm_pos - foe.global_position
	out_dir.y = 0.0
	player.global_position = Vector3(arm_pos.x, foe.global_position.y, arm_pos.z) + out_dir.normalized() * 2.4
	await _frames(2)
	# The rifle volley can already have shot this arm off (hits on a lost part
	# land on the chassis), so measure total part HP, not just the arm.
	var arm_before := _total_hp(foe)
	for i in 4:
		player.cooldowns["weapon_r"] = 0.0
		player.heat = 0.0
		player.fire_weapon("weapon_r", (foe.pivots["weapon_l"] as Node3D).global_position)
		await _frames(1)
	check(_total_hp(foe) < arm_before, "player buzz saw (melee) hits the bot at close range")
	yard.queue_free()
	await _frames(3)

	# 5. Junkyard run uses junk parts that never enter the stash.
	GameState.deploying_junk = true
	yard = YardScript.new()
	add_child(yard)
	await _frames(10)
	check(yard.player.loadout["chassis"] == "junk_frame", "junkyard deploy uses the junk loadout")
	check(yard.player.cargo_capacity == 6, "junkyard bot has a 6-part cargo hold")
	yard.queue_free()
	await _frames(3)

	SafeSave.remove_all(GameState.save_path)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
