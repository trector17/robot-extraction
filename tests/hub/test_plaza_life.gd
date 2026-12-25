extends RefCounted
## Tests for the plaza_life hub module: crowd, statue, creator, mirror, talkers.


static func _find_interactable(t: Node, prefix: String) -> HubInteractable:
	for n in t.get_tree().get_nodes_in_group("hub_interactable"):
		var it := n as HubInteractable
		if it and it.prompt.begins_with(prefix):
			return it
	return null


static func run(t: Node, hub: Hub) -> void:
	var m: Node3D = hub.module("plaza_life")
	t.check(m != null, "plaza_life module loaded")
	if m == null:
		return
	t.check(not hub.is_panel_open(), "creator does not auto-open for a created pilot")

	# Crowd
	var crowd: PlazaCrowd = m.get("crowd")
	var n := crowd.npc_count()
	t.check(n >= 30 and n <= 40, "crowd size in range (%d)" % n)
	var wp_ok := true
	for wp in PlazaCrowd.WAYPOINTS:
		if crowd.blocked(wp, 0.0):
			wp_ok = false
			print("    blocked waypoint ", wp)
	t.check(wp_ok, "all crowd waypoints are clear of obstacles")
	var start: Array[Vector3] = []
	for w in crowd.walkers:
		start.append(w.node.position)
	await t.frames(180)
	var moved := 0
	for i in crowd.walkers.size():
		if crowd.walkers[i].node.position.distance_to(start[i]) > 0.5:
			moved += 1
	t.check(moved >= crowd.walkers.size() / 2, "most walkers moved (%d/%d)" % [moved, crowd.walkers.size()])
	var base_rect: Rect2 = Hub.ZONES["base"]
	var inside := 0
	var on_statue := 0
	for node in crowd.npc_nodes():
		var p := node.global_position
		if base_rect.grow(0.3).has_point(Vector2(p.x, p.z)):
			inside += 1
		if Vector2(p.x - PlazaDecor.STATUE_POS.x, p.z - PlazaDecor.STATUE_POS.z).length() < 2.6:
			on_statue += 1
	t.check(inside == 0, "no NPC inside the Base")
	t.check(on_statue == 0, "no NPC walks through the statue")

	# Statue + decor
	var statue: Node3D = m.get("statue")
	t.check(statue != null and statue.get_child_count() >= 4, "legendary robot statue built")
	var decor: PlazaDecor = m.get("decor")
	t.check(decor.drones.size() >= 3 and decor.vents.size() >= 3, "drones and steam vents exist")
	var ticker_before := decor.ticker.text
	var ad_before := decor.ad_index
	decor.show_ad(ad_before + 1)
	t.check(decor.ad_index != ad_before and decor.billboard_title.text != "", "billboard cycles ads")
	await t.frames(30)
	t.check(decor.ticker.text != ticker_before, "news ticker scrolls")
	await _test_props(t, hub, m, decor)

	# Callsign validation
	t.check(PlazaPilotCreator.callsign_error("ab") != "", "2-char callsign rejected")
	t.check(PlazaPilotCreator.callsign_error("abcdefghijklmnopq") != "", "17-char callsign rejected")
	t.check(PlazaPilotCreator.callsign_error("Bad$Name") != "", "symbols rejected")
	t.check(PlazaPilotCreator.callsign_error("  Ace-7  ") == "", "valid callsign accepted")

	# Creator
	var saved: Dictionary = HubState.profile.duplicate()
	HubState.profile["created"] = false
	var c: PlazaPilotCreator = m.call("open_creator", "Welcome test")
	t.check(hub.is_panel_open() and c != null, "creator opens")
	t.check(c.viewport != null and c.viewport.own_world_3d, "creator has its own 3D preview world")
	t.check(c.model_holder.get_child_count() >= 1, "preview pilot built")
	c.callsign_edit.text = "x"
	t.check(not c.confirm() and c.error_label.text != "", "confirm refuses a bad callsign")
	t.check(not bool(HubState.profile.get("created", false)), "bad callsign does not save")
	var j0 := int(c.draft["jacket"])
	c.cycle("jacket", 1)
	t.check(int(c.draft["jacket"]) != j0, "jacket cycler changes the draft")
	c.cycle("headset", -1)
	c.randomize_look()
	var want := c.draft.duplicate()
	c.callsign_edit.text = "Tester"
	t.check(c.confirm(), "confirm accepts a good callsign")
	await t.frames(2)
	t.check(String(HubState.profile["callsign"]) == "Tester" and bool(HubState.profile["created"]), "confirm saves callsign and created")
	t.check(int(HubState.profile["jacket"]) == int(want["jacket"]) and int(HubState.profile["headset"]) == int(want["headset"]), "confirm saves the look")
	t.check(not hub.is_panel_open(), "creator closes after confirm")
	HubState.set_profile(saved)

	# Mirror
	var mirror := _find_interactable(t, "Change your look")
	t.check(mirror != null and hub.zone_at(mirror.global_position) == "base", "mirror is inside the Base")
	if mirror:
		mirror.trigger()
		t.check(hub.is_panel_open() and m.get("creator") != null, "mirror opens the creator")
		hub.close_panel()
		await t.frames(1)

	await _test_talk(t, hub, m)
	await _test_ambient(t, hub, m)


static func _end(t: Node, hub: Hub) -> void:
	hub.end_focus(0.0)
	await t.frames(2)


# ------------------------------------------------------------------ props
static func _test_props(t: Node, hub: Hub, m: Node3D, decor: PlazaDecor) -> void:
	var props: PlazaProps = m.get("props")
	t.check(props != null, "plaza props built")
	if props == null:
		return
	props.debug_fast = true
	# Plaque: in-world, the lore is engraved on the bronze.
	var plaque := _find_interactable(t, "Read the plaque")
	t.check(plaque != null, "statue plaque interactable exists")
	if plaque:
		plaque.trigger()
		await t.frames(2)
		t.check(hub.is_focused() and hub.focus_owner == props and not hub.is_panel_open(), "plaque focuses the camera on the bronze (no panel)")
		t.check(decor.plaque_lore != null and decor.plaque_lore.is_visible_in_tree() and decor.plaque_lore.text.contains("Varga"), "plaque lore is a Label3D engraved on the plaque")
		var to_plaque := decor.plaque_center - hub.focus_cam.global_position
		t.check(to_plaque.length() < 3.0 and (-hub.focus_cam.global_transform.basis.z).dot(to_plaque.normalized()) > 0.9, "focus camera looks at the plaque up close")
		await _end(t, hub)
		t.check(not hub.is_focused() and props.mode == "", "Esc steps back from the plaque")

	# Vending machine
	var vend := _find_interactable(t, "Use the vending machine")
	t.check(vend != null, "vending machine interactable exists")
	HubState.credits = 100
	vend.trigger()
	await t.frames(2)
	t.check(hub.focus_owner == props and props.mode == "vending" and not hub.is_panel_open(), "vending machine focuses in-world")
	t.check(props.vend_buttons.size() == 3, "vending machine has 3 clickable drink buttons")
	props.vend_buttons[1].click()
	t.check(HubState.credits == 100 - PlazaProps.VEND_PRICE, "drink button charges %d Credits" % PlazaProps.VEND_PRICE)
	t.check(props.tray_cans.size() == 1 and props.cans_dropped == 1, "a can drops into the tray")
	var hidden := 0
	for sc in props.shelf_cans[1]:
		if not (sc as Node3D).visible:
			hidden += 1
	t.check(hidden == 1, "the dropped can leaves a gap on its shelf")
	var can := props.tray_cans[0]
	t.check(can.position.y < 0.5, "can lies in the tray at the bottom")
	var can_click: HubClickable = null
	for c in can.get_children():
		if c is HubClickable:
			can_click = c
	t.check(can_click != null, "can in the tray is clickable")
	if can_click:
		can_click.click()
	t.check(props.tray_cans.is_empty() and int(HubState.stats.get("vending_cans", 0)) >= 1, "clicking the can takes it")
	HubState.credits = 1
	t.check(not props.buy(0) and HubState.credits == 1 and props.tray_cans.is_empty(), "vending refuses without enough Credits")
	HubState.credits = 100
	props.buy(2)
	await _end(t, hub)
	t.check(props.tray_cans.is_empty() and props.mode == "", "leaving the machine pockets the can in the tray")

	# Benches
	t.check(decor.benches.size() >= 2, "plaza has benches (%d)" % decor.benches.size())
	var bench_it := _find_interactable(t, "Sit on the bench")
	t.check(bench_it != null, "bench sit interactable exists")
	if bench_it:
		bench_it.trigger()
		await t.frames(3)
		t.check(props.is_sitting() and hub.focus_owner == props, "E on a bench sits the pilot down")
		t.check(hub.pilot.model_root.visible and hub.pilot.model_root.position.y < -0.1, "pilot model is lowered onto the seat")
		var leg := hub.pilot.model_parts.get("leg_l") as Node3D
		t.check(leg != null and leg.rotation.x > 0.8, "pilot's legs bend into a sitting pose")
		props._orbit_t = 7.0
		props._orbiting = true
		var cam0 := hub.focus_cam.global_position
		await t.frames(20)
		t.check(hub.focus_cam.global_position.distance_to(cam0) > 0.05, "camera slowly orbits the plaza while sitting")
		props.stand()
		await t.frames(50)
		t.check(not props.is_sitting() and not hub.is_focused() and hub.pilot.controls_enabled, "standing up returns control")
		t.check(hub.pilot.model_root.position.length() < 0.01, "pilot model pose restored after standing")


# ------------------------------------------------------------------- talk
static func _drive_to_choices(t: Node, talk: PlazaTalk) -> int:
	var steps := 0
	while talk.state == "lines" and steps < 12:
		talk.advance()
		steps += 1
	return steps


static func _test_talk(t: Node, hub: Hub, m: Node3D) -> void:
	var talk: PlazaTalk = m.get("talk")
	t.check(talk != null, "talk controller exists")
	if talk == null:
		return
	talk.debug_fast = true
	HubState.flags["plaza_met"] = {}
	HubState.profile["callsign"] = "Tester"
	var it := _find_interactable(t, "Talk to Old Sprocket")
	t.check(it != null, "Old Sprocket is talkable")
	it.trigger()
	await t.frames(2)
	t.check(talk.is_talking() and hub.is_focused() and hub.focus_owner == talk, "talking pans the camera to the conversation")
	t.check(not hub.is_panel_open(), "no dialogue window opens")
	t.check(hub.pilot.model_root.visible, "pilot is visible in the two-shot")
	var npc := talk.active["node"] as Node3D
	var cam := hub.focus_cam.global_transform
	var fwd := -cam.basis.z
	var to_npc := (npc.global_position + Vector3(0, 1.4, 0) - cam.origin).normalized()
	var to_pilot := (hub.pilot.global_position + Vector3(0, 1.4, 0) - cam.origin).normalized()
	t.check(fwd.dot(to_npc) > 0.8 and fwd.dot(to_pilot) > 0.6, "two-shot frames both the NPC and the pilot")
	var dist := Vector2(npc.global_position.x - hub.pilot.global_position.x, npc.global_position.z - hub.pilot.global_position.z).length()
	t.check(dist > 1.2 and dist < 2.3, "pilot stands at talking distance (%.2f)" % dist)
	var bubble := npc.get_node_or_null("SpeechBubble") as Label3D
	t.check(bubble != null and bubble.text.begins_with(talk.current_line().substr(0, 10)) and bubble.text.length() > 10, "NPC speaks in a speech bubble")
	var first_line := talk.current_line()
	# Typewriter: without debug_fast the first advance completes the line.
	talk.debug_fast = false
	talk._show_line()
	t.check(talk.is_typing(), "lines type out")
	talk.advance()
	t.check(not talk.is_typing() and talk.current_line() == first_line, "advance finishes a typing line first")
	talk.debug_fast = true
	_drive_to_choices(t, talk)
	t.check(talk.state == "choose", "lines advance to the reply choices")
	t.check(talk.option_nodes.size() >= 2 and talk.option_nodes.size() <= 3, "2-3 reply options appear (%d)" % talk.option_nodes.size())
	var labels: Array[String] = []
	for o in talk.options:
		labels.append(String(o[0]))
	t.check(labels.has("Any tips?") and labels.has("Bye"), "replies include 'Any tips?' and 'Bye' (%s)" % ", ".join(labels))
	var opt_ok := true
	for c in talk.option_nodes:
		if not (c is HubClickable) or not c.is_visible_in_tree():
			opt_ok = false
	t.check(opt_ok, "replies are clickable world objects")
	var tips_idx := labels.find("Any tips?")
	talk.option_nodes[tips_idx].click()
	await t.frames(2)
	t.check(talk.state == "lines" and talk.current_line() == String(PlazaDialogue.node("Old Sprocket", "tips")["lines"][0]), "clicking a reply branches to its answer")
	var pb := hub.pilot.get_node_or_null("SpeechBubble") as Label3D
	t.check(pb != null and pb.text == "Any tips?", "pilot says the chosen reply")
	_drive_to_choices(t, talk)
	t.check(talk.state == "choose", "branch ends with new replies")
	# Esc ends the talk and restores the camera.
	hub.end_focus()
	t.check(not talk.is_talking(), "Esc ends the conversation")
	await t.frames(50)
	t.check(not hub.is_focused() and hub.pilot.camera.current and hub.pilot.controls_enabled, "camera returns to the pilot after the talk")
	var tagged := 0
	for tk in m.get("talkers"):
		for l in (tk["node"] as Node3D).find_children("*", "Label3D", true, false):
			if l.name != "SpeechBubble":
				tagged += 1
	t.check(tagged == 0, "no name floats over the plaza folk (%d labels)" % tagged)

	# Second visit: greets by callsign and remembers the record.
	t.check(PlazaDialogue.visits("Old Sprocket") == 1, "visit is remembered")
	HubState.stats["arena_fights"] = 3
	HubState.stats["arena_wins"] = 2
	t.check(m.call("talk_to", "Old Sprocket"), "talk again")
	await t.frames(2)
	t.check(talk.current_line().contains("Tester"), "second visit greets by callsign (%s)" % talk.current_line())
	t.check(talk.lines.size() >= 2 and talk.lines[1].contains("3 fights"), "second visit references the arena record")
	_drive_to_choices(t, talk)
	var bye := -1
	for i in talk.options.size():
		if String(talk.options[i][1]) == "bye":
			bye = i
	talk.choose(bye)
	t.check(talk.state == "lines" and talk.ending, "'Bye' plays a farewell line")
	_drive_to_choices(t, talk)
	t.check(not talk.is_talking(), "farewell ends the conversation")
	await t.frames(50)
	t.check(not hub.is_focused(), "camera back after farewell")

	# Every named NPC has a working tree.
	var talk_count := 0
	for node in t.get_tree().get_nodes_in_group("hub_interactable"):
		var ti := node as HubInteractable
		if ti == null or not ti.prompt.begins_with("Talk to "):
			continue
		talk_count += 1
		ti.trigger()
		await t.frames(1)
		var ok := talk.is_talking() and talk.lines.size() >= 1
		_drive_to_choices(t, talk)
		ok = ok and talk.state == "choose" and talk.options.size() >= 2
		# Take the first non-bye branch, then leave.
		var branched := false
		for i in talk.options.size():
			var g := String(talk.options[i][1])
			if g != "bye":
				talk.choose(i)
				branched = talk.state == "lines" and talk.current_line() != ""
				break
		t.check(ok and branched, "%s: conversation opens, offers replies and branches" % ti.prompt)
		hub.end_focus(0.0)
		await t.frames(2)
	t.check(talk_count >= 4 and talk_count <= 6, "4-6 named talkable NPCs (%d)" % talk_count)
	t.check(not hub.is_focused() and not talk.is_talking(), "all talks closed")


# ---------------------------------------------------------------- ambient
static func _test_ambient(t: Node, hub: Hub, m: Node3D) -> void:
	var amb: PlazaAmbient = m.get("ambient")
	var crowd: PlazaCrowd = m.get("crowd")
	t.check(amb != null, "ambient life exists")
	if amb == null:
		return
	var w: PlazaCrowd.Walker = crowd.walkers[0]
	var home := hub.pilot.global_position
	hub.pilot.global_position = w.node.global_position + Vector3(1.2, 0.1, 0)
	await t.frames(2)
	var said_before := amb.lines_said
	var who := amb.proximity_check(true)
	t.check(who != null and amb.lines_said > said_before, "a crowd member near the pilot says something")
	if who:
		var b := who.get_node_or_null("SpeechBubble") as Label3D
		t.check(b != null and b.text != "", "passer-by line shows as a speech bubble")
	t.check(amb.group_line(0) != null, "chat groups trade speech bubbles")
	t.check(amb.shout() != null and amb.shouts >= 1, "news vendor shouts a headline")
	var carriers := 0
	for wk in crowd.walkers:
		if wk.carry != "":
			carriers += 1
	t.check(carriers >= 3, "some walkers carry ramen bowls or chip cups (%d)" % carriers)
	# Bumping into someone: they step aside and say so. Ambient chatter runs
	# while the test waits, so a given walker may have just spoken and be on
	# its speech cooldown (the bump is then ignored by design). Bump a walker
	# that is free to speak, then check the cooldown with a second bump.
	var bumpee: Node3D = null
	for wk in crowd.walkers:
		if amb._can_speak(wk.node):
			bumpee = wk.node
			break
	t.check(bumpee != null, "some walker is free to react to a bump")
	if bumpee:
		var lines0 := amb.lines_said
		crowd.bumped.emit(bumpee)
		t.check(amb.lines_said == lines0 + 1, "walking into someone gets a reaction")
		crowd.bumped.emit(bumpee)
		t.check(amb.lines_said == lines0 + 1, "bumping the same walker again right away stays quiet")
	# Scrap pigeons scatter when you run through them.
	t.check(amb.birds.size() >= 12, "ground drones (scrap pigeons) exist (%d)" % amb.birds.size())
	amb.scatter(PlazaAmbient.FLOCK_HOMES[0])
	t.check(amb.birds_flying() >= PlazaAmbient.BIRDS_PER_FLOCK, "pigeons scatter into the air")
	var y0 := 0.0
	await t.frames(20)
	for b in amb.birds:
		if b.state == 1:
			y0 = maxf(y0, b.node.position.y)
	t.check(y0 > 0.5, "scattered pigeons fly up (%.2f)" % y0)
	hub.pilot.global_position = home
	await t.frames(2)
