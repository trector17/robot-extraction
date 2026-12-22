extends Node
## Mech bay training missions (Training + TrainingCoach + the Pilot Bay
## board column): walks the whole chain through the real garage and hub,
## checks each mission completes on its action and pays once, and saves
## screenshots when a renderer is present:
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver vulkan res://tests/training_shots.tscn -- --dir=/tmp/training
## Headless it only runs the checks.

const GarageScript := preload("res://scripts/garage/garage.gd")
const HubScript := preload("res://scripts/hub/hub.gd")

var dir := "/tmp/training"
var fails := 0
var passes := 0
var shots := true


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if ok:
		passes += 1
		print("  PASS  ", what)
	else:
		fails += 1
		print("  FAIL  ", what)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	if not shots:
		return
	await _frames(3)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img == null:
		return
	var path := dir.path_join("training-%s.png" % name)
	img.save_png(path)
	print("saved ", path)


## Waits until the coach shows GOT IT (it polls 5x/s).
func _got_it_shows(coach: TrainingCoach) -> bool:
	for i in 400:
		if coach.got_it.visible:
			return true
		await _frames(1)
	return false


## Waits until the current mission moves on from `from` (coach polls 5x/s).
func _advance(from: String) -> bool:
	for i in 400:
		if Training.current() != from:
			return true
		await _frames(1)
	return false


func _run() -> void:
	print("== Training missions ==")
	shots = DisplayServer.get_name() != "headless"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	if shots:
		DirAccess.make_dir_recursive_absolute(dir)
		DisplayServer.window_set_size(Vector2i(1600, 900))
	GameState.save_path = "user://training_save.json"
	HubState.save_path = "user://training_hub.json"
	LootVault.save_path = "user://training_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	# A few spare parts so "fit a part" has choices.
	for id in ["ion_laser", "buzz_saw", "walker_legs", "scav_logic"]:
		if PartDB.parts.has(id):
			GameState.add_part(id, 0.9)
	_check(Training.current() == "purpose", "new pilot starts on WHY YOU'RE HERE")
	_check(Training.count() == 26, "26 missions")
	_check(Training.groups() == ["START", "BUILD", "WORKSHOP", "PAINT", "INVENTORY", "SALVAGE BAY", "GADGETS", "PILOT", "LINK IN"], "tabs in top-bar order, LINK IN last")

	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(10)
	var coach: TrainingCoach = g.get_node_or_null("TrainingCoach")
	_check(coach != null, "garage adds the training coach")
	_check(coach.card.visible and coach.title_label.text == "WHY YOU'RE HERE", "card shows the purpose briefing")
	_check(coach.target() == coach.got_it, "ring points at GOT IT")
	_check(not coach.back_button.visible, "no BACK on the first step")
	await _save("01-purpose")

	coach.got_it.pressed.emit()
	await _frames(2)
	_check(Training.current() == "slot", "GOT IT -> BUILD slots")
	_check(coach.explain_label.text.begins_with("The BUILD tab is where you BUILD your robot"), "BUILD text wording")
	_check(coach.target() == (g.get("slot_rows") as Dictionary)["chassis"], "ring on the chassis slot")
	# BACK rereads the previous step; NEXT returns.
	_check(coach.back_button.visible, "BACK shows from step 2")
	coach.back_button.pressed.emit()
	await _frames(2)
	_check(coach.title_label.text == "WHY YOU'RE HERE" and coach.next_button.visible and not coach.got_it.visible, "BACK shows the purpose step again")
	coach.got_it.pressed.emit()
	_check(Training.current() == "slot", "GOT IT does nothing while rereading")
	coach.next_button.pressed.emit()
	await _frames(2)
	_check(coach.title_label.text == "BUILD: YOUR ROBOT" and not coach.next_button.visible, "NEXT returns to the current step")
	await _save("02-build-slots")

	g.call("select_slot", "weapon_r")
	_check(await _advance("slot"), "picking a slot completes it")
	_check(Training.current() == "fit", "-> FIT A PART")
	_check(coach.explain_label.text.contains("not currently fitted to a stored bot") and not coach.explain_label.text.contains("BUDGET"), "fit text: stash wording, no budgets")
	await _save("03-fit-part")

	var fit_uid := ""
	for u in GameState.instances_of("ion_laser") + GameState.instances_of("buzz_saw"):
		if not GameState.is_equipped(String(u["uid"])):
			fit_uid = String(u["uid"])
			break
	_check(fit_uid != "", "a spare arm weapon to fit")
	var err := String(g.call("equip_part", fit_uid, "weapon_r"))
	_check(err == "", "fitted it (%s)" % err)
	_check(await _advance("fit"), "fitting completes FIT A PART")
	_check(Training.current() == "hover", "-> READ A PART")
	_check(coach.got_it.visible, "hover step offers GOT IT (no mouse needed)")
	coach.got_it.pressed.emit()
	await _frames(2)

	# Budgets: a loaned part breaks the budget, then the player fixes it.
	_check(Training.current() == "budget", "-> BUDGETS right after fitting")
	await _frames(3)
	var bp := Training.practice("budget")
	_check(bp.has("uid"), "budget step loaned a power-hungry part: %s" % str(bp))
	var old_uid := String(GameState.equipped.get(String(bp.get("slot", "")), ""))
	if bp.has("uid"):
		_check(coach.todo_label.text.contains(PartDB.part_name(String(bp["id"]))), "todo names the loaned part")
		err = String(g.call("equip_part", String(bp["uid"]), String(bp["slot"])))
		_check(err == "", "fitted the loaned part (%s)" % err)
		_check(Training.over_budget(), "the build is over budget")
		_check(await _advance("budget"), "going over budget completes BUDGETS")
		_check(Training.current() == "budget_fix", "-> OVER BUDGET")
		await _save("04-over-budget")
		err = String(g.call("equip_part", old_uid, String(bp["slot"])))
		_check(err == "", "refitted the old part (%s)" % err)
		_check(await _advance("budget_fix"), "back under budget completes it")
	_check(Training.current() == "loadouts", "-> SAVED LOADOUTS")
	Customize.save_loadout(0)
	_check(await _advance("loadouts"), "saving a loadout completes it")
	for id in ["bonuses", "deploymap", "deploy"]:
		_check(Training.current() == id, "-> " + id)
		_check(coach.got_it.visible, id + " has GOT IT")
		coach.got_it.pressed.emit()
		await _frames(2)

	# Workshop, sub-tab by sub-tab.
	_check(Training.current() == "workshop", "-> WORKSHOP")
	_check(not coach.got_it.visible, "WORKSHOP needs the tab opened before GOT IT")
	g.call("set_mode", "workshop")
	_check(await _got_it_shows(coach), "GOT IT once WORKSHOP is open")
	coach.got_it.pressed.emit()
	await _frames(5)
	var wp: TabContainer = g.get("workshop_panel")
	_check(Training.current() == "ws_repair", "-> REPAIR")
	await _frames(5)
	_check(String(wp.call("current_key")) == "repair", "coach opened the Repair tab")
	var rp := Training.practice("ws_repair")
	_check(rp.has("uid") and float(GameState.get_instance(String(rp["uid"]))["condition"]) < 1.0, "a worn practice part is there")
	_check(String(wp.call("repair_part", String(rp.get("uid", "")))) == "", "repair practice part")
	_check(await _advance("ws_repair"), "repairing completes REPAIR")
	await _frames(5)
	_check(String(wp.call("current_key")) == "fuse", "coach opened the Fuse tab")
	var fp := Training.practice("ws_fuse")
	_check(fp.has("uid") and bool(Workshop.fuse_plan(String(fp["uid"]))["ready"]), "fuse fodder handed out")
	_check(String(wp.call("fuse_part", String(fp.get("uid", "")))) == "", "fuse practice part")
	_check(await _advance("ws_fuse"), "fusing completes FUSE")
	await _frames(5)
	var rf := Training.practice("ws_refine")
	_check(rf.has("uid"), "a part to refine")
	_check(String(wp.call("refine_part", String(rf.get("uid", "")))) == "", "refine it")
	_check(await _advance("ws_refine"), "refining completes REFINE")
	_check(Training.current() == "ws_affixes", "-> AFFIXES")
	coach.got_it.pressed.emit()
	await _frames(5)
	var bk := Training.practice("ws_breakdown")
	_check(bk.has("uid"), "a spare to break down")
	_check(String(wp.call("breakdown_part", String(bk.get("uid", "")), true)) == "", "break it down")
	_check(await _advance("ws_breakdown"), "breaking down completes it")
	for id in ["ws_fabricate", "ws_salvage", "ws_research", "ws_companion"]:
		_check(Training.current() == id, "-> " + id)
		await _frames(3)
		_check(String(wp.call("current_key")) == Training.workshop_tab(id), id + " tab opened")
		coach.got_it.pressed.emit()
		await _frames(2)
	await _save("05-workshop")

	# The other tabs: open, look, GOT IT.
	for id in ["paint", "inventory", "salvage", "gadgets", "pilot"]:
		_check(Training.current() == id, "-> " + id)
		_check(not coach.got_it.visible, id + ": GOT IT waits for the tab")
		g.call("set_mode", id)
		_check(await _got_it_shows(coach), id + ": GOT IT once open")
		coach.got_it.pressed.emit()
		await _frames(2)
	_check(Training.current() == "link", "-> LINK IN")
	_check(coach.todo_label.text.contains("BUILD"), "LINK IN asks to go back to BUILD")
	g.call("set_mode", "build")
	await _frames(3)
	_check(coach.target() == g.get("deploy_button"), "ring on LINK IN")
	await _save("09-link-in")

	Training.set_collapsed(true)
	coach.call("_refresh")
	await _frames(2)
	_check(coach.pill.visible and not coach.card.visible, "Hide folds the card to a pill")
	await _save("10-folded")
	Training.set_collapsed(false)
	_check(Training.done_count() == 25, "25 of 26 missions done before the first raid")
	var cr1 := HubState.credits
	Training.mark("link")
	_check(HubState.credits == cr1 + Training.REWARD, "each mission pays %d Cr" % Training.REWARD)
	_check(not Training.mark("paint"), "a mission pays only once")

	# Already-raided pilots: LINK IN is done.
	GameState.runs = 1
	_check(Training.is_done("link") and Training.complete(), "a pilot with a run has LINK IN done")
	g.queue_free()
	await _frames(3)

	# Skip hides the coach.
	GameState.runs = 0
	HubState.flags[Training.FLAG] = {"done": ["purpose"]}
	var g2: Node = GarageScript.new()
	add_child(g2)
	await _frames(4)
	var c2: TrainingCoach = g2.get_node("TrainingCoach")
	c2.skip_button.pressed.emit()
	_check(c2.visible, "first Skip click only arms it")
	c2.skip_button.pressed.emit()
	await _frames(2)
	_check(not c2.visible and Training.current() == "", "second Skip click hides training")
	g2.queue_free()
	await _frames(3)

	# Pilot Bay board column.
	HubState.flags[Training.FLAG] = {"done": ["purpose", "slot", "fit"], "v2": true}   # v2: skip the legacy migration (runs = 1 below would mark everything done)
	HubState.flags[FirstRun.FLAG] = {"done": ["link"], "intro": true}
	GameState.runs = 1
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(20)
	var tb: Node3D = hub.module("training_board")
	_check(tb != null, "hub loads the training board module")
	var txt := String(tb.call("board_text"))
	_check(txt.contains("MECH BAY TRAINING  4 / 26"), "board column counts missions: " + txt.get_slice("\n", 0))
	_check(txt.contains("[x]  START") and txt.contains(">>  BUILD  2/9"), "board rows are tabs, BUILD in progress: " + txt)
	(hub.module("first_run") as Node).call("read")
	await _frames(60)
	await _save("11-pilot-bay-board")
	hub.end_focus(0.0)
	HubState.flags[Training.FLAG]["skipped"] = true
	tb.call("use_plate")
	_check(not Training.skipped(), "the TRAINING floor plate turns training back on")

	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	print("== %d/%d checks passed ==" % [passes, passes + fails])
	get_tree().quit(1 if fails > 0 else 0)
