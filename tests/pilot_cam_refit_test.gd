extends Node
## Field part swaps must not push the third-person camera away: after a refit
## the camera's side offset is fitted to the robot's body, not to stray
## top-level meshes (the gadget belt's trajectory preview sits at the world
## origin). Also: a lost-bot wreck is stood on this run's ground, and
## neighbouring wreck tags use different heights.
##
## Run headless:  godot --headless --path . res://tests/pilot_cam_refit_test.tscn

const YardScript := preload("res://scripts/yard/yard.gd")
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var failures := 0
var checks := 0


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
	GameState.save_path = "user://pilot_cam_refit_test_save.json"
	LootVault.save_path = "user://pilot_cam_refit_test_loot.json"
	GameState.new_game()
	LootVault.new_game()
	LootVault.run_reset()
	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
		(e as Node3D).global_position += Vector3(0, -60, 0)
	var p: PlayerRobot = yard.player
	p.global_position = Vector3(0, 0.1, 150)   # far from the origin, where top-level meshes sit
	await _frames(5)
	var cam: Node = p.pilot_cam
	var before := float(cam.get("tp_lateral"))
	p.refit(p.loadout.duplicate(), p.part_instances.duplicate(), {})
	await _frames(5)
	var after := float(cam.get("tp_lateral"))
	check(before < 6.0, "camera side offset is small before the swap (%.1f m)" % before)
	check(after < 6.0, "camera side offset is still small after a swap (%.1f m)" % after)
	yard.queue_free()
	await _frames(3)

	# Wreck of a lost bot from an earlier run: a different map seed, so a stale height.
	var d: Node = DeployWorldScript.new()
	d.set_meta("seed", 5)
	add_child(d)
	await _frames(5)
	var map_id := String(d.get("map_id"))
	var spot := Vector3(20.0, 0.0, 30.0)
	GameState.lost_wrecks.clear()
	GameState.lost_wrecks.append({"map": map_id, "zone": "outer", "zone_name": "Outer Yard", "pos": [spot.x, 45.0, spot.z], "yaw": 0.0,
		"left_run": GameState.runs, "loadout": PartDB.starter_loadout.duplicate(),
		"parts": [{"slot": "weapon_l", "id": String(PartDB.starter_loadout["weapon_l"]), "instance": {}}], "scrap": 10})
	var old: Node = d.get("lost_wreck")
	if old:
		old.queue_free()
	var rb := WreckRecovery.spawn(d, map_id)
	check(rb != null, "the lost bot's wreck spawns")
	if rb:
		var ground := WorldGen.surface_at(Vector3(spot.x, 45.0, spot.z))
		check(absf(rb.global_position.y - ground) < 0.1 and rb.global_position.y < 40.0, "wreck stands on the ground (y %.2f, ground %.2f), not at its old height" % [rb.global_position.y, ground])

	# Wreck tags of two bots lying together get different heights.
	var a := EnemyRobot.new()
	var b := EnemyRobot.new()
	var c := EnemyRobot.new()
	for r in [a, b, c]:
		r.setup(PartDB.starter_loadout.duplicate(), "enemy", false, {})
		add_child(r)
		r.dead = true
		r._refresh_tag()
	var ys := {}
	for r in [a, b, c]:
		ys[snappedf(r.name_tag.position.y, 0.01)] = true
	check(ys.size() >= 2, "wreck tags use more than one height (%d)" % ys.size())
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
