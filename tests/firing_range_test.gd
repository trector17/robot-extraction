extends Node
## C71 Firing Range: the hangar booth (scripts/home/stations/firing_range.gd),
## the test lane (scripts/home/range/range_world.gd), its targets and the
## RangeStats bookkeeping.
## Run headless:  godot --headless --path . res://tests/firing_range_test.tscn

var failures: int = 0
var checks: int = 0
var scene_asked: String = ""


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
	# The range's clock, pads and board run in _process: two process frames
	# so a full _process pass ran after the physics frames.
	await get_tree().process_frame
	await get_tree().process_frame


func _ready() -> void:
	_run.call_deferred()


func _set_level(lv: int) -> void:
	var st := HomeBase.state()
	st["unlocked"] = true
	(st["stations"] as Dictionary)["firing_range"] = lv


func _run() -> void:
	print("== Firing range test (C71) ==")
	GameState.save_path = "user://range_test_game.json"
	GameState.new_game()
	HubState.save_path = "user://range_test_hub.json"
	HubState.new_game()
	GameState.scene_change_requested.connect(func(n: String) -> void: scene_asked = n)

	# --- data
	var def := HomeBase.station_def("firing_range")
	check(String(def.get("room", "")) == "hangar" and HomeBase.max_station_level("firing_range") == 2, "data: the Firing Range is a 2-level hangar station")
	check(HomeHangar.BAYS.has("firing_range"), "hangar: the range booth has a bay")
	check(not FiringRangeWorld.kinds_for(1).has("drone") and FiringRangeWorld.kinds_for(2).has("drone"), "data: Mk II adds the drones")

	# --- RangeStats
	var s := RangeStats.new(5.0)
	s.shot("weapon_l", 0.0)
	s.shot("weapon_l", 0.5)
	s.hit("weapon_l", 10.0, 0.5)
	s.hit("weapon_r", 20.0, 1.0)
	s.hit("", 5.0, 1.0)
	check(is_equal_approx(s.total, 35.0) and is_equal_approx(float(s.arms["weapon_l"]["damage"]), 10.0) and is_equal_approx(s.other_damage, 5.0), "stats: damage splits per arm")
	check(is_equal_approx(s.dps(1.0), 35.0), "stats: early DPS divides by at least one second (%.1f)" % s.dps(1.0))
	check(is_equal_approx(s.dps(5.0), 7.0), "stats: DPS is a rolling 5 s window (%.1f)" % s.dps(5.0))
	check(is_equal_approx(s.dps(20.0), 0.0) and s.peak_dps >= 35.0, "stats: DPS falls off when you stop, the peak stays")
	check(is_equal_approx(s.accuracy("weapon_l"), 0.5), "stats: hit rate per arm")
	s.heat(50.0, false)
	s.heat(100.0, true)
	s.heat(90.0, true)
	s.heat(20.0, false)
	s.heat(100.0, true)
	check(s.overheats == 2 and is_equal_approx(s.heat_peak, 100.0), "stats: each overheat counts once, heat peak kept")
	var txt := RangeStats.board_text(s.summary(2.0, {"weapon_l": "Scrap Rifle", "weapon_r": "Buzz Saw"}), 7.0, 40.0)
	check(txt.contains("DPS") and txt.contains("SCRAP RIFLE") and txt.contains("BUZZ SAW") and txt.contains("HEAT 40%") and txt.contains("OVERHEATS 2"), "stats: board shows DPS, both arms, heat and overheats")
	s.reset()
	check(is_equal_approx(s.total, 0.0) and int(s.arms["weapon_l"]["shots"]) == 0, "stats: reset clears the board")

	# --- the lane (Mk I)
	_set_level(1)
	var inv_before := JSON.stringify(GameState.inventory)
	var belt_before := JSON.stringify(GameState.gadget_belt)
	var credits_before := HubState.credits if "credits" in HubState else 0
	var w := FiringRangeWorld.new()
	add_child(w)
	await frames(5)
	check(w.player != null and w.is_in_group("yard") and w.hud != null, "range: your bot spawns, HUD bound")
	check(w.player.loadout == GameState.loadout, "range: you fly your current build")
	check(w.player.get_node_or_null("GadgetBelt") == null, "range: gadgets stay in the locker")
	var kinds := {}
	for t in w.targets:
		kinds[t.kind] = int(kinds.get(t.kind, 0)) + 1
	check(int(kinds.get("post", 0)) == 4 and int(kinds.get("sled", 0)) == 2 and not kinds.has("drone"), "range: Mk I lane has 4 posts and 2 sleds, no drones (%s)" % str(kinds))
	var sled: RangeTarget = null
	var post: RangeTarget = null
	for t in w.targets:
		if t.kind == "sled" and sled == null:
			sled = t
		if t.kind == "post" and post == null:
			post = t
	var sp0 := sled.global_position
	await frames(20)
	check(sled.global_position.distance_to(sp0) > 0.05, "range: sleds slide across the lane")

	# Real fire: the starter rifle at the nearest post.
	var near: RangeTarget = post
	for t in w.targets:
		if t.kind == "post" and t.global_position.distance_to(w.player.global_position) < near.global_position.distance_to(w.player.global_position):
			near = t
	near.health_mult = 50.0
	for slot in near.parts:
		near.parts[slot]["hp"] = 5000.0
		near.parts[slot]["max_hp"] = 5000.0
	var gun := "weapon_l" if String(PartDB.get_part(String(w.player.loadout.get("weapon_l", ""))).get("kind", "")) != "melee" else "weapon_r"
	w.player.controls_enabled = false
	for i in 60:
		w.player.heat = 0.0
		w.player.fire_weapon(gun, near.chest_point())
		await get_tree().physics_frame
	await frames(2)
	check(int(w.stats.arms[gun]["shots"]) > 0, "range: shots fired are counted per arm (%d)" % int(w.stats.arms[gun]["shots"]))
	check(float(w.stats.arms[gun]["damage"]) > 0.0 and w.stats.total > 0.0, "range: real hits land on a dummy and count for that arm (%.1f)" % float(w.stats.arms[gun]["damage"]))
	check(w.stats.dps(w.clock) > 0.0 and w.board_label.text.contains("DPS"), "range: the scoreboard shows live DPS")
	# Dummies repair themselves after a quiet spell.
	near.parts["chassis"]["hp"] = 100.0
	near.since_hit = 100.0
	await frames(2)
	check(is_equal_approx(float(near.parts["chassis"]["hp"]), 5000.0), "range: an idle dummy repairs itself")

	# Knock a dummy down: no wreck, no loot, it comes back.
	var n_before := w.targets.size()
	post = w.targets[w.targets.size() - 1] if w.targets[w.targets.size() - 1].kind == "post" else post
	var victim: RangeTarget = null
	for t in w.targets:
		if t.kind == "post" and t != near:
			victim = t
			break
	w.player.hit_weapon_slot = gun
	victim.take_hit("core", 99999.0, "kinetic", w.player)
	w.player.hit_weapon_slot = ""
	await frames(2)
	check(victim.dead and victim.salvage.is_empty() and victim.salvage_scrap == 0 and not victim.is_in_group("wrecks"), "range: a downed dummy is no wreck to strip")
	check(get_tree().get_nodes_in_group("pickups").is_empty(), "range: nothing drops")
	check(w.stats.kills == 1 and w.targets.size() == n_before - 1, "range: the kill counts")
	w.clock += 10.0
	await frames(3)
	check(w.targets.size() == n_before, "range: a fresh dummy goes up after the respawn delay")

	# Your bot is patched up: nothing wears.
	w.player.parts["chassis"]["hp"] = 10.0
	w.patch_player()
	check(is_equal_approx(float(w.player.parts["chassis"]["hp"]), float(w.player.parts["chassis"]["max_hp"])), "range: the rig patches your bot back up")

	# The RESET pad zeroes the board.
	w.player.global_position = Vector3(w.RESET_POS.x, 0.3, w.RESET_POS.z)
	await frames(int(float(w.cfg.get("unlink_hold", 1.2)) * 60) + 20)
	check(is_equal_approx(w.stats.total, 0.0), "range: the amber pad resets the board")
	# Standing on it does not keep re-firing: it latches until you step off.
	w.player.hit_weapon_slot = gun
	near.take_hit("chassis", 7.0, "kinetic", w.player)
	w.player.hit_weapon_slot = ""
	await frames(int(float(w.cfg.get("unlink_hold", 1.2)) * 60) * 3 + 60)
	check(w.stats.total >= 7.0 and w.reset_latched, "range: RESET latches while you stay on the pad (total %.1f)" % w.stats.total)
	w.player.global_position = Vector3(0, 0.3, 0)
	await frames(2)
	check(not w.reset_latched, "range: stepping off the RESET pad re-arms it")
	# Pad aim friction applies to dummies, which are not "enemies".
	check(near.is_in_group("aim_targets") and not near.is_in_group("enemies"), "range: dummies are aim-friction targets, not enemies")
	var PadInputScript: GDScript = load("res://scripts/input/pad_input.gd")
	var was_pad: bool = PadInputScript.using_gamepad
	PadInputScript.using_gamepad = true
	var aim_at: Vector3 = (near.hitboxes[0].get_child(0) as Node3D).global_position
	var eye := w.player.global_position + Vector3(0, 1.5, 0)
	var view := Transform3D(Basis(), eye).looking_at(aim_at, Vector3.UP)
	check(PadInputScript.aim_friction(view, w.player) < 1.0, "range: pad aim friction slows the look over a dummy")
	PadInputScript.using_gamepad = was_pad
	# Some damage again for the report, then UNLINK.
	w.player.hit_weapon_slot = gun
	near.take_hit("chassis", 42.0, "kinetic", w.player)
	w.player.hit_weapon_slot = ""
	w.player.global_position = Vector3(w.UNLINK_POS.x, 0.3, w.UNLINK_POS.z)
	await frames(int(float(w.cfg.get("unlink_hold", 1.2)) * 60) + 20)
	check(w.run_over, "range: standing on the green pad unlinks")
	var rs: Dictionary = HubState.flags.get("range", {})
	check(bool(rs.get("return", false)) and int(rs.get("sessions", 0)) == 1 and float((rs.get("last", {}) as Dictionary).get("total", 0)) >= 42.0, "range: the session report is saved for the booth")
	check(float(rs.get("best_dps", 0.0)) > 0.0, "range: best DPS is kept")
	await get_tree().create_timer(1.5).timeout
	check(scene_asked == "hub", "range: unlinking goes back to the hub")
	check(JSON.stringify(GameState.inventory) == inv_before, "range: no wear, no loot (inventory untouched)")
	check(JSON.stringify(GameState.gadget_belt) == belt_before, "range: no gadgets spent")
	check((HubState.credits if "credits" in HubState else 0) == credits_before, "range: no fee")
	w.queue_free()
	await frames(2)

	# --- Mk II adds drones
	_set_level(2)
	w = FiringRangeWorld.new()
	add_child(w)
	await frames(3)
	var drones := w.targets.filter(func(t: RangeTarget) -> bool: return t.kind == "drone")
	check(drones.size() == 2 and (drones[0] as RangeTarget).global_position.y > 2.0, "range: Mk II lane has hovering drones")
	w.queue_free()
	await frames(2)

	# --- the booth
	_set_level(1)
	scene_asked = ""
	var slot := HomeStationSlot.make(null, "firing_range", Vector3(3, 2.9, 3), func(sl: HomeStationSlot, lv: int) -> void: HomeFiringRange.build(sl, lv))
	add_child(slot)
	await frames(2)
	var booth := slot.content.get_child(0) as HomeFiringRange
	check(booth != null and booth.screen_label != null, "booth: builds when the station is built")
	check(booth.screen_label.text.contains("LAST SESSION") and booth.screen_label.text.contains("DPS"), "booth: the screen shows the last session's report")
	check(booth.best_label.text.contains("DPS") and booth.best_label.text.contains("1 SESSION"), "booth: best DPS plate")
	check(booth.screen_label.font_size >= 12, "booth: report text fits the screen (font %d)" % booth.screen_label.font_size)
	check(not HomeFiringRange.range_state().has("return"), "booth: the return flag is used up")
	var keep: Dictionary = GameState.loadout.duplicate()
	GameState.loadout.erase("weapon_l")
	GameState.loadout.erase("weapon_r")
	check(HomeFiringRange.block_reason() != "", "booth: no weapons, no range session")
	GameState.loadout = keep
	check(HomeFiringRange.block_reason() == "", "booth: a normal build may link in")
	booth.link_in()
	await get_tree().create_timer(1.0).timeout
	check(scene_asked == "range", "booth: E at the chair links into the range")
	slot.queue_free()

	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
