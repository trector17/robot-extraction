extends Node
## C126 (playtest 2 RAID-6, RAID-7, TAGBJ-3):
##   - a junkyard bot run is never told it risks equipped parts or Recall
##     Tags: gate sign, gate banner/log, hold prompt, stake line, Red Yard
##     entry log and the quit confirm all say "haul only"
##   - the quit confirm (D7) lists the wear and the gadget belt you'd lose,
##     and in the Red Yard names the equipped parts that would go
##   - "Keep playing" on the quit confirm closes the pause menu and unpauses
## Run headless:  godot --headless --path . res://tests/c126_risk_text_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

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
		await get_tree().physics_frame


func _new_world() -> DeployWorld:
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(10)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	return w


func _teleport(w: DeployWorld, pos: Vector3) -> void:
	w.player.global_position = pos + Vector3(0, 0.4, 0)
	w.player.velocity = Vector3.ZERO
	await _frames(3)
	await get_tree().process_frame
	await get_tree().process_frame


func _log(w: DeployWorld) -> String:
	return "\n".join(w.hud.log_history.map(func(e: Dictionary) -> String: return String(e["text"])))


func _sign(g: RedGate) -> String:
	var out := ""
	for c in g.get_node("WarningSign").get_children():
		if c is Label3D:
			out += (c as Label3D).text + "\n"
	return out


func _gate(w: DeployWorld) -> Array:
	var gate: Array = (MapDB.zone(w.map_id, "red")["gates"] as Array)[1]
	for g in w.red_gates:
		if absf(g.gate_x - float(gate[0])) < 0.5:
			return [g, float(gate[0]), float(gate[1])]
	return []


func _run() -> void:
	print("== C126 risk text test ==")
	GameState.save_path = "user://c126_test_save.json"
	var lv := get_node_or_null("/root/LootVault")
	if lv:
		lv.set("save_path", "user://c126_test_vault.json")
	GameState.new_game()

	# 1. Junkyard bot: haul-only wording everywhere.
	GameState.deploying_junk = true
	var w := await _new_world()
	var ga := _gate(w)
	var rg: RedGate = ga[0]
	var gx: float = ga[1]
	var gz: float = ga[2]
	var sign := _sign(rg)
	check(sign.find("EQUIPPED") < 0 and sign.find("RECALL") < 0 and sign.find("HAUL ONLY") >= 0, "junk: gate sign risks only the haul: '%s'" % sign.replace("\n", " | "))
	await _teleport(w, Vector3(gx, 0, gz + 8))
	var prompt := ""
	for _i in 20:
		await get_tree().physics_frame
		prompt = w.player.prompt_text
		if prompt.find("Death here") >= 0:
			break
	check(prompt.find("never lost") >= 0 and prompt.find("lose equipped") < 0 and prompt.find("Recall Tag") < 0, "junk: hold prompt: '%s'" % prompt.replace("\n", " | "))
	check(prompt.find("haul only") >= 0 and prompt.find("fitted") < 0, "junk: stake line says haul only")
	rg.unseal()
	await _teleport(w, Vector3(gx, 0, gz - 8))
	check(w.committed_red, "(setup) junk bot committed to the Red Yard")
	var lg := _log(w)
	check(lg.find("equipped parts (") < 0 and lg.find("Recall Tag") < 0, "junk: no Red Yard log line threatens parts or names Recall Tags")
	check(lg.find("junkyard bot parts are never lost") >= 0, "junk: Red Yard entry log says junk parts are never lost")
	var warn := PauseMenu.quit_warning()
	check(String(warn[0]) == "Quit = haul lost" and String(warn[1]).find("equipped parts lost") < 0 and String(warn[1]).find("costs nothing") >= 0, "junk: Red Yard quit confirm only costs the haul")
	w.run_over = true
	w.queue_free()
	await _frames(5)
	GameState.deploying_junk = false

	# 2. Own bot, Outer Yard: the confirm lists the wear and the belt.
	GameState.new_game()
	w = await _new_world()
	var belt := PauseMenu.belt_line()
	warn = PauseMenu.quit_warning()
	var body := String(warn[1])
	var wear := "-%d%% condition" % PauseMenu.wear_pct()
	check(PauseMenu.wear_pct() == int(round(GameState.WEAR_SEVERED * 100.0)), "wear on a quit = WEAR_SEVERED (%d%%)" % PauseMenu.wear_pct())
	check(body.find(wear) >= 0, "Outer Yard confirm names the wear: %s" % wear)
	check(belt != "" and body.find("Gadget belt lost: " + belt) >= 0, "Outer Yard confirm lists the belt: %s" % belt)
	GadgetStock.belt()  # normalised
	var saved_belt: Array = GameState.gadget_belt.duplicate(true)
	GameState.gadget_belt = GadgetStock.empty_belt()
	check(String(PauseMenu.quit_warning()[1]).find("Gadget belt: empty") >= 0, "empty belt: the confirm says there is nothing to lose")
	GameState.gadget_belt = saved_belt

	# 3. "Keep playing" closes the menu and unpauses (RAID-7).
	PauseMenu.open()
	PauseMenu._quit_button.pressed.emit()
	check(PauseMenu.confirm_page.visible and PauseMenu._confirm_back.text == "Keep playing", "Quit opens the confirm")
	PauseMenu._confirm_back.pressed.emit()
	check(not PauseMenu.is_open and not get_tree().paused and not w.run_over, "Keep playing resumes the run")
	PauseMenu.open()
	PauseMenu._menu_button.pressed.emit()
	check(PauseMenu.confirm_page.visible and PauseMenu._confirm_go.text == "Sever link and return" and PauseMenu._menu_button.text.contains("link severed"), "Return to main menu mid-run asks first, like quitting")
	PauseMenu._confirm_back.pressed.emit()
	check(not PauseMenu.is_open and not w.run_over, "Keep playing from that confirm resumes the run")

	# 4. Red Yard: the confirm names the parts that would go.
	ga = _gate(w)
	rg = ga[0]
	rg.unseal()
	await _teleport(w, Vector3(gx, 0, gz - 8))
	check(w.committed_red, "(setup) own bot committed to the Red Yard")
	warn = PauseMenu.quit_warning()
	body = String(warn[1])
	var lost := RunGuard.preview_losses(w.map_id, "red", w.player.loadout)
	var first := "%s (%s)" % [PartDB.part_name(String(lost[0]["id"])), PartDB.SLOT_LABELS.get(String(lost[0]["slot"]))] if not lost.is_empty() else ""
	check(not lost.is_empty() and body.find("Equipped parts lost: ") >= 0 and body.find(first) >= 0, "Red Yard confirm names the lost parts (%s)" % first)
	check(body.find("the parts you keep come home " + wear) >= 0 and body.find("Gadget belt lost") >= 0, "Red Yard confirm names wear and belt")
	# A mid-run field swap changes what is worn, but a quit settles back to
	# the deployed build first: the preview must name the deployed parts.
	var deployed: Dictionary = w.player.loadout.duplicate()
	var worn := {}
	for sl in PartDB.SLOTS:
		worn[sl] = ""
	w.player.loadout = worn
	var swapped := String(PauseMenu.quit_warning()[1])
	check(swapped.find(first) >= 0 and swapped.find("Equipped parts lost: none") < 0, "field-swapped bot: the confirm previews the deployed build (%s)" % first)
	w.player.loadout = deployed
	var stash := GameState.inventory.size()
	w.sever_on_quit()
	check(stash - GameState.inventory.size() == lost.size(), "the preview matched the real quit: %d parts lost" % lost.size())
	w.queue_free()
	await _frames(5)

	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
