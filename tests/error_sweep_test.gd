extends Node
## C119 script-error sweep driver: hub -> garage -> yard -> garage -> hub
## swaps through the real main scene, plus the mesh-rebuild paths that used to
## spam deferred auto_surface errors. A Logger counts engine/script errors and
## the test fails on the C119 ones (freed lambda captures, deferred calls on
## freed objects).
##
## Run: godot --headless --path . res://tests/error_sweep_test.tscn

const MainScript := preload("res://scripts/main.gd")

var failures: int = 0
var checks: int = 0
var main: Node
var errors: Array[String] = []


class ErrorCounter extends Logger:
	var sink: Array[String]

	func _init(into: Array[String]) -> void:
		sink = into

	func _log_error(function: String, _file: String, _line: int, code: String, rationale: String, _editor_notify: bool, _error_type: int, _script_backtrace: Array[ScriptBacktrace]) -> void:
		var msg := rationale if rationale != "" else code
		if msg.contains("Lambda capture") or msg.contains("Error calling deferred method") or function.contains("deferred"):
			sink.append(msg)

	func _log_message(_message: String, _error: bool) -> void:
		pass


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func mark(s: String) -> void:
	printerr("  ---- ", s)


func _ready() -> void:
	OS.add_logger(ErrorCounter.new(errors))
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _scene() -> String:
	return String(main.current.name) if main and main.current else ""


func _wait_scene(scene_name: String, timeout: float = 10.0) -> bool:
	var t := 0.0
	while _scene() != scene_name and t < timeout:
		await _frames(1)
		t += get_process_delta_time()
	await _frames(3)
	return _scene() == scene_name


func _esc() -> void:
	var ev := InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.physical_keycode = KEY_ESCAPE
	ev.pressed = true
	Input.parse_input_event(ev)
	await _frames(2)
	var up := ev.duplicate() as InputEventKey
	up.pressed = false
	Input.parse_input_event(up)
	await _frames(3)
	await _poke()


## A mouse move and click after an overlay closes: the testers saw the freed
## capture on "the next input".
func _poke() -> void:
	for pos in [Vector2(400, 300), Vector2(800, 450), Vector2(1200, 200)]:
		var mm := InputEventMouseMotion.new()
		mm.position = pos
		mm.global_position = pos
		Input.parse_input_event(mm)
		await _frames(1)
	var k := InputEventKey.new()
	k.keycode = KEY_SHIFT
	k.pressed = true
	Input.parse_input_event(k)
	await _frames(1)
	k = k.duplicate()
	k.pressed = false
	Input.parse_input_event(k)
	await _frames(2)


## Playtest 2 SCREEN-12 / TAGBJ-10 triggers: open and close each mech-bay
## overlay (Pilot screen, Salvage Bay, Inventory, Gadget Belt) with Esc,
## right-click a stash card, save and load a loadout.
func _overlays_open(g: Node) -> int:
	var n := 0
	for c in g.get_children():
		if c is CanvasLayer and (c as CanvasLayer).layer == 10 and not c.is_queued_for_deletion():
			n += 1
	if g.has_method("tab_screen") and g.call("tab_screen") != null:
		n += 1  # INVENTORY / SALVAGE BAY / GADGETS / PILOT are bay tabs now
	return n


func _garage_overlays() -> void:
	var g: Node = main.current
	var before := errors.size()
	mark("pilot screen")
	PilotScreen.open_over(g)
	await _frames(5)
	check(_overlays_open(g) == 1, "Pilot screen opens")
	await _esc()
	check(_overlays_open(g) == 0, "Esc closes the Pilot screen")
	await _secs(0.3)
	mark("salvage bay")
	g.call("_open_salvage_bay")
	await _frames(5)
	check(_overlays_open(g) == 1, "Salvage Bay opens")
	await _esc()
	check(_overlays_open(g) == 0, "Esc closes the Salvage Bay (SCREEN-9)")
	await _secs(0.3)
	mark("gadget belt")
	GadgetBeltPanel.open(g)
	await _frames(5)
	await _esc()
	check(_overlays_open(g) == 0, "Esc closes the Gadget Belt")
	await _secs(0.3)
	mark("inventory")
	var inv: Node = g.call("open_inventory")
	await _frames(5)
	inv.call("close")
	await _frames(2)
	await _poke()
	await _secs(0.3)
	mark("right-click card")
	var uid := String((GameState.inventory[0] as Dictionary).get("uid", ""))
	g.call("_on_card_right_clicked", uid)
	await _frames(5)
	await _poke()
	g.call("set_mode", "build")
	await _frames(3)
	mark("loadouts")
	var lp: Node = g.get("loadout_panel")
	lp.call("save_slot", 0)
	await _frames(3)
	lp.call("load_slot", 0)
	await _frames(3)
	g.call("refresh_all")
	await _secs(0.5)
	check(errors.size() == before, "mech-bay overlays open/close cleanly (%s)" % str(errors.slice(before, before + 3)))


func _run() -> void:
	print("== Error sweep test ==")
	GameState.save_path = "user://sweep_test_save.json"
	GameState.new_game()
	var hub_state := get_node_or_null("/root/HubState")
	if hub_state:
		hub_state.set("save_path", "user://sweep_test_hub.json")
		hub_state.call("new_game")
	var vault := get_node_or_null("/root/LootVault")
	if vault:
		vault.set("save_path", "user://sweep_test_loot.json")
		vault.call("new_game")

	main = MainScript.new()
	add_child(main)
	check(await _wait_scene("Hub"), "boots into the hub")
	await _secs(1.0)
	mark("hub -> garage")
	GameState.request_scene("garage")
	check(await _wait_scene("Garage"), "hub -> garage")
	await _secs(1.0)
	await _garage_overlays()
	mark("garage -> yard (sever)")
	GameState.deploy(false)
	check(await _wait_scene("Yard"), "garage -> yard")
	await _secs(0.5)
	var player: Node = main.current.get("player")
	player.call("take_hit", "core", 99999.0, "kinetic", null)
	check(await _wait_scene("Garage"), "severed run returns to the garage")
	mark("garage -> yard (junk)")
	GameState.deploy(true)
	check(await _wait_scene("Yard"), "garage -> yard")
	await _secs(0.5)
	mark("end_run")
	main.current.call("end_run", true)
	for i in 12:
		await _secs(0.25)
		mark("tick %d %s" % [i, _scene()])
	check(await _wait_scene("Garage"), "yard -> garage")
	await _secs(1.0)
	mark("garage -> hub")
	GameState.request_scene("hub")
	check(await _wait_scene("Hub"), "garage -> hub")
	await _secs(1.0)
	# A hub toast still on screen when the hub is freed: its expiry timer used
	# to call a lambda whose captured label was gone.
	main.current.call("toast", "sweep toast", 0.6)
	# Meshes and lights freed in the frame they were added: the deferred
	# SurfaceMats / Settings passes used to get a freed Object.
	for i in 5:
		var mi := MeshInstance3D.new()
		mi.mesh = BoxMesh.new()
		mi.material_override = StandardMaterial3D.new()
		main.current.add_child(mi)
		var li := OmniLight3D.new()
		main.current.add_child(li)
		mi.free()
		li.free()
	await _frames(2)
	mark("hub -> garage again")
	GameState.request_scene("garage")
	check(await _wait_scene("Garage"), "hub -> garage again")
	await _secs(1.0)
	mark("done")
	check(errors.is_empty(), "no freed-capture / deferred-call errors (%d: %s)" % [errors.size(), str(errors.slice(0, 3))])

	for p in ["user://sweep_test_save.json", "user://sweep_test_hub.json", "user://sweep_test_loot.json"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
