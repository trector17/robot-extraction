class_name HandlerRadio
extends CanvasLayer
## C107 (H55): the handler on the radio. Key raid events (drop-in, entering
## the Red Yard, lift called, a beacon closing, Outer Yard offline, the raid
## clock failing, reinforcements, a part torn off, a new raid event, a
## weather turn) get one short spoken line: a radio subtitle panel slides in
## at the top of the screen and a procedural squelch blip plays
## (SoundKit "radio_blip"). A rival pilot showing up is an INTERCEPTED
## transmission, in a red panel.
##
## Lines, priorities and cooldowns live in data/handler_barks.json. A bark
## never repeats its last line, a higher priority bark cuts off a lower one
## on air, and lower-or-equal ones wait out `gap_seconds` (they are dropped,
## not queued: stale radio chatter is worse than none).
##
## DeployWorld hook: `HandlerRadio.attach(self)` at the end of _ready.

const DATA_PATH := "res://data/handler_barks.json"
const CYAN := Color(0.55, 0.95, 1.0)
const RED := Color(1.0, 0.45, 0.38)

static var _data: Dictionary = {}

var world: Node = null
## Last bark: {event, speaker, text, priority, t}. Empty before the first.
var current: Dictionary = {}
## Every bark that went on air this run (event ids, oldest first).
var history: Array[String] = []
var _now: float = 0.0
var _on_air_until: float = -1.0
var _quiet_until: float = -1.0
var _last_by_event: Dictionary = {}   # event -> time
var _last_line: Dictionary = {}       # event -> line index
var _drop_in_at: float = -1.0
var _rng := RandomNumberGenerator.new()
var _panel: PanelContainer = null
var _speaker: Label = null
var _text: Label = null
var _style: StyleBoxFlat = null


static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		if f:
			var d: Variant = JSON.parse_string(f.get_as_text())
			if d is Dictionary:
				_data = d
	return _data


static func event_cfg(event: String) -> Dictionary:
	return ((data().get("events", {}) as Dictionary).get(event, {})) as Dictionary


static func attach(w: Node) -> HandlerRadio:
	var r := HandlerRadio.new()
	r.name = "HandlerRadio"
	r.world = w
	w.add_child(r)
	r._hook()
	return r


func _ready() -> void:
	layer = 3
	_rng.randomize()
	_build()
	_drop_in_at = float(data().get("drop_in_delay", 4.0))


func _build() -> void:
	_panel = PanelContainer.new()
	_panel.name = "RadioPanel"
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style = StyleBoxFlat.new()
	_style.bg_color = Color(0.03, 0.07, 0.09, 0.82)
	_style.border_color = CYAN
	_style.border_width_left = 4
	_style.set_corner_radius_all(3)
	_style.content_margin_left = 12
	_style.content_margin_right = 12
	_style.content_margin_top = 6
	_style.content_margin_bottom = 7
	_panel.add_theme_stylebox_override("panel", _style)
	# Top centre, under the compass stack (_process follows it) and above the
	# C16 centre banner (the left edge belongs to field tips).
	_panel.anchor_left = 0.5
	_panel.anchor_right = 0.5
	_panel.anchor_top = 0.0
	_panel.anchor_bottom = 0.0
	_panel.offset_left = -165
	_panel.offset_right = 165
	_panel.offset_top = 92
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 1)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(box)
	_speaker = Label.new()
	_speaker.add_theme_font_size_override("font_size", 12)
	_speaker.add_theme_color_override("font_color", CYAN)
	box.add_child(_speaker)
	_text = Label.new()
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size = Vector2(306, 0)
	_text.add_theme_font_size_override("font_size", 15)
	_text.add_theme_color_override("font_color", Color(0.92, 0.96, 0.97))
	_text.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_text.add_theme_constant_override("outline_size", 3)
	box.add_child(_text)
	_panel.visible = false
	add_child(_panel)


## Connects to the world's signals. Every source is optional, so test
## stand-ins and maps without a raid clock still work.
func _hook() -> void:
	if world == null:
		return
	if world.has_signal("zone_changed"):
		world.connect("zone_changed", func(_r: Node, _from: String, to: String) -> void:
			if to == "red":
				bark("enter_red"))
	var director: Variant = world.get("director")
	if director is Node:
		(director as Node).connect("wave_spawned", func(_i: int) -> void: bark("reinforcements"))
		(director as Node).connect("rival_arrived", func(r: Node) -> void:
			bark("rival_arrived", {"name": String(r.get("display_name")) if r else "Rival"}))
	var clock: Variant = world.get("raid_clock")
	if clock is Node:
		(clock as Node).connect("warning", func(p: Node, secs: float) -> void:
			if String(world.get("player_zone")) != "red":
				bark("extract_closing", {"name": String(p.get("display_name")), "seconds": int(secs)}))
		(clock as Node).connect("outer_offline", func() -> void: bark("outer_offline"))
		(clock as Node).connect("final_warning", func(_s: float) -> void: bark("final_warning"))
	var points: Variant = world.get("extract_points")
	if points is Array:
		for p in points:
			(p as Node).connect("called", func(_pt: Node, caller: Node) -> void:
				if caller == world.get("player"):
					bark("extract_called"))
	var player: Variant = world.get("player")
	if player is Node:
		(player as Node).connect("part_destroyed", func(_slot: String, _intact: bool) -> void: bark("part_lost"))
	var events: Variant = world.get("events")
	if events is Node and (events as Node).has_signal("event_started"):
		(events as Node).connect("event_started", func(ev: Object) -> void:
			bark("event_started", {"event": String(ev.get("display_name")) if ev else "Something"}))
	var wx: Variant = world.get("weather")
	if wx is Node:
		(wx as Node).connect("weather_changed", func(_id: String, display_name: String, desc: String) -> void:
			bark("weather", {"weather": display_name, "description": desc}))


func _process(delta: float) -> void:
	_now += delta
	if _drop_in_at >= 0.0 and _now >= _drop_in_at:
		_drop_in_at = -1.0
		bark("drop_in")
	if world != null and world.get("run_over") == true:
		_on_air_until = minf(_on_air_until, _now)
	if _panel.visible:
		var h: Variant = world.get("hud") if world != null else null
		if h is Node and is_instance_valid(h):
			_panel.offset_top = CompassStrip.stack_end(h)
			_panel.offset_bottom = _panel.offset_top
		var left := _on_air_until - _now
		if left <= 0.0:
			_panel.visible = false
		else:
			_panel.modulate.a = clampf(left / 0.4, 0.0, 1.0) * clampf((_now - float(current.get("t", 0.0))) / 0.15, 0.0, 1.0)


func on_air() -> bool:
	return _panel != null and _panel.visible and _now < _on_air_until


## Puts a line for `event` on air. Returns false when it was held back
## (unknown event, cooldown, a more important line on air, run over).
func bark(event: String, vars: Dictionary = {}) -> bool:
	var cfg := event_cfg(event)
	var lines: Array = cfg.get("lines", [])
	if lines.is_empty():
		return false
	if world != null and world.get("run_over") == true:
		return false
	var prio := int(cfg.get("priority", 1))
	if _last_by_event.has(event) and _now - float(_last_by_event[event]) < float(cfg.get("cooldown", 20.0)):
		return false
	if _now < _quiet_until and prio <= int(current.get("priority", 0)):
		return false
	var idx := _rng.randi_range(0, lines.size() - 1)
	if lines.size() > 1 and idx == int(_last_line.get(event, -1)):
		idx = (idx + 1) % lines.size()
	_last_line[event] = idx
	_last_by_event[event] = _now
	var text := String(lines[idx])
	for k in vars:
		text = text.replace("{%s}" % k, str(vars[k]))
	var speaker := String(cfg.get("speaker", data().get("speaker", "HANDLER")))
	var hold := float(data().get("hold_seconds", 4.5))
	current = {"event": event, "speaker": speaker, "text": text, "priority": prio, "t": _now}
	history.append(event)
	_on_air_until = _now + hold
	_quiet_until = _now + hold + float(data().get("gap_seconds", 6.0))
	var intercept := speaker != String(data().get("speaker", "HANDLER"))
	_speaker.text = ("((( %s )))" if intercept else "◉ %s") % speaker
	_speaker.add_theme_color_override("font_color", RED if intercept else CYAN)
	_style.border_color = RED if intercept else CYAN
	_text.text = text
	_panel.visible = true
	_panel.modulate.a = 0.0
	var sk := get_node_or_null("/root/SoundKit")
	if sk:
		sk.call("play", "radio_blip", "SFX", -9.0 if not intercept else -11.0, 0.8 if intercept else 1.0)
	return true
