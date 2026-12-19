extends Node
## Mech bay tab screens: INVENTORY, SALVAGE BAY, GADGETS and PILOT open as
## tabs under the top bar (like WORKSHOP / PAINT), not full-window overlays.
## Checks each tab embeds its screen in the body, the top bar stays visible
## with the tab lit, nothing spills outside the body at 1280x720 / 1920x1080,
## Esc / close goes back to BUILD, switching tabs frees the previous screen,
## and the old open_* entry points route to the tabs.
##
## Run headless:  godot --headless --path . res://tests/bay_tabs_test.tscn
## Uses its own save files, so your real save is untouched.

const GarageScript := preload("res://scripts/garage/garage.gd")

const SCREENS := {
	"inventory": "InventoryScreen",
	"salvage": "SalvageBay",
	"gadgets": "GadgetBeltPanel",
	"pilot": "PilotScreen",
}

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


static func _is_class(n: Node, cls: String) -> bool:
	var s: Script = n.get_script() if n else null
	while s:
		if String(s.get_global_name()) == cls:
			return true
		s = s.get_base_script()
	return false


static func _rect(c: Control) -> Rect2:
	return c.get_global_transform() * Rect2(Vector2.ZERO, c.size)


## Visible controls of `n` (not inside scroll areas, which clip on purpose)
## whose rect leaves `area`.
func _spills(n: Node, area: Rect2, out: Array) -> void:
	for ch in n.get_children():
		if not (ch is Control) or not (ch as Control).visible:
			continue
		var c := ch as Control
		if c.size.x > 0 and c.size.y > 0 and not area.grow(1.0).encloses(_rect(c)):
			out.append("%s %s" % [c.get_class() if c.name.begins_with("@") else String(c.name), _rect(c)])
		if not (c is ScrollContainer):
			_spills(c, area, out)


func _run() -> void:
	print("== Bay tabs test ==")
	GameState.save_path = "user://bay_tabs_test_save.json"
	HubState.save_path = "user://bay_tabs_test_hub.json"
	LootVault.save_path = "user://bay_tabs_test_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(3)
	var host: Control = g.get("tab_host")
	var body: Control = g.get("body")
	var buttons: Dictionary = g.get("mode_buttons")
	check(host != null and body != null, "garage has a body and a tab host")
	for m: String in SCREENS:
		check(buttons.has(m) and (buttons[m] as Button).toggle_mode, "%s is a toggle tab in mode_buttons" % m)
	check((buttons["gadgets"] as Button).name == "GadgetsButton" and (buttons["pilot"] as Button).name == "PilotButton", "GADGETS / PILOT keep their node names")
	check((buttons["pilot"] as Button).text.begins_with("PILOT  LV"), "PILOT tab keeps its level text")

	var win := get_tree().root
	var size0: Vector2i = win.size
	var prev: Control = null
	for m: String in SCREENS:
		(buttons[m] as Button).pressed.emit()
		await _frames(3)
		var s: Control = g.call("tab_screen")
		check(String(g.get("mode")) == m and s != null and _is_class(s, String(SCREENS[m])), "%s tab shows a %s" % [m, SCREENS[m]])
		check(s != null and s.get_parent() == host and host.visible and not body.visible, "%s: the screen sits in the body area, bay content hidden" % m)
		var lit := true
		for k: String in buttons:
			lit = lit and (buttons[k] as Button).button_pressed == (k == m)
		check((buttons[m] as Button).is_visible_in_tree() and lit, "%s: top bar stays visible with only its tab lit" % m)
		check(_rect(host).position.y >= _rect(buttons[m] as Control).end.y, "%s: the screen starts below the top bar" % m)
		check(prev == null or not is_instance_valid(prev), "%s: switching tabs freed the previous screen" % m)
		for sz in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
			win.size = sz
			await _frames(3)
			var spills: Array = []
			if s:
				_spills(s, _rect(host), spills)
			check(spills.is_empty(), "%s at %dx%d fits the body %s %s" % [m, sz.x, sz.y, _rect(host), spills.slice(0, 4)])
		win.size = size0
		await _frames(2)
		prev = s

	# Clicking BUILD leaves the tab and frees its screen.
	(buttons["build"] as Button).pressed.emit()
	await _frames(3)
	check(String(g.get("mode")) == "build" and g.call("tab_screen") == null and body.visible and not host.visible, "BUILD tab returns to the bay")
	check(not is_instance_valid(prev), "leaving a tab frees its screen")

	# Esc / close on each screen returns to BUILD.
	for m: String in SCREENS:
		g.call("set_mode", m)
		await _frames(3)
		await _esc()
		check(String(g.get("mode")) == "build" and g.call("tab_screen") == null and body.visible, "Esc in %s goes back to BUILD" % m)
		g.call("set_mode", m)
		await _frames(3)
		var s: Control = g.call("tab_screen")
		if s.has_method("close_bay"):
			s.call("close_bay")
		else:
			s.call("close")
		await _frames(3)
		check(String(g.get("mode")) == "build" and g.call("tab_screen") == null, "%s's close button goes back to BUILD" % m)

	# Old entry points route to the tabs.
	var inv: InventoryScreen = g.call("open_inventory")
	await _frames(2)
	check(inv != null and inv == g.call("tab_screen") and String(g.get("mode")) == "inventory", "open_inventory() switches to the INVENTORY tab and returns its screen")
	g.call("_open_salvage_bay")
	await _frames(2)
	check(String(g.get("mode")) == "salvage" and g.call("tab_screen") is SalvageBay and not is_instance_valid(inv), "_open_salvage_bay() switches tabs")
	var bp := GadgetBeltPanel.open(g)
	await _frames(2)
	check(bp != null and bp == g.call("tab_screen") and String(g.get("mode")) == "gadgets", "GadgetBeltPanel.open(garage) uses the GADGETS tab")
	var ps := PilotScreen.open_over(g)
	await _frames(2)
	check(ps != null and ps == g.call("tab_screen") and String(g.get("mode")) == "pilot", "PilotScreen.open_over(garage) uses the PILOT tab")
	var layers := 0
	for c in g.get_children():
		if c is CanvasLayer and (c as CanvasLayer).layer == 10:
			layers += 1
	check(layers == 0, "no full-window overlay layers in the mech bay")
	g.call("set_mode", "workshop")
	await _frames(2)
	check(g.call("tab_screen") == null and body.visible and (g.get("workshop_panel") as Control).visible, "WORKSHOP after a tab shows the workshop again")

	# Outside the mech bay the overlays still work.
	var other := Control.new()
	add_child(other)
	var ps2 := PilotScreen.open_over(other)
	await _frames(2)
	check(ps2 != null and ps2.get_parent() is CanvasLayer and not ps2.embedded, "PilotScreen.open_over elsewhere still opens an overlay")
	ps2.close()
	var bp2 := GadgetBeltPanel.open(other)
	await _frames(2)
	check(bp2 != null and bp2.get_parent() is CanvasLayer, "GadgetBeltPanel.open elsewhere still opens an overlay")
	bp2.close()
	await _frames(2)
	other.queue_free()

	g.queue_free()
	await _frames(3)
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(p)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
