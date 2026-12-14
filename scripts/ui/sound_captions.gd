class_name SoundCaptions
extends VBoxContainer
## Sound captions (C55, Settings > Accessibility > Sound captions). A short
## line with a direction for the key sounds, above the hint bar:
##   [Lift engines inbound · ahead left]   [Thunder · behind]
## The HUD adds one (Hud._build). Captions are off by default.
##
## Two ways in:
##   SoundCaptions.say(cue, world_pos)   the API sound code calls. The C50
##       SoundKit (PR 127, not merged yet) should call it from its play
##       hooks: gate(), thunder(), footstep() for nearby bots, extract_called().
##   Self-hooking: until then this widget finds the sources itself through
##       SceneTree.node_added (lift beacons, Red Yard gates, weather, boss
##       fights) and polls for unseen robots walking close by (footsteps), so
##       captions work with or without SoundKit. Repeats are rate-limited per
##       cue, so both paths at once never double up.

const GROUP := "sound_captions"
## cue -> caption text.
const CUES := {
	"lift_incoming": "Lift engines inbound",
	"lift_landed": "Lift touching down",
	"gate_seal": "Gate slams shut",
	"gate_unseal": "Gate grinding open",
	"boss_windup": "Heavy slam winding up",
	"thunder": "Thunder",
	"footsteps": "Footsteps nearby",
}
const HOLD := 3.0          # seconds a caption stays at full strength
const FADE := 0.6
const MAX_LINES := 4
const REPEAT := 0.6        # default: same cue again within this is merged
const REPEAT_BY_CUE := {"footsteps": 5.0}
const STEP_RANGE := 14.0   # m: robots closer than this can be heard walking
const STEP_SPEED := 1.2    # m/s: slower than this makes no footsteps
const POLL := 0.5

var _last: Dictionary = {}       # cue -> time shown
var _lines: Dictionary = {}      # cue -> {panel, label, t}
var _now: float = 0.0
var _poll_t: float = 0.0


static func create() -> SoundCaptions:
	var w := SoundCaptions.new()
	w.name = "SoundCaptions"
	return w


## Shows the caption for `cue` (a key of CUES, or any text) heard at
## `pos` (Vector3, or null for no direction). No-op while captions are off.
static func say(cue: String, pos: Variant = null) -> void:
	if not A11y.captions:
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree:
		tree.call_group(GROUP, "show_cue", cue, pos)


func _ready() -> void:
	add_to_group(GROUP)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	alignment = BoxContainer.ALIGNMENT_END
	add_theme_constant_override("separation", 4)
	set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	offset_left = -320
	offset_right = 320
	offset_top = -250
	offset_bottom = -150
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	var tree := get_tree()
	tree.node_added.connect(_on_node_added)
	for n in tree.root.find_children("*", "", true, false):
		_on_node_added(n)


func _exit_tree() -> void:
	var tree := get_tree()
	if tree and tree.node_added.is_connected(_on_node_added):
		tree.node_added.disconnect(_on_node_added)


# ------------------------------------------------------------- discovery
func _on_node_added(n: Node) -> void:
	var s: Variant = n.get_script()
	if not s is Script:
		return
	match (s as Script).get_global_name():
		&"ExtractPoint":
			_hook(n, "called", func(p: Node, _by: Variant) -> void: _cue_at("lift_incoming", p))
			_hook(n, "opened", func(p: Node) -> void:
				if String(p.get("mode")) == "call_in":
					_cue_at("lift_landed", p))
		&"RedGate":
			_hook(n, "sealed", func(g: Node) -> void: _cue_at("gate_seal", g))
			_hook(n, "unsealed", func(g: Node) -> void: _cue_at("gate_unseal", g))
		&"Weather":
			_hook(n, "lightning_strike", func(pos: Vector3) -> void: SoundCaptions.say("thunder", pos))
		&"BossFight":
			_hook(n, "slam_started", func(pos: Vector3) -> void:
				var r: Variant = n.get("robot")
				SoundCaptions.say("boss_windup", (r as Node3D).global_position if r is Node3D and is_instance_valid(r) else pos))


func _hook(n: Node, sig: String, f: Callable) -> void:
	if n.has_signal(sig):
		n.connect(sig, f)


static func _cue_at(cue: String, n: Node) -> void:
	SoundCaptions.say(cue, (n as Node3D).global_position if n is Node3D and n.is_inside_tree() else null)


# ------------------------------------------------------------- display
func show_cue(cue: String, pos: Variant = null) -> void:
	if not A11y.captions:
		return
	var gap := float(REPEAT_BY_CUE.get(cue, REPEAT))
	if _last.has(cue) and _now - float(_last[cue]) < gap:
		return
	_last[cue] = _now
	var text := String(CUES.get(cue, cue))
	var dir := direction_text(pos)
	text = "[%s%s]" % [text, "  ·  " + dir if dir != "" else ""]
	var line: Dictionary = _lines.get(cue, {})
	if line.is_empty() or not is_instance_valid(line.get("panel")):
		line = _make_line()
		_lines[cue] = line
	(line["label"] as Label).text = text
	line["t"] = 0.0
	(line["panel"] as Control).modulate.a = 1.0
	move_child(line["panel"], get_child_count() - 1)  # newest at the bottom
	while get_child_count() > MAX_LINES:
		_drop(get_child(0))


func _make_line() -> Dictionary:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.72)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 2
	sb.content_margin_bottom = 3
	p.add_theme_stylebox_override("panel", sb)
	var l := Label.new()
	l.add_theme_font_size_override("font_size", 17)
	l.add_theme_color_override("font_color", Color(0.96, 0.96, 0.9))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.add_child(l)
	add_child(p)
	A11y.scale_text(p)
	return {"panel": p, "label": l, "t": 0.0}


func _drop(panel: Node) -> void:
	for k in _lines.keys():
		if _lines[k].get("panel") == panel:
			_lines.erase(k)
	remove_child(panel)
	panel.queue_free()


## "ahead", "behind left", ... relative to the active camera; "" without a
## position or camera.
func direction_text(pos: Variant) -> String:
	if not pos is Vector3:
		return ""
	var cam := get_viewport().get_camera_3d() if get_viewport() else null
	if cam == null:
		return ""
	var to: Vector3 = (pos as Vector3) - cam.global_position
	to.y = 0.0
	if to.length() < 2.0:
		return "close"
	var fwd := -cam.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length() < 0.01:
		return ""
	var ang := rad_to_deg(fwd.normalized().signed_angle_to(to.normalized(), Vector3.UP))  # + = left
	const NAMES := ["ahead", "ahead left", "left", "behind left", "behind", "behind right", "right", "ahead right"]
	var i := int(round(wrapf(ang, 0.0, 360.0) / 45.0)) % 8
	return NAMES[i]


func _process(delta: float) -> void:
	_now += delta
	for k in _lines.keys():
		var line: Dictionary = _lines[k]
		if not is_instance_valid(line.get("panel")):
			_lines.erase(k)
			continue
		line["t"] = float(line["t"]) + delta
		var t := float(line["t"])
		if t > HOLD + FADE:
			_drop(line["panel"])
		elif t > HOLD:
			(line["panel"] as Control).modulate.a = 1.0 - (t - HOLD) / FADE
	if not A11y.captions:
		return
	_poll_t -= delta
	if _poll_t <= 0.0:
		_poll_t = POLL
		_poll_footsteps()


## Robots walking close by that you can't see: the cue a hearing player
## would turn around for.
func _poll_footsteps() -> void:
	var cam := get_viewport().get_camera_3d() if get_viewport() else null
	if cam == null:
		return
	var fwd := -cam.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	# Robot.GROUP holds every Robot (each adds itself in _ready); the older
	# "robots" group is only joined by deploy spawns, so ring fights and the
	# classic yard would stay silent. Dedupe in case a robot is in both.
	var seen := {}
	for r in get_tree().get_nodes_in_group(Robot.GROUP) + get_tree().get_nodes_in_group("robots"):
		if seen.has(r):
			continue
		seen[r] = true
		if not r is Robot or r is PlayerRobot or bool(r.get("dead")) or not (r as Node3D).is_inside_tree():
			continue
		var rb := r as Robot
		var hv := Vector2(rb.velocity.x, rb.velocity.z).length()
		if hv < STEP_SPEED:
			continue
		var to := rb.global_position - cam.global_position
		to.y = 0.0
		if to.length() > STEP_RANGE:
			continue
		if fwd.dot(to.normalized()) > 0.5:   # in front of you (~60° cone): you can see it
			continue
		SoundCaptions.say("footsteps", rb.global_position)
		return
