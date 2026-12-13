extends Node
## Enemy AI test: builds small arenas in code and checks perception,
## squads, tokens, retreat-to-cover, telegraphs and turret mode.
## Run headless:  godot --headless --path . res://tests/ai_test.tscn

const AIBrainScript := preload("res://scripts/ai/ai_brain.gd")
const DirectorScript := preload("res://scripts/ai/ai_director.gd")
const Cover := preload("res://scripts/ai/cover_finder.gd")
const AIConf := preload("res://scripts/ai/ai_config.gd")


class YardStub extends Node3D:
	var player: Robot

	func _ready() -> void:
		add_to_group("yard")

	func log_msg(_text: String) -> void:
		pass

	func spawn_part_pickup(_id: String, _pos: Vector3) -> void:
		pass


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


func _box(size: Vector3, pos: Vector3) -> void:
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


func _make_arena(walls: bool) -> void:
	if arena:
		arena.queue_free()
		await _frames(3)
	arena = YardStub.new()
	add_child(arena)
	_box(Vector3(300, 1, 300), Vector3(0, -0.5, 0))
	if walls:
		for p in [Vector3(-7, 1.5, -18), Vector3(7, 1.5, -18), Vector3(0, 1.5, -26), Vector3(-14, 1.5, -10), Vector3(14, 1.5, -10)]:
			_box(Vector3(4, 3, 1), p)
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
	e.health_mult = float(t.get("health_mult", 1.0))
	e.damage_mult = 0.05
	e.aim_error_deg = float(t.get("aim_error", 4.0))
	e.detect_range = float(t.get("detect", 30.0))
	e.setup(t["loadout"], "enemy", false)
	e.position = Vector3(pos.x, 0.3, pos.z)
	e.rotation.y = rot_y
	arena.add_child(e)
	e.target = player
	return e


func _brain(e: EnemyRobot) -> Object:
	return e.brain


func _run() -> void:
	print("== AI test ==")
	GameState.save_path = "user://ai_test_save.json"
	GameState.new_game()
	var cannon_speed: float = AIConf.projectile_speed(PartDB.get_part("slug_cannon"))
	check(cannon_speed > 1.0, "AI reads the cannon's projectile speed for leading (%.0f)" % cannon_speed)

	# 1. Hearing: facing away; a gunshot draws it in.
	await _make_arena(false)
	var e := _enemy("scav", Vector3(0, 0, -22), 0.0)  # faces -Z, away from player; inside the 26 m hearing range
	await _frames(20)
	check(e.state == "patrol", "unaware bot starts on patrol (%s)" % e.state)
	e.home = e.global_position
	var start_d := e.global_position.distance_to(player.global_position)
	player.heat = 0.0
	player.fire_weapon("weapon_l", player.chest_point() + Vector3(5, 0, -20))
	await _frames(3)
	check(e.state == "investigate", "bot heard the gunshot and investigates (%s)" % e.state)
	await _frames(150)
	check(e.global_position.distance_to(player.global_position) < start_d - 3.0, "investigating bot moved toward the sound")
	await _frames(180)
	check(e.state in ["engage", "flank", "take_cover"] or _brain(e).suspicion > 0.3, "investigating bot spots the player (%s, sus %.2f)" % [e.state, _brain(e).suspicion])

	# 1b. No hordes: a gunshot near six idle bots wakes at most max_responders.
	await _make_arena(false)
	var crowd: Array = []
	for k in 6:
		crowd.append(_enemy("scav", Vector3(-10.0 + float(k) * 4.0, 0, -16.0 - float(k % 2) * 3.0), 0.0))
	await _frames(20)
	player.heat = 0.0
	player.cooldowns["weapon_l"] = 0.0
	player.fire_weapon("weapon_l", player.chest_point() + Vector3(20, 0, 20))  # shoot away from the crowd
	await _frames(3)
	var woke := 0
	for x in crowd:
		if (x as EnemyRobot).state != "patrol":
			woke += 1
	var cap := int(AIConf.section("hearing").get("max_responders", 999))
	check(woke >= 1 and woke <= cap, "one gunshot wakes at most %d of 6 nearby bots (%d)" % [cap, woke])

	# 2. Damage alerts the squad, not bots far away; 3. exactly one flanker.
	await _make_arena(false)
	var a := _enemy("patrol", Vector3(-3, 0, -45), PI)
	var b := _enemy("scav", Vector3(3, 0, -46), PI)
	var c := _enemy("scav", Vector3(0, 0, -50), PI)
	var far := _enemy("scav", Vector3(60, 0, -80), PI)
	for x in [a, b, c, far]:
		x.detect_range = 10.0  # can't see the player at 45 m
	await _frames(10)
	a.take_hit("chassis", 1.0, "kinetic", player)
	await _frames(2)
	check(a.state in AIBrainScript.AWARE_STATES, "damaged bot alerts (%s)" % a.state)
	check(b.state in AIBrainScript.AWARE_STATES and c.state in AIBrainScript.AWARE_STATES, "damage alerted its squad (%s, %s)" % [b.state, c.state])
	check(not (far.state in AIBrainScript.AWARE_STATES), "distant bot not alerted (%s)" % far.state)
	await _frames(60)
	var flankers := 0
	for x in [a, b, c]:
		if _brain(x).is_flanker:
			flankers += 1
	check(flankers == 1, "squad of 3 assigns exactly one flanker (%d)" % flankers)
	await _frames(30)
	var flank_state := false
	for x in [a, b, c]:
		if _brain(x).is_flanker and x.state == "flank":
			flank_state = true
	check(flank_state, "flanker is in flank state")

	# 4. Attack tokens cap simultaneous shooters on the player.
	await _make_arena(false)
	var bots: Array = []
	for i in 5:
		var ang := -0.6 + 0.3 * i
		bots.append(_enemy("scav", Vector3(sin(ang) * 13.0, 0, -cos(ang) * 13.0), 0.0))
	var last_shot: Dictionary = {}
	for x in bots:
		var bot: EnemyRobot = x
		bot.weapon_fired.connect(func(_s: String, _f: Vector3, _t: Vector3) -> void: last_shot[bot.get_instance_id()] = Engine.get_physics_frames())
	await _frames(5)
	for x in bots:
		(x as EnemyRobot).alert(false)
	var max_concurrent := 0
	var max_tokens := 0
	var shooters_seen: Dictionary = {}
	for f in 300:
		await get_tree().physics_frame
		var now := Engine.get_physics_frames()
		var n := 0
		for id in last_shot:
			if now - int(last_shot[id]) <= 2:
				n += 1
				shooters_seen[id] = true
		max_concurrent = maxi(max_concurrent, n)
		max_tokens = maxi(max_tokens, DirectorScript.instance.token_holders(player))
	check(max_tokens <= 2 and max_tokens >= 1, "attack tokens never exceed 2 holders (max %d)" % max_tokens)
	check(max_concurrent <= 2, "never more than 2 bots shooting at once (max %d)" % max_concurrent)
	check(shooters_seen.size() >= 2, "tokens rotate/share between bots (%d shooters)" % shooters_seen.size())

	# 5. Crippled bot retreats to a spot the player can't see.
	await _make_arena(true)
	var r := _enemy("scav", Vector3(0, 0, -13), 0.0)
	await _frames(5)
	r.alert(false)
	await _frames(20)
	r.parts["chassis"]["hp"] = float(r.parts["chassis"]["max_hp"]) * 0.2
	r.take_hit("chassis", 1.0, "kinetic", player)
	await _frames(2)
	check(r.state == "retreat", "bot below 25%% integrity retreats (%s)" % r.state)
	var cp: Vector3 = _brain(r).cover_point
	var arrived := false
	for f in 360:
		await get_tree().physics_frame
		cp = _brain(r).cover_point
		if r.state == "retreat" and _brain(r).cover_phase == "hide":
			arrived = true
			break
	await _frames(6)
	check(arrived, "retreating bot reached a hiding spot (%.1f m from it)" % r.global_position.distance_to(cp))
	check(not Cover.visible_from(r, player.chest_point(), cp), "retreat point is out of the player's line of sight (%s)" % cp)
	# If the spot turns out exposed (e.g. it settled on a shadow edge) the brain
	# re-seeks cover; give it up to 2 s to end up hidden.
	for f in 120:
		if not r.has_line_of_sight():
			break
		await get_tree().physics_frame
	check(not r.has_line_of_sight(), "player has no line of sight to the hiding bot (bot %s, %s/%s)" % [r.global_position, r.state, _brain(r).cover_phase])

	# 6. Sentinel telegraphs (aim laser) before its slug shot.
	await _make_arena(false)
	var s := _enemy("sentinel", Vector3(0, 0, -20), 0.0)
	var slug_frame := [-1]
	s.weapon_fired.connect(func(slot: String, _f: Vector3, _t: Vector3) -> void:
		if slot == "weapon_l" and slug_frame[0] < 0:
			slug_frame[0] = Engine.get_physics_frames())
	await _frames(5)
	s.alert(false)
	var tele_frame := -1
	var laser_seen := false
	for f in 300:
		await get_tree().physics_frame
		var sb: Object = _brain(s)
		if tele_frame < 0 and sb.telegraph_slot == "weapon_l":
			tele_frame = Engine.get_physics_frames()
		if sb.laser and sb.laser.visible:
			laser_seen = true
		if slug_frame[0] >= 0:
			break
	check(tele_frame >= 0 and laser_seen, "sentinel shows an aim laser before the slug shot")
	check(slug_frame[0] > 0 and slug_frame[0] - tele_frame >= 33, "slug fired %d frames (>= ~0.55 s) after the telegraph began" % (slug_frame[0] - tele_frame))

	# 7. Destroyed legs: turret mode (no movement, still fires).
	await _make_arena(false)
	var t := _enemy("patrol", Vector3(4, 0, -14), 0.0)
	var fired := [0]
	t.weapon_fired.connect(func(_s: String, _f: Vector3, _t: Vector3) -> void: fired[0] += 1)
	await _frames(5)
	t.alert(false)
	t.take_hit("legs", 9999.0, "kinetic", player)
	await _frames(20)
	var p0 := t.global_position
	fired[0] = 0
	await _frames(240)
	check(Vector2(t.global_position.x - p0.x, t.global_position.z - p0.z).length() < 0.3, "legless bot stays in place (moved %.2f m)" % t.global_position.distance_to(p0))
	check(fired[0] > 0 and not t.dead, "legless bot keeps firing as a turret (%d shots)" % fired[0])

	arena.queue_free()
	await _frames(3)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameState.save_path))
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
