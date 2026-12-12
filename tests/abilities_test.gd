extends Node
## Core abilities (Overdrive) test: data and core -> ability mapping
## (including fallbacks for cores added later), input bindings, every
## ability's effect measured against real robots in a small arena (dome
## absorbs, overclock fire rate + heat + speed, blink distance and walls,
## pulse knockback + stagger, ping reveal + alert, mend heals you and a
## friendly bot, magnet pulls pickups and wreck scrap, purge vents heat and
## burns what's in front), cooldowns and the heat gate, AI use (elite dome,
## boss pulse, rival blink, ordinary bots never), the garage tooltip, and a
## scripted run in the real DeployWorld driven by the core_ability action.
##
## Run headless:  godot --headless --path . res://tests/abilities_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const PickupScript := preload("res://scripts/yard/pickup.gd")
const PartTooltip := preload("res://scripts/garage/part_tooltip.gd")


class YardStub extends Node3D:
	var player: Robot
	var alerts: float = 0.0
	var run_over: bool = false

	func _ready() -> void:
		add_to_group("yard")

	func log_msg(_text: String) -> void:
		pass

	func spawn_part_pickup(_id: String, _pos: Vector3, _inst: Dictionary = {}) -> void:
		pass

	func add_alert(amount: float, _reason: String = "") -> void:
		alerts += amount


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


func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _run() -> void:
	print("== Abilities test ==")
	seed(7)
	GameState.save_path = "user://abilities_test_save.json"
	HubState.save_path = "user://abilities_test_hub.json"
	LootVault.save_path = "user://abilities_test_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	GameState.deploying_junk = false
	_test_data()
	_test_input()
	_test_tooltip()
	await _test_bulwark()
	await _test_overclock()
	await _test_phase_step()
	await _test_pulse()
	await _test_ping()
	await _test_mend()
	await _test_magnet()
	await _test_purge()
	await _test_cooldowns()
	await _test_ai()
	await _test_playthrough()
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	print("== %d checks, %d failed ==" % [checks, failures])
	print("ABILITIES TEST: ", "PASS" if failures == 0 else "FAIL")
	get_tree().quit(1 if failures > 0 else 0)


# ------------------------------------------------------------------ data
func _test_data() -> void:
	AbilityDB.reload()
	var ids := AbilityDB.ids()
	check(ids.size() >= 8, "abilities.json loads %d abilities" % ids.size())
	for id in ["bulwark", "overclock", "phase_step", "shock_pulse", "echo_ping", "mend_field", "magnet_lure", "heat_purge"]:
		check(AbilityDB.exists(id) and AbilityDB.ability_name(id) != "" and AbilityDB.cooldown(id) > 0.0 and AbilityDB.desc(id) != "", "%s has name, desc and cooldown" % id)
	var cores := PartDB.ids_of_type("core")
	check(cores.size() >= 10, "PartDB has %d cores" % cores.size())
	var used := {}
	var all_ok := true
	for c in cores:
		var a := AbilityDB.for_core(String(c))
		if not AbilityDB.exists(a):
			all_ok = false
			printerr("    core %s -> %s" % [c, a])
		used[a] = true
	check(all_ok, "every core in PartDB resolves to an ability")
	check(used.size() >= 8, "cores cover all %d abilities" % used.size())
	check(AbilityDB.for_core("battery_core") == "bulwark", "Battery Core -> Bulwark")
	check(AbilityDB.for_core("ion_lattice") == "phase_step", "Ion Lattice -> Phase Step")
	# Fallbacks for cores another data file adds later.
	PartDB.parts["test_optic_core"] = {"id": "test_optic_core", "name": "Test Optic Core", "slot": "core", "tier": 2, "family": "optics"}
	PartDB.parts["test_volatile_core"] = {"id": "test_volatile_core", "name": "Test Volatile", "slot": "core", "tier": 4, "risk": "volatile"}
	PartDB.parts["test_plain_core"] = {"id": "test_plain_core", "name": "Test Plain", "slot": "core", "tier": 3}
	check(AbilityDB.for_core("test_optic_core") == "echo_ping", "unknown core falls back by family (optics -> Echo Ping)")
	check(AbilityDB.for_core("test_volatile_core") == "overclock", "unknown core falls back by risk (volatile -> Overclock)")
	check(AbilityDB.for_core("test_plain_core") == String(AbilityDB.data()["by_tier"][3]), "unknown core falls back by tier")
	check(AbilityDB.for_core("no_such_core") == String(AbilityDB.data()["default"]), "missing core gets the default ability")
	for k in ["test_optic_core", "test_volatile_core", "test_plain_core"]:
		PartDB.parts.erase(k)
	var junk := AbilityDB.core_power("junk_cell")
	var relic := AbilityDB.core_power("sunken_star")
	check(junk < 1.0 and relic > 1.0 and junk < AbilityDB.core_power("battery_core"), "tier power: junk %.2f < scrap %.2f < relic %.2f" % [junk, AbilityDB.core_power("battery_core"), relic])
	check(AbilityDB.param("bulwark", "absorb", junk) < AbilityDB.param("bulwark", "absorb", relic), "scaled params grow with core tier")
	check(is_equal_approx(AbilityDB.param("overclock", "heat_mult", junk), AbilityDB.raw("overclock", "heat_mult")), "unscaled params stay put")
	check(is_equal_approx(Perks.mult("ability_cooldown"), 1.0), "Perks.mult(\"ability_cooldown\") defaults to 1.0")
	# Refine raises the effective tier one step per level (Workshop rule), capped.
	var bt := int(PartDB.get_part("battery_core").get("tier", 1))
	var top := PartDB.TIER_NAMES.size() - 1
	check(is_equal_approx(AbilityDB.core_power("battery_core", {"id": "battery_core", "refine": 1}), AbilityDB.tier_power(mini(bt + 1, top))), "a refined core gets the next tier's power")
	check(is_equal_approx(AbilityDB.core_power("battery_core", {"id": "battery_core", "refine": 0}), AbilityDB.core_power("battery_core")), "an unrefined instance keeps the base power")
	check(is_equal_approx(AbilityDB.core_power("sunken_star", {"id": "sunken_star", "refine": 3}), AbilityDB.tier_power(mini(int(PartDB.get_part("sunken_star").get("tier", 1)) + 3, top))), "refine power caps at the top tier")


func _test_input() -> void:
	AbilityInput.ensure_actions()
	var has_c := false
	var has_pad := false
	for ev in InputMap.action_get_events(AbilityInput.ACTION):
		if ev is InputEventKey and (ev as InputEventKey).physical_keycode == KEY_C:
			has_c = true
		if ev is InputEventJoypadButton and (ev as InputEventJoypadButton).button_index == JOY_BUTTON_BACK:
			has_pad = true
	check(has_c and has_pad, "core_ability is bound to C and the View/Back button")
	var cam_back := false
	var cam_pad := false
	for ev in InputMap.action_get_events("camera_toggle"):
		if ev is InputEventJoypadButton:
			cam_pad = true
			if (ev as InputEventJoypadButton).button_index == JOY_BUTTON_BACK:
				cam_back = true
	check(not cam_back and cam_pad, "camera toggle keeps Y / D-pad up, no longer shares View/Back")
	for a in ["gadget_use", "gadget_cycle", "gadget_cycle_back", "inventory", "dash", "boost", "vent", "interact"]:
		if not InputMap.has_action(a):
			continue
		for ev in InputMap.action_get_events(a):
			if ev is InputEventJoypadButton and (ev as InputEventJoypadButton).button_index == JOY_BUTTON_BACK:
				check(false, "%s does not use View/Back" % a)


func _test_tooltip() -> void:
	var uid := String(GameState.equipped.get("core", ""))
	var txt := PartTooltip.build_text(uid, "") if uid != "" else ""
	check(txt.find("Overdrive") >= 0 and txt.find(AbilityDB.ability_name(AbilityDB.for_core("battery_core"))) >= 0, "garage core tooltip shows the Overdrive ability")


# ----------------------------------------------------------------- arena
func _box(size: Vector3, pos: Vector3) -> StaticBody3D:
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
	return sb


func _make_arena() -> void:
	if arena:
		arena.queue_free()
		await _frames(3)
	arena = YardStub.new()
	add_child(arena)
	_box(Vector3(400, 1, 400), Vector3(0, -0.5, 0))
	player = PlayerRobot.new()
	player.health_mult = 10.0
	player.setup(PartDB.starter_loadout, "player")
	player.position = Vector3(0, 0.3, 0)
	arena.add_child(player)
	player.controls_enabled = false
	arena.player = player
	await _frames(4)


func _enemy(type_id: String, pos: Vector3, frozen: bool = true) -> EnemyRobot:
	var t: Dictionary = PartDB.enemy_types[type_id]
	var e := EnemyRobot.new()
	e.display_name = String(t.get("name", type_id))
	e.health_mult = 3.0
	e.damage_mult = 0.0
	e.aim_error_deg = 0.0
	e.detect_range = 40.0
	e.setup(t["loadout"], "enemy", false)
	e.position = Vector3(pos.x, 0.3, pos.z)
	arena.add_child(e)
	e.target = player
	if frozen:
		e.set_physics_process(false)
	return e


## Lets a frozen robot's physics run for `n` frames (knockback, gravity).
func _run_physics(rs: Array, n: int) -> void:
	for r in rs:
		(r as Node).set_physics_process(true)
	await _frames(n)
	for r in rs:
		if is_instance_valid(r):
			(r as Node).set_physics_process(false)


func _hp(r: Robot) -> float:
	var t := 0.0
	for s in r.parts:
		t += float(r.parts[s]["hp"])
	return t


func _fresh(id: String) -> CoreAbility:
	var old := CoreAbility.of(player)
	if old:
		for k in old.active.keys():
			old.end_effect(String(k))
		player.remove_child(old)
		old.free()
	var a := CoreAbility.attach(player, id)
	return a


func _test_bulwark() -> void:
	await _make_arena()
	var front := _enemy("scav", Vector3(0, 0, -10))
	var back := _enemy("scav", Vector3(0, 0, 10))
	var a := _fresh("bulwark")
	check(a.ability_id == "bulwark" and is_equal_approx(a.power, AbilityDB.core_power("battery_core")), "player's ability node uses the core's power")
	var base_power := a.power
	var saved_insts := player.part_instances.duplicate()
	var core_id := String(player.loadout.get("core", ""))
	player.part_instances["core"] = {"id": core_id, "refine": 1}
	var refined := _fresh("bulwark")
	check(refined.power > base_power and is_equal_approx(refined.power, AbilityDB.core_power(core_id, {"id": core_id, "refine": 1})), "a refined core instance powers up the ability (%.2f -> %.2f)" % [base_power, refined.power])
	player.part_instances = saved_insts
	a = _fresh("bulwark")
	check(a.try_use(), "Bulwark fires")
	await _frames(2)
	check(a.is_active() and player.has_meta(CoreAbility.META_SHIELD), "dome is up")
	check(player.find_child("BulwarkDome", true, false) != null, "dome visual exists")
	player.stats["armor_mult"] = 1.0  # isolate the dome from chassis/head armor tradeoffs
	var hp0 := _hp(player)
	var seen := {"damaged": 0, "landed": -1.0, "broke": true}
	var on_dmg := func(_s: String, _a: Robot) -> void: seen["damaged"] = int(seen["damaged"]) + 1
	var on_land := func(_t: Robot, _s: String, amt: float, broke: bool) -> void:
		seen["landed"] = amt
		seen["broke"] = broke
	player.damaged.connect(on_dmg)
	front.hit_landed.connect(on_land)
	player.take_hit("chassis", 40.0, "kinetic", front)
	player.damaged.disconnect(on_dmg)
	front.hit_landed.disconnect(on_land)
	check(is_equal_approx(_hp(player), hp0), "a hit from the front is absorbed (hp unchanged)")
	check(int(seen["damaged"]) == 1 and is_equal_approx(float(seen["landed"]), 0.0) and not bool(seen["broke"]), "an absorbed hit still signals damaged + hit_landed (0 damage, no break)")
	check(absf(a.shield_hp - (a.shield_max - 40.0 * 1.2)) < 0.5, "dome lost the hit's damage (%.0f / %.0f)" % [a.shield_hp, a.shield_max])
	player.take_hit("chassis", 20.0, "energy", back)
	check(_hp(player) < hp0, "a hit from behind gets through")
	var hp1 := _hp(player)
	player.take_hit("legs", a.shield_hp + 30.0, "energy", front)
	check(not a.is_active() and not player.has_meta(CoreAbility.META_SHIELD), "an over-sized hit breaks the dome")
	check(absf((hp1 - _hp(player)) - 30.0) < 1.0, "the excess passes through (%.1f)" % (hp1 - _hp(player)))
	await _frames(20)
	check(player.find_child("BulwarkDome", true, false) == null, "dome visual cleared")
	# Times out on its own.
	a.cooldowns.clear()
	a.try_use()
	a.active["bulwark"] = 0.1
	await _secs(0.3)
	check(not a.is_active() and not player.has_meta(CoreAbility.META_SHIELD), "dome fades when its time runs out")


func _test_overclock() -> void:
	await _make_arena()
	var a := _fresh("overclock")
	var aim := player.chest_point() + Vector3(0, 0, -20)
	player.cooldowns["weapon_l"] = 0.0
	player.heat = 0.0
	player.fire_weapon("weapon_l", aim)
	var base_cd := float(player.cooldowns["weapon_l"])
	player.release_weapon("weapon_l", aim)
	var base_speed := player.move_speed()
	player.heat = 0.0
	player.add_heat(10.0)
	var base_heat := player.heat
	check(a.try_use(), "Overclock fires")
	await _frames(1)
	player.cooldowns["weapon_l"] = 0.0
	player.heat = 0.0
	player.fire_weapon("weapon_l", aim)
	var oc_cd := float(player.cooldowns["weapon_l"])
	player.release_weapon("weapon_l", aim)
	var fr := AbilityDB.param("overclock", "fire_rate", a.power)
	check(base_cd > 0.0 and absf(oc_cd - base_cd / fr) < 0.01, "weapon cycles %.2fx faster (%.3fs -> %.3fs)" % [fr, base_cd, oc_cd])
	check(player.move_speed() > base_speed * 1.15, "move speed up (%.1f -> %.1f)" % [base_speed, player.move_speed()])
	player.heat = 0.0
	player.add_heat(10.0)
	check(absf(player.heat - base_heat * 2.0) < 0.01, "heat counts double (%.0f -> %.0f)" % [base_heat, player.heat])
	check(player.find_child("GadgetAura", true, false) != null, "overclock aura visible")
	a.active["overclock"] = 0.05
	await _secs(0.2)
	player.heat = 0.0
	player.add_heat(10.0)
	check(not a.is_active() and is_equal_approx(player.heat, base_heat) and is_equal_approx(player.move_speed(), base_speed), "everything back to normal when it ends")


func _test_phase_step() -> void:
	await _make_arena()
	var a := _fresh("phase_step")
	var start := player.global_position
	var reach := AbilityDB.param("phase_step", "range", a.power)
	check(a.try_use("", Vector3(1, 0, 0)), "Phase Step fires")
	var moved := player.global_position - start
	check(moved.x > reach * 0.9 and absf(moved.z) < 0.5, "blinks %.1f m in the move direction (range %.1f)" % [moved.x, reach])
	await _frames(5)
	check(player.is_on_floor() or player.global_position.y < start.y + 0.6, "lands on the ground")
	# Wall 5 m ahead (facing -Z): stops short.
	player.global_position = Vector3(0, 0.3, 0)
	player.rotation.y = 0.0
	_box(Vector3(10, 6, 1), Vector3(0, 3, -5.5))
	await _frames(3)
	a.cooldowns.clear()
	check(a.try_use(), "blinks toward a wall")
	var z := player.global_position.z
	check(z < -1.5 and z > -5.0, "stops in front of the wall (z %.2f, wall face at -5.0)" % z)
	# No room: wall right in front.
	await _frames(3)
	a.cooldowns.clear()
	var before := player.global_position
	check(not a.try_use(), "refuses with no room to blink")
	check(player.global_position.distance_to(before) < 0.01 and a.cooldown_left() <= 0.0, "no move and no cooldown spent")


func _test_pulse() -> void:
	await _make_arena()
	var near := _enemy("scav", Vector3(0, 0, -4))
	var far := _enemy("scav", Vector3(0, 0, -20))
	var hidden := _enemy("scav", Vector3(6, 0, 0))
	_box(Vector3(1, 5, 6), Vector3(3, 2.5, 0))
	await _frames(3)
	var a := _fresh("shock_pulse")
	var d0 := near.global_position.distance_to(player.global_position)
	var hp_near := _hp(near)
	var hp_far := _hp(far)
	var hp_hidden := _hp(hidden)
	check(a.try_use(), "Shock Pulse fires")
	check(a.last_hits == 1, "hits the one robot in range and in sight (%d)" % a.last_hits)
	check(near.stagger_timer > 0.0 and near.knock_velocity.length() > 1.0, "near bot staggered and shoved")
	check(_hp(near) < hp_near, "near bot takes a little damage")
	await _run_physics([near, far, hidden], 20)
	check(near.global_position.distance_to(player.global_position) > d0 + 1.0, "near bot knocked back (%.1f -> %.1f m)" % [d0, near.global_position.distance_to(player.global_position)])
	check(is_equal_approx(_hp(far), hp_far) and far.stagger_timer <= 0.0, "bot out of range untouched")
	check(is_equal_approx(_hp(hidden), hp_hidden) and hidden.knock_velocity.length() < 0.01, "wall shields the bot behind it")


func _test_ping() -> void:
	await _make_arena()
	var near := _enemy("scav", Vector3(0, 0, -30))
	var far := _enemy("scav", Vector3(0, 0, -150))
	var a := _fresh("echo_ping")
	var alert0 := arena.alerts
	check(a.try_use(), "Echo Ping fires")
	check(CoreAbility.is_pinged(near) and not CoreAbility.is_pinged(far), "bot at 30 m revealed, bot at 150 m not")
	check(near.find_child("PingMarker", true, false) != null, "revealed bot gets a through-walls marker")
	var mk := near.find_child("PingMarker", true, false)
	var icon_mat: StandardMaterial3D = (mk.get_child(0) as MeshInstance3D).material_override if mk else null
	check(icon_mat != null and icon_mat.no_depth_test, "marker draws through walls")
	check(near.investigate_timer > 0.0 and near.investigate_pos.distance_to(player.global_position) < 1.0, "the ping alerts it: it comes to look")
	check(far.investigate_timer <= 0.0, "far bot didn't hear it")
	check(arena.alerts > alert0, "ping raises the alert level")
	var until := float(near.get_meta(CoreAbility.META_PINGED))
	check(absf(until - CoreAbility.now() - AbilityDB.duration("echo_ping")) < 0.5, "reveal lasts %.0f s" % AbilityDB.duration("echo_ping"))
	# The reveal clock is game time: it stands still while paused.
	var t0 := CoreAbility.now()
	get_tree().paused = true
	await get_tree().create_timer(0.4, true).timeout
	var t_paused := CoreAbility.now()
	get_tree().paused = false
	await _frames(3)
	check(is_equal_approx(t_paused, t0) and CoreAbility.now() > t0, "reveal clock stops while paused (%.2f -> %.2f), runs after" % [t0, t_paused])
	near.set_meta(CoreAbility.META_PINGED, CoreAbility.now() - 1.0)
	check(not CoreAbility.is_pinged(near), "reveal expires")


func _test_mend() -> void:
	await _make_arena()
	var buddy := EnemyRobot.new()
	buddy.setup(PartDB.enemy_types["scav"]["loadout"], "player", false)
	buddy.position = Vector3(3, 0.3, 0)
	arena.add_child(buddy)
	buddy.set_physics_process(false)
	var foe := _enemy("scav", Vector3(-3, 0, 0))
	var outside := EnemyRobot.new()
	outside.setup(PartDB.enemy_types["scav"]["loadout"], "player", false)
	outside.position = Vector3(30, 0.3, 0)
	arena.add_child(outside)
	outside.set_physics_process(false)
	await _frames(2)
	for r in [player, buddy, foe, outside]:
		var p: Dictionary = (r as Robot).parts["chassis"]
		p["hp"] = float(p["max_hp"]) * 0.4
	var hp_p := _hp(player)
	var hp_b := _hp(buddy)
	var hp_f := _hp(foe)
	var hp_o := _hp(outside)
	var a := _fresh("mend_field")
	check(a.try_use(), "Mend Field fires")
	check(arena.find_child("MendField", true, false) != null, "field placed in the world")
	await _secs(1.5)
	var hps := AbilityDB.param("mend_field", "heal_per_sec", a.power)
	check(_hp(player) - hp_p > hps * 0.8, "heals your parts (+%.0f HP in 1.5 s)" % (_hp(player) - hp_p))
	check(_hp(buddy) > hp_b + hps * 0.8, "heals a friendly bot inside (+%.0f)" % (_hp(buddy) - hp_b))
	check(is_equal_approx(_hp(foe), hp_f), "enemies inside are not healed")
	check(is_equal_approx(_hp(outside), hp_o), "friendly bot outside the ring not healed")
	await _secs(AbilityDB.duration("mend_field"))
	check(arena.find_child("MendField", true, false) == null, "field expires")


func _test_magnet() -> void:
	await _make_arena()
	var pk := PickupScript.new()
	pk.setup("scrap_rifle")
	arena.add_child(pk)
	pk.global_position = Vector3(12, 0.5, -6)
	var pk_far := PickupScript.new()
	pk_far.setup("buzz_saw")
	arena.add_child(pk_far)
	pk_far.global_position = Vector3(60, 0.5, 0)
	var wreck := _enemy("scav", Vector3(-15, 0, 0))
	wreck.die()
	wreck.salvage_scrap = 12
	var scrap0 := player.cargo_scrap
	var a := _fresh("magnet_lure")
	check(a.try_use(), "Scrap Magnet fires")
	await _secs(AbilityDB.duration("magnet_lure") + 0.2)
	var d := Vector2(pk.global_position.x - player.global_position.x, pk.global_position.z - player.global_position.z).length()
	check(d < PlayerRobot.PICKUP_RANGE, "loose part pulled into pickup range (%.1f m)" % d)
	check(pk_far.global_position.distance_to(Vector3(60, 0.5, 0)) < 0.01, "pickup outside the radius stays")
	check(player.cargo_scrap >= scrap0 + 12 and wreck.salvage_scrap == 0, "wreck scrap magnetised into cargo (+%d)" % (player.cargo_scrap - scrap0))
	check(a.last_hits == 1, "counted one pulled pickup")


func _test_purge() -> void:
	await _make_arena()
	var front := _enemy("scav", Vector3(0, 0, -5))
	var behind := _enemy("scav", Vector3(0, 0, 5))
	await _frames(2)
	var a := _fresh("heat_purge")
	player.heat = 80.0
	var hp_f := _hp(front)
	var hp_b := _hp(behind)
	check(a.try_use(), "Heat Purge fires")
	check(player.heat < 0.01, "all heat vented")
	check(_hp(front) < hp_f and front.is_burning(), "robot in front burned (%.0f damage)" % (hp_f - _hp(front)))
	check(is_equal_approx(_hp(behind), hp_b), "robot behind untouched")
	# Works during an overheat shutdown.
	a.cooldowns.clear()
	player.heat = 100.0
	player.shutdown_timer = 2.0
	check(a.try_use() and player.shutdown_timer <= 0.0 and player.heat < 0.01, "works while overheated and ends the shutdown")


func _test_cooldowns() -> void:
	await _make_arena()
	var a := _fresh("shock_pulse")
	check(a.try_use(), "first use")
	check(not a.try_use(), "second use blocked by the cooldown")
	check(absf(a.cooldown_left() - AbilityDB.cooldown("shock_pulse")) < 0.1 and a.cooldown_frac() > 0.95, "cooldown %.1f s" % a.cooldown_left())
	check(is_equal_approx(a.full_cooldown("shock_pulse"), AbilityDB.cooldown("shock_pulse") * Perks.mult("ability_cooldown")), "cooldown goes through the Perks hook")
	a.cooldowns["shock_pulse"] = 0.05
	await _secs(0.15)
	check(a.is_ready() and a.ready_flash > 0.0, "ready again, with a HUD flash")
	player.heat = 95.0
	check(not a.try_use() and a.last_message.find("Too hot") >= 0, "won't fire if it would overheat")
	player.heat = 0.0
	player.stagger_timer = 0.5
	check(not a.try_use(), "can't fire while staggered")
	player.stagger_timer = 0.0
	player.take_hit("chassis", 1.0e6, "kinetic", null)
	check(not a.try_use(), "dead robots can't fire")


# -------------------------------------------------------------------- AI
func _ai_ticks(e: Robot, n: int) -> void:
	for i in n:
		AbilityAI.think(e, 0.2)
		await _frames(1)


func _test_ai() -> void:
	await _make_arena()
	# Make the chance rolls deterministic for the test.
	for kind in ["elite", "boss", "rival"]:
		for rule in AbilityDB.ai_profile(kind):
			(rule as Dictionary)["chance"] = 1.0
	var plain := _enemy("scav", Vector3(0, 0, -12))
	plain.alert(false)
	plain.parts["chassis"]["hp"] = float(plain.parts["chassis"]["max_hp"]) * 0.2
	await _ai_ticks(plain, 5)
	check(CoreAbility.of(plain) == null, "ordinary Outer Yard bots never use abilities")
	var elite := _enemy("sentinel", Vector3(4, 0, -12))
	elite.set_meta("zone", "red")
	elite.look_at(Vector3(0, elite.global_position.y, 0), Vector3.UP)
	elite.alert(false)
	await _ai_ticks(elite, 3)
	check(CoreAbility.of(elite) != null and not CoreAbility.of(elite).is_active("bulwark"), "healthy elite holds its dome")
	for s in elite.parts:
		elite.parts[s]["hp"] = float(elite.parts[s]["max_hp"]) * 0.45
	await _ai_ticks(elite, 3)
	var ea := CoreAbility.of(elite)
	check(ea != null and ea.is_active("bulwark"), "hurt Red Yard elite throws up a Bulwark dome")
	var ehp := _hp(elite)
	elite.take_hit("chassis", 30.0, "kinetic", player)
	check(is_equal_approx(_hp(elite), ehp), "player shots from the front hit the elite's dome")
	check(ea.cooldown_left("bulwark") > AbilityDB.cooldown("bulwark"), "AI cooldowns are longer (%.0f s)" % ea.cooldown_left("bulwark"))
	# Boss: pulse when you're close.
	var boss := _enemy("brute", Vector3(0, 0, -4))
	boss.set_meta("boss", true)
	boss.alert(false)
	var p0 := player.global_position
	await _ai_ticks(boss, 3)
	var ba := CoreAbility.of(boss)
	check(ba != null and ba.uses >= 1 and ba.cooldown_left("shock_pulse") > 0.0, "boss uses Shock Pulse up close")
	check(player.knock_velocity.length() > 0.5 or player.stagger_timer > 0.0 or player.global_position.distance_to(p0) > 0.3, "boss pulse shoves the player")
	# Rival profile: blink away when fleeing.
	var rival := _enemy("patrol", Vector3(-8, 0, -6))
	rival.set_meta("ability_profile", "rival")
	rival.state = "retreat"
	var r0 := rival.global_position
	await _ai_ticks(rival, 2)
	var ra := CoreAbility.of(rival)
	check(ra != null and ra.cooldown_left("phase_step") > 0.0, "fleeing rival uses Phase Step")
	check(rival.global_position.distance_to(player.global_position) > r0.distance_to(player.global_position) + 3.0, "and blinks away from the threat (%.1f -> %.1f m)" % [r0.distance_to(player.global_position), rival.global_position.distance_to(player.global_position)])
	AbilityDB.reload()


# ------------------------------------------------------------ playthrough
func _freeze(w: DeployWorld) -> void:
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED


func _tap(action: String, hold_frames: int = 2) -> void:
	await get_tree().physics_frame
	Input.action_press(action)
	await _frames(hold_frames)
	Input.action_release(action)
	await _frames(2)


func _test_playthrough() -> void:
	if arena:
		arena.queue_free()
		arena = null
		await _frames(3)
	GameState.new_game()
	GameState.deploying_junk = false
	GameState.save_game()
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(10)
	_freeze(w)
	var p := w.player
	var a := CoreAbility.of(p)
	var core := String(p.loadout.get("core", ""))
	check(a != null and a.ability_id == AbilityDB.for_core(core), "run starts with the core's ability (%s -> %s)" % [core, a.ability_id if a else "none"])
	var widget: Node = w.hud.find_child("AbilityWidget", true, false)
	check(widget != null, "HUD has the ability widget")
	await _frames(2)
	check(widget != null and widget.visible, "ability widget visible")
	check(w.hud.find_child("GadgetBeltWidget", true, false) != null, "gadget belt widget still there")
	await _tap(AbilityInput.ACTION)
	check(a.uses == 1 and a.cooldown_left() > 0.0, "pressing C fires %s" % AbilityDB.ability_name(a.ability_id))
	check(a.ability_id != "bulwark" or a.is_active("bulwark"), "the dome is up")
	await _tap(AbilityInput.ACTION)
	check(a.uses == 1, "pressing again during the cooldown does nothing")
	# Swap to a Phase Step core and blink sideways with move input held.
	p.remove_child(a)
	a.free()
	a = CoreAbility.attach(p, "phase_step")
	await _frames(2)
	var start := p.global_position
	var right := Basis(Vector3.UP, p.yaw) * Vector3.RIGHT
	Input.action_press("move_right")
	await _tap(AbilityInput.ACTION)
	Input.action_release("move_right")
	var moved := p.global_position - start
	check(a.uses == 1 and moved.dot(right) > 3.0, "C + D blinks to the right (%.1f m)" % moved.dot(right))
	# Paused input (Esc) blocks the ability.
	a.cooldowns.clear()
	p.controls_enabled = false
	await _tap(AbilityInput.ACTION)
	check(a.uses == 1, "no ability while controls are off")
	p.controls_enabled = true
	# A rival pilot spawned into the real world uses its blink when it flees.
	var rv: RivalRobot = w.director.spawn_rival(0, p.global_position + Vector3(10, 0, 10))
	await _frames(3)
	check(rv != null and AbilityAI.profile_kind(rv) == "rival", "rival pilots get the rival ability profile")
	if rv:
		for rule in AbilityDB.ai_profile("rival"):
			(rule as Dictionary)["chance"] = 1.0
		# Freeform maps put terrain around the drop; try a few spots until the
		# rival has open ground behind it to blink into.
		var rd0 := 0.0
		var ra: CoreAbility = null
		var blinked := false
		# Anchors: where the player stands, then each extract beacon (open, flat
		# ground on every map), so the check doesn't hinge on one random spot.
		var anchors: Array[Vector3] = [p.global_position]
		for ep in w.extract_points:
			anchors.append(ep.global_position)
		for anchor in anchors:
			if blinked:
				break
			for off in [Vector3(10, 0, 10), Vector3(-10, 0, 10), Vector3(10, 0, -10), Vector3(-10, 0, -10), Vector3(14, 0, 0), Vector3(-14, 0, 0), Vector3(0, 0, 14), Vector3(0, 0, -14)]:
				p.global_position = anchor + Vector3(0, 0.5, 0)
				p.velocity = Vector3.ZERO
				rv.global_position = anchor + off + Vector3(0, 0.5, 0)
				rv.velocity = Vector3.ZERO
				await _frames(2)
				# The rival's own AI runs during those frames and may already have
				# blinked (it flees the player on sight). Put it back, clear the
				# cooldown and count only the blink from the think() call below.
				ra = CoreAbility.of(rv)
				if ra != null:
					ra.cooldowns.clear()
					ra.cooldown_total.clear()
				var u0 := ra.uses if ra != null else 0
				p.global_position = anchor + Vector3(0, 0.5, 0)
				rv.global_position = anchor + off + Vector3(0, 0.5, 0)
				rv.velocity = Vector3.ZERO
				rv.state = "flee"
				rv.flee_from = p.global_position
				rd0 = rv.global_position.distance_to(p.global_position)
				AbilityAI.think(rv, 0.4)
				ra = CoreAbility.of(rv)
				if ra != null and ra.uses > u0:
					blinked = true
					break
		check(blinked and rv.global_position.distance_to(p.global_position) > rd0, "rival blinks away in Rustfield (%.1f -> %.1f m)" % [rd0, rv.global_position.distance_to(p.global_position)])
		AbilityDB.reload()
	# Abilities add nothing to the save.
	p.take_hit("chassis", 1.0e6, "kinetic", null)
	await _frames(5)
	check(w.run_over, "run ends normally")
	var f := FileAccess.open(GameState.save_path, FileAccess.READ)
	var txt := f.get_as_text() if f else ""
	check(txt != "" and txt.find("abilit") < 0, "save file has no ability data (back-compatible)")
	w.queue_free()
	await _frames(5)
