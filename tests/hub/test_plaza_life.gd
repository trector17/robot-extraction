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
	var plaque := _find_interactable(t, "Read the plaque")
	t.check(plaque != null, "statue plaque interactable exists")
	if plaque:
		plaque.trigger()
		t.check(hub.is_panel_open(), "plaque opens lore panel")
		hub.close_panel()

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

	# Talkers
	var talk_count := 0
	for node in t.get_tree().get_nodes_in_group("hub_interactable"):
		var it := node as HubInteractable
		if it == null or not it.prompt.begins_with("Talk to "):
			continue
		talk_count += 1
		it.trigger()
		var lbl: Label = m.get("dialogue_label")
		t.check(hub.is_panel_open() and lbl != null and lbl.text.length() > 5, "%s opens dialogue" % it.prompt)
		var steps := 0
		while hub.is_panel_open() and steps < 8:
			m.call("dialogue_next")
			steps += 1
		t.check(not hub.is_panel_open() and steps >= 2, "%s dialogue pages through and closes (%d)" % [it.prompt, steps])
		await t.frames(1)
	t.check(talk_count >= 4 and talk_count <= 6, "4-6 named talkable NPCs (%d)" % talk_count)
	hub.close_panel()
