class_name PlazaPilotCreator
extends HBoxContainer
## Pilot creator panel content: callsign, five look cyclers, a live rotating
## 3D preview in its own world, Randomize and Confirm. Put it inside a
## HubUI.window body; listen to `confirmed` to close the window.
##
## If the cosmetics vendor module exists (res://scripts/hub/vendors/cosmetics.gd,
## static is_unlocked(kind, index)), locked jacket / headset / visor options
## are skipped. It is loaded dynamically so this file compiles without it.

signal confirmed
## Emitted when Close / Esc is pressed once on an unregistered pilot (C24):
## the panel stays open and warns that closing skips registration.
signal close_warned

const Pieces := preload("res://scripts/hub/visual/pilot_pieces.gd")
const COSMETICS_PATH := "res://scripts/hub/vendors/cosmetics.gd"
const KINDS: Array[String] = ["body", "skin", "hair", "hair_color", "facial", "outfit", "jacket", "pants", "accessory", "headset", "visor"]
const KIND_LABELS := {"body": "Body", "skin": "Skin", "jacket": "Top colour", "headset": "Headset", "visor": "Visor",
	"hair": "Hair", "hair_color": "Hair colour", "facial": "Face", "outfit": "Outfit", "pants": "Trousers", "accessory": "Gear"}
const JACKET_NAMES: Array[String] = ["Rust Orange", "Navy", "Crimson", "Moss", "Charcoal", "Bone", "Violet", "Gold"]
const VISOR_NAMES: Array[String] = ["Cyan", "Red", "Green", "Amber", "Violet", "White", "Orange", "Blue"]
const CALLSIGN_MIN := 3
const CALLSIGN_MAX := 16
const RANDOM_CALLSIGNS: Array[String] = ["Rivet", "Ashfall", "Nox", "Cinder", "Patch", "Vanta", "Kestrel", "Bolt", "Static", "Juno", "Torque", "Grit"]

var draft: Dictionary = {}
var callsign_edit: LineEdit
var error_label: Label
var value_labels: Dictionary = {}    # kind -> Label
var swatches: Dictionary = {}        # kind -> ColorRect
var arrows: Dictionary = {}          # kind -> [Button, Button]
var notice_label: Label
var viewport: SubViewport
var model_holder: Node3D
var preview_parts: Dictionary = {}
var _cosmetics: Script = null
var _t: float = 0.0
var _rng := RandomNumberGenerator.new()
## First-run Registry: the first Close / Esc only warns (see request_close()).
var guard_close: bool = false
var warn_label: Label
var _close_warned: bool = false


## First-run Registry (lean): only these look options show up front; "More
## options" reveals the rest (onboarding: fewer choices for a new pilot).
const LEAN_KINDS: Array[String] = ["body", "skin", "hair", "jacket"]

var more_button: Button
var _extra_rows: Array[Control] = []


## Builds the UI. welcome: optional line shown at the top. lean: show only
## LEAN_KINDS until "More options" is pressed.
func setup(welcome: String = "", lean: bool = false) -> void:
	_rng.randomize()
	add_theme_constant_override("separation", 18)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	if ResourceLoader.exists(COSMETICS_PATH):
		var s: Variant = load(COSMETICS_PATH)
		if s is Script:
			for m in (s as Script).get_script_method_list():
				if String(m.get("name", "")) == "is_unlocked":
					_cosmetics = s
					break
	draft = HubState.profile.duplicate()
	for k in KINDS:
		draft[k] = int(draft.get(k, 0))
	# A pilot who never registered starts on the hair the new pilot has.
	if Pieces.available() and not bool(draft.get("created", false)) and int(draft["hair"]) == 0:
		draft["hair"] = Pieces.HAIR_SWEPT

	var left := HubUI.vbox(8)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(left)
	if welcome != "":
		left.add_child(HubUI.wrap_label(welcome, 18, HubUI.CYAN))
	left.add_child(HubUI.label("Callsign (%d-%d letters, digits, - or _)" % [CALLSIGN_MIN, CALLSIGN_MAX], 14, HubUI.DIM))
	var crow := HubUI.hbox()
	callsign_edit = LineEdit.new()
	callsign_edit.text = String(draft.get("callsign", "Rookie"))
	callsign_edit.max_length = 24
	callsign_edit.custom_minimum_size = Vector2(260, 36)
	callsign_edit.add_theme_font_size_override("font_size", 18)
	callsign_edit.text_changed.connect(func(_s: String) -> void: error_label.text = "")
	crow.add_child(callsign_edit)
	crow.add_child(HubUI.button("Random name", _random_callsign, 130, 14))
	left.add_child(crow)
	left.add_child(HSeparator.new())

	# Two columns of compact cyclers.
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 6)
	left.add_child(grid)
	for kind in KINDS:
		var row := HubUI.hbox(4)
		var name_l := HubUI.label(String(KIND_LABELS[kind]), 14, HubUI.DIM)
		name_l.custom_minimum_size = Vector2(82, 0)
		row.add_child(name_l)
		var prev := HubUI.button("<", func() -> void: cycle(kind, -1), 30)
		row.add_child(prev)
		var sw := ColorRect.new()
		sw.custom_minimum_size = Vector2(20, 20)
		sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(sw)
		swatches[kind] = sw
		var val := HubUI.label("", 14)
		val.custom_minimum_size = Vector2(124, 0)
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		val.clip_text = true
		row.add_child(val)
		value_labels[kind] = val
		var next := HubUI.button(">", func() -> void: cycle(kind, 1), 30)
		row.add_child(next)
		arrows[kind] = [prev, next]
		grid.add_child(row)
		if lean and not (kind in LEAN_KINDS):
			row.visible = false
			_extra_rows.append(row)
	if not _extra_rows.is_empty():
		more_button = HubUI.button("More options  (%d more)" % _extra_rows.size(), _show_more, 220, 14)
		left.add_child(more_button)

	notice_label = HubUI.wrap_label("", 13, HubUI.DIM)
	left.add_child(notice_label)
	error_label = HubUI.label("", 15, HubUI.BAD)
	left.add_child(error_label)
	warn_label = HubUI.wrap_label("", 15, HubUI.ACCENT)
	warn_label.visible = false
	left.add_child(warn_label)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(spacer)
	var brow := HubUI.hbox(10)
	brow.add_child(HubUI.button("Randomize", randomize_look, 140))
	var ok := HubUI.button("Confirm", func() -> void: confirm(), 160, 18)
	ok.add_theme_color_override("font_color", HubUI.GOOD)
	brow.add_child(ok)
	left.add_child(brow)

	add_child(_build_preview())
	_refresh()


# ------------------------------------------------------------------ logic
func _show_more() -> void:
	for r in _extra_rows:
		r.visible = true
	if more_button:
		more_button.visible = false


## Asks to close the panel. On the first-run Registry (guard_close) the first
## call shows a warning instead and returns false; the next call returns true.
func request_close() -> bool:
	if not guard_close or _close_warned:
		return true
	_close_warned = true
	warn_label.text = ("You're not registered yet. Close again to skip for now: you'll fly as \"%s\" with this look, " +
		"and the Registry asks again next time. You can register or change your look any time at a MIRROR " +
		"(Pilot Services, just outside the Pilot Bay door).") % String(HubState.profile.get("callsign", "Rookie"))
	warn_label.visible = true
	close_warned.emit()
	return false


func _input(event: InputEvent) -> void:
	# Esc closes hub panels directly (Hub._unhandled_input); catch the first one here.
	if guard_close and not _close_warned and is_visible_in_tree() and event.is_action_pressed("release_mouse"):
		request_close()
		get_viewport().set_input_as_handled()


## "" if the callsign is valid, otherwise the reason.
static func callsign_error(s: String) -> String:
	var c := s.strip_edges()
	if c.length() < CALLSIGN_MIN:
		return "Callsign needs at least %d characters." % CALLSIGN_MIN
	if c.length() > CALLSIGN_MAX:
		return "Callsign can be at most %d characters." % CALLSIGN_MAX
	var re := RegEx.new()
	re.compile("^[A-Za-z0-9 _\\-]+$")
	if re.search(c) == null:
		return "Use only letters, digits, spaces, - and _."
	return ""


func option_count(kind: String) -> int:
	match kind:
		"body": return HubState.BODY_TYPES.size()
		"skin": return HubState.SKIN_TONES.size()
		"jacket": return HubState.JACKET_COLORS.size()
		"headset": return HubState.HEADSET_STYLES.size()
		"visor": return HubState.VISOR_COLORS.size()
		"hair": return PilotModel.HAIR_STYLES.size()
		"hair_color": return PilotModel.HAIR_COLORS.size()
		"facial": return PilotModel.FACIAL.size()
		"outfit": return PilotModel.OUTFITS.size()
		"pants": return PilotModel.PANTS_COLORS.size()
		"accessory": return PilotModel.ACCESSORIES.size()
	return 1


func is_unlocked(kind: String, index: int) -> bool:
	if _cosmetics == null or index <= 0:
		return true
	if not (kind in ["jacket", "headset", "visor"]):
		return true
	return bool(_cosmetics.call("is_unlocked", kind, index))


## Selectable values for a kind (headset includes -1 = none). The current
## value always stays selectable.
func options(kind: String) -> Array[int]:
	var out: Array[int] = []
	if kind == "headset":
		out.append(-1)
	for i in option_count(kind):
		if is_unlocked(kind, i) or int(draft.get(kind, 0)) == i:
			out.append(i)
	if Pieces.available():
		# Only choices with a piece on the new pilot are selectable. The saved
		# one stays in the list (so it can be cycled back to) even if it has none.
		var current := int(draft.get(kind, 0))
		out = out.filter(func(i: int) -> bool: return Pieces.supports(kind, i) or i == current)
	return out


## Can this choice be seen on the new pilot? (False for saved picks with no
## piece yet; the saved value is kept either way.)
func is_fitted(kind: String, index: int) -> bool:
	return not Pieces.available() or (Pieces.row_available(kind) and Pieces.supports(kind, index))


## Rows that cannot change anything (no piece for any choice, or only one).
func row_locked(kind: String) -> bool:
	if not Pieces.available():
		return false
	if not Pieces.row_available(kind):
		return true
	var count := 0
	for i in options(kind):
		if Pieces.supports(kind, i):
			count += 1
	return count <= 1 and not (count == 1 and not Pieces.supports(kind, int(draft.get(kind, 0))))


func cycle(kind: String, dir: int) -> void:
	var opts := options(kind)
	if opts.is_empty():
		return
	var idx := opts.find(int(draft.get(kind, 0)))
	if idx < 0:
		idx = 0
	draft[kind] = opts[posmod(idx + dir, opts.size())]
	_refresh()


func randomize_look() -> void:
	for kind in KINDS:
		var opts := options(kind)
		if Pieces.available():
			if not Pieces.row_available(kind):
				continue
			opts = opts.filter(func(i: int) -> bool: return Pieces.supports(kind, i))
			if opts.is_empty():
				continue
		if kind == "headset" and opts.size() > 1 and _rng.randf() < 0.85:
			opts.erase(-1)
		draft[kind] = opts[_rng.randi_range(0, opts.size() - 1)]
	_refresh()


func _random_callsign() -> void:
	callsign_edit.text = "%s-%d" % [RANDOM_CALLSIGNS[_rng.randi_range(0, RANDOM_CALLSIGNS.size() - 1)], _rng.randi_range(2, 99)]
	error_label.text = ""


## Validates and saves. Returns true on success (and emits `confirmed`).
func confirm() -> bool:
	var err := callsign_error(callsign_edit.text)
	if err != "":
		error_label.text = err
		return false
	var p := {"callsign": callsign_edit.text.strip_edges(), "created": true}
	for k in KINDS:
		p[k] = int(draft[k])
	HubState.set_profile(p)
	confirmed.emit()
	return true


func value_text(kind: String) -> String:
	var text := _value_name(kind)
	if Pieces.available():
		if not Pieces.row_available(kind):
			return "Not yet"
		if not Pieces.supports(kind, int(draft.get(kind, 0))):
			return "%s (not yet)" % text
	return text


func _value_name(kind: String) -> String:
	var v := int(draft.get(kind, 0))
	match kind:
		"body": return HubState.BODY_TYPES[clampi(v, 0, 2)]
		"skin": return "Tone %d" % (v + 1)
		"jacket": return JACKET_NAMES[clampi(v, 0, JACKET_NAMES.size() - 1)]
		"headset": return "None" if v < 0 else HubState.HEADSET_STYLES[clampi(v, 0, HubState.HEADSET_STYLES.size() - 1)]
		"visor": return VISOR_NAMES[clampi(v, 0, VISOR_NAMES.size() - 1)]
		"hair": return PilotModel.HAIR_STYLES[clampi(v, 0, PilotModel.HAIR_STYLES.size() - 1)]
		"hair_color": return PilotModel.HAIR_COLOR_NAMES[clampi(v, 0, PilotModel.HAIR_COLOR_NAMES.size() - 1)]
		"facial": return PilotModel.FACIAL[clampi(v, 0, PilotModel.FACIAL.size() - 1)]
		"outfit": return PilotModel.OUTFITS[clampi(v, 0, PilotModel.OUTFITS.size() - 1)]
		"pants": return PilotModel.PANTS_NAMES[clampi(v, 0, PilotModel.PANTS_NAMES.size() - 1)]
		"accessory": return PilotModel.ACCESSORIES[clampi(v, 0, PilotModel.ACCESSORIES.size() - 1)]
	return str(v)


func _swatch_color(kind: String) -> Color:
	var look := PilotModel.look_from_profile(draft)
	match kind:
		"skin": return look["skin"]
		"jacket": return look["jacket"]
		"visor": return look["visor"]
		"hair_color": return look["hair_color"]
		"pants": return look["pants"]
		"headset": return Color(0.12, 0.12, 0.14) if int(draft["headset"]) >= 0 else Color(0, 0, 0, 0)
	return Color(0, 0, 0, 0)


func _refresh() -> void:
	var not_yet := false
	for kind in KINDS:
		var label := value_labels[kind] as Label
		label.text = value_text(kind)
		var fitted := is_fitted(kind, int(draft.get(kind, 0)))
		label.add_theme_color_override("font_color", Color.WHITE if fitted else HubUI.DIM)
		label.tooltip_text = "" if fitted else "No model for this on the new pilot yet. Your pick stays saved."
		label.mouse_filter = Control.MOUSE_FILTER_PASS
		(swatches[kind] as ColorRect).color = _swatch_color(kind) if fitted else Color(0, 0, 0, 0)
		var locked := row_locked(kind)
		for b: Button in arrows[kind]:
			b.disabled = locked
		not_yet = not_yet or not fitted
	notice_label.text = "" if not Pieces.available() else ("Options marked \"not yet\" have no model on the new pilot. They stay saved and show up when they do." \
		if not_yet else "Trousers and Visor colours, and some hair, headsets, outfits and gear, are coming to the new pilot.")
	_rebuild_model()


# ---------------------------------------------------------------- preview
func _build_preview() -> Control:
	var box := HubUI.vbox(4)
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.custom_minimum_size = Vector2(300, 400)
	box.add_child(svc)
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.size = Vector2i(300, 400)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	svc.add_child(viewport)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.05, 0.06, 0.1)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.52, 0.65)
	env.ambient_light_energy = 0.6
	env.glow_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	viewport.add_child(we)

	var cam := Camera3D.new()
	cam.fov = 40
	cam.transform = Transform3D(Basis(), Vector3(0, 1.25, 3.6)).looking_at(Vector3(0, 0.95, 0), Vector3.UP)
	viewport.add_child(cam)
	cam.current = true
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-35, 30, 0)
	key.light_energy = 1.2
	viewport.add_child(key)
	var rim := OmniLight3D.new()
	rim.position = Vector3(-1.2, 2.0, -1.5)
	rim.light_color = HubUI.CYAN
	rim.light_energy = 2.0
	rim.omni_range = 5
	viewport.add_child(rim)
	var floor_disc := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.8
	cm.bottom_radius = 0.85
	cm.height = 0.08
	floor_disc.mesh = cm
	floor_disc.position = Vector3(0, -0.04, 0)
	floor_disc.material_override = RobotBuilder.make_mat(Color(0.25, 0.27, 0.32))
	viewport.add_child(floor_disc)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.84
	tm.outer_radius = 0.88
	ring.mesh = tm
	ring.material_override = RobotBuilder.make_mat(HubUI.ACCENT, true)
	viewport.add_child(ring)

	model_holder = Node3D.new()
	model_holder.rotation.y = PI
	viewport.add_child(model_holder)
	box.add_child(HubUI.label("Preview", 13, HubUI.DIM))
	return box


func _rebuild_model() -> void:
	if model_holder == null:
		return
	for c in model_holder.get_children():
		model_holder.remove_child(c)
		c.queue_free()
	preview_parts = {}
	var assembled := Pieces.make_figure(draft)
	if assembled != null:
		model_holder.add_child(assembled)
		return
	var fig := Node3D.new()
	model_holder.add_child(fig)
	preview_parts = PilotModel.build(fig, PilotModel.look_from_profile(draft))


func _process(delta: float) -> void:
	_t += delta
	if model_holder:
		model_holder.rotation.y += delta * 0.8
		if preview_parts.has("head"):
			(preview_parts["head"] as Node3D).rotation.y = sin(_t * 1.3) * 0.25
		if preview_parts.has("arm_r"):
			(preview_parts["arm_r"] as Node3D).rotation.z = 0.08 + sin(_t * 2.0) * 0.04
