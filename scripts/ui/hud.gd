class_name Hud
extends CanvasLayer
## In-run HUD drawn as the robot's sensor overlay: part damage map, heat,
## cargo, prompts, message log, and a static/glitch layer that grows as
## the chassis (and its optics) take damage.

const STATIC_SHADER := """
shader_type canvas_item;
uniform float intensity : hint_range(0.0, 1.0) = 0.0;
float rnd(vec2 co) { return fract(sin(dot(co, vec2(12.9898, 78.233))) * 43758.5453); }
void fragment() {
	vec2 cell = floor(UV * vec2(320.0, 180.0));
	float n = rnd(cell + vec2(floor(TIME * 30.0) * 7.13, floor(TIME * 30.0) * 3.71));
	float band = step(0.985, rnd(vec2(floor(UV.y * 60.0), floor(TIME * 12.0))));
	COLOR = vec4(vec3(n), clamp(intensity + band * intensity, 0.0, 1.0));
}
"""

var player: PlayerRobot
var part_rows: Dictionary = {}   # slot -> {bar, label}
var heat_bar: ProgressBar
var heat_label: Label
var cargo_label: Label
var objective_label: Label
var prompt_label: Label
var center_label: Label
var log_box: VBoxContainer
var static_mat: ShaderMaterial
var center_text: String = ""
var force_static: float = 0.0
var enemies_left: int = 0
var objective_text: String = ""   # set by the deployment; overrides the default line


func bind(p: PlayerRobot) -> void:
	player = p
	_build()


func _label(text: String, size: int, color: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 6)
	return l


## Anchors a control to a screen corner/edge with a pixel offset from it.
static func _place(c: Control, preset: Control.LayoutPreset, ofs: Vector2) -> void:
	c.set_anchors_preset(preset)
	c.offset_left = ofs.x
	c.offset_top = ofs.y
	c.offset_right = ofs.x + c.custom_minimum_size.x
	c.offset_bottom = ofs.y + c.custom_minimum_size.y


func _build() -> void:
	# Static overlay (behind the HUD text).
	var static_rect := ColorRect.new()
	static_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	static_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = STATIC_SHADER
	static_mat = ShaderMaterial.new()
	static_mat.shader = sh
	static_rect.material = static_mat
	add_child(static_rect)

	# Crosshair
	var cross := _label("+", 30, Color(0.6, 1.0, 1.0))
	cross.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cross.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cross.custom_minimum_size = Vector2(40, 40)
	add_child(cross)
	_place(cross, Control.PRESET_CENTER, Vector2(-20, -20))

	# Part damage map (top left)
	var panel := PanelContainer.new()
	panel.position = Vector2(16, 16)
	add_child(panel)
	var vb := VBoxContainer.new()
	panel.add_child(vb)
	vb.add_child(_label("PART DAMAGE MAP", 16, Color(0.6, 1.0, 1.0)))
	for slot in PartDB.SLOTS:
		if not player.parts.has(slot):
			continue
		var row := HBoxContainer.new()
		var name_l := _label("%s: %s" % [PartDB.SLOT_LABELS[slot], PartDB.part_name(String(player.parts[slot]["id"]))], 14)
		name_l.custom_minimum_size = Vector2(250, 0)
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(150, 16)
		bar.show_percentage = false
		bar.max_value = 100
		row.add_child(name_l)
		row.add_child(bar)
		vb.add_child(row)
		part_rows[slot] = {"bar": bar, "label": name_l}

	# Heat (bottom centre)
	var heat_box := VBoxContainer.new()
	heat_box.custom_minimum_size = Vector2(320, 44)
	add_child(heat_box)
	_place(heat_box, Control.PRESET_CENTER_BOTTOM, Vector2(-160, -80))
	heat_label = _label("HEAT 0%", 16)
	heat_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heat_box.add_child(heat_label)
	heat_bar = ProgressBar.new()
	heat_bar.custom_minimum_size = Vector2(320, 18)
	heat_bar.show_percentage = false
	heat_box.add_child(heat_bar)

	# Cargo + objective (top right)
	var tr := VBoxContainer.new()
	tr.custom_minimum_size = Vector2(414, 0)
	add_child(tr)
	_place(tr, Control.PRESET_TOP_RIGHT, Vector2(-430, 16))
	objective_label = _label("", 16, Color(0.5, 1.0, 0.5))
	objective_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	objective_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	tr.add_child(objective_label)
	cargo_label = _label("", 18, Color(1.0, 0.85, 0.4))
	cargo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cargo_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	tr.add_child(cargo_label)

	# Interaction prompt (below crosshair)
	prompt_label = _label("", 20, Color(1.0, 1.0, 0.7))
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt_label.custom_minimum_size = Vector2(800, 0)
	add_child(prompt_label)
	_place(prompt_label, Control.PRESET_CENTER, Vector2(-400, 60))

	# Big centre banner
	center_label = _label("", 44, Color(1, 1, 1))
	center_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_label.custom_minimum_size = Vector2(1000, 0)
	add_child(center_label)
	_place(center_label, Control.PRESET_CENTER, Vector2(-500, -170))

	# Message log (bottom left)
	log_box = VBoxContainer.new()
	log_box.custom_minimum_size = Vector2(560, 170)
	log_box.alignment = BoxContainer.ALIGNMENT_END
	add_child(log_box)
	_place(log_box, Control.PRESET_BOTTOM_LEFT, Vector2(16, -190))

	# Controls hint (bottom right)
	var hint := _label("WASD move · Mouse aim · LMB/RMB fire arms · Shift boost (heat)\nE pick up / hold to strip · Esc free mouse", 13, Color(0.8, 0.8, 0.8))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint.custom_minimum_size = Vector2(600, 0)
	add_child(hint)
	_place(hint, Control.PRESET_BOTTOM_RIGHT, Vector2(-616, -56))


func log_msg(text: String) -> void:
	if log_box == null:
		return
	var l := _label(text, 15)
	log_box.add_child(l)
	while log_box.get_child_count() > 7:
		log_box.get_child(0).free()
	get_tree().create_timer(7.0).timeout.connect(_expire_msg.bind(weakref(l)))


func _expire_msg(ref: WeakRef) -> void:
	var l: Node = ref.get_ref()
	if l:
		l.queue_free()


func _process(_delta: float) -> void:
	if player == null:
		return
	for slot in part_rows:
		var p: Dictionary = player.parts[slot]
		var row: Dictionary = part_rows[slot]
		var bar: ProgressBar = row["bar"]
		var ratio := clampf(float(p["hp"]) / maxf(1.0, float(p["max_hp"])), 0.0, 1.0)
		bar.value = ratio * 100.0
		bar.modulate = Color(1.0, 0.25, 0.2).lerp(Color(0.3, 1.0, 0.4), ratio)
		if p["destroyed"]:
			(row["label"] as Label).add_theme_color_override("font_color", Color(1, 0.3, 0.3))
			(row["label"] as Label).text = "%s: DESTROYED" % PartDB.SLOT_LABELS[slot]

	heat_bar.value = player.heat
	heat_bar.modulate = Color(1, 1, 1).lerp(Color(1, 0.3, 0.1), player.heat / 100.0)
	if player.shutdown_timer > 0.0:
		heat_label.text = "OVERHEAT: SHUTDOWN %.1fs" % player.shutdown_timer
		heat_label.add_theme_color_override("font_color", Color(1, 0.3, 0.2))
	else:
		heat_label.text = "HEAT %d%%" % int(player.heat)
		heat_label.add_theme_color_override("font_color", Color(1, 1, 1))

	cargo_label.text = "Cargo %d/%d parts · %d Scrap" % [player.cargo_parts.size(), player.cargo_capacity, player.cargo_scrap]
	objective_label.text = objective_text if objective_text != "" else "Rogue bots active: %d\nReach a green EXTRACT beacon and hold for 5s to bank your haul." % enemies_left
	prompt_label.text = player.prompt_text
	center_label.text = center_text

	# Optics damage -> sensor static. Flicker scales with chassis damage.
	var glitch := 0.0
	if player.parts.has("chassis"):
		var c: Dictionary = player.parts["chassis"]
		var dmg := 1.0 - clampf(float(c["hp"]) / maxf(1.0, float(c["max_hp"])), 0.0, 1.0)
		glitch = dmg * 0.12 * (0.6 + 0.4 * sin(Time.get_ticks_msec() * 0.02))
	static_mat.set_shader_parameter("intensity", clampf(maxf(force_static, glitch + player.hit_flash * 0.25), 0.0, 1.0))
