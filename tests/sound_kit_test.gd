extends Node
## C50 sound pass: SoundKit buses and volume sliders, every procedural
## recipe renders clean audio, loot chimes get brighter per tier, loops are
## seamless, buttons / gates / extract / abilities / weather are discovered,
## footfalls come from RobotAnim, and the adaptive music context follows the
## yard zone and combat. Headless: SoundKit must stay silent (no synthesis,
## no playback) while still counting requests.

var checks := 0
var failed := 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failed += 1
		print("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	# --- buses and sliders
	for b in ["SFX", "UI", "Music", "Ambient"]:
		check(AudioServer.get_bus_index(b) >= 0, "%s bus exists" % b)
	Settings.save_path = "user://sound_kit_test_settings.json"
	Settings.set_value("vol_ambient", 0.5)
	var db := AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Ambient"))
	check(absf(db - linear_to_db(0.5)) < 0.05, "Ambience slider sets the Ambient bus (%.2f dB)" % db)
	Settings.set_value("vol_music", 0.25)
	db = AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Music"))
	check(absf(db - linear_to_db(0.25)) < 0.05, "Music slider sets the Music bus (%.2f dB)" % db)
	Settings.reset_all()
	check(SoundKit.silent, "headless: SoundKit is silent")
	check(SoundKit.buffers.is_empty(), "headless: nothing synthesised at startup")

	# --- recipes
	var t0 := Time.get_ticks_msec()
	var all: Array = SoundSynth.ONE_SHOTS + SoundSynth.LOOPS
	var bad: Array = []
	var rendered := {}
	for n in all:
		var a := SoundSynth.render(n)
		rendered[n] = a
		var peak := 0.0
		var nan := false
		for v in a:
			if is_nan(v):
				nan = true
			peak = maxf(peak, absf(v))
		if a.size() < 100 or nan or peak < 0.05 or peak > 1.0:
			bad.append("%s(n=%d peak=%.2f nan=%s)" % [n, a.size(), peak, nan])
	check(bad.is_empty(), "all %d recipes render clean audio %s" % [all.size(), str(bad)])
	print("  info  rendered everything in %d ms" % (Time.get_ticks_msec() - t0))
	check(SoundSynth.render("nope").is_empty(), "unknown sound renders nothing")

	# loot: longer and brighter per tier (zero-crossing rate as brightness)
	var zcr: Array = []
	var lens: Array = []
	for tier in PartDB.TIER_NAMES.size():
		var a: PackedFloat32Array = rendered["loot_%d" % tier]
		lens.append(a.size())
		var z := 0
		for i in range(1, a.size()):
			if (a[i - 1] < 0.0) != (a[i] < 0.0):
				z += 1
		zcr.append(float(z) / a.size())
	var rising := true
	for tier in range(1, PartDB.TIER_NAMES.size()):
		if float(zcr[tier]) <= float(zcr[tier - 1]) or int(lens[tier]) <= int(lens[tier - 1]):
			rising = false
	check(rising, "loot chimes rise in pitch/brightness and length per tier %s" % str(zcr.map(func(x: float) -> String: return "%.3f" % x)))

	# loops: seamless wrap (no click at the seam) and WAV loop points
	var seams: Array = []
	for n in SoundSynth.LOOPS:
		var a: PackedFloat32Array = rendered[n]
		var jump := absf(a[0] - a[a.size() - 1])
		var mean_step := 0.0   # noisy beds jump a lot between any two samples
		for i in range(1, a.size()):
			mean_step += absf(a[i] - a[i - 1])
		mean_step /= a.size()
		if jump > maxf(0.12, mean_step * 4.0):
			seams.append("%s %.3f" % [n, jump])
	check(seams.is_empty(), "loops wrap without a click %s" % str(seams))
	var pad: PackedFloat32Array = rendered["music_pad"]
	var ten: PackedFloat32Array = rendered["music_tension"]
	check(is_equal_approx(float(pad.size()) / SoundSynth.rate_of("music_pad"), float(ten.size()) / SoundSynth.rate_of("music_tension")), "music layers share one loop length (stay in sync)")
	var w := SoundSynth.to_wav(rendered["wind"], SoundSynth.SR, true)
	check(w.loop_mode == AudioStreamWAV.LOOP_FORWARD and w.loop_end == (rendered["wind"] as PackedFloat32Array).size(), "loop WAVs loop the whole buffer")
	check(SoundSynth.make("ui_click").loop_mode == AudioStreamWAV.LOOP_DISABLED, "one-shots don't loop")

	# --- UI buttons
	check(SoundKit.button_kind("DEPLOY") == "confirm" and SoundKit.button_kind("CANCEL") == "back" and SoundKit.button_kind("CLOSE") == "back" and SoundKit.button_kind("STASH") == "click", "button labels map to confirm / back / click")
	var before := _p("ui_confirm")
	var b := Button.new()
	b.text = "Deploy"
	add_child(b)
	b.pressed.emit()
	check(_p("ui_confirm") == before + 1, "a new button gets a confirm sound")
	var before_deny := _p("ui_deny")
	b.disabled = true
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	b.gui_input.emit(ev)
	check(_p("ui_deny") == before_deny + 1, "clicking a disabled button denies")
	var bh := _p("ui_hover")
	b.disabled = false
	b.mouse_entered.emit()
	check(_p("ui_hover") == bh + 1, "hover blips")
	# C106: slider / grid-tile ticks reuse the hover blip, rate limited
	var th := _p("ui_hover")
	SoundKit.tick(0.2)
	SoundKit.tick(0.8)  # inside the 0.04 s window: dropped
	check(_p("ui_hover") == th + 1, "tick plays once per rate-limit window")

	# --- loot throttle: Take All plays one chime, a better tier still rings
	var l3 := _p("loot_3")
	SoundKit.loot(3)
	SoundKit.loot(3)
	SoundKit.loot(1)
	check(_p("loot_3") == l3 + 1 and _p("loot_1") == 0, "Take All burst plays one chime")
	SoundKit.loot(5)
	check(_p("loot_5") == 1, "a higher tier in the same burst still rings")

	# --- discovered gameplay signals
	var gate := RedGate.new()
	SoundKit._on_node_added(gate)
	gate.sealed.emit(gate)
	check(_p("gate_seal") == 1, "Red Yard gate seal clunks")
	SoundKit._gate_t = -10.0
	gate.unsealed.emit(gate)
	check(_p("gate_unseal") == 1, "gate unseal hisses")
	gate.free()
	var ep := ExtractPoint.new()
	SoundKit._on_node_added(ep)
	ep.called.emit(ep, null)
	check(_p("extract_start") == 1, "calling a lift beeps")
	ep.free()
	SoundKit.run_end(true)
	SoundKit.run_end(false)
	check(_p("extract_done") == 1 and _p("link_severed") == 1, "run end: extracted / link severed stings")
	var ab := CoreAbility.new()
	SoundKit._on_node_added(ab)
	ab.used.emit("phase_step")
	check(_p("ability") == 1, "core ability activation sound")
	ab.free()
	var wx := Weather.new()
	SoundKit._on_node_added(wx)
	wx.lightning_strike.emit(Vector3(10, 0, 10))
	check(_p("thunder_near") + _p("thunder_far") == 1, "lightning brings thunder")
	wx.free()

	# --- footfalls from RobotAnim
	var root := Node3D.new()
	add_child(root)
	var anim := RobotAnim.new()
	root.add_child(anim)
	var hip := Node3D.new()
	var knee := Node3D.new()
	var foot := Node3D.new()
	root.add_child(hip)
	hip.add_child(knee)
	knee.add_child(foot)
	anim.hips = [{"hip": hip, "knee": knee, "foot": foot, "phase": 0.0, "kind": "biped"}]
	anim.bind(root)
	anim.set_process(false)
	var f0 := _p("footfall")
	for i in 90:
		root.position.z -= 5.0 / 60.0
		anim._process(1.0 / 60.0)
	var steps := _p("footfall") - f0
	check(steps >= 3 and steps <= 12, "walking 1.5 s at 5 m/s makes footfalls (%d)" % steps)
	var f1 := _p("footfall")
	for i in 60:
		anim._process(1.0 / 60.0)
	check(_p("footfall") == f1, "standing still makes no footfalls")
	root.queue_free()

	# --- whose feet: RobotAnim's root is the robot's Visual node, so the
	# owning Robot must be resolved (player = headset mix, bots = positional)
	var pr := PlayerRobot.new()
	pr.setup(PartDB.starter_loadout, "player")
	var p_anim := pr.get_node("Visual/Anim") as RobotAnim
	check(p_anim != null and p_anim.owner_robot() == pr, "player rig resolves its owning PlayerRobot")
	var h0 := _p("footfall_headset")
	var q0 := _p("footfall_positional")
	_stomp(p_anim)
	check(_p("footfall_headset") == h0 + 1 and _p("footfall_positional") == q0, "player footstep plays in the headset, not positional")
	pr.free()
	var et: Dictionary = PartDB.enemy_types["scav"]
	var er := EnemyRobot.new()
	er.setup(et["loadout"], "enemy", false)
	er.position = Vector3(500, 0.3, 500)
	add_child(er)
	er.set_physics_process(false)
	er.set_process(false)
	var cam := Camera3D.new()
	add_child(cam)
	cam.global_position = er.global_position + Vector3(0, 2, 4)
	cam.make_current()
	var e_anim := er.get_node("Visual/Anim") as RobotAnim
	check(e_anim != null and e_anim.owner_robot() == er, "enemy rig resolves its owning EnemyRobot")
	h0 = _p("footfall_headset")
	q0 = _p("footfall_positional")
	_stomp(e_anim)
	check(_p("footfall_positional") == q0 + 1 and _p("footfall_headset") == h0, "enemy footstep nearby plays positionally")
	cam.free()
	er.free()

	# --- adaptive context (a stand-in world with DeployWorld's fields)
	var gs := GDScript.new()
	gs.source_code = "extends Node\nvar player_zone := \"outer\"\nvar weather = null\nvar run_over := false\n"
	gs.reload()
	var world := Node.new()
	world.set_script(gs)
	add_child(world)
	SoundKit._world = weakref(world)
	SoundKit.update_context()
	check(SoundKit.context == "yard" and float(SoundKit.bed_targets.get("wind", 0.0)) > 0.0 and SoundKit.pad_target > 0.0 and SoundKit.tension_target == 0.0, "Outer Yard: wind bed, calm pad, no tension")
	world.set("player_zone", "red")
	SoundKit.update_context()
	check(SoundKit.context == "red" and float(SoundKit.bed_targets.get("hum", 0.0)) >= 1.0 and SoundKit.tension_target > 0.5, "Red Yard: industrial hum and the tension layer")
	world.set("player_zone", "outer")
	SoundKit.combat_ping()
	SoundKit.update_context()
	check(SoundKit.tension_target >= 1.0, "combat raises the tension layer in the Outer Yard")
	world.set("run_over", true)
	SoundKit.update_context()
	check(SoundKit.tension_target == 0.0, "tension drops when the run is over")
	world.queue_free()
	await get_tree().process_frame
	SoundKit.update_context()
	check(SoundKit.context == "" and SoundKit.pad_target == 0.0 and SoundKit.bed_targets.is_empty(), "no world: silence")
	check(SoundKit.buffers.is_empty() and SoundKit.get_child_count() == 0, "headless: still nothing synthesised or created")

	SafeSave.remove_all(Settings.save_path)
	print("sound_kit_test: %d checks, %d failed" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)


func _p(n: String) -> int:
	return int(SoundKit.plays.get(n, 0))


## One footfall from `anim`, whatever legs the loadout has (wheeled rigs
## get a stand-in biped hip so _footfall has a kind to report).
func _stomp(anim: RobotAnim) -> void:
	if anim.hips.is_empty():
		var hip := Node3D.new()
		anim.add_child(hip)   # freed with the robot
		anim.hips = [{"hip": hip, "phase": 0.0, "kind": "biped"}]
	anim._gait += PI
	anim._footfall(1.0)
