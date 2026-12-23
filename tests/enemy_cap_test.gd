extends Node
## Live-bot cap test (EnemyDirector, data/mechanics/enemy_cap.json).
## Builds a fake deployment world with a walled courtyard around the player
## (so spawn spots outside it are "out of sight"), then checks: the cap holds,
## fixed bots are kept, protected bots are never recycled, respawns are
## delayed and out of sight, the per-raid budget ends respawns, idle far bots
## are moved near the player for free, and a map without a cap entry keeps
## today's full roster.
##
## Run headless:  godot --headless --path . res://tests/enemy_cap_test.tscn

const MAP := "rustfield"
const CAP := 50
const PLAYER_AT := Vector3(0, 0.3, 300)

var failures: int = 0
var checks: int = 0


class FakeWorld:
	extends Node3D
	var player: PlayerRobot
	var world_info: Dictionary = {}
	var drop_pos := Vector3(0, 0, 300)
	var safe_radius := 100.0
	var logs: Array = []

	func _ready() -> void:
		add_to_group("yard")

	func log_msg(text: String) -> void:
		logs.append(text)

	func spawn_part_pickup(_id: String, _pos: Vector3) -> void:
		pass

	func in_safe_zone(p: Vector3) -> bool:
		return Vector2(p.x - drop_pos.x, p.z - drop_pos.z).length() < safe_radius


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
	# state set in _process settles one frame after physics (AGENTS.md section 6)
	await get_tree().process_frame
	await get_tree().process_frame


var _walls: Array = []


func _box(parent: Node, pos: Vector3, size: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	b.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	b.add_child(cs)
	b.position = pos
	parent.add_child(b)
	return b


func _build_world() -> FakeWorld:
	var w := FakeWorld.new()
	_box(w, Vector3(0, -0.5, 0), Vector3(1100, 1, 1100))
	# courtyard: four tall walls 60 m around the player (blocks every long sight line)
	for sx in [-1, 1]:
		_walls.append(_box(w, PLAYER_AT + Vector3(sx * 60.0, 12, 0), Vector3(2, 25, 124)))
		_walls.append(_box(w, PLAYER_AT + Vector3(0, 12, sx * 60.0), Vector3(124, 25, 2)))
	var spawns: Array = []
	var patrol: Array = []
	for x in range(-400, 401, 25):
		for z in range(-450, 451, 25):
			var p := Vector3(x, 0, z)
			spawns.append({"pos": p, "zone": MapDB.zone_at(MAP, p), "district": "grid"})
			var q := p + Vector3(10, 0, 5)
			patrol.append({"pos": q, "zone": MapDB.zone_at(MAP, q)})
	w.world_info = {
		"spawn_spots": spawns, "patrol_points": patrol,
		"landmarks": [], "crate_spots": [], "buildings": [], "container_spots": [], "roads": [], "obstacles": [],
	}
	add_child(w)
	var pl := PlayerRobot.new()
	pl.name = "Player"
	pl.health_mult = 60.0
	pl.setup(GameState.active_loadout(), "player", false)
	pl.position = PLAYER_AT
	w.add_child(pl)
	pl.controls_enabled = false
	w.player = pl
	return w


func _roster_total() -> int:
	var n := 0
	for zid in MapDB.get_map(MAP)["zones"]:
		for entry in (MapDB.get_map(MAP)["zones"][zid] as Dictionary).get("roster", []):
			n += int(entry.get("count", 1))
	return n


func _pool_bots(d: EnemyDirector) -> Array:
	return d.robots().filter(func(r) -> bool: return r.has_meta("pool") and not r.dead and r is EnemyRobot)


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _visible(w: FakeWorld, pos: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(w.player.chest_point(), pos + Vector3(0, 1.2, 0), 1, w.player.exclude_rids)
	return w.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _run() -> void:
	print("== Enemy cap test ==")
	GameState.save_path = "user://enemy_cap_test_save.json"
	GameState.new_game()
	GameState.deploying_junk = false

	var w := _build_world()
	await _frames(2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var d := EnemyDirector.new()
	d.rivals_enabled = false
	d.cap_override = {"enabled": true, "live_cap": CAP, "budget_mult": 0.2, "respawn_delay": [10.0, 10.0],
		"first_respawn_after": 20.0, "cleared_radius": 70.0, "cleared_hold": 100.0,
		"tick": 1.0e9, "recycle": {"interval": 1.0e9}}   # the test drives cap_tick / recycle_tick itself
	w.add_child(d)
	d.setup(w, MAP, rng)
	d.time_scale = 0.0   # the test owns the director clock
	await _frames(3)

	# ---------------------------------------------------------- 1. the cap
	var live := d.cap_live_count()
	check(d.live_cap == CAP, "live cap read from data (%d)" % d.live_cap)
	check(live <= CAP and live >= CAP - 3, "setup spawns up to the cap, not the whole roster (%d live of %d roster)" % [live, _roster_total()])
	var boss: EnemyRobot = null
	var guards := 0
	for r in d.robots():
		if r.has_meta("boss"):
			boss = r
		elif r is EnemyRobot and not r.has_meta("pool"):
			guards += 1
	check(boss != null, "the boss is a fixed roster member and always spawns")
	check(guards >= 5, "near-extract guards are fixed members and always spawn (%d)" % guards)
	var reserve0 := d.reserve_left()
	var held_back := _roster_total() - live
	check(reserve0 > 0 and abs(reserve0 - int(round(held_back * 0.2))) <= 3, "the held-back roster becomes a reserve scaled by budget_mult (%d of %d)" % [reserve0, held_back])
	check(d.respawned_total == 0, "nothing respawned before any kill")
	check(d.cap_tick() == null, "no respawn without a kill")

	# ---------------------------------------------------- 2. protected bots
	d._update_lod(true)
	var far: Array = []
	for r in _pool_bots(d):
		if _flat(r.global_position, w.player.global_position) > 200.0 and d.is_asleep(r):
			far.append(r)
	check(far.size() >= 6, "enough far sleeping pool bots to test with (%d)" % far.size())
	var plain: EnemyRobot = far[0]
	check(d.cap_recyclable(plain), "a far, asleep, unhurt, untagged roster bot may be moved")
	check(not d.cap_recyclable(boss), "the boss is never moved")
	var cases := {}
	var bounty: EnemyRobot = far[1]
	bounty.set_meta("bounty", true)
	cases["bounty target"] = bounty
	var mission: EnemyRobot = far[2]
	mission.set_meta("mission", true)
	cases["mission target"] = mission
	var tagged: EnemyRobot = far[3]
	tagged.always_tagged = true
	cases["always-tagged (hauler-style)"] = tagged
	var hurt: EnemyRobot = far[4]
	hurt.take_hit("chassis", 1.0, "kinetic", null)
	cases["damaged bot"] = hurt
	var fighting: EnemyRobot = far[5]
	fighting.state = "engage"
	cases["fighting bot"] = fighting
	var evented: EnemyRobot = far[6] if far.size() > 6 else far[1]
	evented.set_meta("event", "x")
	cases["event bot"] = evented
	var nem: EnemyRobot = far[7] if far.size() > 7 else far[2]
	nem.set_meta("nemesis_id", "n1")
	cases["nemesis"] = nem
	for k in cases:
		check(not d.cap_recyclable(cases[k]), "%s is never moved" % k)
	# Codex P2: a fixed post (no pool meta) is never moved; a moved bot drops its old waypoint.
	var post: EnemyRobot = far[1] if far.size() > 1 else plain
	var post_had := post.has_meta("pool")
	post.remove_meta("pool")
	check(not d.cap_recyclable(post), "a fixed post without the pool meta is never moved")
	if post_had:
		post.set_meta("pool", true)
	if plain.brain != null:
		plain.brain.has_goal = true
		d._relocate(plain, plain.global_position + Vector3(40, 0, 0))
		check(not plain.brain.has_goal, "a moved bot forgets its old patrol waypoint")
	var wave := d.spawn_add("scav", "outer", PLAYER_AT + Vector3(0, 0, -400), "")
	check(wave != null and not d.cap_recyclable(wave), "a boss add / wave unit is never moved")
	# squad: a healthy squad member is protected while a mate is hurt
	var squad_pair: Array = []
	for s in d.squads:
		var alive: Array = (s as Array).filter(func(m) -> bool: return is_instance_valid(m) and not m.dead and m.has_meta("pool"))
		alive = alive.filter(func(m) -> bool: return not cases.values().has(m) and m != plain and d.is_asleep(m))
		if alive.size() >= 2 and _flat(alive[0].global_position, w.player.global_position) > 200.0:
			squad_pair = alive
			break
	check(squad_pair.size() >= 2, "found a far, idle squad to test with")
	if squad_pair.size() >= 2:
		var healthy: bool = d.cap_recyclable(squad_pair[0])
		(squad_pair[1] as Robot).take_hit("chassis", 1.0, "kinetic", null)
		d._last_attacker[squad_pair[1]] = w.player
		check(healthy and not d.cap_recyclable(squad_pair[0]), "a squad stops being moved once a mate is hurt")
	# shuffle the population hard: protected bots never move, the others land well
	var respawned_before := d.respawned_total
	var reserve_before := d.reserve_left()
	var live_before := d.cap_live_count()
	var guarded: Array = cases.values()
	guarded.append(boss)
	guarded.append(wave)
	var guarded_pos := {}
	for g in guarded:
		guarded_pos[g] = (g as Node3D).global_position
	var moved_n := 0
	var moved_ok := true
	for i in 60:
		var snap := {}
		for r in _pool_bots(d):
			snap[r] = r.global_position
		d.recycle_tick()
		for r in snap:
			if is_instance_valid(r) and r.global_position.distance_to(snap[r]) > 1.0:
				moved_n += 1
				var dist := _flat(r.global_position, w.player.global_position)
				if dist < 85.0 or dist > 178.0 or _visible(w, r.global_position) \
						or _flat(r.global_position, w.drop_pos) < w.safe_radius or guarded.has(r):
					moved_ok = false
					printerr("      bad move: dist %.0f visible %s guarded %s" % [dist, _visible(w, r.global_position), guarded.has(r)])
	var stayed := true
	for g in guarded:
		if not is_instance_valid(g) or (g as Node3D).global_position.distance_to(guarded_pos[g]) > 0.5:
			stayed = false
	check(stayed, "60 recycle ticks never moved a protected bot (boss, bounty, mission, tagged, hurt, fighting, event, nemesis, wave unit)")
	check(moved_n >= 5 and d.recycled_total >= 5, "far idle bots are moved toward the player (%d moved)" % moved_n)
	check(moved_ok, "moved bots land 90-170 m out, out of sight and outside the safe ring")
	check(d.recycled_total < 60, "recycling stops once enough bots are near the pilot (%d moves in 60 ticks)" % d.recycled_total)
	check(d.respawned_total == respawned_before and d.reserve_left() == reserve_before and d.cap_live_count() == live_before,
		"moving a bot costs no budget and adds no bots")
	wave.queue_free()
	d._last_attacker.clear()
	var spawned_before := d.cap_live_count()

	# ------------------------------------------------- 4. delayed respawns
	var pool := _pool_bots(d)
	pool.sort_custom(func(a, b) -> bool: return _flat(a.global_position, w.player.global_position) > _flat(b.global_position, w.player.global_position))
	var victim: EnemyRobot = pool[0]
	var kill_pos := victim.global_position
	d.elapsed = 100.0
	var t_kill := d.elapsed
	victim.take_hit("core", 99999.0, "energy", w.player)
	await _frames(2)
	check(victim.dead and d.cap_live_count() == spawned_before - 1, "a kill opens a slot under the cap")
	check(d.cap_tick() == null and d.respawned_total == respawned_before, "the replacement is not instant")
	d.elapsed = t_kill + 6.0
	check(d.cap_tick() == null, "still inside the respawn delay (%.0f s after the kill)" % (d.elapsed - t_kill))
	d.elapsed = t_kill + 30.0
	var fresh: EnemyRobot = d.cap_tick()
	check(fresh != null, "the replacement spawns once its delay has passed")
	if fresh:
		var fd := _flat(fresh.global_position, w.player.global_position)
		check(fd >= 90.0 and fd <= 175.0, "respawn is %.0f m from the pilot (never inside the ring)" % fd)
		check(not _visible(w, fresh.global_position), "respawn is out of the pilot's sight")
		check(_flat(fresh.global_position, w.drop_pos) >= w.safe_radius, "respawn is outside the safe ring")
		check(_flat(fresh.global_position, kill_pos) >= 70.0, "respawn keeps clear of the fresh kill site (%.0f m)" % _flat(fresh.global_position, kill_pos))
		check(fresh.has_meta("pool") and fresh.patrol_route.size() >= 2, "respawn is a normal roster bot with a patrol route")
	check(d.cap_live_count() <= CAP, "cap still respected after the respawn (%d)" % d.cap_live_count())
	# a respawn needs cover: with the courtyard walls gone every spot is in sight
	var v2: EnemyRobot = _pool_bots(d)[0]
	v2.take_hit("core", 99999.0, "energy", w.player)
	await _frames(2)
	d.elapsed += 200.0
	for wl in _walls:
		(wl as Node3D).position.y -= 500.0
	await _frames(2)
	check(d.cap_tick() == null, "no respawn while every candidate spot is in the pilot's sight")
	for wl in _walls:
		(wl as Node3D).position.y += 500.0
	await _frames(2)
	check(d.cap_tick() != null, "respawn resumes once cover is back")

	# --------------------------------------------------- 5. per-raid budget
	# the pilot stands in the outer zone, so only the outer reserve can be reached
	var budget_start := d.respawned_total + int(d._reserve["outer"])
	var guard := 0
	while int(d._reserve["outer"]) > 0 and guard < 80:
		guard += 1
		var vv := _pool_bots(d)
		if vv.is_empty():
			break
		(vv[0] as Robot).take_hit("core", 99999.0, "energy", w.player)
		await _frames(1)
		d.elapsed += 200.0
		d.cap_tick()
	check(int(d._reserve["outer"]) == 0, "the outer reserve (raid budget) runs dry (%d respawns)" % d.respawned_total)
	check(d.respawned_total == budget_start, "total respawns equal the budget set at setup (%d)" % budget_start)
	var live_now := d.cap_live_count()
	var vv2 := _pool_bots(d)
	(vv2[0] as Robot).take_hit("core", 99999.0, "energy", w.player)
	await _frames(2)
	d.elapsed += 500.0
	check(d.cap_tick() == null and d.cap_live_count() == live_now - 1, "once the budget is spent, kills are not replaced")
	check(CAP + d.respawned_total <= _roster_total(), "one raid never spawns more bots than the roster it always had (%d <= %d)" % [CAP + d.respawned_total, _roster_total()])
	w.queue_free()
	await _frames(2)

	# ------------------------------------------- 6. no entry = old behaviour
	var w2 := _build_world()
	await _frames(2)
	var d2 := EnemyDirector.new()
	d2.rivals_enabled = false
	d2.cap_override = {"enabled": false}
	w2.add_child(d2)
	d2.setup(w2, MAP, rng)
	await _frames(2)
	check(d2.live_cap == -1, "a map with the cap off stays uncapped")
	check(d2.cap_live_count() == _roster_total(), "uncapped: the whole roster spawns (%d/%d)" % [d2.cap_live_count(), _roster_total()])
	check(d2.reserve_left() == 0 and d2.respawned_total == 0, "uncapped: no reserve, no respawns")
	w2.queue_free()
	await _frames(1)

	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
