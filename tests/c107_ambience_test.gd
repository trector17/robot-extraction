extends Node
## C107: skyline, handler radio barks, footfall dust and engine hum.
##   - SoundSynth renders the radio blip and the looping engine cleanly
##   - EngineHum: pitch and level rise with speed, spool back down at rest
##   - Skyline mesh: piece / lamp / triangle counts follow graphics quality,
##     everything sits on the far ring, and in a deploy world it follows the
##     camera just inside the far plane, unfaded by DrawDistance
##   - HandlerRadio: data-driven lines on world events (drop-in, Red Yard,
##     reinforcements, rival = INTERCEPT with its name), cooldowns,
##     priorities, a radio blip per bark, quiet once the run is over
##   - FootfallDust: a puff burst at a landing foot from RobotAnim, fewer on
##     Low, far / non-player bots skipped on Low
## Run headless:  godot --headless --path . res://tests/c107_ambience_test.tscn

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
	await get_tree().process_frame
	await get_tree().process_frame


func _run() -> void:
	GameState.save_path = "user://c107_test_game.json"
	GameState.new_game()
	_synth()
	await _engine_unit()
	_skyline_unit()
	await _world()
	print("C107 ambience: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _clean(a: PackedFloat32Array) -> bool:
	var peak := 0.0
	for v in a:
		if is_nan(v):
			return false
		peak = maxf(peak, absf(v))
	return a.size() > 100 and peak > 0.05 and peak <= 1.0


func _synth() -> void:
	check(SoundSynth.ONE_SHOTS.has("radio_blip") and SoundSynth.LOOPS.has("engine"), "radio_blip is a one-shot, engine a loop")
	var blip := SoundSynth.render("radio_blip")
	check(_clean(blip) and blip.size() < SoundSynth.SR, "radio blip renders clean and short (%d samples)" % blip.size())
	var eng := SoundSynth.render("engine")
	check(_clean(eng), "engine loop renders clean")
	var mean_step := 0.0
	for i in range(1, eng.size()):
		mean_step += absf(eng[i] - eng[i - 1])
	mean_step /= eng.size()
	check(absf(eng[0] - eng[eng.size() - 1]) <= maxf(0.12, mean_step * 4.0), "engine loop wraps without a click")


func _engine_unit() -> void:
	var c0 := EngineHum.curve(0.0)
	var c5 := EngineHum.curve(0.5)
	var c1 := EngineHum.curve(1.0)
	var c13 := EngineHum.curve(1.3)
	check(c0.x < c5.x and c5.x < c1.x and c1.x < c13.x, "engine pitch rises with speed %.2f < %.2f < %.2f < %.2f" % [c0.x, c5.x, c1.x, c13.x])
	check(c0.y < c5.y and c5.y < c1.y and c1.y <= c13.y, "engine gets louder with speed %.1f < %.1f < %.1f dB" % [c0.y, c5.y, c1.y])
	var body := CharacterBody3D.new()
	add_child(body)
	var e := EngineHum.attach(body)
	body.velocity = Vector3(6.0, 0, 0)   # no move_speed(): 6 m/s is full stride
	for i in 40:
		await get_tree().process_frame
	check(e.throttle > 0.6 and e.pitch > EngineHum.IDLE_PITCH + 0.2, "moving spools the engine up (throttle %.2f, pitch %.2f)" % [e.throttle, e.pitch])
	body.velocity = Vector3.ZERO
	for i in 200:
		await get_tree().process_frame
	check(e.throttle < 0.2 and e.level_db < EngineHum.FULL_DB - 6.0, "standing still spools it back to idle (throttle %.2f, %.1f dB)" % [e.throttle, e.level_db])
	body.queue_free()


func _skyline_unit() -> void:
	var st := {"low": {}, "medium": {}, "high": {}}
	var meshes := {}
	for q in st:
		meshes[q] = Skyline.build_mesh(1234, q, st[q])
	check(int(st["low"]["tris"]) < int(st["medium"]["tris"]) and int(st["medium"]["tris"]) < int(st["high"]["tris"]), "skyline detail follows quality (tris low %d / medium %d / high %d)" % [st["low"]["tris"], st["medium"]["tris"], st["high"]["tris"]])
	check(int(st["high"]["tris"]) < 60000, "high skyline stays cheap (%d tris in one mesh)" % st["high"]["tris"])
	check(int(st["low"]["lamps"]) == 0 and (meshes["low"] as ArrayMesh).get_surface_count() == 1, "low quality: no aviation lamps, one surface")
	check(int(st["high"]["lamps"]) > int(st["medium"]["lamps"]) and int(st["medium"]["lamps"]) > 0, "lamps: high %d > medium %d > 0" % [st["high"]["lamps"], st["medium"]["lamps"]])
	var kinds_ok := true
	for k in ["block", "factory", "crane", "holder", "rubble"]:
		if int(st["high"].get(k, 0)) <= 0:
			kinds_ok = false
	check(kinds_ok, "high skyline mixes blocks, factories, cranes, gas holders and a rubble band %s" % str(st["high"]))
	var v: PackedVector3Array = (meshes["high"] as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var near := INF
	var top := 0.0
	for p in v:
		near = minf(near, maxf(absf(p.x), absf(p.z)))
		top = maxf(top, p.y)
	check(near > Skyline.DEFAULT_HALF + 4.0, "every piece stands outside the %.0f m map square (nearest %.1f m from the centre lines)" % [Skyline.DEFAULT_HALF * 2.0, near])
	check(top > 50.0 and top < 110.0, "tallest piece %.0f m at a %.0f m ring (a low horizon line)" % [top, Skyline.BASE_R])
	var a := Skyline.build_mesh(77, "medium")
	var b := Skyline.build_mesh(77, "medium")
	check((a.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array) == (b.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array), "same map seed, same skyline")


func _world() -> void:
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	var blips0 := int(SoundKit.plays.get("radio_blip", 0))
	var w: DeployWorld = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	add_child(w)
	await _frames(10)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	w.events.auto_schedule = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED

	# --- skyline
	var sky := w.get_node_or_null("Skyline") as Skyline
	check(sky != null and sky.mesh_instance != null, "deploy world has a skyline")
	var cam := get_viewport().get_camera_3d()
	if sky and cam:
		await _frames(2)
		var half := float(MapDB.get_map("rustfield").get("half_size", 0))
		check(is_equal_approx(sky.half, half), "skyline uses the map's half_size from the map data (%.0f)" % sky.half)
		check(sky.global_transform.is_equal_approx(w.global_transform), "skyline is centred on the map and does not follow the camera")
		# Codex P2 (PR 195): the camera-centred ring used to sit inside Rustfield
		# (near z = -153) and hide real buildings. No skyline vertex may be
		# inside the playable square or its perimeter wall.
		var sv: PackedVector3Array = sky.mesh_instance.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var inside := 0
		for p in sv:
			var g := sky.mesh_instance.global_transform * p
			if absf(g.x) < half + 3.0 and absf(g.z) < half + 3.0:
				inside += 1
		check(inside == 0, "no skyline vertex inside Rustfield's %.0f m square (%d inside)" % [half * 2.0, inside])
		check(sky.mesh_instance.visibility_range_end <= 0.0 and sky.mesh_instance.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "skyline is never faded by DrawDistance and casts no shadow")

	# --- engine hum on the player
	var hum := w.player.get_node_or_null("EngineHum") as EngineHum
	check(hum != null, "player mech carries an EngineHum")

	# --- handler radio
	var radio := w.get_node_or_null("HandlerRadio") as HandlerRadio
	check(radio != null, "deploy world has a handler radio")
	if radio:
		radio._now = float(HandlerRadio.data().get("drop_in_delay", 4.0)) - 0.01
		await _frames(3)
		check(radio.history.has("drop_in") and radio.on_air(), "drop-in bark plays after the delay")
		check(radio.current.get("speaker") == "HANDLER" and String(radio.current.get("text")) in HandlerRadio.event_cfg("drop_in")["lines"], "drop-in line comes from handler_barks.json")
		check(int(SoundKit.plays.get("radio_blip", 0)) > blips0, "a bark keys the radio blip")
		check(not radio.bark("weather", {"weather": "Rain"}), "a low-priority bark waits while another is on air")
		check(radio.bark("final_warning"), "a higher-priority bark cuts in")
		check(not radio.bark("final_warning"), "the same event is on cooldown")
		radio._quiet_until = -1.0
		w.zone_changed.emit(w.player, "outer", "red")
		await _frames(1)
		check(radio.current.get("event") == "enter_red", "entering the Red Yard gets a bark")
		radio._quiet_until = -1.0
		w.director.wave_spawned.emit(2)
		check(radio.current.get("event") == "reinforcements", "a reinforcement wave gets a bark")
		radio._quiet_until = -1.0
		var fake := RivalRobot.new()
		fake.display_name = "Rust Baron"
		w.director.rival_arrived.emit(fake)
		check(radio.current.get("speaker") == "INTERCEPT" and String(radio.current.get("text")).contains("Rust Baron") and not String(radio.current.get("text")).contains("{"), "a rival shows up as an intercepted transmission with its name: %s" % radio.current.get("text"))
		fake.free()
		radio._quiet_until = -1.0
		var lines: Array = HandlerRadio.event_cfg("reinforcements")["lines"]
		var prev := String(radio.current.get("text"))
		radio._last_by_event.erase("reinforcements")
		radio.bark("reinforcements")
		check(lines.size() < 2 or String(radio.current.get("text")) != prev, "a bark never repeats its last line back to back")
		check(not radio.bark("no_such_event"), "unknown events stay silent")

	# --- footfall dust
	FootfallDust._window_n = 0
	var before := FootfallDust.spawned
	var q_was := PostFX.quality()
	PostFX.set_quality("high", false)
	check(FootfallDust.spawn(w.player, w.player.global_position + Vector3(0.6, 0, 0), "biped", 1.0) != null and FootfallDust.spawned == before + 1, "a player footfall kicks up dust")
	var puff: Node = null
	for c in w.get_children():
		if c is CPUParticles3D and c.name.begins_with("FootfallDust"):
			puff = c
	check(puff != null and (puff as CPUParticles3D).amount > 0, "dust is a VfxKit puff burst in the world (not on the bot)")
	# RobotAnim wiring: a legged bot near the camera lands a foot.
	var anim: RobotAnim = null
	for r in get_tree().get_nodes_in_group("robots"):
		for n in (r as Node).find_children("*", "", true, false):
			if n is RobotAnim and not (n as RobotAnim).hips.is_empty():
				anim = n
				break
		if anim:
			(r as Node3D).global_position = w.player.global_position + Vector3(4, 0, 4)
			break
	check(anim != null, "found a legged bot")
	if anim:
		await _frames(1)
		var b0 := FootfallDust.spawned
		anim._gait += PI * 1.01
		anim._footfall(1.0)
		check(FootfallDust.spawned == b0 + 1, "RobotAnim's footfall beat spawns the dust")
	PostFX.set_quality(q_was, false)
	check(FootfallDust.amount_for("biped", 1.0, "low") < FootfallDust.amount_for("biped", 1.0, "high"), "Low quality: fewer puffs per step")
	check(FootfallDust.amount_for("spider", 1.0, "high") < FootfallDust.amount_for("biped", 1.0, "high"), "spider feet kick up less than big biped feet")
	var bot: Robot = null
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player and r is Robot:
			bot = r
			break
	if bot:
		var q0 := PostFX.quality()
		PostFX.set_quality("low", false)
		check(FootfallDust.spawn(bot, cam.global_position + Vector3(3, 0, 0), "biped", 1.0) == null, "Low quality: other bots' steps kick up no dust")
		PostFX.set_quality("high", false)
		var far_pos := cam.global_position + Vector3(FootfallDust.RANGE + 30.0, 0, 0)
		check(FootfallDust.spawn(bot, far_pos, "biped", 1.0) == null, "bots far from the camera kick up no dust")
		PostFX.set_quality(q0, false)

	# --- run over: radio goes quiet
	if radio:
		w.run_over = true
		radio._quiet_until = -1.0
		radio._last_by_event.clear()
		check(not radio.bark("reinforcements"), "no barks once the run is over")
	w.queue_free()
	await _frames(2)
