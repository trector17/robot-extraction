extends Node
## Raid FIGHT probe (headless, throwaway diagnostic). The other lag probes
## measure an idle raid; this one drops the player into the densest enemy
## cluster, alerts everything near, fires back, and reports per-frame CPU.
## Args after --:
##   --scene=<map_id>   --bots=N   cap live roster bots to N (default: keep all)
##   --secs=20          --fire=1   player fires at the nearest bot (default on)
##   --ablate=1         per-script ablation at the end
##   --pull=8           teleport N nearest bots to 10-22 m of the player
##   --seed=4242        --at=cluster|spawn|boss   where the player stands
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
var scene_name := "rustfield"
var cap := -1
var secs := 20
var fire := true
var ablate := false
var rng_seed := 4242
var at := "cluster"
var pull := 0
var world: Node3D
var lines: PackedStringArray = []


func _ready() -> void:
	_run.call_deferred()


func _p(s: String) -> void:
	lines.append(s)
	print(s)


func _mon(m: int) -> float:
	return Performance.get_monitor(m)


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scene="): scene_name = a.trim_prefix("--scene=")
		elif a.begins_with("--bots="): cap = int(a.trim_prefix("--bots="))
		elif a.begins_with("--secs="): secs = int(a.trim_prefix("--secs="))
		elif a.begins_with("--fire="): fire = a.trim_prefix("--fire=") == "1"
		elif a.begins_with("--ablate="): ablate = a.trim_prefix("--ablate=") == "1"
		elif a.begins_with("--seed="): rng_seed = int(a.trim_prefix("--seed="))
		elif a.begins_with("--at="): at = a.trim_prefix("--at=")
		elif a.begins_with("--pull="): pull = int(a.trim_prefix("--pull="))
	GameState.save_path = "user://fight_save.json"
	HubState.save_path = "user://fight_hub.json"
	LootVault.save_path = "user://fight_loot.json"
	GameState.new_game(); HubState.new_game(); LootVault.new_game()
	HubState.profile["created"] = true
	if ResourceLoader.exists("res://scripts/missions/missions.gd"):
		var M = load("res://scripts/missions/missions.gd")
		for mid in MapDB.map_ids(): (M.state()["codes"] as Array).append(mid)
	GameState.extracts = 99
	DevHooks.active = true
	DevHooks.values["damage.god_mode"] = true
	GameState.deploy_map = scene_name
	GameState.deploying_junk = false
	world = DeployWorldScript.new()
	world.set_meta("seed", rng_seed)
	add_child(world)
	Engine.max_fps = 0
	for i in 90:
		await get_tree().physics_frame
	var dir: EnemyDirector = world.director
	var all_bots: Array = dir.robots()
	_p("## fight probe %s seed %d: %d robots spawned, cap %d" % [scene_name, rng_seed, all_bots.size(), cap])
	# 1. optional cap: free random plain roster bots (never bosses, rivals, named targets)
	if cap >= 0:
		var plain: Array = []
		for r in all_bots:
			if r is RivalRobot or r.get("is_boss") == true or r.has_meta("boss") or r.has_meta("bounty"):
				continue
			plain.append(r)
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		while all_bots.size() > cap and not plain.is_empty():
			var i := rng.randi_range(0, plain.size() - 1)
			var r = plain[i]
			plain.remove_at(i)
			all_bots.erase(r)
			dir._robots.erase(r)
			r.queue_free()
		await get_tree().physics_frame
		_p("after cap: %d robots" % dir.robots().size())
	# 2. stand the player in the densest cluster of bots
	var pl: PlayerRobot = world.player
	var spot := pl.global_position
	if at == "boss":
		for r in dir.robots():
			if r.has_meta("boss"):
				spot = r.global_position + Vector3(0, 0.5, 22)
				pl.global_position = spot
				pl.set_meta("spawn_protected", false)
				pl.velocity = Vector3.ZERO
				_p("player placed 22 m from boss %s" % r.display_name)
				break
	if at == "cluster":
		var best := -1
		for r in dir.robots():
			if r is RivalRobot:
				continue
			var n := 0
			for o in dir.robots():
				if (o.global_position - r.global_position).length() < 60.0:
					n += 1
			if n > best:
				best = n
				spot = r.global_position + Vector3(0, 0, 18)
		_p("densest cluster: %d robots within 60 m" % best)
		pl.global_position = spot
		pl.set_meta("spawn_protected", false)
		pl.velocity = Vector3.ZERO
	if pull > 0:
		# Laptop test recipe (12/22): pull N bots to 10-22 m of the player, all hunting.
		var cands: Array = []
		for r in dir.robots():
			if r is EnemyRobot and not (r is RivalRobot) and not r.has_meta("boss"):
				cands.append(r)
		cands.sort_custom(func(a, b): return a.global_position.distance_to(pl.global_position) < b.global_position.distance_to(pl.global_position))
		for i in mini(pull, cands.size()):
			var a := TAU * float(i) / float(pull)
			var d := 10.0 + 12.0 * float(i % 3) / 2.0
			var e: EnemyRobot = cands[i]
			e.global_position = pl.global_position + Vector3(cos(a) * d, 0.5, sin(a) * d)
			e.velocity = Vector3.ZERO
		_p("pulled %d bots to 10-22 m" % mini(pull, cands.size()))
	dir._update_lod(true)
	for i in 30:
		await get_tree().physics_frame
	var near := 0
	var awake := 0
	for r in dir.robots():
		if not dir.is_asleep(r):
			awake += 1
		if (r.global_position - pl.global_position).length() < 60.0:
			near += 1
			if r is EnemyRobot:
				r.alert(true)
	_p("awake %d, within 60 m of player %d" % [awake, near])
	await _census()
	# 3. timeline
	var bucket_end := Time.get_ticks_msec() + 1000
	var bp := 0.0; var bph := 0.0; var bn := 0
	var sec := 0
	var tl := "timeline (per second: process ms / physics ms / fps / awake / alive enemies / projectiles-ish nodes):"
	var next_fire := 0.0
	var all_p: Array = []
	var all_ph: Array = []
	while sec < secs:
		await get_tree().process_frame
		if fire and is_instance_valid(pl) and not pl.dead:
			next_fire -= get_process_delta_time()
			if next_fire <= 0.0:
				next_fire = 0.05
				var tgt := _nearest(pl)
				if tgt:
					var aim: Vector3 = tgt.chest_point()
					pl.fire_weapon("weapon_l", aim)
					pl.fire_weapon("weapon_r", aim)
		bp += _mon(Performance.TIME_PROCESS); bph += _mon(Performance.TIME_PHYSICS_PROCESS); bn += 1
		all_p.append(_mon(Performance.TIME_PROCESS) * 1000.0); all_ph.append(_mon(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
		if Time.get_ticks_msec() >= bucket_end:
			var aw := 0
			for r in dir.robots():
				if not dir.is_asleep(r): aw += 1
			tl += "\n  t+%2ds: %6.1f / %5.1f / %3d fps / awake %d / enemies %d / nodes %d" % [sec + 1, bp / bn * 1000.0, bph / bn * 1000.0, bn, aw, dir.alive_enemies(), int(_mon(Performance.OBJECT_NODE_COUNT))]
			bucket_end += 1000; sec += 1; bp = 0.0; bph = 0.0; bn = 0
	_p(tl)
	all_p.sort(); all_ph.sort()
	var k := int(all_p.size() * 0.9)
	var sp := 0.0; var sph := 0.0
	for i in k:
		sp += all_p[i]; sph += all_ph[i]
	_p("STEADY (trimmed mean over %d frames): process %.2f ms  physics %.2f ms   (p50 proc %.2f, p90 %.2f)" % [k, sp / k, sph / k, all_p[all_p.size() / 2], all_p[k]])
	_p("physics3d active %d, pairs %d, islands %d" % [int(_mon(Performance.PHYSICS_3D_ACTIVE_OBJECTS)), int(_mon(Performance.PHYSICS_3D_COLLISION_PAIRS)), int(_mon(Performance.PHYSICS_3D_ISLAND_COUNT))])
	var b0 := await _avg(120)
	PhysicsServer3D.set_active(false)
	var b1 := await _avg(120)
	PhysicsServer3D.set_active(true)
	_p("physics server off: process %.2f -> %.2f ms, physics %.2f -> %.2f ms (server step share)" % [b0.x, b1.x, b0.y, b1.y])
	if ablate:
		await _ablation()
	get_tree().quit(0)


func _nearest(pl: Robot) -> Robot:
	var best: Robot = null
	var bd := 1e9
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e) or (e as Robot).dead:
			continue
		var d := ((e as Node3D).global_position - pl.global_position).length()
		if d < bd and d < 70.0:
			bd = d
			best = e
	return best


func _avg(n: int) -> Vector2:
	var ps: Array = []
	var phs: Array = []
	for i in n:
		await get_tree().process_frame
		ps.append(_mon(Performance.TIME_PROCESS))
		phs.append(_mon(Performance.TIME_PHYSICS_PROCESS))
	ps.sort(); phs.sort()
	var k := int(n * 0.9)
	var a := 0.0; var b := 0.0
	for i in k:
		a += ps[i]; b += phs[i]
	return Vector2(a / k, b / k) * 1000.0


func _census() -> void:
	var by := {}
	var all := world.find_children("*", "", true, false)
	for n in all:
		if n.is_processing() or n.is_physics_processing():
			var s = n.get_script()
			var sp: String = String(s.resource_path) if s else "<engine>:" + n.get_class()
			var e: Dictionary = by.get(sp, {"n": 0})
			e["n"] += 1
			by[sp] = e
	var keys: Array = by.keys()
	keys.sort_custom(func(a, b): return by[a]["n"] > by[b]["n"])
	_p("nodes %d; processing nodes by script:" % all.size())
	for i in mini(10, keys.size()):
		_p("  %-52s n=%d" % [keys[i], by[keys[i]]["n"]])
	await get_tree().process_frame


func _ablation() -> void:
	var by := {}
	var all := world.find_children("*", "", true, false)
	all.append(world)
	for n in all:
		if n.is_processing() or n.is_physics_processing():
			var s = n.get_script()
			var sp: String = String(s.resource_path) if s else "<engine>:" + n.get_class()
			if not by.has(sp): by[sp] = []
			by[sp].append(n)
	var pl: PlayerRobot = world.player
	var rows: Array = []
	var n_frames := 60
	var prev := await _avg(n_frames)
	var order: Array = by.keys()
	order.sort_custom(func(a, b): return by[a].size() > by[b].size())
	for sp in order.slice(0, 10):
		var nodes: Array = by[sp]
		var st: Array = []
		nodes = nodes.filter(func(x): return is_instance_valid(x))
		for n in nodes:
			st.append([n.is_processing(), n.is_physics_processing()])
			n.set_process(false); n.set_physics_process(false)
		var r := await _avg(n_frames)
		for i in nodes.size():
			if is_instance_valid(nodes[i]):
				nodes[i].set_process(st[i][0]); nodes[i].set_physics_process(st[i][1])
		var nxt := await _avg(n_frames)
		var b := (prev + nxt) / 2.0
		rows.append([sp, nodes.size(), b.x - r.x, b.y - r.y])
		prev = nxt
	rows.sort_custom(func(a, b): return (a[2] + a[3]) > (b[2] + b[3]))
	_p("ablation (ms/frame saved when this script's _process/_physics_process is off; noise ~0.5):")
	for i in mini(18, rows.size()):
		_p("  %-56s n=%-4d %+.2f / %+.2f ms" % [rows[i][0], rows[i][1], rows[i][2], rows[i][3]])
