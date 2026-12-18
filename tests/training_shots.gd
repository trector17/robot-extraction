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
	var cr0 := HubState.credits
	_check(Training.current() == "purpose", "new pilot starts on WHY YOU'RE HERE")
	_check(Training.count() == 10, "10 missions")

	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(10)
	var coach: TrainingCoach = g.get_node_or_null("TrainingCoach")
	_check(coach != null, "garage adds the training coach")
	_check(coach.card.visible and coach.title_label.text == "WHY YOU'RE HERE", "card shows the purpose briefing")
	_check(coach.target() == coach.got_it, "ring points at GOT IT")
	await _save("01-purpose")

	coach.got_it.pressed.emit()
	await _frames(2)
	_check(Training.current() == "slot", "GOT IT -> BUILD slots")
	_check(coach.target() == (g.get("slot_rows") as Dictionary)["chassis"], "ring on the chassis slot")
	await _save("02-build-slots")

	g.call("select_slot", "weapon_r")
	_check(await _advance("slot"), "picking a slot completes it")
	_check(Training.current() == "fit", "-> FIT A PART")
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
	_check(Training.current() == "gadgets", "-> GADGETS")
	_check(coach.target() != null and coach.target().name == "GadgetsButton", "ring on the GADGETS button")
	await _save("04-gadgets")

	var belt := GadgetBeltPanel.open(g)
	_check(await _advance("gadgets"), "opening the belt completes GADGETS")
	belt.closed.emit()
	await _frames(2)
	_check(Training.current() == "inventory", "-> INVENTORY")
	_check(coach.target() is Button and (coach.target() as Button).text == "INVENTORY", "ring on INVENTORY")
	await _save("05-inventory")

	var inv: InventoryScreen = g.call("open_inventory")
	_check(await _advance("inventory"), "opening the inventory completes it")
	inv.closed.emit()
	await _frames(2)
	_check(Training.current() == "workshop", "-> WORKSHOP")
	await _save("06-workshop-ring")

	g.call("set_mode", "workshop")
	_check(await _advance("workshop"), "WORKSHOP mode completes it")
	_check(Training.current() == "salvage", "-> SALVAGE BAY")
	await _frames(3)
	await _save("07-salvage-in-workshop")

	g.call("_open_salvage_bay")
	_check(await _advance("salvage"), "opening the Salvage Bay completes it")
	for sb in g.find_children("*", "SalvageBay", true, false):
		(sb as SalvageBay).closed.emit()
	await _frames(2)
	_check(Training.current() == "paint", "-> PAINT")
	g.call("set_mode", "paint")
	_check(await _advance("paint"), "PAINT mode completes it")
	_check(Training.current() == "pilot", "-> PILOT")
	await _save("08-pilot")
	var ps := PilotScreen.open_over(g)
	_check(await _advance("pilot"), "opening PILOT completes it")
	ps.closed.emit()
	g.call("set_mode", "build")
	await _frames(3)
	_check(Training.current() == "link", "-> LINK IN")
	_check(coach.target() == g.get("deploy_button"), "ring on LINK IN")
	await _save("09-link-in")

	Training.set_collapsed(true)
	coach.call("_refresh")
	await _frames(2)
	_check(coach.pill.visible and not coach.card.visible, "Hide folds the card to a pill")
	await _save("10-folded")
	Training.set_collapsed(false)
	_check(HubState.credits - cr0 == 9 * Training.REWARD, "paid %d Cr for 9 missions (got %d)" % [9 * Training.REWARD, HubState.credits - cr0])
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
	HubState.flags[Training.FLAG] = {"done": ["purpose", "slot", "fit"]}
	HubState.flags[FirstRun.FLAG] = {"done": ["link"], "intro": true}
	GameState.runs = 1
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(20)
	var tb: Node3D = hub.module("training_board")
	_check(tb != null, "hub loads the training board module")
	var txt := String(tb.call("board_text"))
	_check(txt.contains("MECH BAY TRAINING  3 / 10") or txt.contains("4 / 10"), "board column counts missions: " + txt.get_slice("\n", 0))
	_check(txt.contains(">>  GADGETS: the belt"), "board marks GADGETS as next")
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
