extends Node
## Flashlight test (scripts/robot/flashlight.gd, scripts/ui/flashlight_chip.gd):
## the toggle action and pad chord exist, the beam follows the view, the battery
## drains / locks out / recharges, a lit beam widens enemy sight only in the
## dark, and the HUD chip shows when it should.
## Run headless:  godot --headless --path . res://tests/flashlight_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const InputSetupScript := preload("res://scripts/input/input_setup.gd")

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
		await get_tree().process_frame


func _run() -> void:
	print("== Flashlight test ==")
	EnemyDirector.cap_force_off = true
	GameState.save_path = "user://flashlight_test_save.json"
	GameState.new_game()
	GameState.deploying_junk = false

	# Input: T on the keyboard, View + R3 on a pad (no pad event of its own).
	Flashlight.ensure_actions()
	check(InputMap.has_action("flashlight"), "the flashlight action exists")
	var has_t := false
	for ev in InputMap.action_get_events("flashlight"):
		if ev is InputEventKey and (ev as InputEventKey).physical_keycode == KEY_T:
			has_t = true
	check(has_t, "T toggles it")
	check(PadChords.SLOT_FOR.get(JOY_BUTTON_RIGHT_STICK, "") == "flashlight", "View + R3 is the pad chord")
	check(not InputSetupScript.has_gamepad_event("flashlight"), "R3 alone does not toggle it (the crate drop keeps R3)")

	# Pure helpers.
	check(is_equal_approx(Flashlight.darkness_for(1.0), 0.0) and is_equal_approx(Flashlight.darkness_for(0.16), 0.84), "darkness_for maps daylight to darkness")
	check(Flashlight.detect_mult(null) == 1.0, "no flashlight, no sight bonus")

	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(10)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	var p: PlayerRobot = w.player
	var f := Flashlight.of(p)
	check(f != null, "a raid attaches a flashlight to the player")
	if f == null:
		_finish()
		return
	check(not f.on and f.light != null and not f.light.visible, "starts off, beam hidden")
	check(is_equal_approx(f.fraction(), 1.0), "starts with a full cell")
	var chip := w.hud.get_node_or_null("FlashlightChip") as FlashlightChip
	check(chip != null, "the HUD has a flashlight chip")

	# Bright day: lit beam changes nothing for enemy sight.
	w.weather.hour = 12.0
	f._sample_darkness()
	check(f.darkness < 0.05, "midday is bright (darkness %.2f)" % f.darkness)
	f.set_on(true)
	check(f.on and f.light.visible, "toggling on lights the beam")
	check(is_equal_approx(Flashlight.detect_mult(p), 1.0), "a lit beam in daylight costs no stealth")
	check(is_equal_approx(ModFx.detect_mult(p), 1.0), "ModFx.detect_mult stays 1.0 in daylight")

	# Night: lit beam widens enemy sight, off does not.
	w.weather.hour = 23.0
	f._sample_darkness()
	check(f.darkness > 0.7, "night is dark (darkness %.2f)" % f.darkness)
	var lit := ModFx.detect_mult(p)
	check(lit > 1.2, "a lit beam at night is seen from farther (x%.2f)" % lit)
	f.set_on(false)
	check(not f.light.visible and is_equal_approx(ModFx.detect_mult(p), 1.0), "switching off hides the beam and the penalty")

	# Beam follows the view: forward axis matches the pilot camera aim.
	f.set_on(true)
	await _frames(3)
	var aim: Transform3D = p.pilot_cam.aim_transform
	var fwd := -f.light.global_transform.basis.z
	var want := -aim.basis.z
	check(fwd.dot(want) > 0.99, "the beam points where the pilot looks (dot %.3f)" % fwd.dot(want))
	check(f.light.global_position.distance_to(p.global_position) < 3.0, "the beam starts at the robot's head")
	p.pitch = -0.3
	await _frames(3)
	check((-f.light.global_transform.basis.z).y < fwd.y - 0.05, "looking down tilts the beam down")

	# Battery: drains while lit, flickers low, cuts out, locks out, recharges.
	var cap := Flashlight.capacity()
	f.charge = cap
	f.tick(10.0)
	check(is_equal_approx(f.charge, cap - 10.0), "lit drains one second of charge per second")
	f.charge = cap * 0.1
	var base_e := Flashlight.num("beam", "energy", 9.0)
	var dimmed := false
	for i in 40:
		f._time = i * 0.05
		f.tick(0.001)
		if f.light.light_energy < base_e * 0.9:
			dimmed = true
	check(dimmed, "the beam flickers when the cell is nearly dry")
	f.charge = 1.0
	f.tick(2.0)
	check(not f.on and f.locked_out and f.charge == 0.0, "running dry cuts the light and locks it out")
	f.set_on(true)
	check(not f.on, "it will not switch on while locked out")
	f.tick(5.0)
	check(f.locked_out and f.fraction() < 0.2, "still locked just after (%.0f%% charged)" % (f.fraction() * 100.0))
	f.tick(cap * 0.2 / Flashlight.num("battery", "recharge_per_second", 0.6) + 1.0)
	check(not f.locked_out, "the lockout clears once the cell is back past the threshold")
	f.set_on(true)
	check(f.on, "and it switches on again")
	f.set_on(false)
	f.tick(1000.0)
	check(is_equal_approx(f.fraction(), 1.0), "a long rest refills the cell, capped at full")

	# Chip: hidden on a full cell in daylight, shown when lit or when dark.
	w.weather.hour = 12.0
	f._sample_darkness()
	f.charge = cap
	check(not chip.should_show(), "chip is hidden in daylight with a full cell")
	f.set_on(true)
	check(chip.should_show(), "chip shows while lit")
	f.set_on(false)
	w.weather.hour = 23.0
	f._sample_darkness()
	check(f.wants_hint() and chip.should_show(), "chip shows (as a reminder) once it is dark")
	f.charge = cap * 0.5
	w.weather.hour = 12.0
	f._sample_darkness()
	check(chip.should_show(), "chip shows while the cell is recharging")

	# The raid hint line names the key.
	var txt := ControlHints._raid_text(false, false, false, true)
	check(txt.contains("Flashlight") and txt.contains("T"), "the control line lists the flashlight key")
	check(not ControlHints._raid_text(false, false).contains("Flashlight"), "no flashlight, no hint")
	check(ControlHints._raid_text(false, true, false, true).contains("View+R3"), "pad hint reads View+R3")

	# Dying turns it off.
	f.charge = cap
	f.set_on(true)
	p.dead = true
	await _frames(2)
	check(not f.on, "a destroyed robot's light goes out")

	w.queue_free()
	_finish()


func _finish() -> void:
	print("== Flashlight test: %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
