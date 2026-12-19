extends Node
## Companion bot + logic chip tests: the pure RuleEngine (first match
## wins, params, NOT flag, missing sensors, slot limit), the companion in a
## real yard (spawns, follows, attacks, repairs, shrugs off lethal hits
## without becoming a wreck) and the garage panel (rule editing, slots, presets).
##
## Run headless:  godot --headless --path . res://tests/companion_test.tscn
## Uses its own save file, so your real save is untouched.

const YardScript := preload("res://scripts/yard/yard.gd")
const PANEL_PATH := "res://scripts/companion/companion_panel.gd"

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


func _flat_dist(a: Node3D, b: Node3D) -> float:
	return Vector2(a.global_position.x - b.global_position.x, a.global_position.z - b.global_position.z).length()


func _run() -> void:
	print("== Companion test ==")
	GameState.save_path = "user://companion_test_save.json"
	GameState.new_game()
	_test_engine()
	_test_data()
	await _test_yard()
	await _test_panel()
	SafeSave.remove_all(GameState.save_path)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


# --------------------------------------------------------------- pure engine
func _test_engine() -> void:
	var eng := RuleEngine.shared()
	check(eng.conditions.size() >= 10, "engine loaded %d conditions" % eng.conditions.size())
	check(eng.actions.size() >= 8, "engine loaded %d actions" % eng.actions.size())
	for id in ["always", "enemy_within", "my_health_below", "player_health_below", "player_farther", "enemies_nearby",
			"my_heat_above", "player_hit_recently", "wreck_within", "player_carrying_loot"]:
		check(eng.conditions.has(id), "condition '%s' defined" % id)
	for id in ["follow_player", "attack_nearest", "attack_player_target", "guard_player", "retreat_to_player",
			"repair_player", "hold_position", "scout_ahead", "ping_enemies", "cool_down"]:
		check(eng.actions.has(id), "action '%s' defined" % id)

	var rules := [
		RuleEngine.make_rule("player_health_below", 30, false, "repair_player", 0),
		RuleEngine.make_rule("enemy_within", 10, false, "attack_nearest", 25),
		RuleEngine.make_rule("always", 0, false, "follow_player", 5),
	]
	var calm := {"leader_health_pct": 90.0, "nearest_enemy_dist": 50.0}
	var res := eng.evaluate(rules, calm)
	check(res["index"] == 2 and res["action"] == "follow_player" and is_equal_approx(res["param"], 5.0), "falls through to the last matching rule (always)")
	var fight := {"leader_health_pct": 90.0, "nearest_enemy_dist": 6.0}
	res = eng.evaluate(rules, fight)
	check(res["action"] == "attack_nearest" and is_equal_approx(res["param"], 25.0), "enemy within 10 m -> attack (param passed through)")
	var both := {"leader_health_pct": 20.0, "nearest_enemy_dist": 6.0}
	check(eng.evaluate(rules, both)["action"] == "repair_player", "first match wins when several rules match")
	var edge := {"leader_health_pct": 90.0, "nearest_enemy_dist": 10.0}
	check(eng.evaluate(rules, edge)["action"] == "follow_player", "'within 10 m' is strict (10.0 does not match)")
	rules[1]["if_param"] = 12
	check(eng.evaluate(rules, edge)["action"] == "attack_nearest", "changing the rule's number changes the outcome")
	# Callables as sensors, NOT flag
	var called := [0]
	var lazy := {"leader_health_pct": func() -> float:
		called[0] += 1
		return 25.0}
	check(eng.evaluate(rules, lazy)["action"] == "repair_player" and called[0] == 1, "Callable sensors are read lazily, once")
	var neg := [RuleEngine.make_rule("enemy_within", 10, true, "scout_ahead", 12)]
	check(eng.evaluate(neg, {"nearest_enemy_dist": 50.0})["action"] == "scout_ahead", "NOT inverts a false condition")
	check(eng.evaluate(neg, {"nearest_enemy_dist": 5.0})["index"] == -1, "NOT inverts a true condition")
	# Missing sensors never match (even with NOT)
	var miss := [RuleEngine.make_rule("player_farther", 10, true, "hold_position", 0)]
	res = eng.evaluate(miss, {})
	check(res["index"] == -1 and res["action"] == eng.default_action, "missing sensor -> no match, default action")
	# Slot limit
	check(eng.evaluate(rules, both, 0)["index"] == -1, "max_rules 0 ignores every rule")
	check(eng.evaluate(rules, calm, 2)["index"] == -1, "rules beyond the chip slots are ignored")
	# Fixed-value conditions and invalid rules
	var wpn := [RuleEngine.make_rule("weapon_destroyed", 0, false, "retreat_to_player", 0)]
	check(eng.evaluate(wpn, {"self_weapon_ok": 0.0})["action"] == "retreat_to_player", "param-less condition uses its fixed value")
	check(eng.evaluate(wpn, {"self_weapon_ok": true})["index"] == -1, "bool sensors read as 1/0")
	var bad := [{"if": "no_such_cond", "then": "attack_nearest"}, RuleEngine.make_rule("always", 0, false, "hold_position", 0)]
	check(eng.evaluate(bad, {})["index"] == 1, "invalid rules are skipped")
	var n := eng.normalize({"if": "enemy_within", "if_param": 999, "then": "follow_player"})
	check(is_equal_approx(n["if_param"], 60.0) and n["not"] == false and is_equal_approx(n["then_param"], 4.0), "normalize clamps params and fills defaults")
	check(eng.normalize({"if": "x", "then": "y"}).is_empty(), "normalize rejects unknown ids")
	check(eng.describe(rules[0]).begins_with("IF My player's health is below 30%"), "describe(): %s" % eng.describe(rules[0]))
	# Independent engine with its own vocabulary (enemy / arena reuse)
	var custom := RuleEngine.new({"conditions": [{"id": "low_ammo", "label": "Ammo below", "sensor": "ammo", "op": "<", "param": {"type": "int", "min": 0, "max": 100, "default": 5}}],
		"actions": [{"id": "reload", "label": "Reload"}, {"id": "shoot", "label": "Shoot"}], "default_action": "shoot"})
	var obj := SensorStub.new()
	check(custom.evaluate([{"if": "low_ammo", "if_param": 5, "then": "reload"}], obj)["action"] == "reload", "custom vocabulary + object sensor source (read_sensor)")
	obj.ammo = 50
	check(custom.evaluate([{"if": "low_ammo", "if_param": 5, "then": "reload"}], obj)["action"] == "shoot", "custom engine default action")


class SensorStub:
	var ammo := 2
	func read_sensor(n: String) -> Variant:
		return ammo if n == "ammo" else null


# --------------------------------------------------------------------- data
func _test_data() -> void:
	GameState.companion = {}
	var c := CompanionData.ensure_default()
	check(bool(c["enabled"]) and int(c["slots"]) == 2 and (c["rules"] as Array).size() == 2, "default companion: enabled, 2 slots, 2 rules")
	check(c["rules"][0]["if"] == "enemy_within" and c["rules"][1]["then"] == "follow_player", "default rules: attack within 10 m, else follow")
	check(CompanionData.frames().size() >= 3 and CompanionData.weapons().size() >= 3, "companion frames and weapons defined")
	for d in CompanionData.frames() + CompanionData.weapons():
		check(not PartDB.parts.has(String(d["id"])), "%s is not a main-garage part" % d["id"])
		var lo := CompanionData.loadout_for(String(d["id"]) if d["slot"] == "companion_frame" else "", String(d["id"]) if d["slot"] == "companion_weapon" else "")
		var ok := true
		for slot in ["chassis", "legs", "core", "weapon_l"]:
			var p := PartDB.get_part(String(lo[slot]))
			ok = ok and not p.is_empty() and bool(p.get("companion_only", false)) and bool(p.get("junk", false))
		check(ok, "%s maps to existing companion-only helper parts" % d["id"])
	GameState.scrap = 0
	check(CompanionData.next_slot_cost(2) == 60 and CompanionData.next_slot_cost(8) == -1, "slot prices: 60 for the 3rd, none past 8")
	check(CompanionData.buy_slot() != "" and int(c["slots"]) == 2, "can't buy a slot without Scrap")
	GameState.companion = {"enabled": false, "rules": [{"if": "bogus"}], "slots": 99, "frame": "nope"}
	c = CompanionData.ensure_default()
	check((c["rules"] as Array).is_empty() and int(c["slots"]) == 8 and c["frame"] == CompanionData.frames()[0]["id"] and not c["enabled"], "ensure_default repairs a corrupt save but keeps choices")
	GameState.companion = {}
	CompanionData.ensure_default()


# --------------------------------------------------------------------- yard
func _companions() -> Array:
	return get_tree().get_nodes_in_group("companions")


func _clear_obstacles(yard: Node) -> void:
	for ch in yard.get_children():
		if ch is StaticBody3D and (ch as Node3D).position.y > 0.0:
			ch.queue_free()


func _park_enemies(except: Robot = null) -> void:
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
		if e != except:
			(e as Node3D).global_position = Vector3((e as Node3D).global_position.x, -60, (e as Node3D).global_position.z)


func _test_yard() -> void:
	GameState.deploying_junk = false
	GameState.companion = {}
	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	var player: PlayerRobot = yard.player
	player.controls_enabled = false
	_clear_obstacles(yard)
	_park_enemies()
	var comps := _companions()
	check(comps.size() == 1, "one companion spawned (got %d)" % comps.size())
	if comps.is_empty():
		yard.queue_free()
		return
	var bot: CompanionRobot = comps[0]
	check(get_tree().get_nodes_in_group("enemies").size() == 8, "companion is not counted as an enemy")
	check(bot.team == "player" and not bot.is_in_group("enemies"), "companion is team player")
	check(_flat_dist(bot, player) < 6.0, "companion spawned next to the player (%.1f m)" % _flat_dist(bot, player))
	check(bot.visual_root.scale.x < 0.7 and bot.chest_height < player.chest_height, "companion is smaller than the player")
	check(_total_hp(bot) < _total_hp(player), "companion has less health than the player")
	check(player.exclude_rids.has(bot.hitboxes[0].get_rid()), "player shots pass through the companion")
	check(player.get_collision_exceptions().has(bot) and bot.get_collision_exceptions().has(player),
		"player and companion bodies don't collide (pilot runs through the helper bot)")
	check(bot.untouchable and bot.is_in_group(Robot.PLAYER_COMPANION_GROUP), "the player's companion is untouchable (Tyler 12/18 #6)")
	check(bot.hitboxes.size() > 0 and (bot.hitboxes[0] as Area3D).collision_layer == 0 and bot.collision_layer == 2,
		"companion hitboxes are off the hitbox layer (shots pass through); body stays on its layer")
	var through := bot.global_position - player.global_position
	through.y = 0.0
	if through.length() > 0.01:
		var saved := bot.global_position
		bot.global_position = player.global_position + through.normalized() * 1.2
		await _frames(2)
		var col := KinematicCollision3D.new()
		var blocked := player.test_move(player.global_transform, through.normalized() * 2.4 + Vector3(0, 0.05, 0), col)
		check(not blocked or col.get_collider() != bot, "player's move is not blocked by the companion")
		bot.global_position = saved
		await _frames(2)

	# Follow
	player.global_position += Vector3(14, 0, -6)
	await _frames(2)
	var d0 := _flat_dist(bot, player)
	await _secs(3.0)
	var d1 := _flat_dist(bot, player)
	check(d0 > 12.0 and d1 < 7.0, "companion follows the player (%.1f m -> %.1f m)" % [d0, d1])
	check(bot.action == "follow_player", "no enemies near: rule #2 (follow) is active")
	# Floating tag: short, small and hidden near the first-person camera.
	check(bot.tag.text.ends_with("Follow my player") and not bot.tag.text.contains("#"),
		"tag reads 'Follow my player' with no rule number (got %s)" % bot.tag.text.replace("\n", " | "))
	check(bot.tag.visibility_range_begin >= 4.0 and bot.tag.pixel_size <= 0.004,
		"tag is small and hidden when the camera is within a few metres")
	check(CompanionRobot.short_action_label("Guard my player, radius") == "Guard my player"
		and CompanionRobot.short_action_label("Repair my player") == "Repair my player"
		and CompanionRobot.short_action_label("Collect scrap from wrecks within") == "Collect scrap from wrecks",
		"tag labels drop dangling 'at'/'within'/'radius'")

	# Teleport catch-up
	player.global_position += Vector3(-30, 0, -45)
	await _secs(0.5)
	check(_flat_dist(bot, player) < 8.0, "companion catches up when left far behind")

	# Attack a nearby enemy
	var foe: EnemyRobot = null
	for e in get_tree().get_nodes_in_group("enemies"):
		if (e as EnemyRobot).display_name == "Patrol Bot":
			foe = e
			break
	foe.global_position = Vector3(bot.global_position.x, 0.3, bot.global_position.z) + Vector3(0, 0, -7)
	await _frames(2)
	var foe_hp := _total_hp(foe)
	await _secs(3.0)
	check(bot.action == "attack_nearest" and bot.active_rule == 0, "enemy within 10 m: rule #1 (attack) fires")
	check(_total_hp(foe) < foe_hp, "companion damaged the enemy (%.0f -> %.0f HP)" % [foe_hp, _total_hp(foe)])
	check(not foe.dead or foe.is_in_group("wrecks"), "enemy wreck handling unaffected")
	foe.global_position.y = -60

	# Medic rule heals the player
	bot.rules = [RuleEngine.make_rule("player_part_below", 99, false, "repair_player", 0)]
	player.take_hit("chassis", 40.0, "kinetic", null)
	var hurt := float(player.parts["chassis"]["hp"])
	await _secs(2.5)
	check(bot.action == "repair_player", "medic rule active")
	check(float(player.parts["chassis"]["hp"]) > hurt + 3.0, "companion repaired the player's chassis (%.0f -> %.0f)" % [hurt, float(player.parts["chassis"]["hp"])])
	check(bot.read_sensor("secs_since_leader_hit") < 5.0, "companion noticed the player was hit")

	# Scrap fetching from a wreck
	foe.global_position = Vector3(player.global_position.x + 13, 0.3, player.global_position.z)
	foe.take_hit("core", 9999.0, "energy", player)
	var wreck_scrap := foe.salvage_scrap
	var cargo_before := player.cargo_scrap
	bot.rules = [RuleEngine.make_rule("wreck_within", 25, false, "collect_scrap", 25)]
	# Up to 5 s: the companion may have to walk around the player, and the
	# toppled wreck's origin moves to where its body lies (C54).
	for _i in 25:
		await _secs(0.2)
		if bot.scrap_collected > 0:
			break
	check(wreck_scrap > 0 and bot.scrap_collected == wreck_scrap and player.cargo_scrap == cargo_before + wreck_scrap,
		"companion fetched wreck Scrap into the player's hold (+%d)" % (player.cargo_scrap - cargo_before))

	# Tyler 12/18 #6: the player's companion can't die
	var bot_hp := _total_hp(bot)
	bot.take_hit("core", 9999.0, "kinetic", foe)
	await _frames(2)
	check(not bot.dead and is_equal_approx(_total_hp(bot), bot_hp) and not bot.is_in_group("wrecks") and bot.salvage.is_empty(),
		"a lethal hit does nothing to the player's companion")
	check(not yard.run_over and not player.dead, "run continues")
	check(get_tree().get_nodes_in_group("pickups").is_empty(), "companion parts never drop as pickups")
	yard.queue_free()
	await _frames(3)

	# Disabled companion -> nothing spawns
	GameState.companion["enabled"] = false
	yard = YardScript.new()
	add_child(yard)
	await _frames(5)
	check(_companions().is_empty(), "disabled companion stays home")
	yard.queue_free()
	await _frames(3)
	GameState.companion["enabled"] = true

	# Junkyard runs bring it too (config.on_junk_runs)
	GameState.deploying_junk = true
	yard = YardScript.new()
	add_child(yard)
	await _frames(5)
	check(_companions().size() == int(CompanionData.cfg("on_junk_runs", true)), "junkyard run companion matches config.on_junk_runs")
	yard.queue_free()
	await _frames(3)
	GameState.deploying_junk = false


# -------------------------------------------------------------------- panel
func _test_panel() -> void:
	GameState.companion = {}
	GameState.scrap = 1000
	check(ResourceLoader.exists(PANEL_PATH), "companion_panel.gd exists")
	var panel: Control = load(PANEL_PATH).new()
	check(panel is Control, "panel is a Control with a no-arg constructor")
	add_child(panel)
	await _frames(2)
	var min_size := panel.get_combined_minimum_size()
	check(min_size.x <= 920.0 and min_size.y <= 420.0, "panel fits ~900x400 (min %s)" % min_size)
	var c: Dictionary = GameState.companion
	check((c["rules"] as Array).size() == 2 and panel.rules_box.get_child_count() >= 2, "panel shows the default rules")
	check(panel.add_rule_button.disabled, "Add rule disabled when slots are full")
	check(not panel.add_rule(), "add_rule refuses past the slot count")
	check(panel.buy_slot() == "" and int(c["slots"]) == 3 and GameState.scrap == 940, "bought the 3rd chip slot for 60 Scrap")
	await _frames(2)
	check(not panel.add_rule_button.disabled, "Add rule enabled after buying a slot")
	panel.add_rule_button.pressed.emit()
	await _frames(2)
	check((c["rules"] as Array).size() == 3, "Add rule button adds a rule")
	panel.set_rule_field(2, "if", "my_health_below")
	panel.set_rule_field(2, "then", "retreat_to_player")
	panel.set_rule_field(2, "if_param", 25.0)
	check(c["rules"][2]["if"] == "my_health_below" and is_equal_approx(c["rules"][2]["if_param"], 25.0) and c["rules"][2]["then"] == "retreat_to_player", "rule fields edited")
	panel.move_rule(2, -1)
	check(c["rules"][1]["if"] == "my_health_below", "move rule up")
	await _frames(2)
	# Drive the real widgets of row #2
	var row: Node = panel.rules_box.get_node("Rule1")
	(row.get_node("Not") as CheckBox).button_pressed = true
	check(bool(c["rules"][1]["not"]), "NOT checkbox writes the rule")
	var cond := row.get_node("Cond") as OptionButton
	var idx := RuleEngine.shared().condition_order.find("player_farther")
	cond.select(idx)
	cond.item_selected.emit(idx)
	await _frames(2)
	check(c["rules"][1]["if"] == "player_farther" and is_equal_approx(c["rules"][1]["if_param"], 12.0), "condition dropdown changes the rule and resets its number")
	row = panel.rules_box.get_node("Rule1")
	(row.get_node("CondParam") as SpinBox).value = 20
	check(is_equal_approx(c["rules"][1]["if_param"], 20.0), "param spinbox writes the rule")
	panel.remove_rule(0)
	check((c["rules"] as Array).size() == 2 and c["rules"][0]["if"] == "player_farther", "delete rule")
	panel.apply_preset("Medic")
	check((c["rules"] as Array).size() == 3 and c["rules"][0]["then"] == "repair_player", "Medic preset loaded, truncated to 3 slots")
	check(panel.select_frame("bulwark_pup") == "" and c["frame"] == "bulwark_pup" and GameState.scrap == 940 - 80, "building + fitting the Bulwark Pup frame")
	GameState.scrap = 0
	check(panel.select_weapon("needle_laser") != "" and c["weapon"] == "tack_driver", "can't fit a weapon you can't afford")
	panel.set_enabled(false)
	GameState.load_game()
	check(not bool(GameState.companion["enabled"]) and GameState.companion["frame"] == "bulwark_pup" and (GameState.companion["rules"] as Array).size() == 3, "panel changes were saved")
	panel.queue_free()
	await _frames(2)
