extends Node
## Gadget belt test: catalog data, stash/belt rules and saves (including a
## save from before gadgets existed), the garage panel (buy with Credits,
## craft with Scrap, load/unload), every gadget effect against real enemy
## robots in a small arena (frag damage, walls block blasts, arc stun stops
## firing and moving, smoke blocks detection, mine triggers, sentry shoots,
## nanites repair, coolant dumps heat, lure draws a patrol, rival smoke),
## and a scripted playthrough in the real DeployWorld driven by input
## actions: use gadgets, die -> belt lost; next run, extract -> leftovers kept.
##
## Run headless:  godot --headless --path . res://tests/gadgets_test.tscn
## Uses separate save files, so your real saves are untouched.

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const GarageScript := preload("res://scripts/garage/garage.gd")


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
	print("== Gadgets test ==")
	GameState.save_path = "user://gadgets_test_save.json"
	HubState.save_path = "user://gadgets_test_hub.json"
	LootVault.save_path = "user://gadgets_test_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	GameState.deploying_junk = false
	_test_data()
	_test_stock_and_saves()
	await _test_garage_panel()
	await _test_effects()
	await _test_playthrough()
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path, "user://gadgets_test_old.json"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


# ------------------------------------------------------------------ data
func _test_data() -> void:
	var ids := GadgetDB.ids()
	check(ids.size() >= 8, "catalog has %d gadgets" % ids.size())
	var ok := true
	for id in ids:
		var i := GadgetDB.info(String(id))
		var t := GadgetDB.tier(String(id))
		if String(i.get("name", "")) == "" or String(i.get("desc", "")) == "" or t < 0 or t > 5 \
				or GadgetDB.stack(String(id)) < 1 or GadgetDB.cooldown(String(id)) <= 0.0 \
				or (not GadgetDB.loot_only(String(id)) and (GadgetDB.price(String(id)) <= 0 or GadgetDB.craft_cost(String(id)) <= 0)) \
				or not (GadgetDB.use_kind(String(id)) in ["self", "place", "throw"]):
			ok = false
			printerr("    bad gadget entry: ", id)
	check(ok, "every gadget has name, desc, tier 0-5, stack, cooldown, use kind, and a price and craft cost unless loot-only")
	for id in ["patch_nanites", "murk_canister", "arc_snare", "shrapnel_puck", "clamp_mine", "sentry_pod", "lure_beacon", "cryo_flask"]:
		check(GadgetDB.exists(id), "gadget %s exists (%s, %s)" % [id, GadgetDB.gadget_name(id), GadgetDB.tier_name(id)])
	check(GadgetDB.belt_slots() == 4, "belt has 4 slots")
	check(GadgetDB.is_thrown("murk_canister") and GadgetDB.use_kind("sentry_pod") == "place" and GadgetDB.use_kind("cryo_flask") == "self", "use kinds")


# --------------------------------------------------------- stock / saves
func _test_stock_and_saves() -> void:
	GameState.new_game()
	check(GadgetStock.belt_count() > 0 and GadgetStock.belt().size() == 4, "a new pilot starts with free gadgets on the belt (%d)" % GadgetStock.belt_count())
	check(String(GadgetStock.slot(0)["id"]) == "patch_nanites", "starter slot 1 is Patch Nanites")
	check(GameState.add_gadget("arc_snare", 3), "GameState.add_gadget adds to the stash")
	check(not GameState.add_gadget("no_such_gadget", 1), "unknown gadget ids are refused")
	check(GadgetStock.owned("arc_snare") == 3, "stash count 3")
	check(GadgetStock.load_slot(3, "arc_snare", 5) == "", "load into slot 4")
	check(int(GadgetStock.slot(3)["count"]) == GadgetDB.stack("arc_snare") and GadgetStock.owned("arc_snare") == 3 - GadgetDB.stack("arc_snare"), "loading is capped at the stack size, the rest stays in the stash")
	check(GadgetStock.load_slot(3, "arc_snare", 1) != "", "a full slot refuses more")
	check(GadgetStock.load_slot(2, "sentry_pod", 1) != "", "can't load what you don't own")
	GameState.add_gadget("sentry_pod", 1)
	check(GadgetStock.load_slot(2, "sentry_pod", 1) == "" and String(GadgetStock.slot(2)["id"]) == "sentry_pod", "loading another gadget swaps the slot (old contents back to the stash)")
	check(GadgetStock.owned("murk_canister") == 1, "swapped-out Murk Canister went back to the stash")
	GameState.save_game()
	var belt_before := GadgetStock.belt().duplicate(true)
	var owned_before := GameState.gadgets.duplicate()
	GameState.gadgets = {}
	GameState.gadget_belt = []
	GameState.load_game()
	check(GadgetStock.belt() == belt_before, "belt survives save/load")
	check(GameState.gadgets == owned_before, "stash gadgets survive save/load")
	# A save from before the gadget belt existed (no "gadgets" key) loads.
	var f := FileAccess.open(GameState.save_path, FileAccess.READ)
	var d: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()
	d.erase("gadgets")
	var old := "user://gadgets_test_old.json"
	var w := FileAccess.open(old, FileAccess.WRITE)
	w.store_string(JSON.stringify(d))
	w.close()
	var keep := GameState.save_path
	GameState.save_path = old
	var parts_before := GameState.inventory.size()
	GameState.load_game()
	check(GameState.inventory.size() == parts_before, "old save without gadgets still loads its parts")
	check(GameState.gadgets.is_empty() and GadgetStock.belt_count() > 0 and String(GadgetStock.slot(0)["id"]) == "patch_nanites", "old save gets the starter belt")
	GameState.save_path = keep
	GameState.load_game()
	# Bad data in the save is cleaned up.
	GadgetStock.load_from({"owned": {"arc_snare": 2, "bogus": 4}, "belt": [{"id": "bogus", "count": 2}, {"id": "cryo_flask", "count": 99}]})
	check(GameState.gadgets.size() == 1 and String(GadgetStock.slot(0)["id"]) == "" and int(GadgetStock.slot(1)["count"]) == GadgetDB.stack("cryo_flask"), "unknown ids dropped, counts clamped to stack size")
	# Run rules
	GadgetStock.grant_starters()
	var n := GadgetStock.belt_count()
	var line := GadgetStock.on_run_end(true)
	check(GadgetStock.belt_count() == n and line.find("still on the belt") >= 0, "extract keeps the belt")
	line = GadgetStock.on_run_end(false)
	check(GadgetStock.belt_count() == 0 and line.find("Belt lost") >= 0, "a severed link loses the belt")
	# Economy
	GameState.gadgets = {}
	HubState.credits = 100
	check(GadgetStock.buy("lure_beacon") == "" and GadgetStock.owned("lure_beacon") == 1 and HubState.credits == 100 - GadgetDB.price("lure_beacon"), "buying spends Credits")
	check(HubState.ledger.size() > 0 and String(HubState.ledger[-1]["reason"]) == "gadget_buy", "purchase is in the HubState ledger")
	HubState.credits = 5
	check(GadgetStock.buy("sentry_pod") != "" and GadgetStock.owned("sentry_pod") == 0 and HubState.credits == 5, "can't buy without the Credits")
	GameState.scrap = 50
	check(GadgetStock.craft("cryo_flask") == "" and GadgetStock.owned("cryo_flask") == 1 and GameState.scrap == 50 - GadgetDB.craft_cost("cryo_flask"), "crafting spends Scrap")
	GameState.scrap = 0
	check(GadgetStock.craft("cryo_flask") != "" and GadgetStock.owned("cryo_flask") == 1, "can't craft without the Scrap")


# ------------------------------------------------------------ garage panel
func _test_garage_panel() -> void:
	GameState.new_game()
	HubState.credits = 1000
	GameState.scrap = 200
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(2)
	var btn: Button = g.find_child("GadgetsButton", true, false)
	check(btn != null, "garage top bar has the GADGETS button")
	btn.pressed.emit()
	await _frames(2)
	var panel: GadgetBeltPanel = g.find_child("GadgetBeltLayer", true, false).get_child(0) if g.find_child("GadgetBeltLayer", true, false) else null
	check(panel != null and panel.slot_cards.size() == 4 and panel.rows.size() >= 8, "the panel opens with 4 belt slots and the catalog")
	if panel:
		check(panel.buy_gadget("clamp_mine") == "" and GadgetStock.owned("clamp_mine") == 1, "panel: buy a Clamp Mine")
		check(panel.craft_gadget("clamp_mine") == "" and GadgetStock.owned("clamp_mine") == 2, "panel: craft a Clamp Mine")
		panel.select_slot(3)
		check(panel.load_gadget("clamp_mine", panel.selected_slot) == "" and String(GadgetStock.slot(3)["id"]) == "clamp_mine", "panel: load into the selected slot")
		check(panel.unload_slot(3) == 1 and GadgetStock.owned("clamp_mine") == 2, "panel: unload back to the stash")
		check((panel.rows["clamp_mine"]["owned"] as Label).text == "Stash 2", "panel shows stash counts")
		panel.close()
		await _frames(2)
		check(g.find_child("GadgetBeltLayer", true, false) == null, "panel closes")
	g.queue_free()
	await _frames(2)


# ---------------------------------------------------------------- arena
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
	_box(Vector3(300, 1, 300), Vector3(0, -0.5, 0))
	player = PlayerRobot.new()
	player.health_mult = 50.0
	player.setup(PartDB.starter_loadout, "player")
	player.position = Vector3(0, 0.3, 0)
	arena.add_child(player)
	player.controls_enabled = false
	arena.player = player
	await _frames(2)


func _enemy(type_id: String, pos: Vector3, rot_y: float = 0.0) -> EnemyRobot:
	var t: Dictionary = PartDB.enemy_types[type_id]
	var e := EnemyRobot.new()
	e.display_name = String(t.get("name", type_id))
	e.health_mult = float(t.get("health_mult", 1.0)) * 3.0
	e.damage_mult = 0.05
	e.aim_error_deg = 0.0
	e.detect_range = float(t.get("detect", 30.0))
	e.setup(t["loadout"], "enemy", false)
	e.position = Vector3(pos.x, 0.3, pos.z)
	e.rotation.y = rot_y
	arena.add_child(e)
	e.target = player
	return e


func _hp(r: Robot) -> float:
	var t := 0.0
	for s in r.parts:
		t += float(r.parts[s]["hp"])
	return t


func _test_effects() -> void:
	GameState.new_game()
	# --- Shrapnel Puck: damages hostiles in radius, aggros them, walls block.
	await _make_arena()
	var e := _enemy("scav", Vector3(0, 0, -14), 0.0)
	var hidden := _enemy("scav", Vector3(12, 0, -14), 0.0)
	_box(Vector3(1, 4, 6), Vector3(9.5, 2, -14))
	await _frames(5)
	var hp0 := _hp(e)
	var hp_hidden := _hp(hidden)
	var player_hp := _hp(player)
	GadgetEffects.detonate("shrapnel_puck", arena, Vector3(1.5, 0, -14), player)
	await _frames(2)
	check(_hp(e) < hp0 - 20.0, "Shrapnel Puck damages a robot in radius (%.0f -> %.0f)" % [hp0, _hp(e)])
	check(is_equal_approx(_hp(hidden), hp_hidden), "a wall shields a robot from the blast")
	check(is_equal_approx(_hp(player), player_hp), "the thrower is not hit by their own puck")
	await _frames(3)
	check(e.brain.is_aware() and e.target == player, "the hit bot engages the thrower (%s)" % e.state)
	check(get_tree().get_nodes_in_group("fx_gadgets").size() > 0, "blast spawns gadget VFX")

	# --- Arc Snare: stun stops firing and moving.
	await _make_arena()
	e = _enemy("scav", Vector3(0, 0, -12), 0.0)
	e.rotation.y = 0.0
	e.alert(false)
	var shots := [0]
	e.weapon_fired.connect(func(_s: String, _f: Vector3, _t: Vector3) -> void: shots[0] += 1)
	await _frames(60)
	check(shots[0] > 0, "control: an aware bot fires at the player (%d shots)" % shots[0])
	var hit := GadgetEffects.arc_blast(arena, e.global_position + Vector3(1, 0, 0), player, 6.0, 2.6, 6.0)
	check(hit.has(e) and not e.can_act() and GadgetEffects.is_stunned(e), "Arc Snare stuns the bot")
	shots[0] = 0
	var pos0 := e.global_position
	await _secs(1.6)
	check(shots[0] == 0, "stunned bot does not fire")
	check(Vector2(e.global_position.x - pos0.x, e.global_position.z - pos0.z).length() < 0.3, "stunned bot does not move (%.2f m)" % Vector2(e.global_position.x - pos0.x, e.global_position.z - pos0.z).length())
	check(e.find_child("StunCrackle", true, false) != null, "stun crackle VFX on the bot")
	await _secs(1.6)
	check(e.can_act(), "stun wears off")

	# --- Murk Canister: smoke blocks sight and detection.
	await _make_arena()
	e = _enemy("scav", Vector3(0, 0, -16), 0.0)
	e.rotation.y = 0.0  # facing -Z (away)
	e.look_at(Vector3(0, e.global_position.y, 0), Vector3.UP)  # face the player
	await _frames(2)
	check(e.has_line_of_sight(), "control: clear line of sight")
	var smoke := GadgetSmoke.spawn(arena, Vector3(0, 0, -8), 6.5, 13.0)
	await _secs(1.2)
	check(not e.has_line_of_sight(), "smoke between blocks line of sight")
	check(not e._can_see(player), "smoke blocks _can_see (rival pilot targeting)")
	check(GadgetSmoke.blocks(Vector3(0, 1, -16), Vector3(0, 1, 0)) and not GadgetSmoke.blocks(Vector3(30, 1, -16), Vector3(30, 1, 0)), "blocks() only for lines through the cloud")
	# Drive perception directly with the bot frozen facing you (deterministic).
	e.set_physics_process(false)
	e.look_at(Vector3(0, e.global_position.y, 0), Vector3.UP)
	e.brain.suspicion = 0.0
	for i in 15:
		e.brain._perceive(0.2)
	check(not e.brain.is_aware() and e.brain.suspicion == 0.0, "bot facing you through smoke never notices you (suspicion %.2f, %s)" % [e.brain.suspicion, e.state])
	smoke.queue_free()
	await _frames(2)
	for i in 3:
		e.brain._perceive(0.2)
	check(e.brain.suspicion > 0.0 or e.brain.is_aware(), "without smoke the same bot starts noticing you (%.2f, %s)" % [e.brain.suspicion, e.state])
	e.set_physics_process(true)
	# Aware bot loses you when smoke drops between.
	e.alert(false)
	await _frames(10)
	GadgetSmoke.spawn(arena, Vector3(0, 0, -8), 6.5, 13.0)
	await _secs(1.0)
	# Freeze the bot where it stands (a charging bot could close inside
	# close_sense and legitimately sense you), then tick perception.
	e.set_physics_process(false)
	e.global_position = Vector3(0, e.global_position.y, -16)
	for i in 8:
		e.brain._perceive(0.2)
	check(not e.brain.los and e.brain.since_seen > 0.5, "an engaged bot loses sight of you behind smoke (since_seen %.1f)" % e.brain.since_seen)

	# --- Clamp Mine: arms, then triggers on a hostile.
	await _make_arena()
	var mine: Node3D = GadgetEffects.place("clamp_mine", player, Vector3(0, 0, -10))
	e = _enemy("scav", Vector3(0, 0, -30), 0.0)
	e.process_mode = Node.PROCESS_MODE_DISABLED
	await _frames(5)
	check(not mine.get("armed"), "mine starts unarmed")
	await _secs(1.4)
	check(mine.get("armed") and is_instance_valid(mine), "mine arms after its delay and waits")
	hp0 = _hp(e)
	e.process_mode = Node.PROCESS_MODE_INHERIT
	e.global_position = Vector3(1.0, 0.3, -10)
	await _frames(8)
	check(not is_instance_valid(mine) or mine.get("exploded"), "mine triggers on a hostile robot")
	check(_hp(e) < hp0 - 20.0, "mine damages the robot (%.0f -> %.0f)" % [hp0, _hp(e)])

	# --- Sentry Pod: shoots the nearest hostile.
	await _make_arena()
	e = _enemy("scav", Vector3(4, 0, -14), 0.0)
	e.set_physics_process(false)  # stand still (PROCESS_MODE_DISABLED would remove its hitboxes)
	var sentry: Node3D = GadgetEffects.place("sentry_pod", player, Vector3(0, 0, -2))
	hp0 = _hp(e)
	# Poll instead of a fixed wait so slow CI runners get time to acquire and fire.
	var saw_enemy := false
	var saw_player := false
	var t_wait := 0.0
	while t_wait < 12.0:
		await _frames(1)
		t_wait += get_physics_process_delta_time()
		var tg: Variant = sentry.get("target")
		if tg == e:
			saw_enemy = true
		elif tg == player:
			saw_player = true
		if t_wait > 3.0 and int(sentry.get("shots")) > 3 and int(sentry.get("hits")) > 0 and _hp(e) < hp0:
			break
	check(int(sentry.get("shots")) > 3 and int(sentry.get("hits")) > 0, "sentry fires at the hostile (%d shots, %d hits)" % [sentry.get("shots"), sentry.get("hits")])
	check(_hp(e) < hp0, "sentry damages the hostile (%.0f -> %.0f)" % [hp0, _hp(e)])
	check(saw_enemy and not saw_player, "sentry targets the enemy, not the player")
	sentry.set("age", 999.0)
	await _secs(0.6)
	check(not is_instance_valid(sentry), "sentry folds up when its time runs out")

	# --- Patch Nanites: repairs the most damaged part over time.
	await _make_arena()
	var legs: Dictionary = player.parts["legs"]
	legs["hp"] = float(legs["max_hp"]) * 0.3
	var before := float(legs["hp"])
	check(GadgetEffects.most_damaged_slot(player) == "legs", "nanites pick the most damaged part")
	check(GadgetEffects.apply_self("patch_nanites", player), "nanites start")
	await _secs(GadgetDB.param("patch_nanites", "seconds", 4.0) + 0.5)
	var gained := float(legs["hp"]) - before
	check(absf(gained - GadgetDB.param("patch_nanites", "heal", 70.0)) < 3.0, "nanites repaired %.0f HP over a few seconds" % gained)
	check(player.find_child("PatchNanites", true, false) == null, "nanite job ends")
	for s in player.parts:
		player.parts[s]["hp"] = player.parts[s]["max_hp"]
	check(not GadgetEffects.apply_self("patch_nanites", player), "nanites aren't wasted on a healthy bot")

	# --- Cryo Flask: dumps heat, even in an overheat shutdown.
	player.heat = 80.0
	check(GadgetEffects.apply_self("cryo_flask", player) and player.heat < 1.0, "Cryo Flask drops heat to zero")
	player.add_heat(150.0)
	check(player.shutdown_timer > 0.0, "control: bot overheated and shut down")
	GameState.gadget_belt = GadgetStock.empty_belt()
	GameState.add_gadget("cryo_flask", 1)
	GadgetStock.load_slot(0, "cryo_flask", 1)
	var belt := GadgetBelt.of(player)
	player.controls_enabled = true
	check(belt != null and belt.use_slot(0) and player.shutdown_timer <= 0.0 and player.heat < 1.0, "Cryo Flask works during a shutdown and ends it")
	player.controls_enabled = false

	# --- Lure Beacon: pulls a patrol over.
	await _make_arena()
	e = _enemy("scav", Vector3(-30, 0, -30), 0.0)
	await _frames(20)
	check(not e.brain.is_aware(), "control: patrol unaware")
	var lure_pos := Vector3(-30, 0, -6)
	var d0 := e.global_position.distance_to(lure_pos)
	GadgetEffects.detonate("lure_beacon", arena, lure_pos, player)
	await _frames(30)
	check(e.state == "investigate", "the lure sends the patrol to investigate (%s)" % e.state)
	await _secs(3.0)
	var d1 := e.global_position.distance_to(lure_pos)
	check(d1 < d0 - 4.0, "the patrol walks toward the lure (%.0f m -> %.0f m)" % [d0, d1])

	# --- Rival pilots pop smoke when they break off under fire.
	await _make_arena()
	var rv := EnemyRobot.new()
	rv.setup(PartDB.enemy_types["scav"]["loadout"], "rival_1", false)
	rv.position = Vector3(10, 0.3, -10)
	arena.add_child(rv)
	await _frames(2)
	check(not GadgetEffects.rival_smoke(rv), "no smoke when not under fire")
	rv.last_attacker_time = Time.get_ticks_msec() / 1000.0
	var clouds := GadgetSmoke.live().size()
	check(GadgetEffects.rival_smoke(rv) and GadgetSmoke.live().size() == clouds + 1, "a rival under fire pops smoke when fleeing")
	check(not GadgetEffects.rival_smoke(rv), "rivals carry just one")

	# --- Thrown arc lands where predicted.
	await _make_arena()
	var from := Vector3(0, 2, 0)
	var target := Vector3(0, 0, -15)
	var tt := 0.9
	var g := 16.0
	var vel := (target - from) / tt + Vector3(0, 0.5 * g * tt, 0)
	var pts := GadgetThrowable.predict(arena.get_world_3d().direct_space_state, from, vel, g, [])
	var land: Vector3 = pts[pts.size() - 1]
	check(land.distance_to(target) < 1.0, "trajectory prediction lands on the target (%.2f m off)" % land.distance_to(target))
	var th := GadgetThrowable.launch(arena, "lure_beacon", player, from, vel, g)
	var landed_at := [Vector3.INF]
	th.landed.connect(func(p: Vector3) -> void: landed_at[0] = p)
	await _secs(1.4)
	check((landed_at[0] as Vector3).distance_to(target) < 1.2, "thrown gadget lands at the predicted spot")
	check(get_tree().get_nodes_in_group("gadget_lures").size() > 0, "the thrown lure deployed on landing")
	arena.queue_free()
	arena = null
	await _frames(3)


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


func _new_world() -> DeployWorld:
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(10)
	_freeze(w)
	return w


func _test_playthrough() -> void:
	GameState.new_game()
	GameState.deploying_junk = false
	GameState.gadget_belt = GadgetStock.empty_belt()
	GameState.gadgets = {}
	for id in ["shrapnel_puck", "patch_nanites", "cryo_flask", "murk_canister"]:
		GameState.add_gadget(id, 3)
	GadgetStock.load_slot(0, "shrapnel_puck", 2)
	GadgetStock.load_slot(1, "patch_nanites", 2)
	GadgetStock.load_slot(2, "cryo_flask", 1)
	GadgetStock.load_slot(3, "murk_canister", 2)
	GameState.save_game()

	# Run 1: use gadgets with the real input actions, then die.
	var w := await _new_world()
	var belt := GadgetBelt.of(w.player)
	check(belt != null and belt.total() == 7, "run starts with the belt on the bot (%d gadgets)" % (belt.total() if belt else -1))
	var widget: Node = w.hud.find_child("GadgetBeltWidget", true, false)
	check(widget != null, "HUD shows the belt widget")
	await _frames(2)
	check(widget != null and widget.visible, "belt widget is visible in the run")
	var legs: Dictionary = w.player.parts["legs"]
	legs["hp"] = float(legs["max_hp"]) * 0.4
	await _tap("gadget_2")
	check(belt.count(1) == 1 and belt.cooldown_left("patch_nanites") > 0.0, "key 2 uses Patch Nanites (1 left, cooling down)")
	await _tap("gadget_2")
	check(belt.count(1) == 1, "cooldown blocks a second use")
	w.player.heat = 70.0
	await _tap("gadget_3")
	check(belt.count(2) == 0 and w.player.heat < 1.0, "key 3 uses the Cryo Flask (heat %.0f)" % w.player.heat)
	# Throw: hold to aim (preview), release to throw.
	await get_tree().physics_frame
	Input.action_press("gadget_1")
	await _frames(4)
	check(belt.aiming and belt.preview.visible, "holding key 1 aims a Shrapnel Puck with a trajectory preview")
	var landing: Vector3 = belt.preview.landing
	check(landing != Vector3.ZERO, "preview shows a landing spot")
	Input.action_release("gadget_1")
	await _frames(2)
	check(not belt.aiming and belt.count(0) == 1, "releasing throws it (1 left)")
	check(w.find_child("Thrown_shrapnel_puck", true, false) != null, "the puck is in flight")
	await _secs(1.6)
	check(w.find_child("Thrown_shrapnel_puck", true, false) == null, "the puck landed and burst")
	# Q cycles, F uses the selected slot.
	belt.select(0)
	await _tap("gadget_cycle")
	check(belt.selected == 1, "Q cycles to the next loaded slot (%d)" % belt.selected)
	await _tap("gadget_cycle")
	check(belt.selected == 3, "Q skips the empty slot (%d)" % belt.selected)
	await get_tree().physics_frame
	Input.action_press("gadget_use")
	await _frames(3)
	check(belt.aiming, "F aims the selected Murk Canister")
	Input.action_release("gadget_use")
	await _frames(3)
	check(belt.count(3) == 1, "F throws it (1 left)")
	check(GadgetStock.belt_count() == 3, "used gadgets are gone from the belt (%d left)" % GadgetStock.belt_count())
	# Die: the belt is lost.
	w.player.take_hit("chassis", 1.0e6, "kinetic", null)
	await _frames(5)
	check(w.run_over, "run 1 ends with a severed link")
	check(GadgetStock.belt_count() == 0, "belt lost on death")
	GameState.gadget_belt = []
	GameState.load_game()
	check(GadgetStock.belt_count() == 0, "the lost belt is saved")
	check(GameState.last_report.find("Belt lost") >= 0, "run report mentions the lost belt")
	w.queue_free()
	await _frames(5)

	# Run 2: load what's left in the stash, use one, extract.
	GadgetStock.load_slot(0, "shrapnel_puck", 1)
	GadgetStock.load_slot(1, "patch_nanites", 1)
	GameState.save_game()
	w = await _new_world()
	belt = GadgetBelt.of(w.player)
	check(belt.total() == 2, "run 2 starts with the reloaded belt (%d)" % belt.total())
	w.player.parts["chassis"]["hp"] = float(w.player.parts["chassis"]["max_hp"]) * 0.5
	await _tap("gadget_2")
	check(belt.total() == 1, "used Patch Nanites in run 2")
	var fixed: ExtractPoint = null
	for p in w.extract_points:
		if p.mode == "fixed":
			fixed = p
			break
	w.player.global_position = fixed.global_position + Vector3(0, 0.4, 0)
	w.player.velocity = Vector3.ZERO
	await _secs(MapDB.extract_hold_seconds() + 0.8)
	check(w.run_over and GameState.last_report.begins_with("EXTRACTED"), "run 2 extracts")
	check(GadgetStock.belt_count() == 1 and String(GadgetStock.slot(0)["id"]) == "shrapnel_puck", "leftover gadget kept on the belt after extracting")
	GameState.gadget_belt = []
	GameState.load_game()
	check(GadgetStock.belt_count() == 1, "kept belt is saved")
	w.queue_free()
	await _frames(5)

	# Run 3: a junkyard bot carries no belt, and its death leaves the belt alone.
	GameState.deploying_junk = true
	w = await _new_world()
	check(GadgetBelt.of(w.player) == null, "a junkyard bot deploys without the gadget belt")
	w.player.take_hit("chassis", 1.0e6, "kinetic", null)
	await _frames(5)
	check(w.run_over, "junk run ends with a severed link")
	check(GadgetStock.belt_count() == 1, "a junkyard bot's death keeps the real belt (%d)" % GadgetStock.belt_count())
	check(GameState.last_report.find("Belt lost") < 0, "junk run report does not mention a lost belt")
	GameState.deploying_junk = false
	w.queue_free()
	await _frames(5)
