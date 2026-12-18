extends Node
## C19 dynamic control hints: the HUD controls line follows the real key
## bindings (Settings rebinds) and the gamepad, shows only what's relevant
## now, and hides under windows / the map / the pause menu.
##
## Run headless:  godot --headless --path . res://tests/control_hints_test.tscn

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
		await get_tree().process_frame


func _run() -> void:
	print("== Scrapline control hints test (C19) ==")
	Settings.save_path = "user://c19_hints_settings.json"
	SafeSave.remove_all(Settings.save_path)
	Settings.reset_binds()
	GameState.save_path = "user://c19_hints_save.json"
	GameState.new_game()
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	GadgetInput.ensure_actions()
	AbilityInput.ensure_actions()
	LockedCrate.ensure_input()

	# --- static builders, keyboard defaults
	var kb := ControlHints.build_text({}, false)
	check(kb.contains("WASD move") and kb.contains("Mouse aim") and kb.contains("LMB/RMB fire arms"), "keyboard: move / aim / fire from the default binds")
	check(kb.contains("Shift boost") and kb.contains("Space dash") and kb.contains("R vent") and kb.contains("V camera"), "keyboard: boost, dash, vent, camera")
	check(kb.contains("Tab inventory") and kb.contains("Esc pause"), "keyboard: inventory and menu")
	check(not kb.contains("strip"), "no out-of-date 'hold to strip' wording")
	check(not kb.contains("drop crate") and not kb.contains("gadget") and not kb.contains("hold to charge"), "nothing situational when nothing applies")
	var full := ControlHints.build_text({"interact": "loot wreck", "carrying": true, "gadgets": true, "ability": "Bulwark", "charge": true}, false)
	var first := full.split("\n")[0]
	check(first.contains("E loot wreck") and first.contains("G drop crate") and first.contains("C Bulwark") and first.contains("F gadget") and first.contains("Q next gadget"), "situational entries lead on their own line: %s" % first)
	check(full.contains("(hold to charge)"), "heavy melee arm adds 'hold to charge'")

	# --- gamepad names
	var pad := ControlHints.build_text({"interact": "pick up", "gadgets": true, "ability": "Bulwark"}, true)
	check(pad.contains("LS move") and pad.contains("RS aim") and pad.contains("LT/RT fire arms"), "pad: sticks and triggers")
	check(pad.contains("A pick up") and pad.contains("B vent") and pad.contains("D-pad down inventory") and pad.contains("Menu pause"), "pad: face buttons, D-pad, Menu")
	check(pad.contains("View Bulwark") and pad.contains("RB gadget") and pad.contains("D-pad right next gadget"), "pad: ability and gadget buttons (C34: RB uses the gadget)")
	# C34 one-job pad layout: map on D-pad up, crate drop on R3, run log on L3.
	var pad_carry := ControlHints.build_text({"carrying": true}, true)
	check(pad_carry.contains("R3 drop crate"), "pad: R3 drops a carried crate")
	check(pad_carry.contains("D-pad up map"), "pad: D-pad up opens the map")
	check(pad_carry.contains("hold L3 log history"), "pad: hold L3 for the run log")
	check(not pad_carry.contains("LB/") and not pad_carry.contains("RB boost"), "pad: LB alone boosts (RB is the gadget)")

	# --- rebinds through Settings show at once
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_T
	Settings.rebind("interact", ev)
	var ev2 := InputEventKey.new()
	ev2.physical_keycode = KEY_UP
	Settings.rebind("move_forward", ev2)
	var rb := ControlHints.build_text({"interact": "loot wreck"}, false)
	check(rb.contains("T loot wreck"), "rebound interact (T) is what the hint names")
	check(rb.contains("Up/A/S/D move"), "rebound movement key replaces WASD: %s" % rb.split("\n")[1].left(30))
	check(ControlHints.build_text({"interact": "loot wreck"}, true).contains("A loot wreck"), "pad label unaffected by a keyboard rebind")
	Settings.reset_binds()

	# --- ring context
	var ring := ControlHints.build_text({}, false, "ring")
	check(not ring.contains("inventory") and not ring.contains("map") and ring.contains("Esc pause (forfeit)"), "ring: no yard-only keys, Esc forfeits")

	# --- live in a raid
	var w: DeployWorld = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	add_child(w)
	await _frames(20)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	w.events.auto_schedule = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	var hint := w.hud.get_node_or_null("ControlsHint") as ControlHints
	check(hint != null, "HUD carries a ControlHints line")
	if hint == null:
		_done()
		return
	hint.force_pad = false
	await _frames(2)
	check(hint.text.contains("M Map") and not hint.text.contains("R vent"), "raid line includes the map key")
	hint.force_pad = true
	await _frames(2)
	check(hint.text.contains("%s Cargo" % ControlHints.key_for("inventory", true)), "pad device switches the line to pad names")
	hint.force_pad = false

	# carrying a crate -> drop key appears
	var crate := LockedCrate.create(1)
	w.add_child(crate)
	crate.global_position = w.player.global_position + Vector3(0, 0, 40)
	w.player.carried_crate = crate
	await _frames(2)
	check(hint.text.contains("G Drop crate"), "carrying a crate shows the drop key")
	w.player.carried_crate = null
	crate.queue_free()
	await _frames(2)
	check(not hint.text.contains("Drop crate"), "drop key gone once you're not carrying")

	# The interact hint names what E would actually do: the same target
	# PlayerRobot._handle_interact / LootInteract.handle pick (Codex P2).
	var pp := w.player.global_position
	await _frames(2)
	check(not hint.text.split("\n")[0].contains("E "), "no interact entry with nothing in reach")
	var wreck: Robot = null
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player and r is Robot:
			wreck = r
			break
	check(wreck != null, "found a bot to stand in as a wreck")
	if wreck != null:
		wreck.add_to_group("wrecks")
		wreck.salvage = [{"id": "ion_laser", "slot": "arm_l"}]
		wreck.global_position = pp + Vector3(1.0, 0, 0)
		w.spawn_part_pickup("ion_laser", pp + Vector3(0, 0, 2.2))
		await _frames(2)
		var it: Dictionary = w.player.interact_target()
		check(String(it.get("kind", "")) == "pickup", "pickup + closer wreck: E takes the pickup (got %s)" % it.get("kind", "none"))
		check(not hint.text.contains("pick up"), "pickup does not repeat in the shortcut strip")
		for pk in get_tree().get_nodes_in_group("pickups"):
			(pk as Node).remove_from_group("pickups")
			(pk as Node).queue_free()
		await _frames(2)
		check(String(w.player.interact_target().get("kind", "")) == "wreck" and not hint.text.contains("loot wreck"), "wreck is actionable without adding to the shortcut strip")
		# A container closer than the wreck: LootInteract wins, so does the hint.
		wreck.global_position = pp + Vector3(3.0, 0, 0)
		var box := LootContainer.create("crate", w.map_id, "outer", 777)
		w.add_child(box)
		box.global_position = pp + Vector3(-1.0, 0, 0)
		await _frames(2)
		it = w.player.interact_target()
		check(String(it.get("kind", "")) == "world" and it.get("node") == box, "closer container: E drives the container (got %s)" % it.get("kind", "none"))
		check(not hint.text.contains("container"), "container action stays out of the shortcut strip")
		box.queue_free()
		wreck.remove_from_group("wrecks")
		wreck.salvage = []
		await _frames(2)

	# windows / map / pause hide it
	w.hud.open_inventory()
	await _frames(2)
	check(hint.text == "", "hidden while the Tab inventory is open")
	w.hud.close_inventory()
	await _frames(2)
	check(hint.text != "", "back after the inventory closes")
	w.minimap.set_full_open(true)
	await _frames(2)
	check(hint.text == "", "hidden under the full map")
	w.minimap.set_full_open(false)
	await _frames(2)
	get_tree().paused = true
	await _frames(2)
	check(hint.text == "", "hidden under the pause menu (tree paused)")
	get_tree().paused = false
	await _frames(2)
	check(hint.text != "", "back after unpausing")
	Settings.set_value("show_hints", false)
	await _frames(1)
	check(not hint.visible, "Settings > Show control hints still hides it")
	Settings.set_value("show_hints", true)
	_done()


func _done() -> void:
	SafeSave.remove_all(Settings.save_path)
	print("== %d/%d checks passed ==" % [checks - failures, checks])
	get_tree().quit(1 if failures > 0 else 0)
