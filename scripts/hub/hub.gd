class_name Hub
extends Node3D
## The overworld hub: the pilot's private Base (link rig, robot display
## stand, mirror) and the Plaza outside its door (arena, casino, vendors,
## arcade, crowd). Everything is built in code from primitives.
##
## Feature modules live in scripts/hub/modules/*.gd. Each is a Node3D with
##   func setup(hub: Hub) -> void
## that builds its geometry inside its zone (see ZONES) and adds
## HubInteractables. The hub loads every module that exists, so modules can
## be added or removed without touching this file.
##
## Layout (metres, +X east, -Z north). The Base door is at (0, 0, 12).

const ZONES := {
	"base": Rect2(-14, 12, 28, 24),      # x, z, width, depth (private Base interior)
	"plaza": Rect2(-18, -22, 36, 30),    # open central square
	"arena": Rect2(-18, -58, 36, 34),    # north: ring + stands + betting window
	"casino": Rect2(-46, -30, 26, 34),   # west building
	"vendors": Rect2(20, -30, 26, 24),   # east row of shops
	"arcade": Rect2(20, -4, 26, 12),     # east, south of vendors
}
const RIG_POS := Vector3(-6, 0, 26)
const SPAWN_POS := Vector3(-6, 0, 24.3)
const MODULE_DIR := "res://scripts/hub/modules/"

var pilot: HubPilot
var ui_layer: CanvasLayer
var hud_root: Control
var panel_holder: Control
var current_panel: Control
var prompt_label: Label
var wallet_label: RichTextLabel
var zone_label: Label
var toast_box: VBoxContainer
var fade_rect: ColorRect
var modules: Dictionary = {}     # module name -> Node3D
var _last_zone: String = ""
var display_root: Node3D


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_build_environment()
	_build_ground()
	_build_base()
	_build_ui()
	pilot = HubPilot.new()
	pilot.name = "Pilot"
	pilot.position = SPAWN_POS
	add_child(pilot)
	_load_modules()
	HubState.wallet_changed.connect(_refresh_wallet)
	_refresh_wallet()
	if GameState.last_report != "" and GameState.runs > 0:
		toast("Last run: " + GameState.last_report, 6.0)


# ------------------------------------------------------------ public API
## Opens a modal panel (from HubUI.window or any Control). Frees the mouse
## and stops the pilot until it closes.
func open_panel(root: Control) -> void:
	close_panel()
	current_panel = root
	panel_holder.add_child(root)
	if root.has_user_signal("close_requested"):
		root.connect("close_requested", close_panel)
	pilot.controls_enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close_panel() -> void:
	if current_panel and is_instance_valid(current_panel):
		current_panel.queue_free()
	current_panel = null
	if pilot:
		pilot.controls_enabled = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func is_panel_open() -> bool:
	return current_panel != null and is_instance_valid(current_panel)


## Short message stacked at the top-left.
func toast(text: String, seconds: float = 3.5) -> void:
	var l := HubUI.wrap_label(text, 16, HubUI.CYAN)
	l.custom_minimum_size = Vector2(520, 0)
	toast_box.add_child(l)
	get_tree().create_timer(seconds).timeout.connect(func() -> void:
		if is_instance_valid(l):
			l.queue_free())


## Floating 3D text (signs, neon).
func add_sign(text: String, pos: Vector3, color: Color = HubUI.ACCENT, size: int = 96, parent: Node3D = null, billboard: bool = false) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = 0.01
	l.modulate = color
	l.outline_size = 12
	l.outline_modulate = Color(0, 0, 0, 0.8)
	l.position = pos
	if billboard:
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	(parent if parent else self).add_child(l)
	return l


## Box with collision. Use for walls, counters, tables.
static func solid_box(parent: Node3D, size: Vector3, pos: Vector3, color: Color, emissive: bool = false) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	parent.add_child(body)
	RobotBuilder.add_box(body, size, Vector3.ZERO, color, emissive)
	return body


static func light(parent: Node3D, pos: Vector3, color: Color, energy: float = 2.0, rng: float = 10.0) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_color = color
	l.light_energy = energy
	l.omni_range = rng
	parent.add_child(l)
	return l


## Zone centre on the ground.
static func zone_center(zone: String) -> Vector3:
	var r: Rect2 = ZONES[zone]
	return Vector3(r.position.x + r.size.x / 2, 0, r.position.y + r.size.y / 2)


func zone_at(p: Vector3) -> String:
	for z in ZONES:
		if (ZONES[z] as Rect2).has_point(Vector2(p.x, p.z)):
			return z
	return "plaza"


func module(name: String) -> Node3D:
	return modules.get(name)


# ------------------------------------------------------------- building
func _build_environment() -> void:
	var env := Environment.new()
	PostFX.apply(env, "night_city")
	# Night sky with stars, moon and city glow (also feeds reflections).
	env.background_mode = Environment.BG_SKY
	env.sky = NightSky.make()
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.35, 0.38, 0.55)
	env.ambient_light_energy = 0.55
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_bloom = 0.12
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.12, 0.1, 0.18)
	env.fog_density = 0.008
	env.fog_sky_affect = 0.25
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var moon := DirectionalLight3D.new()
	moon.rotation_degrees = Vector3(-55, -30, 0)
	moon.light_color = Color(0.6, 0.65, 0.9)
	moon.light_energy = 0.35
	moon.shadow_enabled = true
	add_child(moon)


## Rain-slick street look: low roughness so the neon signs reflect (SSR on
## high quality, sky reflections otherwise). Keeps the grime texture.
func _glossy(mi: MeshInstance3D, roughness: float) -> void:
	if mi == null:
		return
	var m := mi.material_override as StandardMaterial3D
	if m:
		m.roughness = roughness
		m.metallic = 0.2
		m.uv1_scale = Vector3.ONE * 0.08
		m.normal_scale = 0.15


func _build_ground() -> void:
	# One big floor slab under the whole hub, plus edge walls so the pilot stays inside.
	var slab := solid_box(self, Vector3(110, 0.4, 110), Vector3(0, -0.2, -12), Color(0.14, 0.14, 0.16))
	_glossy(slab.get_child(1) as MeshInstance3D, 0.35)
	var paving := RobotBuilder.add_box(self, Vector3(36, 0.02, 30), Vector3(0, 0.01, -7), Color(0.2, 0.19, 0.18))  # plaza paving
	_glossy(paving, 0.16)
	for w in [
		[Vector3(110, 8, 1), Vector3(0, 4, -64)], [Vector3(110, 8, 1), Vector3(0, 4, 40)],
		[Vector3(1, 8, 110), Vector3(-52, 4, -12)], [Vector3(1, 8, 110), Vector3(52, 4, -12)],
	]:
		solid_box(self, w[0], w[1], Color(0.1, 0.1, 0.13))
	# City backdrop towers beyond the walls, with lit windows.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 40:
		var ang := float(i) / 40.0 * TAU
		var d := rng.randf_range(70, 95)
		var h := rng.randf_range(18, 55)
		var p := Vector3(cos(ang) * d, h / 2, sin(ang) * d - 12)
		RobotBuilder.add_box(self, Vector3(rng.randf_range(8, 16), h, rng.randf_range(8, 16)), p, Color(0.07, 0.07, 0.1))
		var wc := Color.from_hsv(rng.randf_range(0.05, 0.6), 0.6, 1.0)
		RobotBuilder.add_box(self, Vector3(1.2, h * 0.8, 0.1), p + Vector3(0, 0, 0) + (Vector3(0, 0, -12) - p).normalized() * 6.5, wc, true)
	# Street lamps around the plaza.
	for x in [-16, 16]:
		for z in [-20, -8, 4]:
			RobotBuilder.add_cylinder(self, 0.08, 4.5, Vector3(x, 2.25, z), Vector3.ZERO, Color(0.2, 0.2, 0.22))
			RobotBuilder.add_box(self, Vector3(0.5, 0.15, 0.5), Vector3(x, 4.5, z), Color(1.0, 0.85, 0.6), true)
			light(self, Vector3(x, 4.2, z), Color(1.0, 0.8, 0.55), 1.6, 12)


func _build_base() -> void:
	var r: Rect2 = ZONES["base"]
	var x0 := r.position.x
	var x1 := r.position.x + r.size.x
	var z0 := r.position.y
	var z1 := r.position.y + r.size.y
	var wall := Color(0.18, 0.19, 0.22)
	# Walls with a door gap (4 m) at the north side facing the plaza.
	solid_box(self, Vector3(r.size.x, 6, 0.4), Vector3(0, 3, z1), wall)
	solid_box(self, Vector3(0.4, 6, r.size.y), Vector3(x0, 3, (z0 + z1) / 2), wall)
	solid_box(self, Vector3(0.4, 6, r.size.y), Vector3(x1, 3, (z0 + z1) / 2), wall)
	var side_w := (r.size.x - 4.0) / 2.0
	solid_box(self, Vector3(side_w, 6, 0.4), Vector3(x0 + side_w / 2, 3, z0), wall)
	solid_box(self, Vector3(side_w, 6, 0.4), Vector3(x1 - side_w / 2, 3, z0), wall)
	solid_box(self, Vector3(4, 2, 0.4), Vector3(0, 5, z0), wall)  # lintel
	RobotBuilder.add_box(self, Vector3(r.size.x, 0.3, r.size.y), Vector3(0, 6.1, (z0 + z1) / 2), Color(0.12, 0.12, 0.14))  # roof
	RobotBuilder.add_box(self, Vector3(4.2, 0.12, 0.1), Vector3(0, 4.05, z0 - 0.25), HubUI.ACCENT, true)
	add_sign("YOUR BASE", Vector3(0, 4.5, z0 - 0.3), HubUI.ACCENT, 72).rotation.y = PI  # read from the plaza side
	RobotBuilder.add_box(self, Vector3(r.size.x - 1, 0.02, r.size.y - 1), Vector3(0, 0.02, (z0 + z1) / 2), Color(0.24, 0.24, 0.26))
	light(self, Vector3(-6, 5, 26), Color(0.4, 0.8, 1.0), 2.5, 12)
	light(self, Vector3(6, 5, 22), Color(1.0, 0.75, 0.5), 2.5, 12)
	light(self, Vector3(0, 5, 32), Color(1.0, 0.9, 0.8), 1.5, 12)

	# Link rig chair: the way into the garage console and deployment.
	var rig := Node3D.new()
	rig.position = RIG_POS
	add_child(rig)
	solid_box(rig, Vector3(1.2, 0.5, 1.2), Vector3(0, 0.25, 0), Color(0.15, 0.15, 0.17))
	RobotBuilder.add_box(rig, Vector3(1.0, 0.25, 1.0), Vector3(0, 0.62, 0), Color(0.25, 0.27, 0.32))
	RobotBuilder.add_box(rig, Vector3(1.0, 1.4, 0.25), Vector3(0, 1.3, 0.45), Color(0.25, 0.27, 0.32))
	RobotBuilder.add_box(rig, Vector3(0.7, 0.3, 0.35), Vector3(0, 2.15, 0.3), Color(0.12, 0.12, 0.14))
	RobotBuilder.add_box(rig, Vector3(0.6, 0.06, 0.06), Vector3(0, 2.1, 0.1), HubUI.CYAN, true)
	for sx in [-1.6, 1.6]:
		RobotBuilder.add_box(rig, Vector3(0.9, 0.6, 0.06), Vector3(sx, 1.6, -0.2), HubUI.CYAN.darkened(0.5), true)
	add_sign("LINK RIG", Vector3(0, 2.9, 0.3), HubUI.CYAN, 56, rig, true)
	var rig_it := HubInteractable.make("Sit in the link rig (build and deploy)", _enter_rig, 2.4)
	rig.add_child(rig_it)

	# Display stand with the current build on it.
	var stand := Node3D.new()
	stand.position = Vector3(5, 0, 25)
	add_child(stand)
	RobotBuilder.add_cylinder(stand, 1.8, 0.3, Vector3(0, 0.15, 0), Vector3.ZERO, Color(0.3, 0.32, 0.36))
	RobotBuilder.add_cylinder(stand, 1.85, 0.05, Vector3(0, 0.03, 0), Vector3.ZERO, HubUI.ACCENT)
	display_root = Node3D.new()
	display_root.position = Vector3(0, 0.3, 0)
	stand.add_child(display_root)
	RobotBuilder.build(display_root, GameState.loadout, "player")
	RobotPaint.paint_pilot(display_root, GameState.loadout)
	var spot := SpotLight3D.new()
	spot.position = Vector3(0, 5.5, 2)
	spot.rotation = Vector3(-1.2, 0, 0)
	spot.spot_angle = 30
	spot.light_energy = 5
	stand.add_child(spot)
	var stats := GameState.compute_stats(GameState.loadout)
	add_sign("YOUR BUILD  rating %d" % int(stats["rating"]), Vector3(0, 3.6, 0), Color.WHITE, 40, stand, true)

	# Run board: last report and totals.
	var board := Node3D.new()
	board.position = Vector3(-12.6, 0, 18)
	board.rotation.y = PI / 2
	add_child(board)
	RobotBuilder.add_box(board, Vector3(4, 2.2, 0.1), Vector3(0, 2.2, 0), Color(0.05, 0.06, 0.08))
	var txt := "RUNS %d   EXTRACTS %d   SCRAP %d" % [GameState.runs, GameState.extracts, GameState.scrap]
	add_sign(txt, Vector3(0, 2.9, 0.1), HubUI.CYAN, 32, board)
	var rep := add_sign(GameState.last_report if GameState.last_report != "" else "No runs yet.", Vector3(0, 2.2, 0.1), Color.WHITE, 24, board)
	rep.width = 380
	rep.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _enter_rig() -> void:
	pilot.controls_enabled = false
	fade_rect.visible = true
	var tw := create_tween()
	fade_rect.modulate.a = 0.0
	tw.tween_property(fade_rect, "modulate:a", 1.0, 0.6)
	tw.tween_callback(func() -> void: GameState.request_scene("garage"))


func _load_modules() -> void:
	var dir := DirAccess.open(MODULE_DIR)
	if dir == null:
		return
	var files: Array[String] = []
	for f in dir.get_files():
		# Exported builds list .gd.remap / .gdc; normalise to the .gd path.
		var name := f.replace(".remap", "")
		if name.ends_with(".gd") and not files.has(name):
			files.append(name)
	files.sort()
	for f in files:
		var scr: Script = load(MODULE_DIR + f)
		if scr == null:
			push_error("Hub: failed to load module %s" % f)
			continue
		var m: Node = scr.new()
		var mname := f.get_basename()
		m.name = mname.to_pascal_case()
		add_child(m)
		modules[mname] = m
		if m.has_method("setup"):
			m.setup(self)


# ------------------------------------------------------------------- UI
func _build_ui() -> void:
	ui_layer = CanvasLayer.new()
	add_child(ui_layer)
	hud_root = Control.new()
	hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(hud_root)

	wallet_label = RichTextLabel.new()
	wallet_label.bbcode_enabled = true
	wallet_label.fit_content = true
	wallet_label.scroll_active = false
	wallet_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wallet_label.add_theme_font_size_override("normal_font_size", 18)
	wallet_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	wallet_label.offset_left = -420
	wallet_label.offset_right = -16
	wallet_label.offset_top = 12
	hud_root.add_child(wallet_label)

	zone_label = HubUI.label("", 28, HubUI.ACCENT)
	zone_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	zone_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	zone_label.offset_left = -300
	zone_label.offset_right = 300
	zone_label.offset_top = 14
	hud_root.add_child(zone_label)

	prompt_label = HubUI.label("", 20)
	prompt_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt_label.offset_left = -400
	prompt_label.offset_right = 400
	prompt_label.offset_top = -120
	hud_root.add_child(prompt_label)

	toast_box = HubUI.vbox(4)
	toast_box.position = Vector2(16, 16)
	toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_root.add_child(toast_box)

	var help := HubUI.label("WASD walk   Shift run   Mouse look   E use   Esc menu", 13, HubUI.DIM)
	help.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	help.offset_left = 16
	help.offset_top = -30
	hud_root.add_child(help)

	panel_holder = Control.new()
	panel_holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(panel_holder)

	fade_rect = ColorRect.new()
	fade_rect.color = Color(0, 0, 0)
	fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade_rect.visible = false
	ui_layer.add_child(fade_rect)


func _refresh_wallet() -> void:
	wallet_label.text = "[right][color=#ffd27a]%s[/color]   [color=#7ff0ff]%s[/color]   [color=#d9a6ff]%s[/color]   [color=#cccccc]%s[/color]\n[color=#aaaaaa]%s[/color][/right]" % [
		HubUI.money(HubState.credits, "credits"), HubUI.money(HubState.chips, "chips"),
		HubUI.money(HubState.fame, "fame"), HubUI.money(GameState.scrap, "scrap"),
		String(HubState.profile.get("callsign", "")),
	]


func _unhandled_input(event: InputEvent) -> void:
	if is_panel_open() and event.is_action_pressed("release_mouse"):
		close_panel()
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if pilot == null:
		return
	var z := zone_at(pilot.global_position)
	if z != _last_zone:
		_last_zone = z
		var names := {"base": "YOUR BASE", "plaza": "SCRAPLINE PLAZA", "arena": "THE RING", "casino": "LUCKY BOLT CASINO", "vendors": "VENDOR ROW", "arcade": "ARCADE"}
		zone_label.text = String(names.get(z, z.to_upper()))
		zone_label.modulate.a = 1.0
		create_tween().tween_property(zone_label, "modulate:a", 0.0, 2.5).set_delay(1.5)
	if is_panel_open() or not pilot.controls_enabled:
		prompt_label.text = ""
	elif pilot.nearest:
		var lock := pilot.nearest.lock_text()
		prompt_label.text = lock if lock != "" else "[E]  " + pilot.nearest.prompt
		prompt_label.add_theme_color_override("font_color", HubUI.BAD if lock != "" else Color.WHITE)
	else:
		prompt_label.text = ""
