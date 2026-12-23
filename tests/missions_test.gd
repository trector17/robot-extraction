extends Node
## Missions (scripts/missions/): story chains per map, separate from the
## daily Job Board. Data validation, save/load (old saves too), a chain
## played through by simulated events, access codes opening the next map,
## objective places resolved against a real WorldGen.build of every map (and
## graceful fallbacks for maps not in maps.json yet), the in-raid runtime
## (objective sites, named elite, recover -> extract, sever rollback,
## markers, briefing row, HUD tracker) and the Missions screen headless.
## Run headless:  godot --headless --path . res://tests/missions_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const NEW_MAPS := ["the_underworks", "moon_breakers"]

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


func _fresh() -> void:
	HubState.new_game()
	LootVault.new_game()
	GameState.new_game()
	Missions.reset_state()


func _run() -> void:
	print("== Missions test ==")
	GameState.save_path = "user://missions_test_save.json"
	HubState.save_path = "user://missions_test_hub.json"
	LootVault.save_path = "user://missions_test_loot.json"
	RunEndScreen.hold_in_headless = true
	JobBoard.starters_override = 0
	_fresh()
	_test_data()
	_test_save_load()
	_test_chain()
	_test_access_codes()
	_test_resolution()
	await _test_raid()
	await _test_screen()
	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


# ------------------------------------------------------------------ data
func _test_data() -> void:
	print("-- data")
	var errs := Missions.validate()
	for e in errs:
		printerr("     ", e)
	check(errs.is_empty(), "missions.json validates (%d errors)" % errs.size())
	# Playtest 3 (P3-2, P3-3): the Red Yard is one way, so no Outer step may follow a Red step, and a
	# chain's opening mission never goes into the Red Yard.
	var bad_order := Missions._zone_order_errors("t1", [{"kind": "destroy", "at": ["red"]}, {"kind": "plant", "at": ["style:scrapheap@outer", "far"]}], false)
	check(bad_order.size() == 1, "validator: an Outer step after a Red step is an error")
	var fine_order := Missions._zone_order_errors("t2", [{"kind": "plant", "at": ["far"]}, {"kind": "destroy", "at": ["red"]}, {"kind": "extract"}], false)
	check(fine_order.is_empty(), "validator: Outer first, then Red, then extract is fine")
	var bad_open := Missions._zone_order_errors("t3", [{"kind": "reach", "at": ["style:factory@outer"]}, {"kind": "scan", "at": ["landmark~Gantry", "style:containers@outer"], "seconds": 8}], true)
	check(bad_open.size() == 1, "validator: an opening mission must zone-qualify its specs (landmark~Gantry could be a Red Yard gantry)")
	check(not Missions._zone_order_errors("t4", [{"kind": "survive", "where": "red", "seconds": 60}], true).is_empty(), "validator: an opening mission can't survive in the Red Yard")
	var first_scan: Dictionary = Missions.steps("mb_ss_1")[1]
	check(String((first_scan["at"] as Array)[0]) == "landmark~Gantry@outer", "Selene's first mission scans an Outer Yard gantry")
	# a v1 save that had already killed the Foreman (old step 1) must not skip the beacon under the new order
	var hs_flags: Dictionary = HubState.flags
	var saved_m: Variant = hs_flags.get("missions")
	hs_flags["missions"] = {"v": 1, "progress": {"uw_hn_3": {"step": 1, "t": 0.0, "banked": 1}, "uw_hn_2": {"step": 1, "t": 0.0}}, "done": [], "tracked": [], "paid": [], "tags": [], "codes": []}
	check(Missions.step_index("uw_hn_3") == 0 and Missions.banked_step("uw_hn_3") == 0, "v1 save: Foreman progress restarts at the beacon (kill no longer assumed)")
	check(Missions.step_index("uw_hn_2") == 1 and int(Missions.state()["v"]) == 2, "v1 save: other missions keep their step, state is v2")
	if saved_m == null:
		hs_flags.erase("missions")
	else:
		hs_flags["missions"] = saved_m
	var foreman: Array = Missions.steps("uw_hn_3")
	check(String(foreman[0]["kind"]) == "plant" and String(foreman[1]["kind"]) == "destroy", "The Deep Foreman: plant the beacon in the Outer Yard first, then the Red Yard kill, so one raid finishes it")
	var maps: Array = MapDB.map_ids() + NEW_MAPS
	for m in maps:
		check(Missions.chains_for_map(String(m)).size() >= 2, "%s has at least 2 chains" % m)
	check(Missions.map_ids().size() == MapDB.map_ids().size() and Missions.map_ids().has("the_underworks") and Missions.map_ids().has("moon_breakers"), "maps list = maps.json, biome maps included (%s)" % str(Missions.map_ids()))
	check(Missions.map_ids().slice(-2) == NEW_MAPS, "new maps sort after the charted ones")
	check(Missions.map_name("moon_breakers") == "Selene Breakers" and Missions.map_name("the_underworks") == "The Underworks", "new map names from missions.json")
	var total := Missions.all_ids().size()
	var unique := {}
	for id in Missions.all_ids():
		unique[id] = true
	check(unique.size() == total and total >= 36, "%d missions, ids unique" % total)
	# The ladder: every map's chains hand out the next map's access codes.
	var ladder := {"rustfield": "smelter_row", "smelter_row": "static_docks", "static_docks": "the_crucible",
		"the_crucible": "the_underworks", "the_underworks": "moon_breakers"}
	for from in ladder:
		var found := false
		for ch in Missions.chains_for_map(from):
			for m in (ch as Dictionary)["missions"]:
				for r in m.get("rewards", []):
					if String(r.get("kind", "")) == "access_code" and String(r.get("map", "")) == String(ladder[from]):
						found = true
		check(found, "%s missions give access codes to %s" % [from, ladder[from]])
	# Every map has something only its missions give.
	for m in maps:
		var unique_reward := false
		for ch in Missions.chains_for_map(String(m)):
			for mm in (ch as Dictionary)["missions"]:
				for r in mm.get("rewards", []):
					if String(r.get("kind", "")) in ["unique_tag", "blueprint"]:
						unique_reward = true
		check(unique_reward, "%s has a mission-only reward" % m)
	# Every step kind is used somewhere.
	var used := {}
	for id in Missions.all_ids():
		for s in Missions.steps(String(id)):
			used[String(s["kind"])] = true
	for k in Missions.KINDS:
		check(used.has(k), "step kind used: %s" % k)
	check(Missions.step_text({"kind": "recover", "item": "Box", "at": ["district:Rust Town"]}) == "Recover the Box in Rust Town", "step text names the item and place")


# ----------------------------------------------------------- save / load
func _test_save_load() -> void:
	print("-- save / load")
	_fresh()
	HubState.flags.erase("missions")   # an old save: no missions key at all
	HubState.save_game()
	HubState.load_game()
	check(Missions.tracked().is_empty() and Missions.status("rf_ds_1") == "available", "old save without missions loads: first mission available")
	check(Missions.status("rf_ds_2") == "locked" and Missions.lock_reason("rf_ds_2").contains("Static on Channel 9"), "second mission locked behind the first: %s" % Missions.lock_reason("rf_ds_2"))
	check(Missions.track("rf_ds_1"), "track the first mission")
	Missions.advance("rf_ds_1")
	Missions.add_step_time("rf_ds_1", 12.5)
	HubState.save_game()
	HubState.flags = {}
	HubState.load_game()
	check(Missions.is_tracked("rf_ds_1") and Missions.step_index("rf_ds_1") == 1, "tracked mission and its step survive save/load")
	check(is_equal_approx(Missions.step_time("rf_ds_1"), 12.5), "banked survive time survives save/load")
	# A save with junk in the missions state still loads.
	HubState.flags["missions"] = {"tracked": "oops", "progress": 3, "done": ["no_such_mission"]}
	check(Missions.tracked().is_empty() and Missions.status("rf_ds_1") == "available", "a damaged missions state is repaired, not a crash")
	_fresh()


# ------------------------------------------------------------------ chain
func _test_chain() -> void:
	print("-- chain by simulated events")
	_fresh()
	var cr0 := HubState.credits
	var xp0 := Progression.xp
	check(Missions.status("rf_ds_1") == "available" and Missions.status("rf_sk_1") == "locked", "Scrap Kings waits for the first Dead Signal mission")
	Missions.track("rf_ds_1")
	check(Missions.status("rf_ds_1") == "active", "tracked = active")
	check(not Missions.advance("rf_ds_1"), "step 1 done, mission not done yet")
	check(Missions.advance("rf_ds_1"), "step 2 done finishes the mission")
	check(Missions.status("rf_ds_1") == "done" and not Missions.is_tracked("rf_ds_1"), "done missions drop off the tracked list")
	check(Missions.unpaid() == ["rf_ds_1"], "rewards wait for pay_pending (not paid mid-raid)")
	var lines := Missions.pay_pending()
	check(lines.size() == 1 and HubState.credits == cr0 + 250 and Progression.xp > xp0, "pay_pending pays Credits and XP once: %s" % str(lines))
	check(Missions.pay_pending().is_empty(), "never paid twice")
	check(Missions.status("rf_ds_2") == "available" and Missions.status("rf_sk_1") == "available", "next mission and the second chain open up")
	# Tracking cap.
	_fresh()
	for id in ["rf_ds_1"]:
		Missions.track(id)
	Missions.advance("rf_ds_1")
	Missions.advance("rf_ds_1")
	Missions.pay_pending()
	check(Missions.track("rf_ds_2") and Missions.track("rf_sk_1"), "track two more")
	# Fake a third trackable mission by opening Smelter Row with its codes.
	(Missions.state()["codes"] as Array).append("smelter_row")
	check(Missions.track("sr_sd_1"), "third tracked mission (Smelter Row opened by codes)")
	(Missions.state()["codes"] as Array).append("static_docks")
	check(not Missions.track("sd_hl_1") and Missions.track_block("sd_hl_1").contains("Untrack"), "cap of %d tracked: %s" % [Missions.max_tracked(), Missions.track_block("sd_hl_1")])
	check(Missions.untrack("rf_sk_1") and Missions.track("sd_hl_1"), "untrack frees a slot")
	check(Missions.tracked_on("rustfield") == ["rf_ds_2"], "tracked_on filters by map")
	check(Missions.status("uw_hn_1") == "locked" and Missions.lock_reason("uw_hn_1").contains("Unlock"), "biome map not unlocked yet: missions locked, says why (%s)" % Missions.lock_reason("uw_hn_1"))
	# Unique rewards and blueprints.
	_fresh()
	for id in ["rf_sk_1", "rf_sk_2", "rf_sk_3"]:
		(Missions.state()["done"] as Array).append(id)
	Missions.pay_pending()
	check(Missions.has_tag("decal_scrap_crown"), "unique tag saved on the profile")
	check(Blueprints.is_known("scrap_kings_scepter"), "blueprint reward learned")
	_fresh()


func _test_access_codes() -> void:
	print("-- access codes")
	_fresh()
	GameState.extracts = 0
	check(not MapAccess.requirements_met("smelter_row"), "Smelter Row locked for a new pilot")
	check(Missions.map_lock_text("smelter_row").contains("Keys to the Row"), "lock text names the access-code mission: %s" % Missions.map_lock_text("smelter_row"))
	for id in ["rf_ds_1", "rf_ds_2", "rf_ds_3", "rf_ds_4"]:
		Missions.track(id)
		while not Missions.is_done(id):
			Missions.advance(id)
	Missions.pay_pending()
	check(Missions.has_access_code("smelter_row") and MapAccess.requirements_met("smelter_row"), "Keys to the Row opens Smelter Row early")
	check(not MapAccess.requirements_met("static_docks"), "codes open only their own map")
	check(Missions.map_lock_text("moon_breakers").begins_with("Locked"), "locked biome map lock text: %s" % Missions.map_lock_text("moon_breakers"))
	_fresh()


# ------------------------------------------------------------- resolution
func _test_resolution() -> void:
	print("-- objective places vs a real WorldGen.build")
	for mid in MapDB.map_ids():
		var host := Node3D.new()
		add_child(host)
		var rng := RandomNumberGenerator.new()
		rng.seed = 11
		var info := WorldGen.build(host, String(mid), rng, [])
		var half := float(WorldGen.config(String(mid))["half_size"])
		var n := 0
		var bad := 0
		var fb: Array[String] = []
		for ch in Missions.chains_for_map(String(mid)):
			for m in (ch as Dictionary)["missions"]:
				for s in m["steps"]:
					if (s.get("at", []) as Array).is_empty():
						continue
					n += 1
					var deep := String(s["kind"]) in ["recover", "plant", "destroy"]
					var r := MissionPlaces.resolve(info, String(mid), s["at"], rng, deep)
					var p: Vector3 = r["pos"]
					if absf(p.x) > half or absf(p.z) > half or not MissionPlaces.open_at(info, p, 1.5):
						bad += 1
						printerr("     %s %s -> %s at %s not open" % [m["id"], s["kind"], r["name"], p])
					if bool(r["fallback"]):
						fb.append("%s:%s" % [m["id"], s["kind"]])
					if String(s.get("at", [""])[0]).begins_with("red") or (s["at"] as Array) == ["red"]:
						if String(r["zone"]) != "red":
							bad += 1
							printerr("     %s red spec resolved outside the Red Yard" % m["id"])
		check(n > 0 and bad == 0, "%s: %d objective places resolve to open ground inside the map" % [mid, n])
		check(fb.size() <= 1, "%s: named places found (fallbacks: %s)" % [mid, str(fb)])
		# A named place that isn't there falls back to the next spec, then "far".
		var r2 := MissionPlaces.resolve(info, String(mid), ["district:Nowhere Street", "landmark:Gone Tower"], rng, true)
		check(bool(r2["fallback"]) and String(r2["spec"]) == "far" and String(r2["zone"]) != "red", "%s: missing names fall back to the far district (%s)" % [mid, r2["name"]])
		host.free()
	# The two maps another agent is building: not in maps.json yet. WorldGen
	# builds its default layout for them; every step still lands somewhere.
	for mid in NEW_MAPS:
		var host := Node3D.new()
		add_child(host)
		var rng := RandomNumberGenerator.new()
		rng.seed = 3
		var info := WorldGen.build(host, mid, rng, [])
		var ok := true
		for ch in Missions.chains_for_map(mid):
			for m in (ch as Dictionary)["missions"]:
				for s in m["steps"]:
					if (s.get("at", []) as Array).is_empty():
						continue
					var r := MissionPlaces.resolve(info, mid, s["at"], rng, true)
					var r0 := MissionPlaces.resolve({}, mid, s["at"], rng, true)   # no world info at all
					if not (r["pos"] is Vector3) or not (r0["pos"] is Vector3) or String(r["name"]) == "":
						ok = false
		check(ok, "%s (not in maps.json): every step resolves, even with empty world info" % mid)
		host.free()


# ------------------------------------------------------------------- raid
func _world(map_id: String = "rustfield") -> DeployWorld:
	GameState.deploying_junk = false
	GameState.deploy_map = map_id
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(3)
	return w


func _entry(r: MissionRun, id: String) -> Dictionary:
	for e in r.entries:
		if String(e["id"]) == id:
			return e
	return {}


func _put_player(w: DeployWorld, pos: Vector3) -> void:
	w.player.global_position = Vector3(pos.x, w.player.global_position.y, pos.z)


func _test_raid() -> void:
	print("-- in-raid runtime")
	_fresh()
	GameState.extracts = 99
	Missions.track("rf_ds_1")
	(Missions.state()["tracked"] as Array).append("rf_sk_2")   # test shortcut: Crown Hunt (destroy) tracked directly
	Missions.set_step("rf_sk_2", 0)
	var w := await _world()
	var r := MissionRun.find(w)
	check(r != null and r.entries.size() == 2, "MissionRun attached with both tracked Rustfield missions")
	check(r.tracker != null and r.tracker.is_inside_tree() and r.tracker.hud == w.hud, "HUD tracker panel added (own layer, follows the HUD)")
	var e1 := _entry(r, "rf_ds_1")
	check((e1.get("site") as MissionSite) != null and String((e1["place"] as Dictionary)["name"]) != "", "scan step: marker site at %s" % (e1.get("place", {}) as Dictionary).get("name", ""))
	var marks := MissionRun.markers(get_tree())
	check(marks.size() == 2 and marks.all(func(m: Dictionary) -> bool: return bool(m["pin"])), "two pinned map markers")
	check(w.events.markers(false).size() >= 2, "markers reach the minimap / compass through RaidEvents.markers()")
	var row := MissionRun.briefing_row("rustfield")
	check(String(row["text"]).contains("Static on Channel 9") and String(row["text"]).contains("Crown Hunt"), "briefing row lists the tracked missions: %s" % row["text"])
	check(DeployBriefing.build_rows(w).any(func(x: Dictionary) -> bool: return String(x["key"]) == "missions"), "deploy briefing has a missions row")
	# Scan: stand in the ring for the scan time.
	_put_player(w, (e1["place"] as Dictionary)["pos"])
	r._tick_entry(e1, w.player, 3.0)
	check(Missions.step_index("rf_ds_1") == 0 and String(r.step_text(e1)).contains("50%"), "half a scan: %s" % r.step_text(e1))
	r._tick_entry(e1, w.player, 3.5)
	check(Missions.step_index("rf_ds_1") == 1, "scan done -> step 2 (reach)")
	_put_player(w, (e1["place"] as Dictionary)["pos"])
	r._tick_entry(e1, w.player, 0.2)
	check(Missions.is_done("rf_ds_1"), "reach done -> Static on Channel 9 complete")
	# Destroy: the named elite is spawned and tagged.
	var e2 := _entry(r, "rf_sk_2")
	var t: Variant = e2.get("target")
	check(t is EnemyRobot and (t as EnemyRobot).display_name == "The Scrap Prince" and (t as Node).has_meta("mission"), "named elite spawned: The Scrap Prince")
	var tracker := r.tracker
	tracker.refresh(true)
	check(tracker.visible and tracker.lines().size() >= 3, "tracker shows the missions (%d lines)" % tracker.lines().size())
	var compact := tracker.lines().size()
	tracker.toggle()
	check(tracker.lines().size() > compact, "J expands the checklist (%d -> %d lines)" % [compact, tracker.lines().size()])
	check(InputMap.has_action(MissionRun.TOGGLE_ACTION), "J action registered")
	tracker.toggle()
	w.minimap.set_full_open(true)
	tracker._place()
	check(tracker.is_expanded() and tracker.position.x > get_viewport().get_visible_rect().size.x * 0.4, "tactical map open: expanded, beside the map (pad friendly)")
	w.minimap.set_full_open(false)
	w.hud.visible = false
	tracker._place()
	check(not (tracker.get_parent() as CanvasLayer).visible, "hidden with the HUD")
	w.hud.visible = true
	tracker._place()
	tracker.toggle()
	(t as Node).queue_free()
	await _frames(1)
	r._tick_entry(e2, w.player, 0.2)
	check(Missions.step_index("rf_sk_2") == 1 and String(Missions.current_step("rf_sk_2")["kind"]) == "extract", "target down -> extract step")
	var out := r.finish(true)
	check(Missions.is_done("rf_sk_2") and Missions.unpaid().is_empty(), "extract finishes Crown Hunt and pays at run end: %s" % str(out))
	check(out.size() >= 2, "run-end lines for the LAST RUN board")
	w.queue_free()
	await _frames(3)

	# Recover: the item only counts if you extract with it.
	_fresh()
	GameState.extracts = 99
	(Missions.state()["done"] as Array).append("rf_ds_1")
	(Missions.state()["paid"] as Array).append("rf_ds_1")
	Missions.track("rf_ds_2")
	w = await _world()
	r = MissionRun.find(w)
	var e3 := _entry(r, "rf_ds_2")
	var site := e3.get("site") as MissionSite
	check(site != null and site.kind == "cache" and site.is_in_group(EventInteract.GROUP), "recover step: courier case spawned, interactable")
	check(MissionPlaces.open_at(w.world_info, site.global_position, 1.5), "case sits on open ground")
	check(String(site.ev_prompt(0.0)).contains("Courier black box"), "prompt names the item: %s" % site.ev_prompt(0.0))
	site.ev_interact(w.player)
	check(Missions.step_index("rf_ds_2") == 1 and (e3["carrying"] as Array).has("Courier black box"), "case cracked: carrying the box, extract next")
	r.finish(false)
	check(Missions.step_index("rf_ds_2") == 0 and not Missions.is_done("rf_ds_2"), "severed link: the box is lost, back to the recover step")
	w.queue_free()
	await _frames(3)
	w = await _world()
	r = MissionRun.find(w)
	e3 = _entry(r, "rf_ds_2")
	(e3["site"] as MissionSite).ev_interact(w.player)
	var cr0 := HubState.credits
	MissionRun.run_ended(w, true)
	check(Missions.is_done("rf_ds_2") and HubState.credits == cr0 + 400, "extracted with the box: Black Box done and paid")
	check(GameState.last_report.contains("Missions:"), "LAST RUN report has a missions line")
	# Extracting with the item while a later step is still open keeps it banked.
	_fresh()
	Missions.reset_state()
	Missions.track("sr_sd_4")
	Missions.set_step("sr_sd_4", 2)       # destroy done, recover done, extract left
	Missions.set_step("sr_sd_4", 2)
	var st_t := Missions.steps("sr_sd_4")
	check(String(st_t[1].get("kind", "")) == "recover", "sr_sd_4 has a recover step before the extract")
	Missions.bank_steps("sr_sd_4")
	MissionRun._drop_stale_items("sr_sd_4")
	check(Missions.step_index("sr_sd_4") == 2, "banked recover item is not rolled back at the next drop")
	Missions.set_step("sr_sd_4", 2)
	Missions.state()["progress"]["sr_sd_4"].erase("banked")
	MissionRun._drop_stale_items("sr_sd_4")
	check(Missions.step_index("sr_sd_4") == 1, "an unbanked item is still dropped (crash/closed game)")

	w.queue_free()
	await _frames(3)
	# A run cut short after the pickup (crash, closed game): the next run
	# starts back at the recover step, the box isn't magically in the cargo.
	_fresh()
	GameState.extracts = 99
	(Missions.state()["done"] as Array).append("rf_ds_1")
	Missions.track("rf_ds_2")
	Missions.advance("rf_ds_2")
	w = await _world()
	check(Missions.step_index("rf_ds_2") == 0 and String(Missions.current_step("rf_ds_2")["kind"]) == "recover", "a new run starts empty-handed: back to the recover step")
	w.queue_free()
	await _frames(3)
	# Other maps don't spawn this map's missions.
	_fresh()
	GameState.extracts = 99
	Missions.track("rf_ds_1")
	w = await _world("smelter_row")
	r = MissionRun.find(w)
	check(r != null and r.entries.is_empty() and MissionRun.markers(get_tree()).is_empty(), "Rustfield missions don't show on Smelter Row")
	var tr := r.tracker
	tr.refresh(true)
	check(tr.lines().size() == 2 and String(tr.lines()[1][0]).contains("other maps"), "tracker notes missions tracked elsewhere")
	w.queue_free()
	await _frames(3)
	_fresh()


# ----------------------------------------------------------------- screen
func _test_screen() -> void:
	print("-- Missions screen")
	_fresh()
	GameState.extracts = 0
	var layer := CanvasLayer.new()
	add_child(layer)
	var s := MissionsScreen.new()
	layer.add_child(s)
	await _frames(2)
	check(s.map_buttons.size() == Missions.map_ids().size(), "lists every map (%d)" % s.map_buttons.size())
	check((s.map_buttons["smelter_row"] as Button).text.begins_with("LOCKED"), "locked map says LOCKED and what opens it: %s" % (s.map_buttons["smelter_row"] as Button).text.replace("\n", " / "))
	check((s.map_buttons["moon_breakers"] as Button).text.begins_with("LOCKED"), "locked biome map shown")
	check(s.selected_map == "rustfield" and s.mission_buttons.size() == 7, "Rustfield chains listed (%d missions)" % s.mission_buttons.size())
	check(s.selected_mission == "rf_ds_1", "first playable mission selected")
	check(s._track_button != null and not s._track_button.disabled, "TRACK button enabled")
	s._track_button.pressed.emit()
	check(Missions.is_tracked("rf_ds_1") and s._track_button.text == "UNTRACK", "TRACK tracks it")
	s.select_mission("rf_ds_3")
	check(s._track_button.disabled, "locked mission can't be tracked")
	s.select_map("the_underworks")
	check(s.mission_buttons.size() == 7 and Missions.status(s.selected_mission) == "locked", "new map's missions listed as locked")
	var closed := [false]
	s.closed.connect(func() -> void: closed[0] = true)
	var ev := InputEventAction.new()
	ev.action = "ui_cancel"
	ev.pressed = true
	Input.parse_input_event(ev)
	await _frames(2)
	check(closed[0], "Esc closes the screen")
	layer.queue_free()
	var b := MissionsScreen.bay_button(self)
	check(b.text.begins_with("MISSIONS"), "mech bay button: %s" % b.text)
	b.free()
	await _frames(1)
	_fresh()
