extends Node
## Piloted ranked bouts (scripts/hub/arena/ring_fight.gd): real combat in
## The Ring against a calibrated rival.
## Run headless:  godot --headless --path . res://tests/ring_fight_test.tscn

const RingFightScript := preload("res://scripts/hub/arena/ring_fight.gd")
const Arena := preload("res://scripts/hub/modules/arena.gd")

var failures: int = 0
var checks: int = 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
	# RingFight's clock, decision and ring walls run in _process, and
	# process_frame fires before _process: wait two so a full _process pass
	# ran after the physics frames (several can land in one slow frame).
	await get_tree().process_frame
	await get_tree().process_frame


func _ready() -> void:
	_run.call_deferred()


func _bout(rival_id: String) -> void:
	HubState.flags["arena"] = {"piloting": {"rival_id": rival_id, "pool_seed": Arena.POOL_SEED, "rival_elo": 1100,
		"names": ["Rookie", "Rival"], "title": "RANKED  -  LIGHT CLASS"}}


func _ring() -> Node3D:
	var r: Node3D = RingFightScript.new()
	add_child(r)
	return r


func _run() -> void:
	print("== Ring fight test ==")
	GameState.save_path = "user://ring_test_game.json"
	GameState.new_game()
	HubState.save_path = "user://ring_test_hub.json"
	HubState.new_game()
	var inv_before := JSON.stringify(GameState.inventory)
	var gadgets_before := JSON.stringify(GameState.gadget_belt)

	# --- spawn and countdown
	_bout("r0")
	var ring := _ring()
	await frames(5)
	check(ring.player != null and ring.rival != null and ring.rival.display_name != "", "ring: your bot and the rival spawn")
	check(ring.rival.loadout == ring.rival_def["loadout"] and not ring.rival.part_instances.is_empty(), "ring: the rival fights its real build and parts")
	check(ring.player.get_node_or_null("GadgetBelt") == null, "ring: gadgets stay in the locker")
	check(not ring.player.controls_enabled and not ring.rival.is_physics_processing(), "ring: both bots wait for the countdown")
	check(ring.is_in_group("yard") and ring.hud != null, "ring: HUD bound and robots find the ring")
	ring.clock = -0.01
	await frames(3)
	check(ring.player.controls_enabled and ring.rival.is_physics_processing(), "ring: FIGHT! frees both bots")
	# the rival engages
	var p0: Vector3 = ring.rival.global_position
	await frames(60)
	check(ring.rival.global_position.distance_to(p0) > 0.2 or ring.rival.state == "engage", "ring: the rival's AI is fighting")
	# hazards after 60 s: a saw chews the legs
	ring.clock = ring.HAZARD_AT + 0.5
	ring.rival.global_position = Vector3(ring.SAWS[0].x, 0.3, ring.SAWS[0].y)
	var legs0 := float(ring.rival.parts["legs"]["hp"])
	await frames(10)
	check(ring.hazards_on and float(ring.rival.parts["legs"]["hp"]) < legs0, "ring: floor saws switch on after 60 s and hurt locomotion")
	# robots stay inside the ring
	ring.player.global_position = Vector3(30, 0.3, 0)
	await frames(2)
	check(Vector2(ring.player.global_position.x, ring.player.global_position.z).length() < ring.RING_R, "ring: nobody leaves the octagon")
	var hint := ring.hud.find_child("ControlsHint", true, false) as Label
	check(hint != null and not hint.text.contains("strip") and not hint.text.contains("inventory"), "ring: the controls line has no yard-only keys")
	check(not ring.rival.name_tag.visible, "ring: no giant 3D name tag over the rival (the HUD names it)")
	check(RunGuard.live_world(get_tree()) == ring, "ring: the pause menu treats a live bout as a run")
	var pw: Array = PauseMenu.quit_warning()
	check(pw.size() == 2 and String(pw[0]).contains("forfeit"), "ring: quitting mid-bout warns that it forfeits the bout")
	# burn and core-ability damage obey the Ring's damage multiplier too
	ring.player.ignite(2.0, 10.0, 0.0, ring.rival)
	check(is_equal_approx(float(ring.player.status.burn_dps), 10.0 * ring.dmg_mult), "ring: flamer burn is scaled by the attacker's damage multiplier (%.1f dps)" % float(ring.player.status.burn_dps))
	ring.player.status.burn_timer = 0.0
	ring.player.status.burn_dps = 0.0
	# KO the rival with a real hit: the killing blow counts for the judges
	var d0 := float(ring.dealt_by()[0])
	var core_hp := float(ring.rival.parts["core"]["hp"])
	ring.rival.take_hit("core", core_hp * 4.0 + 500.0, "kinetic", ring.player)
	await frames(2)
	check(core_hp > 0.0 and float(ring.dealt_by()[0]) > d0, "ring: the killing blow is counted in damage dealt")
	var res: Dictionary = HubState.flags["arena"].get("pilot_result", {})
	check(ring.run_over and bool(res.get("won", false)) and String(res.get("method", "")) == "KO", "ring: destroying the rival's core is a KO win")
	check(ring.rival.salvage.is_empty() and not ring.rival.is_in_group("wrecks"), "ring: nothing to strip in the Ring")
	check(get_tree().get_nodes_in_group("pickups").is_empty(), "ring: no part drops")
	check(float((res["taken"] as Array)[1]) > 0.0 and String(res.get("line", "")).contains("KO"), "ring: result records damage and the call")
	ring.queue_free()
	await frames(2)

	# --- you get KO'd
	_bout("r1")
	ring = _ring()
	await frames(3)
	ring.clock = 1.0
	ring.player._destroy_part("core", "kinetic")
	await frames(2)
	res = HubState.flags["arena"].get("pilot_result", {})
	check(not bool(res.get("won", true)) and String(res["method"]) == "KO", "ring: losing your core is a KO loss")
	ring.queue_free()
	await frames(2)

	# --- concede (pause menu): a saved forfeit loss
	_bout("r3")
	ring = _ring()
	await frames(3)
	ring.clock = 5.0
	await frames(1)
	# "Forfeit bout" asks first; "Keep fighting" backs out (C110 / RING-5)
	PauseMenu.open()
	check(PauseMenu._concede_button.visible and PauseMenu._concede_button.text == "Forfeit bout" and PauseMenu._quit_button.text.contains("forfeit"), "ring: pause menu offers Forfeit bout and says quitting forfeits")
	PauseMenu._concede_button.pressed.emit()
	check(PauseMenu.confirm_page.visible and PauseMenu._confirm_go.text == "Forfeit bout" and PauseMenu._confirm_back.text == "Keep fighting" and not ring.run_over, "ring: Forfeit bout opens a confirm, nothing forfeited yet")
	PauseMenu._confirm_back.pressed.emit()
	check(PauseMenu.main_page.visible and not PauseMenu.confirm_page.visible and not ring.run_over and not HubState.flags["arena"].has("pilot_result"), "ring: Keep fighting backs out of the forfeit")
	PauseMenu._quit_button.pressed.emit()
	check(PauseMenu.confirm_page.visible and PauseMenu._confirm_go.text == "Forfeit and quit" and String(PauseMenu._confirm_title.text).contains("FORFEIT") and not ring.run_over, "ring: Quit opens the 'Quit = bout forfeited' confirm")
	PauseMenu._confirm_back.pressed.emit()
	check(not PauseMenu.is_open and not get_tree().paused and not ring.run_over, "ring: Keep fighting on the quit confirm resumes the bout (RAID-7)")
	PauseMenu.open()
	PauseMenu._concede_button.pressed.emit()
	PauseMenu._confirm_go.pressed.emit()
	check(not PauseMenu.is_open and not get_tree().paused, "ring: confirming the forfeit closes the pause menu")
	res = HubState.flags["arena"].get("pilot_result", {})
	check(ring.run_over and not bool(res.get("won", true)) and String(res.get("method", "")) == "forfeit", "ring: conceding is a saved forfeit loss")
	check(RunGuard.live_world(get_tree()) == null, "ring: a finished bout is no longer a live run")
	ring.queue_free()
	await frames(2)

	# --- time limit: judges on damage dealt
	_bout("r2")
	ring = _ring()
	await frames(3)
	ring.clock = 1.0
	await frames(1)
	ring.player.take_hit("chassis", 60.0, "kinetic", null)   # hazard-style damage: credits nobody
	check(float(ring.dealt_by()[1]) == 0.0 and float(ring.taken_by()[0]) > 0.0, "ring: unattributed damage counts for repairs, not for the judges")
	ring.rival.take_hit("chassis", 40.0, "kinetic", ring.player)
	ring.clock = ring.FIGHT_TIME - 0.001
	await frames(3)
	res = HubState.flags["arena"].get("pilot_result", {})
	check(String(res.get("method", "")) == "Decision" and bool(res.get("won", false)), "ring: at 3:00 the judges award it on damage dealt")
	ring.queue_free()
	await frames(2)

	check(JSON.stringify(GameState.inventory) == inv_before, "ring: owned parts are never lost")
	check(JSON.stringify(GameState.gadget_belt) == gadgets_before, "ring: the gadget belt is untouched")
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
