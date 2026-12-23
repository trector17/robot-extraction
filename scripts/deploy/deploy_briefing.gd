class_name DeployBriefing
extends Node
## C99 (H43): pre-deploy briefing on the pod visor. When the link goes in,
## before the C60 drop-in, the pilot's visor shows one short card:
##   the map (a north-up thumbnail with this run's live exits and the drop
##   zone), the yard condition (C61) and the weather, the live exits (C47),
##   the raid clock, the tracked jobs (C44), the nemesis on this map, and
##   what a death costs.
## The yard is frozen while it is up (no clock, bots or gunfire). Any key,
## click or pad button first finishes the rows typing in, then drops; it
## also drops by itself after `seconds`. Tuning: data/link_sequence.json
## "briefing".
##
## Tests stay instant: like the C60 beats it only shows in the real game
## (LinkSequence.enabled, not headless) or when `force` is set. Its own
## flag, so the C60 tests still get their drop-in at once.
##
## DeployWorld hook: `DeployBriefing.then_drop(self)` replaces the bare
## LinkSequence.drop_in call at the end of _ready.

signal finished

const CYAN := Color(0.55, 0.95, 1.0)
const DIM := Color(0.55, 0.68, 0.72)
const WARN := Color(1.0, 0.72, 0.3)
const DANGER := Color(1.0, 0.42, 0.36)
const GOOD := Color(0.5, 1.0, 0.62)
const MAP_PX := 330.0

static var force: bool = false   # tests / shots: show even headless

var world: Node = null
var t: float = 0.0
var done: bool = false
var revealed: bool = false
var rows: Array = []
var _layer: CanvasLayer = null
var _row_nodes: Array[Control] = []
var _bar: ProgressBar = null
var _hint: Label = null
var _marks: Control = null
var _prev_mode: int = Node.PROCESS_MODE_INHERIT
var _hud_was: bool = true


static func active() -> bool:
	if not bool(LinkSequence.cfg("briefing").get("enabled", true)):
		return false
	if not bool(Settings.get_value("pod_briefing")):  # C99: the player turned it off in Settings
		return false
	return force or (LinkSequence.enabled and DisplayServer.get_name() != "headless")


static func seconds() -> float:
	return LinkSequence.num("briefing", "seconds", 12.0)


static func reveal_time() -> float:
	return LinkSequence.num("briefing", "reveal", 1.1)


## Shows the briefing, then the drop-in. With the briefing off (tests,
## headless, disabled) it goes straight to LinkSequence.drop_in and
## returns null.
static func then_drop(w: Node) -> DeployBriefing:
	if w == null or w.get("player") == null or not active():
		LinkSequence.drop_in(w)
		return null
	var b := DeployBriefing.new()
	b.name = "DeployBriefing"
	b.world = w
	b.process_mode = Node.PROCESS_MODE_ALWAYS   # runs while the yard is frozen
	w.add_child(b)
	b._begin()
	return b


# -------------------------------------------------------------------- data
## The briefing rows for a built DeployWorld:
## [{key, label, text, sub, color}]. Pure read: safe in tests.
static func build_rows(w: Node) -> Array:
	var out: Array = []
	var map_id := String(w.get("map_id"))
	var m := MapDB.get_map(map_id)
	var zone := String(w.get("player_zone")) if w.get("player_zone") != null else "outer"
	out.append({"key": "map", "label": "MAP", "color": CYAN,
		"text": "%s · %s" % [String(m.get("name", map_id)), String(MapDB.zone(map_id, zone).get("name", "Outer Yard"))],
		"sub": Biome.briefing_line(map_id) if not Biome.is_surface(map_id) else "Red Yard to the north: rival pilots, elite bots, better loot"})  # biomes
	# C61 yard condition
	var cond: Dictionary = w.get("condition") if w.get("condition") is Dictionary else {}
	if cond.is_empty() or YardConditions.is_quiet(cond):
		out.append({"key": "condition", "label": "YARD", "color": DIM, "text": "Quiet yard", "sub": "No special conditions this run"})
	else:
		out.append({"key": "condition", "label": "YARD", "color": WARN, "text": String(cond.get("name", "")),
			"sub": String(cond.get("short", cond.get("description", "")))})
	# weather
	var wx: Variant = w.get("weather")
	if wx is Weather:
		var we := wx as Weather
		out.append({"key": "weather", "label": "WEATHER", "color": CYAN,
			"text": "%s · %s" % [we.display_name, Biome.time_label(map_id, we.hour) if not Biome.is_surface(map_id) else DeployWorld.time_of_day_label(we.hour)], "sub": we.description})  # biomes
	# C47 live exits
	var names: Array = []
	var lifts := 0
	for p in w.get("extract_points"):
		var ep := p as ExtractPoint
		if ep == null:
			continue
		if ep.zone == "red":
			lifts += 1
		else:
			names.append(ep.display_name + ("" if ep.kind == "" else " (%s)" % ExtractPoint.kind_text(ep.kind)))
	out.append({"key": "exits", "label": "EXITS", "color": GOOD,
		"text": " · ".join(names) if not names.is_empty() else "No Outer Yard exits live",
		"sub": "%d live in the Outer Yard%s" % [names.size(), "" if lifts == 0 else " · %d Red Yard lift%s (call in)" % [lifts, "" if lifts == 1 else "s"]]})
	# raid clock
	var rc: Variant = w.get("raid_clock")
	if rc is RaidClock:
		var clock := rc as RaidClock
		var first := 0.0
		for e in clock.schedule:
			first = maxf(first, float(e["at"]))
		var sub := "Outer Yard exits go dark from %s left; all dark at %s, then only Red Yard lifts" % [RaidClock.fmt(first), RaidClock.fmt(clock.outer_offline_at())] \
			if not clock.schedule.is_empty() else "At 0:00 the link is severed"
		out.append({"key": "clock", "label": "RAID CLOCK", "color": WARN, "text": RaidClock.fmt(clock.total), "sub": sub})
	# C44 tracked jobs
	var jobs: Array = []
	var cap := int(LinkSequence.num("briefing", "max_jobs", 3))
	for line in JobBoard.hud_lines():
		if jobs.size() < cap:
			jobs.append(String(line).trim_prefix("JOB · "))
	var extra := JobBoard.tracked().size() - jobs.size()
	out.append({"key": "jobs", "label": "JOBS", "color": CYAN if not jobs.is_empty() else DIM,
		"text": "\n".join(jobs) if not jobs.is_empty() else "No jobs tracked",
		"sub": ("+%d more on the Pilot screen" % extra) if extra > 0 else ("" if not jobs.is_empty() else "Take one at the Job Board in the hub")})
	out.append(MissionRun.briefing_row(map_id))  # missions: tracked missions for this map
	# nemesis on this map
	out.append(nemesis_row(w))
	# what's at stake
	if bool(w.get("junk_run")):
		out.append({"key": "stake", "label": "AT STAKE", "color": GOOD, "text": "Only the haul", "sub": RunGuard.JUNK_RISK})
	else:
		var li := HaulValue.link_in_line(map_id)
		out.append({"key": "stake", "label": "AT STAKE", "color": DANGER if HaulValue.fitted_at_stake(map_id, "red") > 0 else GOOD,
			"text": String(li[0]).trim_prefix("At stake: "),
			"sub": "Outer Yard: %s · Red Yard: %s" % [RunGuard.risk_line(map_id, "outer").trim_prefix("Death here: "), RunGuard.risk_line(map_id, "red").trim_prefix("Death here: ")]})
	return out


## The nemesis line: the grudge pilot who won this run's early roll
## (NemesisRun.promised_id) is coming; otherwise the top grudge may.
static func nemesis_row(w: Node) -> Dictionary:
	var run := NemesisRun.of(w)
	var p: Dictionary = {}
	var sure := false
	if run != null and run.promised_id != "":
		p = NemesisRoster.get_pilot(run.promised_id)
		sure = not p.is_empty()
	if p.is_empty():
		var top := NemesisRoster.wanted(1)
		if not top.is_empty():
			p = top[0]
	if p.is_empty():
		return {"key": "nemesis", "label": "NEMESIS", "color": DIM, "text": "No grudges", "sub": "No rival pilot is hunting you yet"}
	var stolen := NemesisRoster.stolen_names(p)
	var bits: Array[String] = ["%s · grudge %d" % [NemesisRoster.rank_title(p), int(p.get("grudge", 0))], "bounty %s Cr" % HaulValue.cr(NemesisRoster.bounty_for(p))]
	if not stolen.is_empty():
		bits.append("holds your " + stolen[0])
	var head := ("%s is in this yard" if sure else "%s may link in (%d%%)") % ([String(p["callsign"])] if sure else [String(p["callsign"]), int(round(NemesisRoster.spawn_chance(p) * 100.0))])
	return {"key": "nemesis", "label": "NEMESIS", "color": NemesisRoster.color_of(p) if sure else WARN, "text": head, "sub": " · ".join(bits), "pilot": String(p["id"]), "sure": sure}


# ---------------------------------------------------------------------- UI
func _begin() -> void:
	rows = build_rows(world)
	_prev_mode = world.process_mode
	world.process_mode = Node.PROCESS_MODE_DISABLED   # freeze the yard: no clock, no bots
	var p: Variant = world.get("player")
	if p is Node:
		(p as Node).set("controls_enabled", false)
	var hud: Variant = world.get("hud")
	if hud is CanvasLayer:
		_hud_was = (hud as CanvasLayer).visible
		(hud as CanvasLayer).visible = false
	var mm: Variant = world.get("minimap")
	if mm is CanvasItem:
		(mm as CanvasItem).visible = false
	_build_ui()
	_sound("gate_unseal", -14.0, 1.4)
	_tick()


func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 45
	_layer.name = "BriefingVisor"
	add_child(_layer)
	var root := Control.new()
	root.name = "Visor"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP   # nothing behind the visor takes clicks
	_layer.add_child(root)
	# Visor glass: tinted, scanlines, a dark curved rim and a glare streak.
	var glass := ColorRect.new()
	glass.name = "Glass"
	glass.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	glass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = "shader_type canvas_item;\nuniform float boot = 1.0;\n" \
		+ "void fragment() {\n\tvec2 d = (UV - 0.5) * vec2(1.0, 1.25);\n\tfloat r = length(d);\n" \
		+ "\tfloat rim = smoothstep(0.52, 0.66, r);\n\tfloat scan = 0.5 + 0.5 * sin(UV.y * 900.0);\n" \
		+ "\tfloat glare = smoothstep(0.035, 0.0, abs(UV.x * 0.55 + UV.y - 0.42)) * 0.06 * (1.0 - rim);\n" \
		+ "\tfloat n = fract(sin(dot(floor(UV * vec2(480.0, 270.0)) + TIME * 31.0, vec2(12.9898, 78.233))) * 43758.5453);\n" \
		+ "\tvec3 tint = vec3(0.01, 0.05, 0.07);\n" \
		+ "\tfloat a = mix(0.80, 0.97, rim) + scan * 0.04 + n * boot * 0.25;\n" \
		+ "\tCOLOR = vec4(tint + vec3(glare) + vec3(0.2, 0.5, 0.55) * n * boot * 0.3, clamp(a, 0.0, 1.0));\n}\n"
	var mat := ShaderMaterial.new()
	mat.shader = sh
	glass.material = mat
	root.add_child(glass)
	# The card.
	var card := PanelContainer.new()
	card.name = "Card"
	card.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_BOTH
	card.custom_minimum_size = Vector2(1180, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.07, 0.09, 0.72)
	sb.border_color = Color(CYAN, 0.55)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(22)
	sb.shadow_color = Color(CYAN, 0.12)
	sb.shadow_size = 12
	card.add_theme_stylebox_override("panel", sb)
	root.add_child(card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	card.add_child(col)
	# header
	var head := HBoxContainer.new()
	col.add_child(head)
	var title := _label("PRE-DEPLOY BRIEFING", 30, CYAN)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(_label("LIFT 07 HOLDING · LINK %s" % ("JUNK BOT" if bool(world.get("junk_run")) else "ARMED"), 16, DIM))
	var rule := ColorRect.new()
	rule.color = Color(CYAN, 0.4)
	rule.custom_minimum_size = Vector2(0, 2)
	col.add_child(rule)
	# body: map on the left, rows on the right
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 26)
	col.add_child(body)
	body.add_child(_map_panel())
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 9)
	body.add_child(list)
	for r: Dictionary in rows:
		var row := HBoxContainer.new()
		row.name = "Row_" + String(r["key"])
		row.add_theme_constant_override("separation", 14)
		row.modulate.a = 0.0
		var tag := _label(String(r["label"]), 14, Color(r["color"], 0.9))
		tag.custom_minimum_size = Vector2(118, 0)
		tag.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		row.add_child(tag)
		var texts := VBoxContainer.new()
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.add_theme_constant_override("separation", 1)
		row.add_child(texts)
		var main := _label(String(r["text"]), 19, Color(0.92, 0.96, 0.98))
		main.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		texts.add_child(main)
		if String(r.get("sub", "")) != "":
			var sub := _label(String(r["sub"]), 14, DIM)
			sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			texts.add_child(sub)
		list.add_child(row)
		_row_nodes.append(row)
	# footer: auto-drop bar and the skip hint
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 16)
	col.add_child(foot)
	_bar = ProgressBar.new()
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(0, 8)
	_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_bar.max_value = 1.0
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(CYAN, 0.8)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(CYAN, 0.12)
	_bar.add_theme_stylebox_override("fill", fill)
	_bar.add_theme_stylebox_override("background", bg)
	foot.add_child(_bar)
	_hint = _label("", 15, Color(0.85, 0.9, 0.92))
	foot.add_child(_hint)


## North-up map thumbnail from the minimap's raster, with the live exits,
## the Red Yard lifts and the drop zone marked.
func _map_panel() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var frame := Panel.new()
	frame.name = "MapThumb"
	frame.custom_minimum_size = Vector2(MAP_PX, MAP_PX)
	var fsb := StyleBoxFlat.new()
	fsb.bg_color = Color(0.03, 0.06, 0.06)
	fsb.border_color = Color(CYAN, 0.45)
	fsb.set_border_width_all(1)
	frame.add_theme_stylebox_override("panel", fsb)
	frame.clip_contents = true
	box.add_child(frame)
	var mm: Variant = world.get("minimap")
	var tex: Variant = (mm as Object).get("_tex") if mm is Minimap else null
	if tex is Texture2D:
		var tr := TextureRect.new()
		tr.texture = tex
		tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_SCALE
		tr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.add_child(tr)
	var marks := Control.new()
	marks.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marks.draw.connect(_draw_marks.bind(marks))
	_marks = marks
	frame.add_child(marks)
	var legend := HBoxContainer.new()
	legend.add_theme_constant_override("separation", 12)
	for e in [["EXIT", GOOD], ["LIFT", DANGER], ["DROP", CYAN]]:
		legend.add_child(_label("■ " + String(e[0]), 12, e[1]))
	box.add_child(legend)
	return box


func _map_pos(mm: Minimap, p: Vector3, px: float) -> Vector2:
	var tpx := float(maxi(1, mm._tex_px))
	return mm._w2t(Vector2(p.x, p.z)) / tpx * px


func _draw_marks(c: Control) -> void:
	var mm: Variant = world.get("minimap")
	if not (mm is Minimap) or (mm as Minimap)._tex_px <= 0:
		return
	var m := mm as Minimap
	var font := ThemeDB.fallback_font
	for p in world.get("extract_points"):
		var ep := p as ExtractPoint
		if ep == null or not is_instance_valid(ep):
			continue
		var at := _map_pos(m, ep.global_position, MAP_PX)
		var col := DANGER if ep.zone == "red" else GOOD
		c.draw_circle(at, 7.0, Color(col, 0.25))
		c.draw_circle(at, 4.0, col)
		if ep.zone != "red":
			var nm := RaidClock.short_name(ep.display_name)
			var w := font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			var off := Vector2(8, 4) if at.x + 8.0 + w < MAP_PX - 2.0 else Vector2(-8.0 - w, 4)   # keep names inside the frame
			c.draw_string_outline(font, at + off, nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 4, Color.BLACK)
			c.draw_string(font, at + off, nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.9, 1.0, 0.92))
	var dp: Variant = world.get("drop_pos")
	if dp is Vector3:
		var at := _map_pos(m, dp, MAP_PX)
		var pulse := 0.5 + 0.5 * sin(t * 5.0)
		c.draw_arc(at, 9.0 + pulse * 4.0, 0, TAU, 24, Color(CYAN, 0.8 - pulse * 0.5), 2.0)
		c.draw_colored_polygon(PackedVector2Array([at + Vector2(0, -6), at + Vector2(5, 5), at + Vector2(-5, 5)]), CYAN)


func _label(text: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", UiFont.size(size))  # C125 readable floor (SCREEN-10)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 4)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


# ------------------------------------------------------------------- flow
func _process(delta: float) -> void:
	if done:
		return
	t += delta
	_tick()
	if t >= seconds():
		finish()


func _tick() -> void:
	var rv := reveal_time()
	var n := maxi(1, _row_nodes.size())
	for i in _row_nodes.size():
		var start := rv * float(i) / float(n)
		_row_nodes[i].modulate.a = 1.0 if revealed else clampf((t - start) / maxf(0.01, rv / float(n)), 0.0, 1.0)
	if t >= rv:
		revealed = true
	var glass := _layer.get_node_or_null("Visor/Glass") as ColorRect if _layer else null
	if glass:
		(glass.material as ShaderMaterial).set_shader_parameter("boot", 1.0 - smoothstep(0.0, 0.6, t))
	if _bar:
		_bar.value = clampf(1.0 - t / seconds(), 0.0, 1.0)
	if _hint:
		_hint.text = "Dropping in %d s · any key to drop now" % int(ceil(maxf(0.0, seconds() - t)))
	if _marks:
		_marks.queue_redraw()   # the drop zone pulses


func _input(event: InputEvent) -> void:
	if done:
		return
	var pressed: bool = (event is InputEventKey and event.pressed and not event.echo) \
		or (event is InputEventMouseButton and event.pressed) \
		or (event is InputEventJoypadButton and event.pressed)
	if not pressed:
		return
	get_viewport().set_input_as_handled()   # never fires, pauses or clicks the UI
	advance()


## A key press: finish the rows typing in first, then drop.
func advance() -> void:
	if done:
		return
	if not revealed:
		revealed = true
		t = maxf(t, reveal_time())
		_tick()
		return
	finish()


## Closes the visor, unfreezes the yard and starts the drop-in.
func finish() -> void:
	if done:
		return
	done = true
	if is_instance_valid(world):
		world.process_mode = _prev_mode
		var p: Variant = world.get("player")
		if p is Node:
			(p as Node).set("controls_enabled", true)
			(p as Node).set("hold_fire_until_release", true)   # the click that closed the visor must not shoot
		var hud: Variant = world.get("hud")
		if hud is CanvasLayer:
			(hud as CanvasLayer).visible = _hud_was
		var mm: Variant = world.get("minimap")
		if mm is CanvasItem:
			(mm as CanvasItem).visible = true
		_sound("gate_seal", -12.0, 1.2)
		if LinkSequence.drop_in(world) == null and hud is CanvasLayer and hud.get("boot_t") != null:
			hud.set("boot_t", Hud.BOOT_TIME)   # no drop-in: the HUD boots as the visor clears
	finished.emit()
	queue_free()


func _sound(sound: String, db: float, pitch: float = 1.0) -> void:
	var sk := get_node_or_null("/root/SoundKit")
	if sk:
		sk.call("play", sound, "SFX", db, pitch)
