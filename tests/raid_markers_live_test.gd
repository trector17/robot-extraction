extends Node
## Live sweep (Tyler 12/22): in every raid map, with the AI running normally,
## no live enemy bot may show an overhead name tag, role glyph or any other
## billboard marker until an Echo Ping. Exempt: wrecks, bounty targets,
## the Scrap Hauler (always_tagged).
## Run headless:  godot --headless --path . res://tests/raid_markers_live_test.tscn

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


func _marks(b: Node) -> Array:
	var out: Array = []
	for c in b.find_children("*", "", true, false):
		if (c is Label3D or c is Sprite3D) and (c as Node3D).is_visible_in_tree():
			out.append("%s(%s)" % [c.name, c.get_class()])
	return out


func _run() -> void:
	print("== Raid markers live sweep ==")
	GameState.save_path = "user://raid_markers_live_save.json"
	get_window().size = Vector2i(1600, 900)
	var ids: Array = MapDB.map_ids()
	for map_id in ids:
		GameState.new_game()
		GameState.deploying_junk = false
		GameState.set("deploy_map", map_id)
		var w: DeployWorld = DeployWorldScript.new()
		add_child(w)
		await _frames(45)
		w.player.set("invulnerable", true)
		var bad: Array = []
		var n := 0
		for r in get_tree().get_nodes_in_group("robots"):
			if r == w.player or not (r is EnemyRobot):
				continue
			var e := r as EnemyRobot
			if e.dead or e.always_tagged or e.has_meta("bounty") or r.is_in_group("player_companion"):
				continue
			n += 1
			var m := _marks(e)
			if not m.is_empty():
				bad.append("%s %s managed=%d script=%s dir=%s" % [e.display_name, m, e._marks_managed, e.get_script().resource_path, str(EnemyDirector.find(e) != null)])
		var drone_bad := 0
		for d in get_tree().get_nodes_in_group("robots"):
			if d is EnemyDrone and (d as EnemyDrone).tag and (d as EnemyDrone).tag.visible:
				drone_bad += 1
		check(drone_bad == 0, "%s: no enemy companion drone shows a tag" % map_id)
		# An Echo Ping reveals the bots in range again (asleep or awake).
		var far: EnemyRobot = null
		for r in get_tree().get_nodes_in_group("robots"):
			if r is EnemyRobot and r != w.player and not (r as EnemyRobot).dead and not (r as EnemyRobot).always_tagged and not r.has_meta("bounty") and (r as EnemyRobot).is_physics_processing() == false:
				far = r
				break
		if far:
			far.set_meta(CoreAbility.META_PINGED, CoreAbility.now() + 5.0)
			await _frames(3)
			check(far.name_tag.visible, "%s: a pinged sleeping bot shows its tag" % map_id)
			far.remove_meta(CoreAbility.META_PINGED)
			await _frames(3)
			check(not far.name_tag.visible, "%s: and hides it again after the ping" % map_id)
		print("  %s: %d live enemies, %d showing marks" % [map_id, n, bad.size()])
		for b in bad.slice(0, 6):
			print("      ", b)
		check(bad.is_empty(), "%s: no live enemy shows an overhead marker" % map_id)
		w.queue_free()
		await _frames(5)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
