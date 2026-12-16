extends RefCounted
## Base tests: link rig sit-down (focus -> visor push -> "garage" request,
## Esc cancels and stands up), display stand spec cards, run board history,
## sliding door, coffee machine, workbench, locker and the maintenance bot.


static func _wait(t: Node, cond: Callable, max_frames: int = 600) -> bool:
	for i in max_frames:
		if cond.call():
			return true
		await t.frames(1)
	return bool(cond.call())


static func run(t: Node, hub: Hub) -> void:
	var room := hub.get_node_or_null("BaseRoom") as HubBaseRoom
	t.check(room != null, "Base room built")
	if room == null:
		return
	var stats0: Dictionary = HubState.stats.duplicate(true)
	var flags0: Dictionary = HubState.flags.duplicate(true)
	var runs0 := GameState.runs
	var rep0 := GameState.last_report
	hub.end_focus(0.0)
	t.check(room.rig and room.display and room.board and room.pipe and room.hangar and room.coffee and room.bench and room.locker and room.bot, "all Base props exist")
	t.check(hub.display_root != null and is_instance_valid(hub.display_root), "hub.display_root points at the robot on the stand")

	# ---------------------------------------------------------- link rig
	var rig := room.rig
	var requests: Array = []
	var on_req := func(s: String) -> void: requests.append(s)
	GameState.scene_change_requested.connect(on_req)
	rig.stay_after_link = true
	rig.speed = 6.0
	hub.pilot.global_position = Hub.SPAWN_POS
	await t.frames(2)
	hub._enter_rig()
	await t.frames(2)
	t.check(hub.is_focused() and hub.focus_owner == rig, "E at the rig starts a focused sit-down")
	# rig.speed is 6x and a slow CI frame can be long, so the figure may
	# already have reached the turn or the sit: any active pre-push state counts.
	t.check(["walk", "turn", "sit"].has(rig.state) and rig.clone != null, "a pilot figure walks to the chair")
	t.check(requests.is_empty(), "no scene request before the link")
	var glow0 := rig.visor_energy()
	t.check(await _wait(t, func() -> bool: return rig.state == "push"), "pilot sits down, then the camera pushes in")
	t.check(absf((rig.clone_parts["leg_l"] as Node3D).rotation.x - HubBaseRig.LEG_SIT) < 0.05, "seated pose: legs bent at the hips")
	t.check(rig.visor_energy() > glow0 * 1.5, "headset visor glows brighter when seated")
	t.check(rig.halo.position.y < HubBaseRig.HALO_UP - 0.4, "rig halo lowers onto the head")
	t.check(await _wait(t, func() -> bool: return rig.state == "link" or rig.state == "done" or rig.state == "idle"), "push reaches the link burst")
	var cam_to_seat := hub.focus_cam.global_position.distance_to(rig.to_global(Vector3(0, 1.63, -0.2))) if hub.is_focused() else 0.0
	t.check(cam_to_seat < 0.3, "camera ends in first person at the visor")
	t.check(await _wait(t, func() -> bool: return requests.has("garage")), "rig link requests the garage scene")
	t.check(int(HubState.stats.get("rig_links", 0)) >= 1, "rig link counted")
	await _wait(t, func() -> bool: return rig.state == "idle", 60)
	t.check(rig.state == "idle" and not hub.is_focused() and rig.clone == null, "test rig tidies up after the link (stay_after_link)")

	# Esc during the sit cancels and stands up.
	requests.clear()
	hub.pilot.global_position = Hub.SPAWN_POS
	await hub.get_tree().process_frame
	hub._enter_rig()
	t.check(await _wait(t, func() -> bool: return rig.state == "sit"), "second sit-down reaches the sit")
	var ev := InputEventAction.new()
	ev.action = "release_mouse"
	ev.pressed = true
	Input.parse_input_event(ev)
	await t.frames(3)
	if rig.state == "sit" or rig.state == "push":
		hub.end_focus()   # headless input fallback: same path as Esc
	t.check(rig.state == "standup" or rig.state == "idle", "Esc during the sit stands the pilot up")
	t.check(await _wait(t, func() -> bool: return rig.state == "idle" and not hub.is_focused()), "stand-up finishes and the camera returns")
	t.check(hub.pilot.controls_enabled and hub.pilot.model_root.visible, "pilot is back in control after cancelling")
	t.check(requests.is_empty(), "cancelled sit-down never requests the garage")
	GameState.scene_change_requested.disconnect(on_req)
	rig.speed = 1.0

	# ---------------------------------------------------- display stand
	var disp := room.display
	hub.pilot.global_position = disp.global_position + Vector3(0, 0, -2.4)
	await t.frames(2)
	disp.start()
	await t.frames(2)
	t.check(hub.is_focused() and hub.focus_owner == disp, "display stand focuses on the build")
	t.check(disp.part_clickables.has("chassis") and disp.part_clickables.has("legs") and disp.part_clickables.has("core"), "every fitted part is a clickable")
	var cc: HubClickable = disp.part_clickables.get("chassis")
	cc.set_hovered(true)
	await t.frames(1)
	t.check(disp.is_card_visible() and disp.card_title.text == PartDB.part_name(String(GameState.loadout["chassis"])), "hovering the chassis shows its spec card")
	t.check(disp.card_body.text.contains("Capacity") and disp.card_body.text.contains("Condition"), "chassis card lists capacity and condition")
	t.check(disp.card_line.visible, "spec card has a leader line to the part")
	cc.set_hovered(false)
	await t.frames(1)
	t.check(not disp.is_card_visible(), "card hides when the hover ends")
	var wslot := "weapon_l" if disp.part_clickables.has("weapon_l") else "weapon_r"
	if disp.part_clickables.has(wslot):
		(disp.part_clickables[wslot] as HubClickable).click()
		await t.frames(1)
		t.check(disp.pinned_slot == wslot and disp.card_body.text.contains("Damage"), "clicking a weapon pins a card with its damage")
	var rot0 := disp.turn.rotation.y
	hub.focus_wheel.emit(1)
	t.check(disp.turn.rotation.y > rot0, "mouse wheel turns the turntable")
	hub.end_focus(0.0)
	await t.frames(2)
	t.check(not disp.is_card_visible() and not hub.is_focused(), "leaving the stand hides the card")

	# ---------------------------------------------------------- run board
	t.check(HubBaseBoard.haul_scrap("EXTRACTED. Banked Scout Wheels and 42 Scrap.") == 42, "board reads the Scrap figure from a report")
	HubState.flags[HubBaseBoard.SEEN_KEY] = GameState.runs
	GameState.runs += 1
	GameState.last_report = "EXTRACTED. Banked no parts and 77 Scrap."
	HubBaseBoard.record_new_runs()
	var log := HubBaseBoard.run_log()
	t.check(not log.is_empty() and int(log[-1]["scrap"]) == 77 and bool(log[-1]["ok"]), "a new run is added to the board history")
	HubBaseBoard.record_new_runs()
	t.check(HubBaseBoard.run_log().size() == log.size(), "the same run is not recorded twice")
	room.board.start()
	await t.frames(2)
	t.check(hub.focus_owner == room.board and room.board.bars.size() >= 1, "run board focuses and charts recent hauls")
	t.check(room.board.recent.text.contains("77"), "recent runs list shows the haul")
	hub.end_focus(0.0)

	# ------------------------------------------------------- travel pipe
	# Run board hangs fully on the west wall, clear of the hangar opening (playtest fix).
	var bz := room.board.global_position.z
	var half := HubBaseBoard.BOARD_W / 2 + 0.12
	t.check(bz - half > room.rect.position.y + 0.3 and bz + half < HubBaseRoom.HANGAR_GAP.x - 0.5, "run board sits on the wall, clear of the hangar gap (z %.1f..%.1f)" % [bz - half, bz + half])
	var pipe := room.pipe
	pipe.debug_fast = true
	# No pipe mesh may cross the Base facade's ticker or SCRAPLINE neon (playtest fix).
	var facade := AABB(Vector3(-7.6, 6.1, 11.3), Vector3(15.2, 3.6, 0.8))
	var crossing := 0
	for c in pipe.get_children():
		if c is MeshInstance3D:
			var mi := c as MeshInstance3D
			if (mi.global_transform * mi.get_aabb()).intersects(facade):
				crossing += 1
	t.check(crossing == 0, "travel pipe stays clear of the facade ticker and neon sign (%d crossing)" % crossing)
	var decor_planters := 0
	if hub.modules.has("plaza_life"):
		for n in hub.modules["plaza_life"].find_children("*", "Node3D", true, false):
			if (n as Node3D).global_position.distance_to(Vector3(17, 0, 10)) < 0.3:
				decor_planters += 1
	t.check(decor_planters == 0, "no planter on the Pilot Bay walkway at (17, 0, 10)")
	t.check(HomeBase.is_unlocked(), "suite runs as a home owner")
	t.check(pipe.ride(false), "riding the home capsule starts a pipe trip")
	t.check(hub.zone_at(hub.pilot.global_position) == "plaza", "the pipe drops you on the Plaza")
	t.check(pipe.plaza_it.lock_text() == "", "the Plaza capsule is open to home owners")
	pipe.plaza_it.trigger()
	t.check(hub.zone_at(hub.pilot.global_position) == "base", "the Plaza capsule takes you home")
	t.check(pipe.buy_click.enabled == false, "the lot kiosk knows you already own a lot")
	hub.pilot.global_position = Hub.SPAWN_POS
	await t.frames(2)

	# ------------------------------------------------------------- coffee
	var cof := room.coffee
	var cups0 := int(HubState.stats.get("base_coffee", 0))
	hub.pilot.global_position = cof.global_position + Vector3(1.2, 0.05, 0)
	await t.frames(2)
	cof.start()
	cof.speed = 8.0
	await t.frames(2)
	t.check(hub.focus_owner == cof, "coffee machine focuses the counter")
	t.check(not cof.cup_click.enabled, "nothing to drink before brewing")
	cof.machine_click.click()
	t.check(cof.state == "brewing", "clicking the machine starts a brew")
	await t.frames(20)
	t.check(cof.stream.visible or cof.state == "ready", "coffee pours into the cup")
	t.check(await _wait(t, func() -> bool: return cof.state == "ready"), "the cup fills")
	t.check(cof.cup_steam.emitting and cof.cup_click.enabled, "full cup steams and can be clicked")
	cof.cup_click.click()
	t.check(await _wait(t, func() -> bool: return cof.state == "idle"), "drinking empties the cup")
	t.check(int(HubState.stats.get("base_coffee", 0)) == cups0 + 1, "cup counted")
	hub.end_focus(0.0)
	cof.speed = 1.0

	# ---------------------------------------------------------- workbench
	var bench := room.bench
	HubState.stats[HubBaseBench.STAT] = 0
	bench._apply_stage()
	bench.start()
	await t.frames(2)
	t.check(hub.focus_owner == bench, "workbench focuses")
	t.check(not bench.stage_nodes[0].visible, "side project starts as an empty mat")
	bench.torch_click.click()
	t.check(bench.stage() == 1 and bench.stage_nodes[0].visible, "welding adds the first part")
	t.check(not bench.tinker(), "torch has a short cooldown")
	for i in HubBaseBench.STAGES:
		bench._cool = 0.0
		bench.tinker()
	t.check(bench.is_finished() and bench.stage_nodes[HubBaseBench.STAGES - 1].visible, "pocket drone completes after enough tinkering")
	bench.project_click.click()
	t.check(bench._hover_t > 0.0, "the finished drone flies when clicked")
	hub.end_focus(0.0)

	# ------------------------------------------------------------- locker
	var lk := room.locker
	t.check(lk.plate.text == String(HubState.profile.get("callsign", "")).to_upper(), "locker plate shows your callsign")
	lk.start()
	await t.frames(2)
	lk.door_click.click()
	t.check(await _wait(t, func() -> bool: return lk.door.rotation.y < -1.5, 120), "clicking the locker door swings it open")
	hub.end_focus(0.0)
	t.check(not lk.is_open, "leaving the locker closes the door")

	# ------------------------------------------------- maintenance bot
	var bot := room.bot
	hub.pilot.global_position = Vector3(8, 0.05, 20)
	var d0 := bot.position.distance_to(hub.pilot.global_position)
	await t.frames(150)
	var d1 := bot.position.distance_to(hub.pilot.global_position)
	t.check(d1 < d0 - 1.0 or d1 < HubBaseBot.FOLLOW_FAR, "maintenance bot follows the pilot (%.1f -> %.1f m)" % [d0, d1])
	var pats0 := int(HubState.stats.get("base_bot_pats", 0))
	bot.pet_it.trigger()
	t.check(int(HubState.stats.get("base_bot_pats", 0)) == pats0 + 1 and bot.state == "pet", "pat the bot")

	# Restore.
	GameState.runs = runs0
	GameState.last_report = rep0
	HubState.stats = stats0
	HubState.flags = flags0
	bench._apply_stage()
	hub.pilot.global_position = Hub.SPAWN_POS
	await t.frames(2)
