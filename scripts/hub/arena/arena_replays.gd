class_name ArenaReplayShelf
extends Node3D
## The Ring's replay booth: a lit shelf of fight tapes (the last 5 fights,
## newest on the left). Walk up and press E to look at the shelf; click a
## tape (or press 1-5) and it slides out, the camera pans to the stands and
## the fight is re-played in the ring from its seed and builds.
## Local frame: the customer stands at +Z looking -Z.

const SHELF_Y: Array[float] = [1.05, 1.55]
const TAPE := Vector3(0.24, 0.36, 0.1)

var arena: Node3D
var hub: Hub
var interactable: HubInteractable
var tapes: Array = []          # HubClickable per history entry shown
var _tape_root: Node3D
var _shown: String = ""
var _label: Label3D


func setup(p_arena: Node3D) -> void:
	arena = p_arena
	hub = arena.hub
	_build()
	interactable = HubInteractable.make("Replay booth: re-watch the last fights", focus, 2.2)
	interactable.position = Vector3(0, 0, 1.1)
	add_child(interactable)
	refresh()


func view() -> Transform3D:
	return Hub.view(to_global(Vector3(0, 1.5, 1.25)), to_global(Vector3(0, 1.28, 0)))


func focus() -> void:
	refresh()
	hub.focus_view(self, view(), _hint(), Callable(), 0.8)
	hub.move_focus(view(), 0.8, 58.0)


func is_focused() -> bool:
	return hub.is_focused() and hub.focus_owner == self


func _hint() -> String:
	if tapes.is_empty():
		return "No tapes yet: fight or watch a bout first   Esc: leave"
	return "Click a tape to play it in the ring (1-%d)   Esc: leave" % tapes.size()


func _unhandled_input(event: InputEvent) -> void:
	if not is_focused():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).physical_keycode
		if k >= KEY_1 and k <= KEY_5:
			var i := k - KEY_1
			if i < tapes.size():
				get_viewport().set_input_as_handled()
				(tapes[i] as HubClickable).click()


## Plays history entry `hist_i` (slides its tape out, then the ring plays it).
func play(hist_i: int) -> ArenaPlayback:
	for c in tapes:
		var tc: HubClickable = c
		if int(tc.payload) == hist_i:
			var root: Node3D = tc.get_meta("root")
			var tw := root.create_tween()
			tw.tween_property(root, "position:z", 0.16, 0.25).set_ease(Tween.EASE_OUT)
			tw.tween_interval(1.2)
			tw.tween_property(root, "position:z", 0.0, 0.3)
	return arena.play_replay_from_stands(hist_i)


func refresh() -> void:
	var h: Array = arena.history()
	var key := ""
	for e in h:
		key += "%s/%d;" % [String((e as Dictionary)["title"]), int((e as Dictionary)["seed"])]
	if key == _shown:
		return
	_shown = key
	for c in tapes:
		((c as HubClickable).get_meta("root") as Node3D).queue_free()
	tapes.clear()
	var n := h.size()
	for k in n:
		var hist_i := n - 1 - k        # newest first
		var e: Dictionary = h[hist_i]
		var names: Array = e["names"]
		var ranked := String(e["kind"]) == "ranked"
		var col := HubUI.CYAN if ranked else ArenaBooth.MAGENTA
		var root := Node3D.new()
		root.position = Vector3(-0.72 + k * 0.36, SHELF_Y[0] + TAPE.y * 0.5 + 0.03, 0.0)
		_tape_root.add_child(root)
		var shell := RobotBuilder.add_box(root, TAPE, Vector3.ZERO, Color(0.08, 0.08, 0.1))
		var spine := RobotBuilder.add_box(root, Vector3(TAPE.x - 0.03, TAPE.y - 0.06, 0.004), Vector3(0, 0, TAPE.z * 0.5 + 0.002), Color(0.92, 0.9, 0.82))
		spine.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var band := RobotBuilder.add_box(root, Vector3(TAPE.x - 0.03, 0.05, 0.006), Vector3(0, TAPE.y * 0.5 - 0.06, TAPE.z * 0.5 + 0.003), col, true)
		band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var txt := "%s\n\n%s\nvs\n%s\n\n%s\n%s %s" % [
			String(e["title"]).replace("  -  ", "\n"), names[0], names[1],
			String(names[int(e["winner"])]).to_upper() + " WON", e["method"], ArenaSim.clock(float(e["duration"]))]
		var l := HubFX.text(root, Vector3(0, -0.02, TAPE.z * 0.5 + 0.006), txt, Color(0.08, 0.08, 0.1), 19, 0.0009)
		l.outline_size = 0
		l.width = (TAPE.x - 0.04) / 0.0009
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var num := HubFX.text(root, Vector3(0, TAPE.y * 0.5 - 0.06, TAPE.z * 0.5 + 0.008), "%d" % (k + 1), Color.WHITE, 22, 0.0011)
		num.outline_size = 4
		var c := HubClickable.make(root, TAPE + Vector3(0.02, 0.02, 0.04), Vector3.ZERO, "Play: %s vs %s (%s)" % [names[0], names[1], e["title"]], func(_b: int, _p: Vector3) -> void: play(hist_i))
		c.highlight = band
		c.highlight_color = Color(1, 1, 1)
		c.payload = hist_i
		c.set_meta("root", root)
		tapes.append(c)
	_label.text = "LAST %d FIGHTS" % arena.HISTORY_MAX if n > 0 else "NO TAPES YET"
	if is_focused():
		hub.set_hint(_hint())


func _build() -> void:
	var wood := Color(0.12, 0.1, 0.13)
	RobotBuilder.add_box(self, Vector3(2.2, 2.3, 0.1), Vector3(0, 1.15, -0.25), Color(0.06, 0.05, 0.08))
	Hub.solid_box(self, Vector3(2.2, 0.9, 0.5), Vector3(0, 0.45, 0), wood)
	for y in SHELF_Y:
		RobotBuilder.add_box(self, Vector3(2.0, 0.03, 0.4), Vector3(0, y, 0), wood.lightened(0.15))
		arena._neon(self, Vector3(2.0, 0.015, 0.015), Vector3(0, y - 0.02, 0.2), HubUI.ACCENT)
	for sx in [-1.0, 1.0]:
		RobotBuilder.add_box(self, Vector3(0.06, 2.3, 0.45), Vector3(sx * 1.07, 1.15, -0.02), wood)
	_tape_root = Node3D.new()
	add_child(_tape_root)
	# upper shelf: an old tape deck and a stack of blank tapes (set dressing)
	RobotBuilder.add_box(self, Vector3(0.6, 0.16, 0.3), Vector3(-0.5, SHELF_Y[1] + 0.095, 0), Color(0.15, 0.15, 0.17))
	RobotBuilder.add_box(self, Vector3(0.3, 0.05, 0.01), Vector3(-0.55, SHELF_Y[1] + 0.12, 0.151), Color(0.02, 0.02, 0.02))
	RobotBuilder.add_box(self, Vector3(0.03, 0.02, 0.01), Vector3(-0.28, SHELF_Y[1] + 0.12, 0.151), HubUI.BAD, true)
	for i in 4:
		var t := RobotBuilder.add_box(self, Vector3(0.36, 0.1, 0.24), Vector3(0.5, SHELF_Y[1] + 0.065 + i * 0.1, 0), Color(0.08, 0.08, 0.1))
		t.rotation.y = randf_range(-0.12, 0.12)
	_label = HubFX.text(self, Vector3(0, 2.05, -0.18), "", HubUI.ACCENT, 40, 0.003)
	hub.add_sign("REPLAYS", Vector3(0, 2.6, -0.2), HubUI.ACCENT, 64, self)
