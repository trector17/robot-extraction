extends Node
## C70: new enemy roles (marksman, medic, shieldbearer), role swaps that keep
## density, and the role glyph over each rogue bot's head.
## Run headless:  godot --headless --path . res://tests/c70_roles_test.tscn

const AIConf := preload("res://scripts/ai/ai_config.gd")
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")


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


func _make_arena() -> void:
	if arena:
		arena.queue_free()
		await _frames(3)
	arena = YardStub.new()
	add_child(arena)
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(300, 1, 300)
	cs.shape = bs
	sb.add_child(cs)
	sb.position = Vector3(0, -0.5, 0)
	arena.add_child(sb)
	player = PlayerRobot.new()
	player.health_mult = 50.0
	player.setup(PartDB.starter_loadout, "player")
	player.position = Vector3(0, 0.3, 0)
	arena.add_child(player)
	player.controls_enabled = false
	arena.player = player
	await _frames(2)


func _enemy(type_id: String, pos: Vector3, rot_y: float = PI) -> EnemyRobot:
	var t: Dictionary = PartDB.enemy_types[type_id]
	var e := EnemyRobot.new()
	e.display_name = String(t.get("name", type_id))
	e.enemy_type = type_id
	e.health_mult = float(t.get("health_mult", 1.0))
	e.damage_mult = 0.01
	e.aim_error_deg = float(t.get("aim_error", 4.0))
	e.detect_range = float(t.get("detect", 30.0))
	e.setup(t["loadout"], "enemy", false)
	if String(t.get("role", "")) != "":
		e.role = String(t["role"])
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


func _run() -> void:
	print("== C70 enemy roles test ==")
	EnemyDirector.cap_force_off = true   # this suite counts the whole roster (the live cap has its own test)
	GameState.save_path = "user://c70_roles_test_save.json"
	GameState.new_game()

	# 1. Data: the new roles and types exist and wire together.
	for r in ["marksman", "medic", "shieldbearer"]:
		check(not AIConf.role_cfg(r).is_empty(), "ai.json has the %s role" % r)
	check(PartDB.enemy_types.has("mender") and String(PartDB.enemy_types["mender"].get("role", "")) == "medic", "Patch Medic type is a medic")
	check(PartDB.enemy_types.has("shieldbearer") and String(PartDB.enemy_types["shieldbearer"].get("role", "")) == "shieldbearer", "Shieldbearer type is a shieldbearer")
	check(String(PartDB.enemy_types["sniper"].get("role", "")) == "marksman", "Longshot now plays the marksman role")
	for typ in ["mender", "shieldbearer"]:
		check(int(PartDB.enemy_types[typ].get("count", 0)) == 0, "%s never spawns on its own count (swaps only)" % typ)
		for z in ["outer", "red"]:
			check(Loot.enemy_table(typ, z, "rustfield") != "", "%s has a %s pocket table" % [typ, z])

	# 2. Role swaps: one for one, last member of every other squad.
	check(EnemyRoles.swap_type("patrol", 0, 2, true) == "shieldbearer", "first patrol squad's last bot becomes a Shieldbearer")
	check(EnemyRoles.swap_type("patrol", 1, 2, true) == "patrol", "second patrol squad stays as is")
	check(EnemyRoles.swap_type("patrol", 0, 2, false) == "patrol", "only the last member swaps")
	check(EnemyRoles.swap_type("scav", 0, 1, true) == "scav", "lone bots never swap")
	check(EnemyRoles.swap_type("scav", 2, 2, true) == "mender", "third scav squad gets a Patch Medic")
	check(EnemyRoles.swap_type("sentinel", 0, 2, true) == "sentinel", "unlisted types never swap")
	check(EnemyRoles.yard_swap("patrol", 1, 2) == "shieldbearer" and EnemyRoles.yard_swap("patrol", 0, 2) == "patrol", "classic yard: last Patrol Bot is a Shieldbearer")

	# 3. Glyph textures: one distinct shape per role.
	var seen_shapes: Dictionary = {}
	var all_ok := true
	for r in EnemyRoles.SHAPES:
		var tex := EnemyRoles.glyph_texture(String(r))
		var img := tex.get_image() if tex else null
		if img == null:
			all_ok = false
			continue
		var opaque := 0
		for y in range(0, img.get_height(), 2):
			for x in range(0, img.get_width(), 2):
				if img.get_pixel(x, y).a > 0.9 and img.get_pixel(x, y).r > 0.9:
					opaque += 1
		if opaque < 60:
			all_ok = false
		seen_shapes[str(img.get_data()).hash()] = r
	check(all_ok, "every role glyph has a solid fill")
	check(seen_shapes.size() == EnemyRoles.SHAPES.size(), "%d roles draw %d distinct glyphs" % [EnemyRoles.SHAPES.size(), seen_shapes.size()])

	# 4. Glyph over each bot's head, faction coloured, fixed screen size.
	await _make_arena()
	var kinds := {"scav": "skirmisher", "patrol": "trooper", "brute": "brawler", "sentinel": "sentinel", "sniper": "marksman", "mender": "medic", "shieldbearer": "shieldbearer"}
	var bots: Dictionary = {}
	var x := -18.0
	for typ in kinds:
		bots[typ] = _enemy(typ, Vector3(x, 0, -60))
		x += 6.0
	await _frames(3)
	var glyph_ok := true
	for typ in kinds:
		var e: EnemyRobot = bots[typ]
		var g := e.get_node_or_null(EnemyRoles.GLYPH_NAME) as Sprite3D
		if g == null or not g.visible or String(g.get_meta("role", "")) != String(kinds[typ]) or not g.fixed_size:
			glyph_ok = false
			printerr("    glyph wrong on %s (%s)" % [typ, g.get_meta("role", "?") if g else "none"])
			continue
		if not g.modulate.is_equal_approx(Color(FactionMarks.SCAV.r, FactionMarks.SCAV.g, FactionMarks.SCAV.b, g.modulate.a)):
			glyph_ok = false
		if g.position.y <= e.name_tag.position.y:
			glyph_ok = false
	check(glyph_ok, "every rogue bot wears its role glyph above its name tag, in scav faction colour")
	var brute: EnemyRobot = bots["brute"]
	brute.take_hit("core", 99999.0, "kinetic", player)
	await _frames(2)
	check(brute.dead and not (brute.get_node(EnemyRoles.GLYPH_NAME) as Sprite3D).visible, "glyph goes out when the bot is wrecked")

	# 5. Medic walks to a hurt ally and drops a Mend Field on it.
	await _make_arena()
	var ally := _enemy("patrol", Vector3(8, 0, -26))
	var medic := _enemy("mender", Vector3(-6, 0, -34))
	await _frames(3)
	for s in ["chassis", "legs", "weapon_l"]:
		ally.parts[s]["hp"] = float(ally.parts[s]["max_hp"]) * 0.35
	ally.alert(false)
	medic.alert(false)
	var hp0 := _hp(ally)
	var start_gap := medic.global_position.distance_to(ally.global_position)
	var closest := start_gap
	for f in 420:
		await get_tree().physics_frame
		closest = minf(closest, medic.global_position.distance_to(ally.global_position))
		if medic.brain.mends_cast > 0 and f > 120:
			break
	await _frames(90)  # let the field tick a few times
	check(closest < start_gap - 6.0, "medic moved to its hurt ally (%.1f -> %.1f m)" % [start_gap, closest])
	check(medic.brain.mends_cast >= 1, "medic dropped a Mend Field (%d)" % medic.brain.mends_cast)
	check(_hp(ally) > hp0 + 5.0, "the Mend Field repaired the ally (%.0f -> %.0f HP)" % [hp0, _hp(ally)])
	var heal_left := float(CoreAbility.of(medic).cooldown_left("mend_field"))
	check(heal_left > 0.0 and heal_left < AbilityDB.cooldown("mend_field"), "medic's Mend Field is on its own (shorter) cooldown (%.1f s)" % heal_left)

	# 5b. An ally whose only damage is destroyed parts can't be mended
	# (Mend Field skips destroyed parts), so the medic keeps its cooldown.
	await _make_arena()
	var wreck := _enemy("patrol", Vector3(4, 0, -30))
	var medic2 := _enemy("mender", Vector3(-2, 0, -32))
	await _frames(3)
	for s in wreck.parts:
		if s == "core" or AbilityAI.hp_ratio(wreck) < 0.6:
			continue
		wreck.parts[s]["hp"] = 0.0
		wreck.parts[s]["destroyed"] = true
	wreck.alert(false)
	medic2.alert(false)
	check(AbilityAI.hp_ratio(wreck) < float(medic2.brain.rc.get("heal_below", 0.8)) and GadgetEffects.most_damaged_slot(wreck) == "", "setup: ally hurt only by destroyed parts")
	check(medic2.brain._hurt_ally() == null, "medic ignores an ally with nothing Mend Field can repair")
	for f in 120:
		await get_tree().physics_frame
	check(medic2.brain.mends_cast == 0 and CoreAbility.of(medic2).is_ready("mend_field"), "medic doesn't burn Mend Field on destroyed-only damage (%d casts)" % medic2.brain.mends_cast)

	# 6. Shieldbearer stands between its squadmate and the target, dome up.
	await _make_arena()
	var ward := _enemy("sniper", Vector3(0, 0, -30))
	ward.brain.rc = ward.brain.rc.duplicate()
	ward.brain.rc["kite_range"] = 0.0
	ward.brain.rc["cover_on_engage"] = false
	ward.brain.rc["uses_cover"] = false
	var guard := _enemy("shieldbearer", Vector3(8, 0, -36))
	await _frames(3)
	ward.alert(false)
	guard.alert(false)
	var raised_seen := false
	for f in 360:
		await get_tree().physics_frame
		if guard.has_meta(CoreAbility.META_SHIELD):
			raised_seen = true
	var wp := ward.global_position
	var to_p := player.global_position - wp
	to_p.y = 0.0
	var rel := guard.global_position - wp
	rel.y = 0.0
	var along := rel.dot(to_p.normalized())
	var off := (rel - to_p.normalized() * along).length()
	check(guard.brain.ward == ward, "shieldbearer picked the Longshot as its ward")
	check(along > 1.0 and along < 6.0 and off < 2.5, "shieldbearer holds a spot in front of its ward (%.1f m ahead, %.1f m off line)" % [along, off])
	check(guard.brain.shields_raised >= 1 and raised_seen, "shieldbearer raised its Bulwark dome (%d)" % guard.brain.shields_raised)

	# 7. Marksman backs off when you close in.
	await _make_arena()
	var ms := _enemy("sniper", Vector3(0, 0, -9))
	ms.brain.rc = ms.brain.rc.duplicate()
	ms.brain.rc["cover_on_engage"] = false
	await _frames(3)
	ms.alert(false)
	var d0 := ms.global_position.distance_to(player.global_position)
	await _frames(180)
	var d1 := ms.global_position.distance_to(player.global_position)
	check(d1 > d0 + 3.0, "marksman kites away when the player is close (%.1f -> %.1f m)" % [d0, d1])

	arena.queue_free()
	await _frames(3)

	# 8. Deployment: support roles replace roster bots one for one.
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(10)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	var roster_total := 0
	for z in ["outer", "red"]:
		for en in MapDB.zone(w.map_id, z).get("roster", []):
			roster_total += int(en.get("count", 1))
	var by_role: Dictionary = {}
	var glyphs := 0
	var swapped := 0
	for r in w.director.robots():
		var en := r as EnemyRobot
		if en == null or en is RivalRobot or en.brain == null:
			continue
		by_role[en.brain.role] = int(by_role.get(en.brain.role, 0)) + 1
		if en.get_node_or_null(EnemyRoles.GLYPH_NAME):
			glyphs += 1
		if en.has_meta("role_swap_of"):
			swapped += 1
	print("  info  roles on %s: %s" % [w.map_id, by_role])
	check(w.director.alive_enemies() == roster_total, "density unchanged: %d bots for a %d roster" % [w.director.alive_enemies(), roster_total])
	check(int(by_role.get("medic", 0)) >= 1 and int(by_role.get("shieldbearer", 0)) >= 1, "the run fields medics and shieldbearers (%d / %d)" % [int(by_role.get("medic", 0)), int(by_role.get("shieldbearer", 0))])
	check(int(by_role.get("marksman", 0)) >= 1, "Longshots field as marksmen (%d)" % int(by_role.get("marksman", 0)))
	check(swapped >= 2 and swapped * 5 <= roster_total, "swaps stay a minority (%d of %d)" % [swapped, roster_total])
	check(glyphs >= roster_total - 2, "every rogue bot carries a glyph (%d)" % glyphs)
	w.queue_free()
	await _frames(3)

	SafeSave.remove_all(GameState.save_path)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
