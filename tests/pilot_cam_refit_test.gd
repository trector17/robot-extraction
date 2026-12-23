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
	# Wear looted parts like FieldSwap does, then look at the robot from the drone (third-person) view.
	var worn := p.loadout.duplicate()
	for slot in ["weapon_l", "core"]:
		for id in PartDB.parts.keys():
			var pd := PartDB.get_part(String(id))
			if String(pd.get("slot", "")) == ("weapon" if slot.begins_with("weapon") else slot) and String(id) != String(worn.get(slot, "")) and not bool(pd.get("junk", false)):
				worn[slot] = id
				break
	p.refit(worn, p.part_instances.duplicate(), {})
	cam.call("set_drone_view", true)
	await _frames(40)
	var cm: Camera3D = cam.get("camera")
	var dist := cm.global_position.distance_to(p.global_position)
	var seen := 0
	for mi in p.visual_root.find_children("*", "MeshInstance3D", true, false):
		if (mi as MeshInstance3D).is_visible_in_tree():
			seen += 1
	check(dist < 12.0, "third-person camera stays with the robot after wearing looted parts (%.1f m away)" % dist)
	check(seen > 20 and p.visual_root.visible, "the robot's body is still drawn after the swap (%d meshes)" % seen)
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
