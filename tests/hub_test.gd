extends Node
## Automated test for the overworld hub. Builds the real hub scene, checks
## the core (wallet, pilot, link rig, modules), then runs every module test
## in tests/hub/*.gd. Each module test is a script with:
##   static func run(t: Node, hub: Hub) -> void   (may await)
## and calls t.check(condition, "what") for each check.
##
## Run headless:  godot --headless --path . res://tests/hub_test.tscn
## Uses separate save files, so your real saves are untouched.

const HubScript := preload("res://scripts/hub/hub.gd")
const TEST_DIR := "res://tests/hub/"

var failures: int = 0
var checks: int = 0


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


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	print("== Scrapline hub test ==")
	HubEvents.enabled = false   # C101: base prices / purses / fees (tests/c101_hub_events_test covers events)
	GameState.save_path = "user://hub_test_game.json"
	GameState.new_game()
	HubState.save_path = "user://hub_test_hub.json"
	HubState.new_game()

	# Wallet and ledger
	check(HubState.credits == HubState.START_CREDITS, "new pilot starts with %d Credits" % HubState.START_CREDITS)
	check(not HubState.change("credits", -999999, "test"), "cannot overspend Credits")
	check(HubState.change("credits", -50, "test_spend") and HubState.credits == HubState.START_CREDITS - 50, "spending Credits works")
	check(HubState.ledger_total("credits", "test_spend") == -50, "ledger records reason codes")
	var bought := HubState.buy_chips(100)
	check(bought == 100 and HubState.chips == 100, "buy 100 Chips with Credits")
	var got := HubState.cash_out_chips(100)
	check(got == 90 and HubState.chips == 0, "cash out 100 Chips for 90 Credits (10% fee)")
	HubState.set_profile({"callsign": "  X  "})
	check(String(HubState.profile["callsign"]) == "Rookie", "too-short callsign falls back to Rookie")
	HubState.set_profile({"callsign": "Sparks", "jacket": 3})
	check(String(HubState.profile["callsign"]) == "Sparks" and int(HubState.profile["jacket"]) == 3, "profile saves callsign and look")
	HubState.load_game()
	check(String(HubState.profile["callsign"]) == "Sparks", "profile survives save and load")
	HubState.profile["created"] = true
	HubState.save_game()

	# Hub scene
	var hub: Hub = HubScript.new()
	add_child(hub)
	await frames(10)
	check(hub.pilot != null and is_instance_valid(hub.pilot), "pilot spawned")
	check(hub.zone_at(hub.pilot.global_position) == "pilot_bay", "a new pilot (no home base) spawns in the public Pilot Bay")
	# home: the rest of the suite runs as a home owner with every station built.
	HomeBase.debug_unlock_all()
	hub.pilot.global_position = Hub.spawn_point()
	await frames(4)
	check(hub.zone_at(hub.pilot.global_position) == "base", "a home owner spawns inside the Base")
	var its := get_tree().get_nodes_in_group("hub_interactable")
	check(its.size() >= 1, "hub has interactables (%d)" % its.size())
	check(hub.pilot.nearest != null and hub.pilot.nearest.prompt.contains("link rig"), "pilot spawns next to the link rig")
	var start := hub.pilot.global_position
	await frames(30)
	check(hub.pilot.global_position.y > -0.5 and hub.pilot.global_position.distance_to(start) < 1.0, "pilot stands on the floor")
	var w := HubUI.window("Test")
	hub.open_panel(w["root"])
	check(hub.is_panel_open() and not hub.pilot.controls_enabled, "opening a panel freezes the pilot")
	w["root"].emit_signal("close_requested")
	await frames(2)
	check(not hub.is_panel_open() and hub.pilot.controls_enabled, "closing a panel frees the pilot")
	# In-world focus + clicking a 3D object through a real raycast
	var probe := Node3D.new()
	probe.position = Vector3(0, 1, 30)
	hub.add_child(probe)
	var hits: Array = []
	var clk := HubClickable.make(probe, Vector3(0.5, 0.5, 0.5), Vector3.ZERO, "Probe", func(b: int, _p: Vector3) -> void: hits.append(b))
	hub.focus_view(self, Hub.view(Vector3(0, 1, 32), Vector3(0, 1, 30)), "hint", func() -> void: hits.append(-1), 0.0)
	await frames(3)
	check(hub.is_focused() and not hub.pilot.controls_enabled, "focus_view takes the camera and freezes the pilot")
	# A second focus request (e.g. table -> wheel hand-off) must keep the pilot frozen.
	hub.focus_view(self, Hub.view(Vector3(0, 1, 32), Vector3(0, 1, 30)), "hint", func() -> void: hits.append(-1), 0.0)
	await frames(1)
	check(hub.is_focused() and not hub.pilot.controls_enabled, "re-focusing while focused keeps the pilot frozen")
	var centre := hub.get_viewport().get_visible_rect().size / 2
	var pick := hub.pick_clickable(centre)
	check(not pick.is_empty() and pick["clickable"] == clk, "raycast from the focus camera finds the clickable under the cursor")
	clk.click(MOUSE_BUTTON_LEFT)
	check(hits.has(MOUSE_BUTTON_LEFT), "clicking a clickable fires its callback")
	hub.end_focus(0.0)
	await frames(2)
	check(not hub.is_focused() and hub.pilot.controls_enabled and hits.has(-1), "end_focus returns to the pilot and runs on_exit")
	check(HubChips.breakdown(726) == [500, 100, 100, 25, 1], "chip breakdown uses the fewest chips")
	var st := HubChips.build_stack(probe, 130, Vector3.ZERO)
	check(st.get_child_count() == 3 and HubChips.stack_amount(st) == 130, "chip stack builds one chip per denomination piece")
	probe.queue_free()
	print("  modules loaded: ", hub.modules.keys())

	# Module tests
	var dir := DirAccess.open(TEST_DIR)
	if dir:
		var files: Array = []
		for f in dir.get_files():
			var n := String(f).replace(".remap", "")
			if n.ends_with(".gd") and not files.has(n):
				files.append(n)
		files.sort()
		for f in files:
			print("-- ", f)
			var scr: Script = load(TEST_DIR + f)
			if scr == null:
				check(false, "load %s" % f)
				continue
			await scr.run(self, hub)
			hub.close_panel()

	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
