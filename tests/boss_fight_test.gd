extends Node
## C32 boss fight test: the Vault Warden roster entry names its signature
## move, BossFight engagement, the Lockdown Slam (telegraph -> hit when you
## stand in the marker, miss when you step out), phases from part loss
## (arm -> enraged, treads -> anchored, chassis plating -> exposed + vents),
## bosses without a signature stay plain, and the HUD BossBar shows the
## engaged boss and hides after it falls.
##
## Run headless:  godot --headless --path . res://tests/boss_fight_test.tscn


class YardStub extends Node3D:
	var player: Robot
	var run_over: bool = false
	var logs: Array = []

	func _ready() -> void:
		add_to_group("yard")

	func log_msg(text: String) -> void:
		logs.append(text)

	func spawn_part_pickup(_id: String, _pos: Vector3, _inst: Dictionary = {}) -> void:
		pass

	func add_alert(_amount: float, _reason: String = "") -> void:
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


func _run() -> void:
	print("== Boss fight test ==")
	GameState.save_path = "user://boss_fight_test_save.json"
	HubState.save_path = "user://boss_fight_test_hub.json"
	LootVault.save_path = "user://boss_fight_test_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	_test_data()
	await _test_slam()
	await _test_phases()
	await _test_anchor_midwindup()
	await _test_plain_boss()
	await _test_bar()
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(p)
	print("== %d checks, %d failed ==" % [checks, failures])
	print("BOSS FIGHT TEST: ", "PASS" if failures == 0 else "FAIL")
	get_tree().quit(1 if failures > 0 else 0)


func _test_data() -> void:
	var warden := {}
	var others := 0
	# C65: the Static Docks Pylon Warden is a Vault Warden variant (same
	# b_vault_warden loot) and carries Lockdown Slam on purpose. Any other
	# boss gaining a signature move is still a regression.
	var intended := {"The Pylon Warden": "lockdown_slam"}
	var intended_seen := {}
	var text := FileAccess.get_file_as_string("res://data/maps.json")
	var d: Variant = JSON.parse_string(text)
	var stack: Array = [d]
	while not stack.is_empty():
		var v: Variant = stack.pop_back()
		if v is Dictionary:
			var dv := v as Dictionary
			if bool(dv.get("boss", false)):
				if String(dv.get("name", "")) == "Vault Warden":
					warden = dv
				elif intended.has(String(dv.get("name", ""))):
					intended_seen[String(dv["name"])] = String(dv.get("signature", ""))
				elif dv.has("signature"):
					others += 1
			for k in dv:
				stack.append(dv[k])
		elif v is Array:
			stack.append_array(v)
	check(String(warden.get("signature", "")) == "lockdown_slam", "Vault Warden roster entry names its signature move")
	check(int(warden.get("count", 0)) == 1, "still exactly one Vault Warden (density unchanged)")
	check(others == 0, "other bosses keep their old kit")
	for n in intended:
		check(String(intended_seen.get(n, "")) == String(intended[n]), "%s carries its intended signature (%s)" % [n, intended[n]])


# ----------------------------------------------------------------- arena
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
	player.health_mult = 10.0
	player.setup(PartDB.starter_loadout, "player")
	player.position = Vector3(0, 0.3, 0)
	arena.add_child(player)
	player.controls_enabled = false
	arena.player = player
	await _frames(4)


func _boss(pos: Vector3, sig: String = "lockdown_slam", type_id: String = "sentinel") -> EnemyRobot:
	var t: Dictionary = PartDB.enemy_types[type_id]
	var e := EnemyRobot.new()
	e.display_name = "Vault Warden"
	e.health_mult = 2.5
	e.damage_mult = 1.0
	e.setup(t["loadout"], "enemy", false)
	e.position = Vector3(pos.x, 0.3, pos.z)
	e.set_meta("boss", true)
	BossFight.attach(e, sig)
	arena.add_child(e)
	e.target = player
	e.set_physics_process(false)  # the boss stands still; BossFight still ticks
	return e


func _chassis_hp(r: Robot) -> float:
	return float(r.parts["chassis"]["hp"])


func _test_slam() -> void:
	await _make_arena()
	var e := _boss(Vector3(0, 0, -8))
	var f := BossFight.of(e)
	check(f != null and f.has_signature(), "BossFight attached with the signature move")
	check(not f.engaged(), "not engaged before the fight starts")
	e.take_hit("weapon_r", 1.0, "kinetic", player)
	check(f.engaged(), "a hit from the pilot engages the boss")
	# Stand in the marker: the slam lands.
	var hp0 := _chassis_hp(player)
	f.start_slam(player.global_position)
	await _frames(2)
	check(f.winding_up(), "slam winds up first")
	check(not e.can_act(), "boss is planted (cannot move or fire) during the wind-up")
	var marker := arena.find_child("BossSlamMarker", true, false)
	check(marker != null, "red ground marker placed at the target")
	check(e.find_child("BossSlamGlow", true, false) != null, "wind-up glow on the boss")
	check(absf(BossFight.SLAM_WINDUP - 1.0) <= 0.2, "about 1 s of warning (%.2fs)" % BossFight.SLAM_WINDUP)
	await _frames(int(BossFight.SLAM_WINDUP * 60.0) + 10)
	check(not f.winding_up() and f.slams == 1, "slam lands after the wind-up")
	check(f.last_slam_hits == 1 and _chassis_hp(player) < hp0, "standing in the marker hurts (%.0f -> %.0f)" % [hp0, _chassis_hp(player)])
	await _frames(2)
	check(arena.find_child("BossSlamMarker", true, false) == null, "marker cleared after impact")
	# Step out of the marker: it misses.
	player.stagger_timer = 0.0
	var hp1 := _chassis_hp(player)
	f.start_slam(player.global_position)
	await _frames(10)
	player.global_position += Vector3(10, 0, 0)
	await _frames(int(BossFight.SLAM_WINDUP * 60.0) + 10)
	check(f.slams == 2 and f.last_slam_hits == 0 and is_equal_approx(_chassis_hp(player), hp1), "stepping out of the circle dodges it")
	# The AI starts slams by itself when engaged, in range and in sight.
	f.slam_cd = 0.0
	e.stagger_timer = 0.0  # frozen test body: nothing ticks the wind-up plant off
	player.global_position = Vector3(0, 0.3, 0)
	e.take_hit("weapon_r", 1.0, "kinetic", player)
	await _frames(3)
	check(f.winding_up() or f.slams == 3, "engaged boss starts a slam on its own")
	await _frames(int(BossFight.SLAM_WINDUP * 60.0) + 10)


func _test_phases() -> void:
	await _make_arena()
	var e := _boss(Vector3(0, 0, -30))
	var f := BossFight.of(e)
	check(f.phase == "guard", "opens in the guard phase")
	var cd0 := float(BossFight.COOLDOWN["guard"])
	e.take_hit("weapon_l", 99999.0, "kinetic", player)
	check(e.parts["weapon_l"]["destroyed"], "arm shot off")
	check(f.phase == "enraged", "losing an arm -> ENRAGED")
	check(CoreAbility.speed_mult(e) > 1.0 and CoreAbility.fire_rate_mult(e) > 1.0, "enraged boss moves and fires faster")
	check(float(BossFight.COOLDOWN["enraged"]) < cd0, "enraged slams come quicker")
	check(arena.logs.size() > 0 and String(arena.logs[-1]).find("ENRAGED") >= 0, "phase change is announced in the log")
	e.take_hit("weapon_r", 99999.0, "kinetic", player)
	check(f.phases_seen.count("enraged") == 1, "second arm does not re-trigger the phase")
	var r0 := f.slam_radius
	e.take_hit("legs", 99999.0, "kinetic", player)
	check(f.phase == "anchored" and f.slam_radius > r0, "losing the treads -> ANCHORED with a wider slam")
	var c: Dictionary = e.parts["chassis"]
	e.take_hit("chassis", float(c["hp"]) - float(c["max_hp"]) * 0.4, "energy", player)
	check(not e.dead and f.phase == "exposed", "chassis plating under half -> CORE EXPOSED")
	f.slam_cd = 999.0
	e.heat = 0.0
	e.shutdown_timer = 0.0  # the big energy hit overheated it
	await _frames(int(2.2 * 60.0))
	check(f.vents >= 1 and e.is_venting(), "exposed boss is forced to vent")
	check(e.stagger_timer > 0.0, "and stands still while it vents")
	check(e.status.incoming_mult("chassis", null) > 1.0, "venting boss takes extra damage")
	e.take_hit("core", 99999.0, "energy", player)
	await _frames(2)
	check(e.dead and not f.winding_up(), "boss dies cleanly")


## Codex P2: breaking the legs mid-wind-up widens slam_radius (ANCHORED),
## but the slam already in flight must resolve with the radius its marker
## telegraphed; the wider radius applies from the next slam.
func _test_anchor_midwindup() -> void:
	await _make_arena()
	var e := _boss(Vector3(0, 0, -20))
	var f := BossFight.of(e)
	e.take_hit("weapon_r", 1.0, "kinetic", player)
	var gap := (BossFight.SLAM_RADIUS + BossFight.SLAM_RADIUS * 1.3) * 0.5  # ~5.2 m
	var aim := player.global_position + Vector3(gap, 0, 0)
	var hp0 := _chassis_hp(player)
	f.start_slam(aim)
	await _frames(20)
	check(f.winding_up(), "anchor test: slam winding up")
	e.take_hit("legs", 99999.0, "kinetic", player)
	f.slam_cd = 999.0
	check(f.phase == "anchored" and f.slam_radius > gap, "legs broke mid-wind-up -> ANCHORED, wider radius queued")
	var marker := arena.find_child("BossSlamMarker", true, false) as Node3D
	check(marker != null and is_equal_approx(marker.scale.x, BossFight.SLAM_RADIUS), "marker keeps the telegraphed size")
	await _frames(int(BossFight.SLAM_WINDUP * 60.0) + 10)
	check(f.slams == 1 and f.last_slam_hits == 0 and is_equal_approx(_chassis_hp(player), hp0), "standing %.2f m out (outside the telegraphed circle) is not hit" % gap)
	# The next slam uses the wider anchored radius, and its marker shows it.
	player.stagger_timer = 0.0
	f.start_slam(player.global_position + Vector3(gap, 0, 0))
	await _frames(5)
	marker = arena.find_child("BossSlamMarker", true, false) as Node3D
	check(marker != null and is_equal_approx(marker.scale.x, f.slam_radius), "next slam's marker shows the wider radius")
	await _frames(int(BossFight.SLAM_WINDUP * 60.0) + 10)
	check(f.slams == 2 and f.last_slam_hits == 1 and _chassis_hp(player) < hp0, "next slam hits at %.2f m" % gap)


func _test_plain_boss() -> void:
	await _make_arena()
	var e := _boss(Vector3(0, 0, -8), "", "brute")
	var f := BossFight.of(e)
	e.take_hit("chassis", 1.0, "kinetic", player)
	f.slam_cd = 0.0
	await _frames(30)
	check(f.engaged() and f.slams == 0 and not f.winding_up(), "a boss without a signature never slams")
	if e.parts.has("weapon_l"):
		e.take_hit("weapon_l", 99999.0, "kinetic", player)
	check(f.phase == "guard" and not e.has_meta(CoreAbility.META_SPEED), "and part loss does not change its phase")


func _test_bar() -> void:
	await _make_arena()
	var layer := CanvasLayer.new()
	arena.add_child(layer)
	var bar := BossBar.create(player)
	layer.add_child(bar)
	var e := _boss(Vector3(0, 0, -12))
	await get_tree().process_frame
	await get_tree().process_frame
	check(bar.current() == null and not bar.visible, "no bar before the boss is engaged")
	e.take_hit("legs", 5.0, "kinetic", player)
	await get_tree().create_timer(BossBar.SCAN_EVERY + 0.3).timeout
	check(bar.visible and bar.current() == e, "bar shows the engaged boss")
	check(bar.fight != null and bar.fight.hp_ratio() < 1.0, "bar reads total HP across parts")
	e.take_hit("core", 99999.0, "energy", player)
	await get_tree().process_frame
	await get_tree().process_frame
	check(bar.visible, "bar stays up briefly after the kill (DOWN)")
	bar._down_t = 0.01
	for i in 3:
		await get_tree().process_frame
	check(not bar.visible, "bar hides after the boss is down")
