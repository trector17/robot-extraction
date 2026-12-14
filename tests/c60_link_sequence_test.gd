extends Node
## C60 (H4): physical drop-in, lift hoist on extract, and the mech bay
## wake-up with the haul cart. Tests and headless runs skip the beats
## (instant path); `LinkSequence.force` plays them here.
## Run headless:  godot --headless --path . res://tests/c60_link_sequence_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const GarageScript := preload("res://scripts/garage/garage.gd")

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


func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout
	await _frames(2)


func _press_key() -> void:
	var ev := InputEventKey.new()
	ev.keycode = KEY_SPACE
	ev.physical_keycode = KEY_SPACE
	ev.pressed = true
	Input.parse_input_event(ev)
	await _frames(1)
	var up := ev.duplicate() as InputEventKey
	up.pressed = false
	Input.parse_input_event(up)
	await _frames(2)


func _world() -> DeployWorld:
	GameState.new_game()
	GameState.deploying_junk = false
	GameState.extracts = 99
	GameState.deploy_map = "rustfield"
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(3)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	if w.events:
		w.events.process_mode = Node.PROCESS_MODE_DISABLED
	if w.raid_clock:
		w.raid_clock.running = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	return w


func _run() -> void:
	print("== C60 link sequence test ==")
	GameState.save_path = "user://c60_link_test_save.json"
	RunEndScreen.hold_in_headless = true

	# 1. Tests / headless: no beat, the bot is ready at once.
	LinkSequence.force = false
	check(not LinkSequence.active(), "headless without force: beats are off (tests stay instant)")
	var w0 := await _world()
	check(w0.get_node_or_null("LinkDropIn") == null, "instant path: no drop-in node")
	check(w0.player.controls_enabled and w0.player.process_mode == Node.PROCESS_MODE_INHERIT, "instant path: controls live at spawn")
	check(LinkSequence.hoist_out(w0) == null, "instant path: hoist_out returns null (old beam-out)")
	w0.queue_free()
	await _frames(3)

	# 2. Drop-in plays: the lift lowers the bot, then hands it over.
	LinkSequence.force = true
	var w := await _world()
	var drop := w.get_node_or_null("LinkDropIn") as LinkSequence
	check(drop != null, "drop-in node added to the world")
	check(drop != null and drop.rig != null and drop.rig.get_node_or_null("LiftRig") == null and drop.rig.name == "LiftRig", "lift rig built")
	check(drop != null and drop.clamps.size() == 2, "rig has two clamp arms")
	check(not w.player.controls_enabled, "no control while hanging from the lift")
	check(not w.hud.visible, "HUD off during the drop")
	check(w.player.global_position.y > w.drop_pos.y + 5.0, "bot starts high above the drop zone (%.1f m)" % (w.player.global_position.y - w.drop_pos.y))
	var y0 := w.player.global_position.y
	await _secs(0.6)
	check(w.player.global_position.y < y0 - 2.0, "bot descends on the cable")
	check(drop.cam != null and drop.cam.current, "drop camera watches the descent")
	await _secs(LinkSequence.num("drop_in", "descend", 1.9) + LinkSequence.num("drop_in", "release", 0.35))
	check(drop.handed_back, "lift lets go after descend + release")
	check(w.player.controls_enabled and w.player.process_mode == Node.PROCESS_MODE_INHERIT, "pilot has the bot after landing")
	check(absf(w.player.global_position.y - w.drop_pos.y) < 1.0, "bot on the ground at the drop zone")
	check(w.hud.visible and w.hud.boot_t > 0.0, "HUD back on and booting")
	check(w.player.camera.current, "player camera current again")
	await _secs(LinkSequence.num("drop_in", "climb", 1.5))
	check(not is_instance_valid(drop) or drop.done, "drop-in finishes after the lift climbs away")

	# 3. A second drop skipped with a key press.
	w.queue_free()
	await _frames(3)
	w = await _world()
	drop = w.get_node_or_null("LinkDropIn") as LinkSequence
	await _frames(3)
	await _press_key()
	check(drop == null or not is_instance_valid(drop) or drop.done, "a key press skips the drop-in")
	check(w.player.controls_enabled and absf(w.player.global_position.y - w.drop_pos.y) < 1.0, "skip: bot on the ground, controls live")

	# 3b. Skipping with a held fire button does not fire: the click is
	#     swallowed until it is released, then fire works again.
	w.queue_free()
	await _frames(3)
	w = await _world()
	drop = w.get_node_or_null("LinkDropIn") as LinkSequence
	await _frames(3)
	w.player.last_fired_slot = ""
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	Input.parse_input_event(click)
	await get_tree().physics_frame
	await _frames(1)
	check(drop == null or not is_instance_valid(drop) or drop.done, "a fire click skips the drop-in")
	for i in 6:
		await get_tree().physics_frame
	check(Input.is_action_pressed("fire_left") and w.player.last_fired_slot == "", "held skip click does not fire the weapon")
	var unclick := click.duplicate() as InputEventMouseButton
	unclick.pressed = false
	Input.parse_input_event(unclick)
	for i in 3:
		await get_tree().physics_frame
	check(w.player.last_fired_slot == "", "releasing the swallowed click does not release-fire either")
	Input.parse_input_event(click)
	for i in 3:
		await get_tree().physics_frame
	check(w.player.last_fired_slot == "weapon_l", "a fresh click after release fires again")
	Input.parse_input_event(unclick)
	await _frames(2)

	# 4. Extract: the lift hoists the bot, then the debrief opens.
	w.player.cargo_scrap = 25
	w.end_run(true)
	await _frames(2)
	var hoist := w.get_node_or_null("LinkHoist") as LinkSequence
	check(hoist != null, "extract starts the hoist")
	check(w.get_node_or_null("RunEndLayer") == null, "debrief waits for the hoist")
	check(hoist != null and hoist.cam != null and hoist.cam.current, "hoist camera watches the lift")
	var gy := w.player.global_position.y
	await _secs(LinkSequence.num("hoist", "descend", 0.6) + LinkSequence.num("hoist", "clamp", 0.25) + 0.6)
	check(w.player.global_position.y > gy + 1.0, "bot hauled into the sky (%.1f m)" % (w.player.global_position.y - gy))
	check(w.get_node_or_null("RunEndLayer") == null, "debrief still waiting mid-hoist")
	await _press_key()
	await _frames(3)
	check(not w.player.visible, "skip: the bot is gone")
	check(w.get_node_or_null("RunEndLayer") != null, "debrief opens once the hoist ends")
	check(bool(LinkSequence.pending_wake.get("extracted", false)) and int(LinkSequence.pending_wake.get("scrap", -1)) == 25, "wake info noted for the mech bay")
	w.queue_free()
	await _frames(3)

	# 5. Mech bay: the pilot wakes and the haul cart rolls in.
	var ids: Array = PartDB.parts.keys().slice(0, 4)
	LinkSequence.pending_wake = {"extracted": true, "parts": ids.map(func(i: String) -> Array: return [i, int(PartDB.get_part(i).get("tier", 1))]), "scrap": 40, "crate": "Locked Crate"}
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(3)
	var wake := g.get_node_or_null("LinkWake") as LinkSequence
	check(wake != null, "garage plays the wake-up")
	check(LinkSequence.pending_wake.is_empty(), "wake info consumed")
	check(wake != null and wake.overlay != null and wake._lids.size() == 2, "eyelid overlay up")
	check(wake != null and wake._sub.text.contains("4 parts") and wake._sub.text.contains("40 Scrap"), "wake line names the haul: %s" % (wake._sub.text if wake else ""))
	var cart := g.find_child("HaulCart", true, false) as Node3D
	check(cart != null, "haul cart added to the bay")
	var crates := 0
	if cart:
		for n in cart.find_children("*", "MeshInstance3D", true, false):
			if n.has_meta("part_id"):
				crates += 1
	check(crates == 4, "one parts crate per hauled part (%d)" % crates)
	check(cart != null and cart.find_child("HaulCrate", true, false) != null, "carried locked crate rides on top")
	var park: Vector3 = cart.get_meta("park") if cart else Vector3.ZERO
	check(cart != null and cart.position.x > park.x + 3.0, "cart starts off to the side")
	await _press_key()
	check(cart != null and cart.position.distance_to(park) < 0.01, "skip: cart parked by the turntable")
	check(not is_instance_valid(wake) or wake.done, "skip ends the wake overlay")
	g.queue_free()
	await _frames(2)

	# 6. Severed: wake-up without a cart; nothing pending = nothing plays.
	LinkSequence.pending_wake = {"extracted": false, "parts": [], "scrap": 0, "crate": ""}
	g = GarageScript.new()
	add_child(g)
	await _frames(3)
	wake = g.get_node_or_null("LinkWake") as LinkSequence
	check(wake != null and wake._title.text == "LINK SEVERED", "severed run: LINK SEVERED wake-up")
	check(g.find_child("HaulCart", true, false) == null, "severed run: no haul cart")
	g.queue_free()
	await _frames(2)
	g = GarageScript.new()
	add_child(g)
	await _frames(3)
	check(g.get_node_or_null("LinkWake") == null, "plain garage entry (from the hub): no wake-up")
	g.queue_free()

	LinkSequence.force = false
	RunEndScreen.hold_in_headless = false
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
