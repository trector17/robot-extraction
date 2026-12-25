extends RefCounted
## Pilot Bay tests: the zone and new-pilot spawn, a clear walk in from the
## Plaza, link pods (sit-down -> "garage" through the module's hook, Esc
## stands up, busy pods refuse), the shared frame (plaque, robot, console
## opens the mech bay), the crate counter (fee charged, crate opened with
## the clerk's tool, refusals), the home-base board text and the bay's life.


static func _wait(t: Node, cond: Callable, max_frames: int = 600) -> bool:
	for i in max_frames:
		if cond.call():
			return true
		await t.frames(1)
	return bool(cond.call())


static func run(t: Node, hub: Hub) -> void:
	var m: Node3D = hub.module("pilot_bay")
	t.check(m != null, "pilot bay module loaded")
	if m == null:
		return
	hub.end_focus(0.0)
	var stats0: Dictionary = HubState.stats.duplicate(true)
	var credits0 := HubState.credits
	var reqs: Array[String] = []
	m.set("scene_hook", func(s: String) -> void: reqs.append(s))
	m.set("stay_after_link", true)

	# ---------------------------------- FIRST SHIFT board is never blocked
	var fr: Node3D = hub.module("first_run")
	var fboard: Node3D = fr.get("board") if fr else null
	if fboard:
		var fc: Dictionary = fr.get_script().get_script_constant_map()
		var bw: float = fc["BOARD_W"]
		var bh: float = fc["BOARD_H"]
		var bp := fboard.global_position
		var slab := AABB(Vector3(bp.x - bw / 2, float(fc["BOARD_Y"]) - bh / 2, bp.z - 2.0), Vector3(bw, bh, 2.0 - 0.07))
		var hits: Array[String] = []
		for n in m.find_children("*", "MeshInstance3D", true, false):
			var mesh_i := n as MeshInstance3D
			if mesh_i.mesh is CylinderMesh and mesh_i.global_transform * mesh_i.get_aabb() != AABB() and slab.intersects(mesh_i.global_transform * mesh_i.get_aabb()):
				hits.append(str(mesh_i.global_position))
		t.check(hits.is_empty(), "no cable or rod hangs in front of the FIRST SHIFT board %s" % str(hits))

	# ------------------------------------------------------ zone + spawn
	var zr: Rect2 = Hub.ZONES.get("pilot_bay", Rect2())
	t.check(zr.size.x > 0 and zr.has_point(Vector2(Hub.BAY_SPAWN.x, Hub.BAY_SPAWN.z)), "Pilot Bay zone exists and holds the spawn point")
	HomeBase.debug_reset()
	t.check(Hub.spawn_point() == Hub.BAY_SPAWN and hub.zone_at(Hub.spawn_point()) == "pilot_bay", "pilots without a home base spawn in the Pilot Bay")
	_check_walk_in(t, hub)

	# ------------------------------------------------------- board text
	var board: BayBoard = m.get("board")
	board.refresh()
	var bt := board.text()
	t.check(bt.contains("PILOT LEVEL %d / %d" % [mini(Progression.level(), HomeBase.unlock_level()), HomeBase.unlock_level()]), "board shows pilot level vs the unlock level")
	t.check(bt.contains(HomeBase.cost_text(HomeBase.lot_cost())), "board shows the home lot cost (%s)" % HomeBase.cost_text(HomeBase.lot_cost()))
	t.check(bt.contains("HOME PIPE kiosk on the Plaza"), "board says where to buy the lot")
	t.check(bt.contains("Mk I") and bt.contains("tier %d" % int(HomeBase.level_def("assembly", 1).get("max_tier", 3))), "board lists the home Robot Assembly perk from the data")
	HomeBase.debug_unlock_all()
	board.refresh()
	t.check(board.text().contains("YOU OWN A HOME BASE"), "board congratulates home owners")

	# ------------------------------------------------------------ pods
	var pods: Array = m.get("pods")
	t.check(pods.size() >= 6 and pods.size() <= 8, "%d public link pods" % pods.size())
	var busy: Array = pods.filter(func(p: BayPod) -> bool: return p.occupied)
	var free: Array = pods.filter(func(p: BayPod) -> bool: return p.is_free())
	t.check(busy.size() >= 1 and free.size() >= 2, "some pods are taken by NPC pilots (%d busy, %d free)" % [busy.size(), free.size()])
	if not busy.is_empty():
		var bp: BayPod = busy[0]
		t.check(bp.interact.lock_text().contains("IN USE") and bp.status_label.text == "IN USE", "a busy pod shows IN USE")
		t.check(bp.figure != null and bp.hood.rotation.x < 0.3, "an NPC pilot sits in a busy pod with the hood down")
		bp.start()
		t.check(not hub.is_focused() and bp.state == "idle", "you can't sit in a busy pod")
	var pod: BayPod = free[0]
	t.check(pod.interact.lock_text() == "" and pod.status_label.text == "FREE", "a free pod is open")
	pod.speed = 6.0
	hub.pilot.global_position = pod.to_global(BayPod.STAND_SPOT)
	await t.frames(2)
	pod.interact.trigger()
	await t.frames(1)
	t.check(hub.is_focused() and hub.focus_owner == pod and pod.state == "seat", "E at a free pod starts the sit-down")
	t.check(pod.figure != null and pod.status_label.text == "IN USE", "your pilot takes the seat and the pod shows IN USE")
	t.check(reqs.is_empty(), "no scene request before the link")
	var worn := pod.figure.find_children("*", "MeshInstance3D", true, false).filter(func(m: Node) -> bool: return m.has_meta("pilot_piece") and int(m.get_meta("pilot_level", -1)) == 0)
	t.check(worn.size() >= 7 and pod._motion != null, "the pilot in the pod is the assembled pilot (%d pieces)" % worn.size())
	t.check(await _wait(t, func() -> bool: return pod.state == "push"), "hood lowers, then the camera pushes in")
	var rig := pod.figure.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var knee := rig.get_bone_global_pose(rig.find_bone("Shin.L")).origin
	var seat_hip := rig.get_bone_global_pose(rig.find_bone("Thigh.L")).origin
	t.check(knee.z > seat_hip.z + 0.1 or knee.z < seat_hip.z - 0.1, "the seated legs are bent out of the standing pose")
	t.check(await _wait(t, func() -> bool: return pod._motion != null and pod._motion.sit > 0.99), "the pilot has settled into the chair")
	t.check(pod.hood.rotation.x < 0.2, "hood visor is down over the pilot")
	t.check(await _wait(t, func() -> bool: return reqs.has("garage")), "the link opens the mech bay (garage request through the hook)")
	t.check(int(HubState.stats.get("bay_pod_links", 0)) >= 1, "pod link counted")
	await _wait(t, func() -> bool: return pod.state == "idle" and not hub.is_focused(), 60)
	t.check(pod.state == "idle" and pod.is_free() and not hub.is_focused(), "pod tidies up after the link (test mode)")
	# Esc during the sit-down.
	reqs.clear()
	pod.start()
	t.check(await _wait(t, func() -> bool: return pod.state == "hood"), "second sit-down reaches the hood")
	hub.end_focus()   # same path as Esc
	await t.frames(2)
	t.check(pod.state == "idle" and pod.figure == null, "Esc stands the pilot back up")
	t.check(await _wait(t, func() -> bool: return not hub.is_focused() and hub.pilot.controls_enabled), "camera returns to the pilot")
	t.check(reqs.is_empty(), "cancelled sit-down never requests the garage")
	t.check(await _wait(t, func() -> bool: return pod.hood.rotation.x > BayPod.HOOD_UP - 0.05), "hood lifts again")
	pod.speed = 1.0

	# ----------------------------------------------------------- frame
	var frame: BayFrame = m.get("frame")
	t.check(frame.plaque.text.contains("PUBLIC FRAME - fits tier 1-%d parts" % HomeBase.bay_max_tier()), "frame plaque states the public tier limit")
	t.check(frame.plaque_sub.text.contains("Assembly Mk I (Lv %d)" % BayData.assembly_level()), "frame plaque points at the home Robot Assembly level")
	hub.pilot.global_position = frame.to_global(Vector3(0, 0, -3.6))
	await t.frames(2)
	frame.interact.trigger()
	await t.frames(1)
	t.check(hub.is_focused() and hub.focus_owner == frame, "E at the frame focuses on it")
	t.check(frame.robot_root != null and frame.robot_root.get_child_count() > 0 and frame.robot_info.has("slots"), "your current robot stands in the frame")
	frame.speed = 6.0
	frame.console_click.click()
	t.check(frame.state == "opening", "clicking the console releases the clamps")
	t.check(await _wait(t, func() -> bool: return reqs.has("garage")), "the frame opens the mech bay (garage request through the hook)")
	await t.frames(2)
	t.check(not hub.is_focused() and frame.state == "idle", "frame returns to idle (test mode)")
	frame.speed = 1.0

	# --------------------------------------------------- crate counter
	var lv := {"path": LootVault.save_path, "vault": LootVault.vault.duplicate(true), "tools": LootVault.tools.duplicate(true),
		"items": LootVault.items.duplicate(true), "slots": LootVault.vault_slots}
	LootVault.save_path = "user://hub_test_loot.json"
	LootVault.vault = []
	LootVault.vault_slots = 6
	var counter: BayCounter = m.get("counter")
	# C114 / SELL-4: the clerk stands clear of every shelf slot, so no crate
	# (or its fee tag) hides behind her.
	var clear := true
	for si in 12:
		var sp := counter.shelf_root.position + BayCounter.slot_pos(si)
		if absf(sp.x - counter.clerk.position.x) < 0.75:
			clear = false
	t.check(clear, "the clerk stands clear of all 12 shelf slots (x %.2f)" % counter.clerk.position.x)
	HubState.change("credits", 1000, "test")
	LootVault.add_crate(1)
	LootVault.tools = {}   # no tools of your own: the clerk uses hers
	var pry0 := LootVault.tool_charges("pry_bar")
	hub.pilot.global_position = counter.to_global(Vector3(0, 0, -1.6))
	await t.frames(2)
	counter.interact.trigger()
	await t.frames(1)
	t.check(hub.is_focused() and hub.focus_owner == counter, "E at the crate counter focuses on it")
	t.check(counter.crate_clicks.size() == 1 and counter.crate_nodes.size() == 1, "your vault crate sits on the shelf")
	var fee := BayData.crate_fee(1)
	t.check(fee > 0 and fee == int(BayData.data()["crate_fee"]["1"]), "fee comes from data/home/pilot_bay.json (%d Cr)" % fee)
	var c_before := HubState.credits
	counter.speed = 6.0
	counter.crate_clicks[0].click()
	var r: Dictionary = counter.last_result
	t.check(bool(r.get("ok", false)), "clicking the crate has it cracked (%s)" % String(r.get("msg", "")))
	t.check(HubState.credits == c_before - fee + int(r.get("credits", 0)), "the counter charged the fee (credits %d -> %d)" % [c_before, HubState.credits])
	t.check(LootVault.vault.is_empty() and not (r.get("drops", []) as Array).is_empty(), "the crate left the vault and dropped loot")
	t.check(LootVault.tool_charges("pry_bar") >= pry0, "the clerk used her own tool, not yours")
	t.check(HubState.ledger_total("credits", "bay_crate_fee") <= -fee, "fee recorded in the ledger")
	t.check(counter.state == "carry", "the clerk carries the crate to the pad")
	t.check(await _wait(t, func() -> bool: return counter.state == "reveal"), "the crate is cracked open on the counter")
	t.check(not counter._pieces.is_empty(), "contents pop out onto the counter")
	t.check(await _wait(t, func() -> bool: return counter.state == "idle"), "the counter clears after the reveal")
	# Every tier opens at the counter (playtest SELL-1: early pilots hold
	# Smelter Row T4/T5 crates long before a Workbench).
	for tier in range(1, Loot.crate_tier_max() + 1):
		t.check(BayData.crate_fee(tier) > 0 and BayData.own_tool_fee(tier) > 0 and BayData.own_tool_fee(tier) < BayData.crate_fee(tier), "tier %d: counter opens it, own tool is cheaper (%d vs %d Cr)" % [tier, BayData.own_tool_fee(tier), BayData.crate_fee(tier)])
	LootVault.add_crate(5)
	await t.frames(1)
	t.check(BayData.crate_block_reason(0) == "", "a Null crate can be cracked at the counter with no Workbench")
	var c5 := HubState.credits
	var rr := counter.crack(0)
	t.check(bool(rr.get("ok", false)) and LootVault.vault.is_empty() and not bool(rr.get("own", true)), "the clerk cracks a tier-5 crate with her tool (%s)" % String(rr.get("msg", "")))
	t.check(HubState.credits == c5 - BayData.crate_fee(5) + int(rr.get("credits", 0)), "tier-5 counter fee charged (%d Cr)" % BayData.crate_fee(5))
	t.check(await _wait(t, func() -> bool: return counter.state == "idle"), "the counter clears after the tier-5 crack")
	# Your own tool: she uses it, spends one charge and charges the bench fee.
	LootVault.add_tool("pry_bar")
	LootVault.add_crate(1)
	counter.refresh_shelf()
	var own_ch := LootVault.tool_charges("pry_bar")
	t.check(BayData.counter_fee(1) == BayData.own_tool_fee(1), "owning a Pry Bar drops the T1 fee to %d Cr" % BayData.own_tool_fee(1))
	var c6 := HubState.credits
	var ro := counter.crack(0)
	t.check(bool(ro.get("ok", false)) and bool(ro.get("own", false)) and LootVault.tool_charges("pry_bar") == own_ch - 1, "with your own tool she uses it (one charge spent)")
	t.check(HubState.credits == c6 - BayData.own_tool_fee(1) + int(ro.get("credits", 0)), "and charges only the bench fee")
	t.check(await _wait(t, func() -> bool: return counter.state == "idle"), "the counter clears after the own-tool crack")
	LootVault.tools = {}
	LootVault.vault = []
	LootVault.add_crate(2)
	var cash := HubState.credits
	HubState.change("credits", -cash, "test")
	var rb := counter.crack(0)
	t.check(not bool(rb.get("ok", true)) and String(rb.get("msg", "")).contains("short") and LootVault.vault.size() == 1, "can't crack without the fee")
	HubState.change("credits", cash, "test")
	hub.end_focus(0.0)
	counter.speed = 1.0
	LootVault.save_path = lv["path"]
	LootVault.vault = lv["vault"]
	LootVault.tools = lv["tools"]
	LootVault.items = lv["items"]
	LootVault.vault_slots = lv["slots"]
	counter.refresh_shelf()

	# ------------------------------------------------------------- life
	var walkers: Array = m.get("walkers")
	t.check(walkers.size() >= 2, "NPC pilots walk the bay")
	var w0: Node3D = walkers[0]["root"]
	walkers[0]["wait"] = 0.0
	var p0 := w0.position
	await t.frames(20)
	t.check(w0.position.distance_to(p0) > 0.05, "walkers move between pods, frame and counter")
	var sw: Node3D = m.get("sweeper")
	m.set("_sweep_wait", 0.0)
	var s0 := sw.position
	await t.frames(20)
	t.check(sw.position.distance_to(s0) > 0.02, "the sweeper bot sweeps")
	var busy0 := pods.filter(func(p: BayPod) -> bool: return p.occupied).size()
	m.call("swap_pods")
	t.check(pods.filter(func(p: BayPod) -> bool: return p.occupied).size() == busy0, "pilots log in and out, the bay stays busy")
	t.check(String(m.call("announce_next")) != "", "the loudspeaker announces")

	# Restore.
	m.set("scene_hook", Callable())
	m.set("stay_after_link", false)
	HubState.stats = stats0
	HubState.change("credits", credits0 - HubState.credits, "test")
	HomeBase.debug_unlock_all()
	hub.pilot.global_position = Hub.spawn_point()
	await t.frames(2)


## The walk from the Plaza through the roller door to the spawn point has no
## walls in the way (rays at knee and chest height, plus the pilot's width).
static func _check_walk_in(t: Node, hub: Hub) -> void:
	var path: Array[Vector3] = [Vector3(16, 0, 6), Vector3(19, 0, 8), Vector3(19, 0, 20), Vector3(24, 0, 20), Hub.BAY_SPAWN]
	var space := hub.get_world_3d().direct_space_state
	var blocked := ""
	for i in path.size() - 1:
		var a := path[i]
		var b := path[i + 1]
		var side := (b - a).normalized().cross(Vector3.UP) * 0.4
		for h in [0.4, 1.2]:
			for off in [Vector3.ZERO, side, -side]:
				var q := PhysicsRayQueryParameters3D.create(a + off + Vector3(0, h, 0), b + off + Vector3(0, h, 0), 1)
				q.exclude = [hub.pilot.get_rid()]
				var hit := space.intersect_ray(q)
				if not hit.is_empty() and blocked == "":
					blocked = "%s -> %s blocked at %s by %s" % [a, b, hit["position"], (hit["collider"] as Node).get_path()]
	t.check(blocked == "", "clear walk from the Plaza into the Pilot Bay %s" % blocked)
