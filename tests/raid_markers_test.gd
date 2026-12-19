extends Node
## Raid feedback 12/18 (markers thread):
##   2. the alert / HOT ZONE strip sits under the robot health silhouette
##   5. enemy overhead tags + role glyphs hide until an Echo Ping reveals them
##   8. the hot zone is drawn on the corner map and the tactical map
##   9. phantom scanner dots: alert waves spawned inside buildings / cliff
##      rock (out of sight, on the scanner); spawns now need a clear spot
## Run headless:  godot --headless --path . res://tests/raid_markers_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var failures: int = 0
var checks: int = 0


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
	print("== Raid markers test (12/18 items 2, 5, 8, 9) ==")
	GameState.save_path = "user://raid_markers_test_save.json"
	GameState.new_game()
	GameState.deploying_junk = false
	get_window().size = Vector2i(1600, 900)
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(10)
	w.player.set("invulnerable", true)
	# Keep the AI still: this test drives the director by hand.
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.director.alert_cfg["waves"] = []

	await _test_alert_strip(w)
	await _test_enemy_marks(w)
	await _test_hot_zone_map(w)
	await _test_spawn_clearance(w)

	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


# ------------------------------------------------------------------ item 2
func _test_alert_strip(w: DeployWorld) -> void:
	var hz := w.get_node_or_null("HotZone") as HotZone
	check(hz != null and hz.badge != null, "HotZone strip attached to the HUD")
	if hz == null:
		return
	var panel := hz.badge.silhouette_panel()
	check(panel != null and w.hud.silhouette != null and panel.is_ancestor_of(w.hud.silhouette), "strip finds the silhouette's HUD panel")
	w.director._set_alert(30.0)
	await _frames(3)
	# process_frame fires before nodes' _process: wait two.
	await get_tree().process_frame
	await get_tree().process_frame
	check(hz.badge.visible, "30% alert: the strip shows")
	var b := hz.badge.get_global_rect()
	var pr := panel.get_global_rect()
	check(absf(b.position.x - pr.position.x) < 1.0, "strip left edge lines up with the silhouette panel (%d vs %d)" % [b.position.x, pr.position.x])
	check(b.position.y >= pr.end.y and b.position.y - pr.end.y <= 16.0, "strip sits just under the silhouette panel (gap %d px)" % int(b.position.y - pr.end.y))
	check(b.end.y < get_viewport().get_visible_rect().size.y * 0.5, "strip stays in the top half of the screen")
	check(not b.intersects(w.hud.log_box.get_global_rect()), "strip clear of the run log")
	var corner := w.minimap.get_node_or_null("Corner") as Control
	if corner and corner.visible:
		check(not b.intersects(corner.get_global_rect()), "strip clear of the corner map")
	# Nothing else on the HUD's left column overlaps it (other visible
	# direct children of the HUD with a real rect on the left side).
	var clash := ""
	for ch in w.hud.get_children():
		if ch == hz.badge or ch == panel or not (ch is Control) or not (ch as Control).visible:
			continue
		var r := (ch as Control).get_global_rect()
		if r.size.x <= 0.0 or r.size.y <= 0.0 or r.size.x >= get_viewport().get_visible_rect().size.x * 0.9:
			continue  # full-screen overlays (vignette, static) don't count
		if r.intersects(b):
			clash += " " + String(ch.name)
	check(clash == "", "no other HUD element under the strip%s" % ("" if clash == "" else " (" + clash + ")"))
	w.director._set_alert(0.0)


# ------------------------------------------------------------------ item 5
func _live_enemies() -> Array:
	var out: Array = []
	for e in get_tree().get_nodes_in_group("enemies"):
		if e is EnemyRobot and not (e as EnemyRobot).dead:
			out.append(e)
	return out


func _shown(e: EnemyRobot) -> bool:
	var g := e.get_node_or_null(EnemyRoles.GLYPH_NAME) as Sprite3D
	return (e.name_tag != null and e.name_tag.visible) or (g != null and g.visible)


func _tick_marks() -> void:
	for e in get_tree().get_nodes_in_group("enemies"):
		if e is EnemyRobot:
			(e as EnemyRobot).refresh_overhead_marks()


func _test_enemy_marks(w: DeployWorld) -> void:
	var enemies := _live_enemies()
	check(enemies.size() > 10, "%d live rogue bots in the yard" % enemies.size())
	_tick_marks()
	var any_shown := 0
	for e in enemies:
		if _shown(e) and not e.has_meta("bounty") and not e.always_tagged:
			any_shown += 1
	check(any_shown == 0, "no name tag or role glyph over live enemies by default (%d shown)" % any_shown)
	# Echo Ping from the player: bots inside its radius light up.
	var near: Array = []
	var far: Array = []
	var pp := w.player.global_position
	var target: EnemyRobot = enemies[0]
	# Park one bot next to the player and one well outside the ping.
	target.global_position = pp + Vector3(12, 0, 0)
	var outside: EnemyRobot = enemies[1]
	outside.global_position = pp + Vector3(200, 0, 0)
	await _frames(1)
	var a := CoreAbility.of(w.player)
	if a == null:
		a = CoreAbility.attach(w.player, "echo_ping")
	var radius := AbilityDB.param("echo_ping", "radius", a.power, 80.0)
	check(AbilityEffects.ping(a), "Echo Ping fires")
	_tick_marks()
	for e in _live_enemies():
		if e.global_position.distance_to(pp) <= radius * 0.9:
			near.append(e)
		elif e.global_position.distance_to(pp) > radius * 1.5:
			far.append(e)
	check(target in near and _shown(target), "pinged bot next to the player shows its name tag")
	var g := target.get_node_or_null(EnemyRoles.GLYPH_NAME) as Sprite3D
	if g != null and EnemyRoles.SHAPES.has(String(g.get_meta("role", ""))):
		check(g.visible, "pinged bot shows its role glyph")
	var far_shown := 0
	for e in far:
		if _shown(e) and not e.has_meta("bounty") and not e.always_tagged:
			far_shown += 1
	check(not _shown(outside) and far_shown == 0, "bots outside the ping radius stay unmarked (%d shown)" % far_shown)
	# The reveal runs out with the ping (game clock past its duration).
	CoreAbility._clock += AbilityDB.duration("echo_ping") + 0.5
	_tick_marks()
	check(not _shown(target), "tags hide again when the Echo Ping wears off")
	# Wrecks keep their salvage tag; event targets keep theirs.
	target.take_hit("core", 99999.0, "kinetic", w.player)
	await _frames(2)
	target.refresh_overhead_marks()
	check(target.dead and target.name_tag.visible and target.name_tag.text.begins_with("WRECK"), "a wreck keeps its WRECK salvage tag")
	var g2 := target.get_node_or_null(EnemyRoles.GLYPH_NAME) as Sprite3D
	check(g2 == null or not g2.visible, "no role glyph over a wreck")
	outside.always_tagged = true
	outside.refresh_overhead_marks()
	check(outside.name_tag.visible, "always_tagged bots (Scrap Hauler) keep their tag")
	outside.always_tagged = false


# ------------------------------------------------------------------ item 8
func _test_hot_zone_map(w: DeployWorld) -> void:
	var d := w.director
	d._set_alert(0.0)
	d.hot_center = Vector3.INF
	await _frames(1)
	check(d.hot_zone_area().is_empty() and w.minimap.hot_zone_area().is_empty(), "cold yard: no hot zone on the map")
	var pp := w.player.global_position
	d.add_alert(60.0, "test")
	check(d.hot_zone, "60% alert: the yard is hot")
	var hz := w.minimap.hot_zone_area()
	check(not hz.is_empty(), "hot yard: the minimap has a hot zone to draw")
	if hz.is_empty():
		return
	check((hz["pos"] as Vector2).distance_to(Vector2(pp.x, pp.z)) < 1.0, "hot zone centred where the noise was (the player)")
	check(is_equal_approx(float(hz["radius"]), float(d.hot_cfg().get("map_radius", 0.0))) and float(hz["radius"]) > 10.0, "hot zone radius from hot_zone.map_radius (%d m)" % int(hz["radius"]))
	# A kill elsewhere pulls the centre toward it, weighted by its share.
	var far := pp + Vector3(100, 0, 0)
	d.add_alert(20.0, "", far)
	var c2: Vector2 = w.minimap.hot_zone_area()["pos"]
	check(c2.x > pp.x + 10.0 and c2.x < pp.x + 50.0, "a kill 100 m away pulls the centre part way (%.0f m)" % (c2.x - pp.x))
	# Both maps draw with it (no errors, legend row present).
	w.minimap.queue_redraw_all()
	await get_tree().process_frame
	w.minimap.set_full_open(true)
	await get_tree().process_frame
	await get_tree().process_frame
	w.minimap.set_full_open(false)
	var has_row := false
	for r in w.minimap.legend_rows():
		if String(r[0]) == "hot":
			has_row = true
	check(has_row, "tactical-map legend explains the hot zone")
	d._set_alert(0.0)
	check(w.minimap.hot_zone_area().is_empty(), "cooled yard: the hot zone leaves the map")


# ------------------------------------------------------------------ item 9
func _test_spawn_clearance(w: DeployWorld) -> void:
	var d := w.director
	# A building's middle is solid (or an interior wall): spot_clear says no,
	# and clear_spot finds standing room nearby.
	var bld: Dictionary = {}
	for b in w.world_info.get("buildings", []):
		if b is Dictionary and (b["size"] as Vector3).x > 8.0 and (b["size"] as Vector3).z > 8.0:
			var c: Vector3 = b["center"]
			if not d.spot_clear(Vector3(c.x, 0, c.z)):
				bld = b
				break
	check(not bld.is_empty(), "found a building whose middle is blocked")
	if not bld.is_empty():
		var c: Vector3 = bld["center"]
		var moved := d.clear_spot(Vector3(c.x, 0, c.z))
		check(d.spot_clear(moved), "clear_spot moves a blocked spawn to standing room (%.1f m)" % moved.distance_to(Vector3(c.x, 0, c.z)))
		var e := d._make_enemy("patrol", {}, "outer", Vector3(c.x, 0, c.z))
		e.process_mode = Node.PROCESS_MODE_DISABLED
		check(d.spot_clear(e.position), "a bot spawned on a blocked spot is placed in the open")
	# Alert-wave origins from many player spots: all clear and walkable.
	var half := float(MapDB.get_map(w.map_id).get("half_size", 200)) - 20.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 1218
	var tried := 0
	var blocked := 0
	var spots := 0
	while spots < 25 and tried < 400:
		tried += 1
		var p := Vector3(rng.randf_range(-half, half), 0.4, rng.randf_range(-half, half))
		if not d.spot_clear(p):
			continue
		spots += 1
		w.player.global_position = p
		await _frames(1)
		for k in 4:
			var o := d._wave_origin(w.player, 50.0, 80.0)
			if not d.spot_clear(o):
				blocked += 1
	check(spots >= 20, "sampled %d player spots" % spots)
	check(blocked == 0, "no alert-wave origin inside a wall, cliff or water (%d of %d blocked)" % [blocked, spots * 4])
	# A real wave: every responder stands in the open where it can be seen.
	var before := _live_enemies()
	d.alert_cfg["waves"] = [{"threshold": 50, "count": 3, "types": ["scav", "patrol", "brute"]}]
	d._spawn_wave(0, d.alert_cfg["waves"][0])
	var bad := 0
	var n := 0
	for e in _live_enemies():
		if e in before:
			continue
		n += 1
		e.process_mode = Node.PROCESS_MODE_DISABLED
		if not d.spot_clear(e.position):
			bad += 1
	check(n == 3 and bad == 0, "wave responders spawn in the open (%d of %d blocked)" % [bad, n])
