extends Node
## C25: first-time tips and the Field Manual.
##   - seen flags: mark once, save/load through the raid save, reset on a new pilot
##   - a real Rustfield run: the raid clock tip shows first, then the gadget belt;
##     heat, chassis hold, locked crate, dig site and Red Yard gate tips trigger
##     on their conditions; a seen tip never comes back in the next run
##   - pause menu: Field Manual page opens, answers crate tools / Fame / Red Yard,
##     Esc goes back, "Show tips again" clears the flags
##   - hub: the PA / venue lines speak once, as toasts (no popup panel)
## Run: godot --headless --path . res://tests/field_tips_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const HubScript := preload("res://scripts/hub/hub.gd")

var failures := 0
var checks := 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	print("== C25 field tips test ==")
	GameState.save_path = "user://field_tips_test_game.json"
	HubState.save_path = "user://field_tips_test_hub.json"
	LootVault.save_path = "user://field_tips_test_vault.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()

	# ---- seen flags
	check(FieldTips.seen.is_empty(), "a new pilot has seen no tips")
	check(FieldTips.mark("heat") and not FieldTips.mark("heat"), "mark() is true only the first time")
	GameState.save_game()
	FieldTips.reset()
	GameState.load_game()
	check(FieldTips.is_seen("heat"), "seen flags survive save and load (GameState tips_seen)")
	GameState.new_game()
	check(not FieldTips.is_seen("heat"), "Reset save / new pilot shows the tips again")
	FieldTips.load_from(null)
	check(FieldTips.seen.is_empty(), "an old save without tips_seen loads with every tip unseen")

	await _run_tips()
	await _manual()
	await _hub()

	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _world() -> DeployWorld:
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	var w: DeployWorld = DeployWorldScript.new()
	w.set_meta("seed", 2525)
	add_child(w)
	await frames(10)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	w.events.auto_schedule = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.hud.boot_t = 0.0
	return w


func _wait_tip(t: FieldTips, id: String, max_frames: int = 400) -> bool:
	for i in max_frames:
		if t.showing == id:
			return true
		if t.showing != "":
			FieldTips.mark(t.showing)   # skip the card on screen (as if read)
			t._hide()
		t._gap_t = minf(t._gap_t, 0.0)
		t._poll_t = 0.0
		await get_tree().process_frame
	print("  (waiting for ", id, ")", " showing=", t.showing, " q=", t._queue, " show_t=", t._show_t, " gap=", t._gap_t, " can=", t._can_show(), " boot=", t.hud.boot_t, " paused=", get_tree().paused)
	return false


func _run_tips() -> void:
	var w := await _world()
	var t: FieldTips = w.hud.get_node_or_null("FieldTips")
	check(t != null, "the HUD carries a FieldTips node")
	if t == null:
		w.queue_free()
		return
	check(await _wait_tip(t, "raid_clock"), "raid clock tip shows first in a Rustfield run")
	check(t.card_visible(), "tip card is on screen")
	check(t._title.text == "RAID CLOCK" and t._body.text.contains("0:00") and t._body.text.contains("Red Yard lift"), "raid clock card gives the deadline and fallback exit")
	check(t._card.mouse_filter == Control.MOUSE_FILTER_IGNORE, "tip card never eats clicks")
	# Covered by Tab: the card's clock freezes and it is not yet "seen".
	check(not FieldTips.is_seen("raid_clock"), "a tip that just appeared is not marked seen yet")
	var show_left := t._show_t
	check(w.hud.open_inventory() and w.hud.modal_open(), "Tab inventory opens over the tip")
	t._process(FieldTips.SHOW_SECONDS + 5.0)
	check(t.showing == "raid_clock" and is_equal_approx(t._show_t, show_left), "tip timer is paused while the inventory covers it")
	check(not FieldTips.is_seen("raid_clock"), "a covered tip is not marked seen")
	w.hud.close_inventory()
	await frames(1)
	t._process(FieldTips.MIN_SEEN + 0.1)
	check(t.showing == "raid_clock" and FieldTips.is_seen("raid_clock"), "after %.0f s uncovered the tip is marked seen and still on screen" % FieldTips.MIN_SEEN)
	t._process(FieldTips.SHOW_SECONDS)
	await get_tree().create_timer(0.5).timeout
	check(not t.card_visible(), "raid clock tip fades away after its reading window")
	check(await _wait_tip(t, "gadgets"), "gadget belt tip follows (starter belt)")
	check(not t._due("heat", w.player, w), "no heat tip while cool")
	w.player.heat = 70.0
	check(t._due("heat", w.player, w), "heat tip due at 70 heat")
	check(await _wait_tip(t, "heat"), "heat tip shows")
	w.player.heat = 0.0
	# Chassis in the cargo bag -> hold tip
	var chassis_id := ""
	for id in PartDB.parts:
		if String(PartDB.parts[id].get("slot", "")) == "chassis" and Holds.is_container_id(String(id)):
			chassis_id = String(id)
			break
	check(chassis_id != "" and not t._due("hold", w.player, w), "no hold tip with an empty bag")
	if chassis_id != "":
		w.player.cargo_parts.append(chassis_id)
		check(t._due("hold", w.player, w), "hold tip due with a chassis in the bag")
		check(await _wait_tip(t, "hold"), "chassis hold tip shows")
	# Proximity tips (gate first: a teleport into the Red Yard would leave the Outer Yard)
	var gate: Node3D = w.red_gates[0] if not w.red_gates.is_empty() else null
	check(gate != null, "Rustfield has Red Yard gates")
	if gate:
		w.player.global_position = gate.global_position + Vector3(0, 0.3, 6.0)
		await frames(3)
		check(t._due("red_gate", w.player, w), "Red Yard gate tip due at the gate mouth")
		check(await _wait_tip(t, "red_gate"), "Red Yard gate tip shows")
		check(t._body.text.contains("One-way"), "gate tip states the one-way rule")
	var min_z: float = (w.red_gates[0].wall_z + 3.0) if not w.red_gates.is_empty() else -INF
	var crate := _nearest(LockedCrate.GROUP, w.player.global_position, min_z)
	if crate == null:  # this seed has no Outer Yard crate: drop one by the player
		crate = LockedCrate.create(1)
		w.add_child(crate)
		crate.global_position = w.player.global_position + Vector3(20, 0, 20)
	check(crate != null, "an Outer Yard locked crate")
	if crate:
		w.player.global_position = crate.global_position + Vector3(2.0, 0.3, 0)
		await frames(3)
		check(t._due("crate", w.player, w), "locked crate tip due next to a crate")
		check(await _wait_tip(t, "crate"), "locked crate tip shows")
		check(t._body.text.contains("Pilot Bay crate counter"), "crate tip says where crates get cracked")
	var site := _nearest(DigSite.GROUP, w.player.global_position, min_z)
	if site:
		w.player.global_position = site.global_position + Vector3(2.0, 0.3, 0)
		await frames(3)
		check(t._due("dig", w.player, w), "dig tip due next to a dig site")
		check(await _wait_tip(t, "dig"), "dig site tip shows")
	var shown_before := t.shown.size()
	w.queue_free()
	await frames(3)
	# A second run: already-seen tips stay quiet.
	var w2 := await _world()
	var t2: FieldTips = w2.hud.get_node_or_null("FieldTips")
	for i in 30:
		t2._gap_t = 0.0
		await get_tree().process_frame
	check(t2 != null and not t2.shown.has("raid_clock") and not t2.shown.has("gadgets"), "a seen tip never shows again (2nd run)")
	check(shown_before >= 7, "7+ tips met in one scripted run (got %d)" % shown_before)
	w2.queue_free()
	await frames(3)


## Nearest node of `group`, south of `min_z` (keeps the test in the Outer Yard).
func _nearest(group: String, from: Vector3, min_z: float = -INF) -> Node3D:
	var best: Node3D = null
	var bd := INF
	for n in get_tree().get_nodes_in_group(group):
		if n is Node3D and (n as Node3D).is_inside_tree() and (n as Node3D).global_position.z > min_z:
			var d := (n as Node3D).global_position.distance_to(from)
			if d < bd:
				bd = d
				best = n
	return best


func _manual() -> void:
	PauseMenu.open()
	await frames(2)
	PauseMenu.show_manual("crate tools")
	var m: FieldManual = PauseMenu.manual_page
	check(m.visible and not PauseMenu.main_page.visible, "Field Manual page opens from the pause menu")
	check(m.answer_text().contains("Quartermaster") and m.answer_text().contains("Cipher Core"), "crate tools answer: Quartermaster + Cipher Core crafting")
	PauseMenu.show_manual("Fame")
	check(m.answer_text().contains("never a currency"), "Fame answer: a rank, never spent")
	for q in ["open a locked crate", "keys", "heat", "holds", "digging", "raid clock", "Red Yard rule", "Recall Tag", "jury-rig", "Credits"]:
		check(FieldManual.find(q) >= 0, "Field Manual answers '%s'" % q)
	PauseMenu.show_manual("Which map")
	check(m.answer_text().contains("entry fee") and m.answer_text().contains("120 Cr") and m.answer_text().contains("rating"), "map answer: rating vs recommended + Smelter Row entry fee (C42)")
	PauseMenu.show_manual("Red Yard rule")
	check(m.answer_text().contains("Jackpot"), "Red Yard answer mentions Jackpot wrecks (C33)")
	PauseMenu.show_manual("first")
	check(m.answer_text().contains("half XP"), "Junkyard bot answer: half XP (C41)")
	PauseMenu.show_manual("heat")
	check(m.answer_text().contains("Smelter Row"), "heat answer covers Smelter Row slag heat (C42)")
	PauseMenu.show_manual("open a locked crate")
	check(m.answer_text().contains("crate counter"), "crate answer names the Pilot Bay crate counter")
	var ev := InputEventAction.new()
	ev.action = "release_mouse"
	ev.pressed = true
	PauseMenu._input(ev)
	check(PauseMenu.main_page.visible and not m.visible and PauseMenu.is_open, "Esc from the manual goes back to the pause menu")
	FieldTips.mark("heat")
	m.reset_tips()
	check(FieldTips.seen.is_empty(), "'Show first-time tips again' clears the flags")
	PauseMenu.close()
	await frames(2)


func _hub() -> void:
	FieldTips.reset()
	HubState.profile["created"] = true
	LootVault.add_crate(2)
	GameState.extracts = 1
	var hub: Hub = HubScript.new()
	add_child(hub)
	await frames(10)
	var ht: Node = hub.module("hub_tips")
	check(ht != null, "hub loads the hub_tips module")
	if ht == null:
		hub.queue_free()
		return
	var toasts_before := hub.toast_box.get_child_count()
	var text := String(ht.call("say", "hub_crates"))
	check(text.contains("1 locked crate") and text.contains("north wall"), "PA tells a pilot with a vault crate about the crate counter")
	check(hub.toast_box.get_child_count() == toasts_before + 1, "the line arrives as a toast (no popup)")
	check(not hub.is_panel_open(), "no panel opened")
	check(FieldTips.is_seen("hub_crates"), "hub line marked seen")
	check(not bool(ht.call("_due", "hub_vendors", "plaza")) and bool(ht.call("_due", "hub_vendors", "vendors")), "Vendor Row line waits for Vendor Row")
	# The poller speaks the next due line (sell) once the gap passes.
	ht.set("_gap_t", 0.0)
	ht.set("_poll_t", 0.0)
	await frames(3)
	check((ht.get("said") as Array).has("hub_sell"), "after an extract the PA points at Gearhead's")
	hub.queue_free()
	await frames(3)
