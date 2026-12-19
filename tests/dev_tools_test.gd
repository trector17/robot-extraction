extends Node
## Dev tools (F10 debug panel + web dashboard bridge).
##   - off by default in a plain test run (no --dev, no flag file): no hooks,
##     no files
##   - force_enable_for_tests() turns it on; schema has every group and the
##     documented fields
##   - set_value drives Engine.time_scale and the real gameplay hooks
##     (Robot.move_speed, Robot.take_hit, RobotAnim, camera shake)
##   - inbox.json -> applied -> outbox.jsonl round trip, live.json snapshot
##   - presets save / load (user + built-in lighting presets)
##   - reset_all restores defaults and Engine.time_scale = 1
## Run headless:  godot --headless --path . res://tests/dev_tools_test.tscn
## Uses a throwaway user://dev_tools_test/ bridge folder.

const DIR := "user://dev_tools_test/"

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


func _rm_tree(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		_rm_tree(path.path_join(sub))
	DirAccess.remove_absolute(path)


func _run() -> void:
	print("== Dev tools test ==")
	_rm_tree(DIR)
	var dt: Node = get_node_or_null("/root/DevTools")
	check(dt != null, "DevTools autoload is registered")
	if dt == null:
		get_tree().quit(1)
		return
	_test_disabled(dt)
	DevTools.force_enable_for_tests(DIR)
	check(dt.enabled and DevHooks.active, "force_enable_for_tests() turns it on")
	_test_schema(dt)
	_test_values_and_hooks(dt)
	await _test_bridge(dt)
	_test_presets(dt)
	_test_reset(dt)
	await _test_panel(dt)
	DevTools.disable_for_tests()
	check(not dt.enabled and not DevHooks.active and DevHooks.mult(&"speed.player_move") == 1.0, "disable_for_tests() turns it back off")
	Engine.time_scale = 1.0
	_rm_tree(DIR)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_disabled(dt: Node) -> void:
	check(DevTools.gate_reason() == "", "gate is closed in a headless test run without --dev (%s)" % DevTools.gate_reason())
	check(not dt.enabled and not DevHooks.active, "disabled by default")
	check(DevHooks.mult(&"damage.dealt_mult") == 1.0 and not DevHooks.flag(&"damage.god_mode")
		and DevHooks.damage(null, null, 7.0) == 7.0 and DevHooks.anim_scale() == 1.0 and DevHooks.shake_scale() == 1.0,
		"hooks are neutral while disabled")
	check(not dt.is_processing() and not dt.is_processing_input(), "no processing or input while disabled")
	check(dt.get_node_or_null("DevToolsLayer") == null, "no UI while disabled")
	check(dt.set_value("speed.time_scale", 0.5) != "" and Engine.time_scale == 1.0, "set_value refused while disabled")
	check(not DirAccess.dir_exists_absolute(DIR) and not FileAccess.file_exists("user://dev/live.json.tmp"), "no bridge files written while disabled")
	# Release builds never open the gate, even with the flag file beside the exe.
	var flag := OS.get_executable_path().get_base_dir().path_join(DevTools.FLAG_FILE)
	var had_flag := FileAccess.file_exists(flag)
	var f := FileAccess.open(flag, FileAccess.WRITE) if not had_flag else null
	if f != null or had_flag:
		if f != null:
			f.close()
		DevTools._debug_build_override = 1
		check(DevTools.gate_reason() == "flag", "debug build: dev_tools.flag beside the exe opens the gate")
		DevTools._debug_build_override = 0
		check(DevTools.gate_reason() == "flag", "release build: dev_tools.flag beside the exe still opens the gate (Tyler 12/19; --dev does not)")
		DevTools._debug_build_override = -1
		if not had_flag:
			DirAccess.remove_absolute(flag)
	else:
		DevTools._debug_build_override = 0
		check(DevTools.gate_reason() == "", "release build: gate stays closed")
		DevTools._debug_build_override = -1


func _test_schema(dt: Node) -> void:
	var sch: Array = dt.schema()
	var groups := {}
	var keys := {}
	var fields_ok := true
	for e in sch:
		groups[e["group"]] = true
		keys[e["key"]] = true
		for f in ["key", "label", "group", "type", "min", "max", "step", "default", "options"]:
			if not (e as Dictionary).has(f):
				fields_ok = false
		if not String(e["type"]) in ["float", "bool", "enum", "action"]:
			fields_ok = false
	check(keys.size() == sch.size(), "every key is unique (%d controls)" % sch.size())
	check(fields_ok, "every control has key/label/group/type/min/max/step/default/options")
	for g in ["Lighting", "Speed", "Damage", "Effects", "Sounds", "Animations", "World"]:
		check(groups.has(g), "schema has the %s group" % g)
	for k in ["lighting.sun_energy", "speed.time_scale", "damage.god_mode", "action.heal", "effects.shake_scale",
			"sound.cue", "anim.speed", "world.enemy_ai"]:
		check(keys.has(k), "schema has " + k)
	var cue: Dictionary = {}
	for e in sch:
		if e["key"] == "sound.cue":
			cue = e
	check(cue.get("options") is Array and (cue["options"] as Array).has("ui_click") and (cue["options"] as Array).has("win_big"),
		"sound cue dropdown lists SoundSynth + SoundSynthExtra sounds")
	var sj: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIR + "schema.json"))
	check(sj is Dictionary and int(sj.get("version", 0)) == 1 and (sj["controls"] as Array).size() == sch.size(), "schema.json written on enable")


func _test_values_and_hooks(dt: Node) -> void:
	check(dt.set_value("speed.time_scale", 0.5) == "" and is_equal_approx(Engine.time_scale, 0.5), "speed.time_scale sets Engine.time_scale")
	check(dt.set_value("speed.time_scale", 99.0) == "" and is_equal_approx(float(dt.get_value("speed.time_scale")), 4.0), "floats clamp to max")
	check(dt.set_value("nope.key", 1) != "", "unknown key is an error")
	check(dt.set_value("damage.god_mode", "yes") != "", "wrong type is an error")
	# Hit-stop must hand time back to the dev time scale, not 1.0.
	var fx := FxDirector.new()
	add_child(fx)
	dt.set_value("speed.time_scale", 0.25)
	fx.hit_stop(5)
	var froze := Engine.time_scale < 0.25
	fx._end_hitstop()
	check(froze and is_equal_approx(Engine.time_scale, 0.25), "hit-stop restores the dev slow-mo (%.2f)" % Engine.time_scale)
	fx.queue_free()
	dt.set_value("speed.time_scale", 1.0)

	# Robot.move_speed hook (enemy multiplier).
	var e := Robot.new()
	e.team = "enemy"
	e.stats = {"speed": 5.0}
	var base := e.move_speed()
	dt.set_value("speed.enemy_move", 2.0)
	check(is_equal_approx(e.move_speed(), base * 2.0), "speed.enemy_move scales Robot.move_speed (%.2f -> %.2f)" % [base, e.move_speed()])
	dt.set_value("speed.player_move", 3.0)
	check(is_equal_approx(e.move_speed(), base * 2.0), "player multiplier leaves enemies alone")
	dt.set_value("speed.enemy_move", 1.0)
	dt.set_value("speed.player_move", 1.0)

	# Robot.take_hit hook (damage taken / god mode / dealt / one-hit).
	var p := PlayerRobot.new()
	p.team = "player"
	p.parts = {"chassis": {"hp": 100.0, "max_hp": 100.0, "destroyed": false}}
	p.take_hit("chassis", 10.0, "dev_test", null)
	var loss := 100.0 - float(p.parts["chassis"]["hp"])
	p.parts["chassis"]["hp"] = 100.0
	dt.set_value("damage.taken_mult", 2.0)
	p.take_hit("chassis", 10.0, "dev_test", null)
	var loss2 := 100.0 - float(p.parts["chassis"]["hp"])
	check(loss > 0.0 and is_equal_approx(loss2, loss * 2.0), "damage.taken_mult doubles the player's hp loss (%.2f -> %.2f)" % [loss, loss2])
	p.parts["chassis"]["hp"] = 100.0
	dt.set_value("damage.god_mode", true)
	p.take_hit("chassis", 50.0, "dev_test", null)
	check(float(p.parts["chassis"]["hp"]) == 100.0, "god mode: the player takes no damage")
	dt.set_value("damage.god_mode", false)
	dt.set_value("damage.taken_mult", 1.0)
	check(is_equal_approx(DevHooks.damage(e, p, 10.0), 10.0), "dealt x1 by default")
	dt.set_value("damage.dealt_mult", 3.0)
	check(is_equal_approx(DevHooks.damage(e, p, 10.0), 30.0) and is_equal_approx(DevHooks.damage(p, e, 10.0), 10.0),
		"damage.dealt_mult scales only the player's hits")
	dt.set_value("damage.one_hit_kills", true)
	check(DevHooks.damage(e, p, 1.0) >= 100000.0, "one-hit kills")
	dt.set_value("damage.one_hit_kills", false)
	dt.set_value("damage.dealt_mult", 1.0)

	# Heal action.
	p.parts["chassis"]["hp"] = 12.0
	p.heat = 50.0
	check(dt.run_action("action.heal") == "no player robot", "heal without a pilot in the scene reports it")
	check(dt.run_action("action.nope") != "", "unknown action is an error")

	# Shake + RobotAnim hooks.
	dt.set_value("effects.shake_scale", 2.0)
	check(is_equal_approx(DevHooks.shake_scale(), 2.0), "shake scale reaches the camera hook")
	dt.set_value("effects.shake", false)
	check(DevHooks.shake_scale() == 0.0, "shake off -> 0")
	var root := Node3D.new()
	add_child(root)
	var anim := RobotAnim.new()
	anim.bind(root)
	var t0: float = anim.get("_t")
	dt.set_value("anim.freeze", true)
	anim._process(0.1)
	check(is_equal_approx(float(anim.get("_t")), t0), "anim.freeze stops RobotAnim time")
	dt.set_value("anim.freeze", false)
	dt.set_value("anim.speed", 2.0)
	anim._process(0.1)
	check(is_equal_approx(float(anim.get("_t")), t0 + 0.2), "anim.speed scales RobotAnim time")
	anim.free()
	root.queue_free()
	e.free()
	p.free()


func _test_bridge(dt: Node) -> void:
	var cmds := {"commands": [
		{"id": "abc", "key": "speed.time_scale", "value": 0.5},
		{"id": "def", "action": "action.slowmo_toggle"},
		{"id": "g", "preset": "Night"},
		{"id": "bad", "key": "no.such", "value": 1},
		{"id": "cue", "action": "action.play_cue"},
	]}
	var f := FileAccess.open(DIR + "inbox.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(cmds))
	f.close()
	# Let the 0.25 s real-time poll pick it up.
	var t := Time.get_ticks_msec()
	while FileAccess.file_exists(DIR + "inbox.json") and Time.get_ticks_msec() - t < 3000:
		await get_tree().process_frame
	check(not FileAccess.file_exists(DIR + "inbox.json"), "inbox.json is read and deleted by the poll")
	var lines := FileAccess.get_file_as_string(DIR + "outbox.jsonl").split("\n", false)
	var res := {}
	for l in lines:
		var d: Variant = JSON.parse_string(l)
		if d is Dictionary:
			res[String(d.get("id"))] = d
	check(res.size() == 5, "one outbox line per command (%d)" % res.size())
	check(res.has("abc") and res["abc"]["ok"] == true and res["abc"]["error"] == null and res["abc"].has("ts"), "set command ok")
	check(res.has("def") and res["def"]["ok"] == true, "action command ok")
	check(res.has("g") and res["g"]["ok"] == true and is_equal_approx(float(dt.get_value("lighting.sun_energy")), 0.12), "preset command applies Night")
	check(res.has("bad") and res["bad"]["ok"] == false and String(res["bad"]["error"]).contains("unknown"), "bad key reports an error")
	check(is_equal_approx(Engine.time_scale, 0.25), "0.5 then slow-mo toggle -> 0.25 (%.2f)" % Engine.time_scale)
	check(dt.run_action("action.slowmo_toggle") == "" and is_equal_approx(Engine.time_scale, 0.5), "slow-mo toggle returns to the previous scale")
	# live.json
	dt.write_live()
	var live: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIR + "live.json"))
	check(live is Dictionary and int(live["version"]) == 1 and int(live["pid"]) == OS.get_process_id()
		and live.has("ts") and live.has("fps") and live.has("frame_ms") and live.has("scene"), "live.json has version/ts/pid/fps/frame_ms/scene")
	check(live is Dictionary and is_equal_approx(float(live["values"]["speed.time_scale"]), 0.5), "live.json values follow set_value")
	check(live is Dictionary and live["stats"].has("draw_calls") and live["stats"].has("nodes") and live["stats"].has("memory_mb")
		and live["stats"].has("enemies") and live["stats"].has("player_hp") and live["stats"].has("player_hp_max"), "live.json stats block")
	check(not FileAccess.file_exists(DIR + "live.json.tmp"), "live.json written atomically (no .tmp left)")
	# outbox trims
	for i in 30:
		var many := {"commands": []}
		for j in 10:
			many["commands"].append({"id": "n%d_%d" % [i, j], "key": "anim.speed", "value": 1.0})
		var f2 := FileAccess.open(DIR + "inbox.json", FileAccess.WRITE)
		f2.store_string(JSON.stringify(many))
		f2.close()
		dt.poll_inbox()
	var n := FileAccess.get_file_as_string(DIR + "outbox.jsonl").split("\n", false).size()
	check(n <= 200 and n >= 100, "outbox.jsonl trimmed to <= 200 lines (%d)" % n)


func _test_presets(dt: Node) -> void:
	dt.set_value("damage.dealt_mult", 4.0)
	dt.set_value("effects.shake_scale", 0.5)
	check(dt.save_preset("Mine"), "save_preset writes presets.json")
	var pj: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIR + "presets.json"))
	check(pj is Dictionary and pj["presets"].has("Mine") and is_equal_approx(float(pj["presets"]["Mine"]["damage.dealt_mult"]), 4.0), "presets.json holds the changed values")
	dt.set_value("damage.dealt_mult", 1.0)
	dt.set_value("effects.shake_scale", 1.0)
	check(dt.load_preset("Mine") and is_equal_approx(float(dt.get_value("damage.dealt_mult")), 4.0)
		and is_equal_approx(float(dt.get_value("effects.shake_scale")), 0.5), "load_preset restores them")
	check(not dt.load_preset("Nope"), "unknown preset fails")
	check(dt.preset_names().has("Day") and dt.preset_names().has("Mine"), "built-in + user presets listed")


func _test_reset(dt: Node) -> void:
	dt.set_value("speed.time_scale", 2.0)
	dt.set_value("world.enemy_ai", false)
	dt.reset_all()
	var same := true
	for e in dt.schema():
		if e["type"] != "action" and not String(e["key"]).begins_with("lighting.") and dt.get_value(e["key"]) != e["default"]:
			same = false
			print("    differs: ", e["key"])
	check(same, "reset_all restores every default")
	check(Engine.time_scale == 1.0, "reset_all puts Engine.time_scale back to 1")


func _test_panel(dt: Node) -> void:
	var layer: CanvasLayer = dt.get_node_or_null("DevToolsLayer")
	check(layer != null and layer.layer >= 100, "panel layer sits above HUD and pause menu")
	check(not dt.is_open(), "panel starts closed")
	var ev := InputEventKey.new()
	ev.keycode = KEY_F10
	ev.physical_keycode = KEY_F10
	ev.pressed = true
	Input.parse_input_event(ev)
	await get_tree().process_frame
	await get_tree().process_frame
	check(dt.is_open(), "F10 opens the panel")
	var panel: Control = layer.get_node_or_null("DevToolsPanel") if layer else null
	var vp := get_viewport().get_visible_rect().size
	check(panel != null and panel.visible and panel.get_rect().size.x <= 440.0 and is_equal_approx(panel.get_rect().end.x, vp.x)
		and panel.get_rect().size.y <= vp.y + 1.0, "side drawer: visible, ~420 px wide, docked right, fits the screen (%s in %s)" % [str(panel.get_rect()) if panel else "none", str(vp)])
	var up := ev.duplicate() as InputEventKey
	up.pressed = false
	Input.parse_input_event(up)
	Input.parse_input_event(ev)
	await get_tree().process_frame
	await get_tree().process_frame
	check(not dt.is_open(), "F10 again closes it")
