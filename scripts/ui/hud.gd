class_name Hud
extends CanvasLayer
## In-run HUD drawn as the robot's sensor overlay: part damage map, heat,
## cargo, prompts, message log, and a static/glitch layer that grows as
## the chassis (and its optics) take damage.
##
## Feedback layer (see scripts/fx/): dynamic reticle with arm readiness and
## charge, hit markers, damage-direction arcs, headset vignette/scanlines,
## boot sequence, low-integrity warning. bind() also creates the FxDirector,
## which hooks every robot for world FX, procedural audio and hit-stop.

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

const HEADSET_SHADER := """
shader_type canvas_item;
uniform float vignette = 0.35;
uniform float scanlines = 0.014;
uniform float red_pulse = 0.0;
uniform float hurt = 0.0;
uniform float boot = 0.0;
void fragment() {
	vec2 d = UV - vec2(0.5);
	d.x *= 1.25;
	float r = length(d);
	float edge = smoothstep(0.38, 0.85, r);
	float scan = scanlines * (0.5 + 0.5 * sin(UV.y * 900.0 + TIME * 6.0));
	float sweep = boot * smoothstep(0.03, 0.0, abs(UV.y - fract(TIME * 0.9)));
	vec3 tint = mix(vec3(0.0, 0.05, 0.06), vec3(0.75, 0.02, 0.0), clamp(red_pulse + hurt, 0.0, 1.0));
	float a = edge * vignette + scan + edge * (red_pulse * 0.55 + hurt * 0.6) + boot * 0.35;
	vec3 col = mix(tint, vec3(0.6, 1.0, 1.0), clamp(sweep, 0.0, 1.0));
	COLOR = vec4(col, clamp(a + sweep * 0.5, 0.0, 1.0));
}
"""
const FxDirectorScript := preload("res://scripts/fx/fx_director.gd")
const ReticleScript := preload("res://scripts/fx/reticle.gd")
const ReticleStyles := preload("res://scripts/fx/reticle_styles.gd")
const MeleeMagnetCfg := preload("res://scripts/combat/melee_magnet.gd")
const CombatCfg := preload("res://scripts/combat/combat_config.gd")

const BOOT_TIME := 1.5
const LOW_INTEGRITY := 0.3
const HEAT_REDLINE := 85.0
const ROW_FLASH_TIME := 0.5
const BANNER_MARGIN := 260.0  # C16: centre banner keeps clear of the screen edges
const AIM_RAY_LEN := 250.0
const MAX_REAL_DELTA := 0.1
const SPREAD_PER_SPEED := 18.0     # px of reticle spread at full move speed
const SPREAD_BOOST := 12.0
const SPREAD_SMOOTH := 12.0
# C18 run log: every line gets a category with its own colour, glyph and
# lifetime, so rules and warnings outlast weather chatter. The log sits in
# the top-right block, under the cargo line (playtest 12/18).
const LOG_WIDTH := 410.0
const LOG_FADE_SECONDS := 0.75
const LOG_LINES := 2          # live lines on screen
const LOG_HISTORY := 60       # lines kept for the hold-L scroll-back
const LOG_HISTORY_SHOWN := 18
const LOG_ACTION := "log_history"
const LOG_CATS := {
	"warn": {"glyph": "!", "color": Color(1.0, 0.66, 0.28), "life": 15.0, "name": "RULE / WARNING"},
	"combat": {"glyph": "x", "color": Color(1.0, 0.45, 0.42), "life": 6.0, "name": "COMBAT"},
	"loot": {"glyph": "+", "color": Color(0.55, 1.0, 0.6), "life": 8.0, "name": "LOOT"},
	"ambient": {"glyph": "~", "color": Color(0.62, 0.76, 0.95), "life": 5.0, "name": "WEATHER"},
	"event": {"glyph": "i", "color": Color(0.93, 0.93, 0.93), "life": 8.0, "name": "EVENT"},
}
const LOG_WARN_WORDS := ["one way", "no way back", "death", "costs your", "lost", "lose ", "can't", "cannot",
	"too late", "last call", "failing", "is dark", "goes dark", "beacon is dark", "sealed", "extraction called",
	"must be called", "only way out", "knows where you are", "cover is off", "cover has expired", "spotted you",
	"redline", "overheated", "no room", "cargo full", "left it behind", "left on the ground", "link severed",
	"link broken", "locked you out", "trace spike", "alert", "last stand", "get out", "locator ping", "flare",
	"recall tag", "red yard", "warning", "timer expired", "nemesis", "carrying your", "furnace heat", "cooking your bot", "taking fire", "window closed"]
const LOG_AMBIENT_WORDS := ["weather", "forecast", "storm", "lightning", "rain", "fog", "dust", "wind", "old boot"]
const LOG_EVENT_WORDS := ["supply drop inbound", "bounty posted", "convoy rolling", "vault surfaced", "link established"]
const LOG_COMBAT_WORDS := ["destroyed", "is down", " down", "boss", "rival", "hostile", "attack", "strike",
	"fried", "scorched", "kill", "guards", "engaging", "shut down", "reinforcements", "damaged", "hit "]
const LOG_LOOT_WORDS := ["scrap", "stowed", "salvage", "loot", "cache", "crate", "found a", "secured", "dug up",
	"mounted", "took ", "parts", "bounty", "credits", "supply drop cracked"]
const PART_TAGS := {"chassis": "CHASSIS", "legs": "LEGS", "weapon_l": "L ARM", "weapon_r": "R ARM", "core": "CORE"}

var player: PlayerRobot
## Per-frame cache so _process only touches the engine when a value changed.
var _sev_cache: Dictionary = {}     # slot -> [hp, max_hp, destroyed, severity]
var _heat_text: String = ""
var _heat_col: Color = Color(-1, -1, -1)
var _heat_val: float = -1.0
var _cargo_sig: Array = []
var _cargo_t: float = 0.0
var _last_center: String = "\u0001"  # center_text last split into the two banner lines
var _banner_key: Array = []
var _banner_t: float = 0.0
var _fx_static: float = -1.0
var _fx_red: float = -1.0
var _fx_hurt: float = -1.0
var _fx_boot: float = -1.0
var fx: FxDirector
var reticle: Reticle
var scan_card: ScanCard  # C31: enemy part card beside the crosshair (scripts/ui/scan_card.gd)
var headset_mat: ShaderMaterial
var boot_label: Label
var warn_label: Label
var heat_redline: ColorRect
var heat_box: VBoxContainer
var condition_chip: Label  # C61: "YARD: Scrap Rush" chip, top right
## First-raid HUD (Onboarding.first_raid): fewer widgets until the pilot needs them.
var minimal: bool = false
var _heat_seen: bool = false
var boot_t: float = 0.0
var integrity_critical: bool = false
var _hurt: float = 0.0
var _last_usec: int = 0
var part_rows: Dictionary = {}   # slot -> {bar, label}
var _damage_pulse_t := 0.0  # C66: PART DAMAGE MAP amber pulse clock
var part_list_box: VBoxContainer  # PART DAMAGE MAP rows live here (rebuilt on refit)
var silhouette: DamageSilhouette  # C103: robot outline beside the rows, parts tinted by damage
var heat_bar: ProgressBar
var heat_label: Label
var cargo_label: Label
var objective_label: Label
var prompt_label: Label
var center_label: Label
var center_sub_label: Label       # banner detail lines (smaller, wraps): C16
var top_right_box: VBoxContainer  # objective + cargo block, with the run log under it
var log_box: VBoxContainer
var log_history: Array = []       # C18: [{text, cat, t}] newest last, for the hold-L scroll-back
var log_history_panel: PanelContainer
var _log_history_box: VBoxContainer
var _log_t0: int = 0
var static_mat: ShaderMaterial
var center_text: String = ""
## Tyler 12/19: in a raid alerts must not sit in the middle of the view and
## distract a fight. When true (DeployWorld sets it) the banner rides in a
## compact lane under the top-centre stack (compass, raid clock, boss bar,
## HOT ZONE tag, handler radio) instead of above the reticle.
var banner_top_lane: bool = false
var center_banner: VBoxContainer
var force_static: float = 0.0
var enemies_left: int = 0
var _hud_alpha: float = 1.0       # Settings > HUD opacity
var objective_text: String = ""   # set by the deployment; overrides the default line
## Contextual help for the first loot and extraction.
var guide_label: Label
var _guide_t: float = 0.0
## Cargo grid screen (scripts/inventory/inventory_screen.gd), open while not null.
var inventory_screen: InventoryScreen = null


func bind(p: PlayerRobot) -> void:
	player = p
	var host := get_parent()
	# A new career pilot's first raid shows only what it needs (Onboarding):
	# no gadget belt, no ability box, and the heat bar only once heat shows up.
	minimal = Onboarding.first_raid() and not (host != null and host.has_method("concede"))
	_build()
	boot_t = BOOT_TIME
	fx = FxDirectorScript.new()
	fx.name = "FxDirector"
	fx.setup(self, p)
	add_child(fx)
	fx.sfx.play_2d.call_deferred("boot", -8.0)
	FieldTips.attach(self)  # C25: first-time tips (scripts/ui/tips.gd)
	_bind_guard(p)  # C72: GRAZE / BLOCK / PARRY reticle tags
	preload("res://scripts/ui/ram_hint.gd").attach(self)  # C73: shoulder-ram hint once both arms are gone


func _label(text: String, size: int, color: Color = Color.WHITE) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", preload("res://art/barlow/BarlowCondensed-SemiBold.ttf"))
	l.text = text
	l.add_theme_font_size_override("font_size", size + 2)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 4)
	A11y.scale_text(l)  # C55: text size (log lines are made after the HUD is built)
	return l


static func _hud_box(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = 3
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.set_corner_radius_all(1)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb


## Thin HUD bar: dark track, white fill (tinted per frame via modulate).
static func _style_bar(bar: ProgressBar) -> void:
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.0, 0.0, 0.0, 0.55)
	bg.set_corner_radius_all(2)
	bg.border_color = Color(1, 1, 1, 0.12)
	bg.set_border_width_all(1)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.92, 0.95, 0.97)
	fill.set_corner_radius_all(2)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)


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

	# Headset overlay: vignette, scanlines, low-integrity pulse, boot sweep.
	var headset := ColorRect.new()
	headset.set_anchors_preset(Control.PRESET_FULL_RECT)
	headset.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hsh := Shader.new()
	hsh.code = HEADSET_SHADER
	headset_mat = ShaderMaterial.new()
	headset_mat.shader = hsh
	headset.material = headset_mat
	add_child(headset)

	# Dynamic reticle (replaces the old "+" crosshair).
	reticle = ReticleScript.new()
	reticle.name = "Reticle"
	reticle.add_to_group("reticle")   # a close-up (the vault keypad) hides it
	add_child(reticle)
	scan_card = ScanCard.new()
	add_child(scan_card)
	# Part damage map (top left)
	var panel := PanelContainer.new()
	panel.position = Vector2(16, 16)
	panel.add_theme_stylebox_override("panel", _hud_box(Color("08131bd1"), Color("ffad37bc")))
	add_child(panel)
	# C103 (H47): robot silhouette beside the rows; the rows keep exact numbers.
	var dmg_hb := HBoxContainer.new()
	dmg_hb.add_theme_constant_override("separation", 10)
	panel.add_child(dmg_hb)
	silhouette = DamageSilhouette.create(player)
	silhouette.critical_ratio = LOW_INTEGRITY
	dmg_hb.add_child(silhouette)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	dmg_hb.add_child(vb)
	part_list_box = vb
	_build_part_rows()
	if not player.refitted.is_connected(_on_player_refitted):
		player.refitted.connect(_on_player_refitted)

	# Heat (bottom centre)
	heat_box = VBoxContainer.new()
	heat_box.custom_minimum_size = Vector2(320, 44)
	add_child(heat_box)
	_place(heat_box, Control.PRESET_CENTER_BOTTOM, Vector2(-160, -80))
	heat_label = _label("HEAT 0%", 16)
	heat_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heat_box.add_child(heat_label)
	heat_bar = ProgressBar.new()
	heat_bar.custom_minimum_size = Vector2(320, 14)
	heat_bar.show_percentage = false
	_style_bar(heat_bar)
	heat_box.add_child(heat_bar)
	heat_redline = ColorRect.new()
	heat_redline.color = Color(1.0, 0.15, 0.1)
	heat_redline.mouse_filter = Control.MOUSE_FILTER_IGNORE
	heat_redline.anchor_left = HEAT_REDLINE / 100.0
	heat_redline.anchor_right = HEAT_REDLINE / 100.0
	heat_redline.anchor_top = 0.0
	heat_redline.anchor_bottom = 1.0
	heat_redline.offset_left = -1.5
	heat_redline.offset_right = 1.5
	heat_redline.offset_top = -4.0
	heat_redline.offset_bottom = 4.0
	heat_bar.add_child(heat_redline)

	# Cargo + objective (top right)
	var tr := VBoxContainer.new()
	tr.name = "TopRight"
	tr.custom_minimum_size = Vector2(414, 0)
	tr.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	top_right_box = tr
	add_child(tr)
	_place(tr, Control.PRESET_TOP_RIGHT, Vector2(-430, 16))
	objective_label = _label("", 16, Color("f1f4ee"))
	objective_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	objective_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	tr.add_child(objective_label)
	guide_label = _label("", 15, Color(0.45, 0.92, 1.0))
	guide_label.name = "GuideLine"
	guide_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	guide_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	guide_label.visible = false
	tr.add_child(guide_label)
	cargo_label = _label("", 18, Color(1.0, 0.85, 0.4))
	cargo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cargo_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	tr.add_child(cargo_label)
	# C61: a small chip for this run's yard condition (Scrap Rush, Blackout, ...). Hidden on
	# a Quiet Yard and on a new pilot's first raid (the minimal HUD).
	condition_chip = _label("", 15, Color("8fb8c8"))
	condition_chip.name = "ConditionChip"
	condition_chip.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	condition_chip.visible = false
	tr.add_child(condition_chip)
	_setup_condition_chip()
	for line in [objective_label, cargo_label, guide_label, condition_chip]:
		var strip := _hud_box(Color("08131bd1"), Color("ffad37bc"))
		strip.border_width_left = 0
		strip.border_width_right = 3
		strip.border_width_top = 0
		strip.border_width_bottom = 0
		strip.content_margin_top = 2
		strip.content_margin_bottom = 2
		line.add_theme_stylebox_override("normal", strip)

	# Interaction prompt (below crosshair)
	prompt_label = _label("", 20, Color(1.0, 1.0, 0.7))
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt_label.custom_minimum_size = Vector2(800, 0)
	add_child(prompt_label)
	_place(prompt_label, Control.PRESET_CENTER, Vector2(-400, 60))

	# Big centre banner (C16: headline + smaller detail lines, both wrap
	# inside the screen width so long gate warnings never run off the edges).
	var banner := VBoxContainer.new()
	center_banner = banner
	banner.name = "CenterBanner"
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.add_theme_constant_override("separation", 2)
	add_child(banner)
	banner.anchor_left = 0.0
	banner.anchor_right = 1.0
	banner.anchor_top = 0.5
	banner.anchor_bottom = 0.5
	banner.offset_left = BANNER_MARGIN
	banner.offset_right = -BANNER_MARGIN
	banner.offset_top = -170.0
	banner.offset_bottom = -170.0
	center_label = _label("", 44, Color(1, 1, 1))
	center_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	banner.add_child(center_label)
	center_sub_label = _label("", 26, Color(1, 1, 1))
	center_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_sub_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	banner.add_child(center_sub_label)

	# Message log: last in the top-right block, so it follows the objective
	# and cargo lines down and shares their edges (playtest 12/18).
	log_box = VBoxContainer.new()
	log_box.name = "RunLog"
	log_box.custom_minimum_size = Vector2(LOG_WIDTH, 0)
	log_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	log_box.add_theme_constant_override("separation", 2)
	top_right_box.add_child(log_box)
	_build_log_history()
	_log_t0 = Time.get_ticks_msec()
	_ensure_log_action()

	# Controls hint (bottom right): built from the live bindings / pad and
	# what you can do right now, hidden under windows (C19, control_hints.gd).
	var hints := ControlHints.create(self)
	add_child(hints)
	A11y.cap_scale(hints, 1.0)  # C55: bigger text would push the hint strip into the gadget belt

	# Low integrity warning (above the heat bar)
	warn_label = _label("INTEGRITY CRITICAL", 26, Color(1.0, 0.2, 0.15))
	warn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	warn_label.custom_minimum_size = Vector2(600, 0)
	warn_label.visible = false
	add_child(warn_label)
	_place(warn_label, Control.PRESET_CENTER_BOTTOM, Vector2(-300, -130))

	# Boot banner
	boot_label = _label("", 30, Color(0.6, 1.0, 1.0))
	boot_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	boot_label.custom_minimum_size = Vector2(800, 0)
	add_child(boot_label)
	_place(boot_label, Control.PRESET_CENTER, Vector2(-400, -110))
	if not minimal:
		add_child(GadgetBeltWidget.create(player))  # gadgets: belt widget (scripts/gadgets/belt_widget.gd)
		add_child(AbilityWidget.create(player))  # abilities: core ability widget (scripts/abilities/ability_widget.gd)
	add_child(BossBar.create(player))  # C32: boss bar while a boss is engaged (scripts/ui/boss_bar.gd)
	add_child(SoundCaptions.create())  # C55: captions for key sounds (scripts/ui/sound_captions.gd)

	var settings := get_node_or_null("/root/Settings")
	if settings:
		settings.changed.connect(func(k: String) -> void:
			_apply_settings()
			if k == "text_scale" or k == "*":
				A11y.scale_text(self)
				_banner_key = [])  # scale_text resets the banner fonts: re-place them
	_apply_settings()
	A11y.scale_text(self)  # C55: Settings > Accessibility > Text size


## C61: shows the run's yard condition from the host world as a coloured chip.
func _setup_condition_chip() -> void:
	var host := get_parent()
	var cond: Variant = host.get("condition") if host != null else null
	if minimal or not (cond is Dictionary) or YardConditions.is_quiet(cond as Dictionary):
		return
	var c := cond as Dictionary
	var col := Color.from_string(String(c.get("color", "#8fb8c8")), Color("8fb8c8"))
	condition_chip.text = "YARD: %s · %s" % [String(c.get("name", "")).to_upper(), String(c.get("short", ""))]
	condition_chip.add_theme_color_override("font_color", col)
	condition_chip.visible = true


## One row per fitted slot. Rebuilt after a field swap.
func _build_part_rows() -> void:
	for slot in part_rows:
		var old_row: Control = part_rows[slot]["row"]
		part_list_box.remove_child(old_row)
		old_row.queue_free()
	part_rows.clear()
	for slot in PartDB.SLOTS:
		if not player.parts.has(slot):
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var tag := _label(String(PART_TAGS.get(slot, slot.to_upper())), 11, Color(0.55, 0.75, 0.8))
		tag.custom_minimum_size = Vector2(64, 0)
		tag.add_theme_constant_override("outline_size", 3)
		row.add_child(tag)
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(84, 8)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.show_percentage = false
		bar.max_value = 100
		_style_bar(bar)
		var pct := _label("100%", 13, Color(0.85, 0.92, 0.95))  # C103: exact number beside the bar
		pct.custom_minimum_size = Vector2(46, 0)
		pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		pct.add_theme_constant_override("outline_size", 3)
		row.add_child(bar)
		row.add_child(pct)
		part_list_box.add_child(row)
		# c_*: last values pushed to the engine, so _process only touches a node on change.
		part_rows[slot] = {"bar": bar, "label": tag, "row": row, "flash": 0.0, "tag": tag, "pct": pct,
			"c_ratio": -1.0, "c_dead": null, "c_sev": -1.0, "c_flash_on": false}


func _on_player_refitted() -> void:
	_build_part_rows()


## Settings > HUD opacity / Show control hints.
func _apply_settings() -> void:
	var settings := get_node_or_null("/root/Settings")
	if settings == null:
		return
	var alpha := float(settings.get_value("hud_opacity"))
	_hud_alpha = alpha
	for c in get_children():
		if c is Control and c.material == null and c != reticle and c != inventory_screen and c != loot_screen:
			(c as Control).modulate.a = alpha
	var hint := get_node_or_null("ControlsHint")
	if hint:
		hint.visible = bool(settings.get_value("show_hints"))


# ------------------------------------------------------------ inventory
func _unhandled_input(event: InputEvent) -> void:
	if loot_screen != null:
		return
	if inventory_screen == null and player != null and event.is_action_pressed("inventory"):
		open_inventory()
		get_viewport().set_input_as_handled()


func _run_over() -> bool:
	var yard := get_tree().get_first_node_in_group("yard")
	return yard != null and bool(yard.get("run_over"))


## Opens the cargo grid. The robot stops (you're exposed while you sort).
## True while a full-screen HUD window (Tab inventory, loot window with its
## chassis holds) is up. The corner minimap hides under it (C16).
func modal_open() -> bool:
	return inventory_screen != null or loot_screen != null


func open_inventory() -> bool:
	if inventory_screen != null or player == null or player.dead or _run_over():
		return false
	inventory_screen = InventoryScreen.new().setup_run(player)
	inventory_screen.closed.connect(close_inventory)
	add_child(inventory_screen)
	UiMotion.open(inventory_screen)  # C106
	player.controls_enabled = false
	player.release_all_weapons()
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	return true


## Loot window (scripts/inventory/loot_screen.gd): a searched container or a
## wreck beside the cargo bag. Open while not null.
var loot_screen: LootScreen = null


func open_loot(source: Node3D) -> bool:
	if loot_screen != null or inventory_screen != null or player == null or player.dead or _run_over():
		return false
	loot_screen = LootScreen.new().setup(player, source)
	loot_screen.closed.connect(close_loot)
	add_child(loot_screen)
	UiMotion.open(loot_screen)  # C106
	player.controls_enabled = false
	player.release_all_weapons()
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	return true


func close_loot() -> void:
	if loot_screen == null:
		return
	var s := loot_screen
	loot_screen = null
	UiMotion.close(s, s.queue_free)  # C106: fades out (instant with Reduce motion)
	if DisplayServer.get_name() != "headless" and player != null and is_instance_valid(player) and not player.dead and not _run_over():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	# Closing with E: keep the robot's hands off Interact until E is
	# released, or the same press would open the window again at once.
	while is_inside_tree() and Input.is_action_pressed("interact"):
		await get_tree().process_frame
	if is_inside_tree():
		await get_tree().physics_frame
	if loot_screen == null and inventory_screen == null and player != null and is_instance_valid(player) and not player.dead and not _run_over():
		player.controls_enabled = true


func close_inventory() -> void:
	if inventory_screen == null:
		return
	var s := inventory_screen
	inventory_screen = null
	UiMotion.close(s, s.queue_free)  # C106
	if player != null and not player.dead and not _run_over():
		player.controls_enabled = true
		if DisplayServer.get_name() != "headless":
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Adds a line to the run log. `cat` is one of LOG_CATS; left empty, the
## line is sorted by its wording (log_category).
func log_msg(text: String, cat: String = "", lifetime: float = 0.0) -> void:
	if log_box == null:
		return
	if not LOG_CATS.has(cat):
		cat = log_category(text)
	var info: Dictionary = LOG_CATS[cat]
	log_history.append({"text": text, "cat": cat, "t": Time.get_ticks_msec() - _log_t0})
	if log_history.size() > LOG_HISTORY:
		log_history.pop_front()
	var l := _log_line(text, cat, 15)
	log_box.add_child(l)
	# Over the line cap, older chatter goes first: rules and warnings keep
	# their spot. The new line is never a candidate; if every older line is a
	# warning, a new warning pushes out the oldest one and new chatter is not
	# shown live (it is still in the hold-L history).
	while log_box.get_child_count() > LOG_LINES:
		var drop: Node = null
		for c in log_box.get_children():
			if c != l and String(c.get_meta("cat", "")) != "warn":
				drop = c
				break
		if drop == null:
			drop = log_box.get_child(0) if cat == "warn" else l
		if drop == l:
			l.free()
			break
		drop.free()
	if is_instance_valid(l):
		var duration := lifetime if lifetime > 0.0 else float(info["life"])
		var fade := minf(duration, LOG_FADE_SECONDS)
		var tween := l.create_tween()
		tween.tween_property(l, "modulate:a", 0.0, fade).set_delay(duration - fade)
		tween.tween_callback(l.queue_free)
	if log_history_panel != null and log_history_panel.visible:
		_fill_log_history()


## Category for a log line from its wording: rules/warnings, combat, loot,
## weather/ambient, or a plain event (C18).
static func log_category(text: String) -> String:
	var t := text.strip_edges().to_lower()
	if t.begins_with("+ "):
		return "loot"
	for w in LOG_WARN_WORDS:
		if t.contains(w):
			return "warn"
	for w in LOG_AMBIENT_WORDS:
		if t.contains(w):
			return "ambient"
	for w in LOG_EVENT_WORDS:
		if t.contains(w):
			return "event"
	for w in LOG_COMBAT_WORDS:
		if t.contains(w):
			return "combat"
	for w in LOG_LOOT_WORDS:
		if t.contains(w):
			return "loot"
	return "event"


## One log line: the Label holds the message (wrapping inside the column);
## a coloured bar and a glyph chip on its left mark the category.
func _log_line(text: String, cat: String, size: int) -> Label:
	var info: Dictionary = LOG_CATS[cat]
	var col: Color = info["color"]
	var l := _label(text, size if cat != "ambient" else size - 1, col)
	l.set_meta("cat", cat)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(LOG_WIDTH, 0)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.04, 0.06, 0.55 if cat == "warn" else 0.32)
	sb.border_color = col
	sb.border_width_left = 3
	sb.content_margin_left = 26
	sb.content_margin_right = 6
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	l.add_theme_stylebox_override("normal", sb)
	var chip := _label(String(info["glyph"]), UiFont.MIN_SIZE, Color(0.03, 0.05, 0.07))
	chip.name = "Glyph"
	chip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	chip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	chip.add_theme_constant_override("outline_size", 0)
	var csb := StyleBoxFlat.new()
	csb.bg_color = col
	csb.set_corner_radius_all(3)
	chip.add_theme_stylebox_override("normal", csb)
	chip.position = Vector2(7, 3)
	chip.size = Vector2(14, 15)
	chip.custom_minimum_size = Vector2(14, 15)
	l.add_child(chip)
	return l


## Hold L (C18): the log column swaps for a taller panel with the last
## LOG_HISTORY_SHOWN lines of this run, time-stamped and colour-coded.
func _build_log_history() -> void:
	log_history_panel = PanelContainer.new()
	log_history_panel.name = "RunLogHistory"
	log_history_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	log_history_panel.add_theme_stylebox_override("panel", _hud_box(Color(0.02, 0.05, 0.07, 0.82), Color(0.35, 0.95, 1.0, 0.45)))
	log_history_panel.custom_minimum_size = Vector2(LOG_WIDTH, 0)
	log_history_panel.visible = false
	top_right_box.add_child(log_history_panel)
	_log_history_box = VBoxContainer.new()
	_log_history_box.add_theme_constant_override("separation", 2)
	log_history_panel.add_child(_log_history_box)


func _fill_log_history() -> void:
	for c in _log_history_box.get_children():
		c.free()
	var head := _label("RUN LOG · last %d lines · release L / L3 to close" % mini(log_history.size(), LOG_HISTORY_SHOWN), 13, Color(0.55, 0.95, 1.0))
	head.add_theme_constant_override("outline_size", 3)
	_log_history_box.add_child(head)
	var legend := HBoxContainer.new()
	legend.add_theme_constant_override("separation", 10)
	for cat in LOG_CATS:
		var tag := _label("%s %s" % [LOG_CATS[cat]["glyph"], LOG_CATS[cat]["name"]], UiFont.MIN_SIZE, LOG_CATS[cat]["color"])
		tag.add_theme_constant_override("outline_size", 3)
		legend.add_child(tag)
	_log_history_box.add_child(legend)
	if GameState.in_run():
		for job in JobBoard.hud_lines():
			var progress := _label(job, 14, Color(1.0, 0.78, 0.45))
			progress.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_log_history_box.add_child(progress)
	if log_history.is_empty():
		_log_history_box.add_child(_label("Nothing logged yet.", 14, Color(0.7, 0.7, 0.7)))
		return
	# Newest first while they fit above the gadget belt and the controls hint.
	var room := _log_history_room()
	var first := _log_history_box.get_child_count()
	for i in range(log_history.size() - 1, maxi(0, log_history.size() - LOG_HISTORY_SHOWN) - 1, -1):
		var e: Dictionary = log_history[i]
		var secs := int(e["t"]) / 1000
		var l := _log_line("%d:%02d  %s" % [secs / 60, secs % 60, e["text"]], String(e["cat"]), 14)
		l.custom_minimum_size.x = LOG_WIDTH - 24.0
		room -= _log_text_height(l)
		if room < 0.0:
			l.free()
			break
		_log_history_box.add_child(l)
		_log_history_box.move_child(l, first)
	head.text = "RUN LOG · last %d lines · release L / L3 to close" % (_log_history_box.get_child_count() - first)


## Pixels left for history lines between the panel's header and whatever sits
## under the block (gadget belt, controls hint).
func _log_history_room() -> float:
	var top := cargo_label.get_global_rect().end.y + 4.0
	var left := top_right_box.get_global_rect().position.x
	var bottom := get_viewport().get_visible_rect().size.y - 16.0
	for n in ["GadgetBeltWidget", "ControlsHint"]:
		var c := get_node_or_null(n) as Control
		if c != null and c.get_global_rect().end.x > left:
			bottom = minf(bottom, c.get_global_rect().position.y)
	var used := 24.0  # panel margins + slack
	for c in _log_history_box.get_children():
		used += _log_text_height(c as Label) if c is Label else 24.0
	return bottom - top - used - 8.0


## Wrapped height of a log line (plus the row gap) before it is laid out.
func _log_text_height(l: Label) -> float:
	var w := LOG_WIDTH - 24.0 - 32.0  # row, less its bar / chip margins
	return l.get_theme_font("font").get_multiline_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, w, l.get_theme_font_size("font_size")).y + 4.0


func show_log_history(on: bool) -> void:
	if log_history_panel == null or log_history_panel.visible == on:
		return
	if on:
		_fill_log_history()
	log_history_panel.visible = on
	log_box.visible = not on


static func _ensure_log_action() -> void:
	if not InputMap.has_action(LOG_ACTION):
		InputMap.add_action(LOG_ACTION)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_L
	if not InputMap.action_has_event(LOG_ACTION, key):
		InputMap.action_add_event(LOG_ACTION, key)


# ------------------------------------------------------- feedback hooks
## Called by FxDirector when one of the player's hits lands.
## kind: "hit" | "part" | "kill".
func on_player_hit(kind: String, slot: String, crit: bool) -> void:
	if reticle:
		reticle.show_hit(kind, String(PART_TAGS.get(slot, slot.to_upper())), crit)


## C72: dash graze and melee guard flash a tag beside the reticle.
func _bind_guard(p: PlayerRobot) -> void:
	var g := DashGuard.of(p)
	if g != null and not g.defended.is_connected(on_player_defended):
		g.defended.connect(on_player_defended)


func on_player_defended(kind: String, _amount: float) -> void:
	if reticle == null:
		return
	match kind:
		"graze":
			reticle.tag_text = "GRAZE"
			reticle.tag_color = DashGuard.COL_GRAZE
		"parry":
			reticle.tag_text = "PARRY"
			reticle.tag_color = DashGuard.COL_PARRY
		_:
			reticle.tag_text = "BLOCK"
			reticle.tag_color = DashGuard.COL_GUARD
	reticle.tag_t = reticle.TAG_TIME
	if kind == "graze":
		log_msg("GRAZE: the hit slipped past your dash. Heat vented, Overdrive charged.", "combat")
	elif kind == "parry":
		log_msg("PARRY: attacker staggered, Overdrive charged.", "combat")


## Called by FxDirector when the player takes damage.
func on_player_damaged(slot: String, attacker: Robot) -> void:
	_hurt = 1.0
	if part_rows.has(slot):
		part_rows[slot]["flash"] = ROW_FLASH_TIME
	if silhouette:
		silhouette.flash(slot)
	_window_hit(slot, attacker)
	if attacker == null or not is_instance_valid(attacker) or reticle == null:
		return
	reticle.add_direction(_screen_angle_to(attacker.global_position))


## C17 (P M-7): a hit while the loot window or Tab inventory covers the
## screen flashes red edges and "TAKING FIRE" inside it, or closes it when
## Settings > Gameplay > "Close loot window when hit" is on.
func _window_hit(slot: String, attacker: Robot) -> void:
	var win: Control = loot_screen if loot_screen != null else inventory_screen
	if win == null or not is_instance_valid(win) or player == null or player.dead:
		return
	var who := ""
	if attacker != null and is_instance_valid(attacker):
		who = attacker.display_name
	var settings := get_node_or_null("/root/Settings")
	if settings != null and bool(settings.get_value("close_window_on_hit")):
		if win == loot_screen:
			close_loot()
		else:
			close_inventory()
		log_msg("Window closed: taking fire%s" % ("" if who == "" else " from " + who))
		return
	var fl := win.get_node_or_null("TakingFire") as TakingFireFlash
	if fl == null:
		fl = TakingFireFlash.new()
		win.add_child(fl)
	var bits: Array[String] = []
	if who != "":
		bits.append(who)
	bits.append("%s hit" % String(PART_TAGS.get(slot, slot.to_upper())))
	if player.parts.has("chassis"):
		var c: Dictionary = player.parts["chassis"]
		bits.append("Chassis %d%%" % int(round(100.0 * float(c["hp"]) / maxf(1.0, float(c["max_hp"])))))
	bits.append("[Tab] close")
	fl.ping("  ·  ".join(bits))


## The TAKING FIRE flash inside the open window, or null (tests).
func window_flash() -> TakingFireFlash:
	var win: Control = loot_screen if loot_screen != null else inventory_screen
	if win == null:
		return null
	return win.get_node_or_null("TakingFire") as TakingFireFlash


func hit_marker_visible() -> bool:
	return reticle != null and reticle.marker_visible()


func kill_marker_visible() -> bool:
	return hit_marker_visible() and reticle.marker_kind == "kill"


func damage_indicator_count() -> int:
	return reticle.dir_indicators.size() if reticle else 0


func _camera() -> Camera3D:
	var vp := get_viewport()
	var cam := vp.get_camera_3d() if vp else null
	if cam == null and player and "camera" in player:
		cam = player.camera
	return cam


## Angle (radians) from the camera's facing to `world_pos` on the ground
## plane: 0 = ahead, positive = to the right.
func _screen_angle_to(world_pos: Vector3) -> float:
	var cam := _camera()
	var basis := cam.global_transform.basis if cam else player.global_transform.basis
	var origin := cam.global_position if cam else player.global_position
	var fwd := -basis.z
	fwd.y = 0.0
	var right := basis.x
	right.y = 0.0
	var v := world_pos - origin
	v.y = 0.0
	if v.length() < 0.01 or fwd.length() < 0.01:
		return 0.0
	return atan2(v.dot(right.normalized()), v.dot(fwd.normalized()))


func _update_reticle(delta: float) -> void:
	# Spread: movement + boost + weapon spread / bloom (degrees -> px).
	var cam := _camera()
	var vp_h := get_viewport().get_visible_rect().size.y if get_viewport() else 720.0
	var px_per_deg := vp_h / (cam.fov if cam else 70.0)
	var hv := Vector2(player.velocity.x, player.velocity.z).length()
	var speed_k := clampf(hv / maxf(1.0, player.move_speed()), 0.0, 1.6)
	var want := Reticle.MIN_GAP + speed_k * SPREAD_PER_SPEED
	if speed_k > 1.05:
		want += SPREAD_BOOST
	var spread_deg := 0.0
	var probe := _aim_probe(cam)
	var aim_dist := float(probe["dist"]) if float(probe["dist"]) > 0.0 else ReticleStyles.num("aim_default_dist_m", 40.0)
	var foe: Robot = probe["enemy"]
	reticle.arm_state.clear()
	for slot in ["weapon_l", "weapon_r"]:
		if not player.parts.has(slot):
			continue
		var w := player.weapon_data(slot)
		var deg := float(w.get("spread", 0.0))
		if player.has_method("get_bloom"):
			deg += float(player.call("get_bloom", slot))
		spread_deg = maxf(spread_deg, deg)
		var cd_max := 1.0 / maxf(0.1, float(w.get("fire_rate", 1.0)))
		var ready := 1.0 - clampf(float(player.cooldowns.get(slot, 0.0)) / cd_max, 0.0, 1.0)
		var charge := 0.0
		if player.has_method("get_charge"):
			charge = float(player.call("get_charge", slot))
		var st := {"ready": ready, "ok": player.has_weapon(slot) and player.shutdown_timer <= 0.0 and not player.status.is_jammed(), "charge": charge}
		st["damaged"] = _severity(slot)  # C66: amber half for a damaged arm
		_fill_family_state(st, w, deg, px_per_deg, aim_dist, foe)
		reticle.arm_state[slot] = st
	want += spread_deg * px_per_deg
	want = clampf(want, Reticle.MIN_GAP, Reticle.MAX_GAP)
	reticle.gap = lerpf(reticle.gap, want, clampf(SPREAD_SMOOTH * delta, 0.0, 1.0))
	reticle.over_enemy = foe != null
	_update_magnet_bracket(cam)
	reticle.tick(delta)
	scan_card.track(player, foe, String(probe["slot"]), delta, modal_open() or player.dead or _run_over())


## C69: bracket on the robot the last melee swing bent toward.
func _update_magnet_bracket(cam: Camera3D) -> void:
	reticle.magnet_a = 0.0
	var t: Robot = player.magnet_target
	if t == null or not is_instance_valid(t) or t.dead or cam == null:
		return
	var p := t.chest_point()
	if cam.is_position_behind(p):
		return
	var dur := maxf(0.01, MeleeMagnetCfg.num("bracket_time", 0.45))
	reticle.magnet_a = clampf(player.magnet_time / dur, 0.0, 1.0)
	reticle.magnet_pos = cam.unproject_position(p)
	# Half-size from a ~1.2 m box at the target's distance.
	var edge := cam.unproject_position(p + cam.global_transform.basis.x * 1.2)
	reticle.magnet_half = clampf(reticle.magnet_pos.distance_to(edge), 18.0, 220.0)


## Adds the per-weapon crosshair fields (reticle_styles.gd) for one arm.
func _fill_family_state(st: Dictionary, w: Dictionary, spread_deg: float, px_per_deg: float, aim_dist: float, foe: Robot) -> void:
	var fam := ReticleStyles.family_for(w)
	st["family"] = fam
	st["spread_px"] = spread_deg * px_per_deg
	var in_sight := foe != null
	match fam:
		"launcher":
			var prof: Dictionary = CombatCfg.profile(w)
			var r := float(prof.get("splash_radius", ReticleStyles.num("launcher_default_splash_m", 3.5)))
			st["splash_px"] = rad_to_deg(atan2(r, maxf(1.0, aim_dist))) * px_per_deg
			# Straight-flying rockets get no shell-drop ladder (C30).
			st["drop"] = float(prof.get("gravity", 4.0)) > 0.5
		"flame":
			var prof: Dictionary = CombatCfg.profile(w)
			var cone := float(prof.get("cone_deg", ReticleStyles.num("flame_default_cone_deg", 28.0)))
			st["cone_px"] = cone * 0.5 * px_per_deg
			var reach := float(prof.get("range", w.get("range", ReticleStyles.num("flame_default_range_m", 8.0))))
			st["in_reach"] = in_sight and aim_dist <= reach
		"melee":
			var reach := float(w.get("range", 3.0)) + ReticleStyles.num("melee_reach_bonus_m", 1.0)
			st["in_reach"] = in_sight and aim_dist <= reach
		"beam":
			st["target_heat"] = clampf(foe.heat / 100.0, 0.0, 1.0) if in_sight else 0.0


## What the crosshair is on: {enemy: Robot or null, slot: the enemy part
## under it, dist: metres to the hit point from the robot's chest (0 =
## nothing hit)}.
func _aim_probe(cam: Camera3D) -> Dictionary:
	var out := {"enemy": null, "slot": "", "dist": 0.0}
	if cam == null or not cam.is_inside_tree() or not player.is_inside_tree():
		return out
	var from := cam.global_position
	var to := from - cam.global_transform.basis.z * AIM_RAY_LEN
	var q := PhysicsRayQueryParameters3D.create(from, to, Robot.RAY_MASK, player.exclude_rids)
	q.collide_with_areas = true
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return out
	out["dist"] = (hit["position"] as Vector3).distance_to(player.chest_point())
	var col: Object = hit["collider"]
	if col is Area3D and col.has_meta("robot"):
		var r: Robot = col.get_meta("robot")
		if r != null and not r.dead and r.team != player.team:
			out["enemy"] = r
			out["slot"] = String(col.get_meta("slot", ""))
	return out


func _aim_over_enemy(cam: Camera3D) -> bool:
	if cam == null or not cam.is_inside_tree() or not player.is_inside_tree():
		return false
	var from := cam.global_position
	var to := from - cam.global_transform.basis.z * AIM_RAY_LEN
	var q := PhysicsRayQueryParameters3D.create(from, to, Robot.RAY_MASK, player.exclude_rids)
	q.collide_with_areas = true
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return false
	var col: Object = hit["collider"]
	if col is Area3D and col.has_meta("robot"):
		var r: Robot = col.get_meta("robot")
		return r != null and not r.dead and r.team != player.team
	return false


## DamageLook.severity for one slot, recomputed only when that part's hp,
## max hp or destroyed flag changed (the config lookups behind it are slow).
func _severity(slot: String) -> float:
	if not player.parts.has(slot):
		return 0.0
	var p: Dictionary = player.parts[slot]
	var hp := float(p["hp"])
	var mx := float(p["max_hp"])
	var dead: bool = p["destroyed"]
	var c: Array = _sev_cache.get(slot, [])
	if c.size() == 4 and c[0] == hp and c[1] == mx and c[2] == dead:
		return float(c[3])
	var sev := DamageLook.severity(player, slot)
	_sev_cache[slot] = [hp, mx, dead, sev]
	return sev


## Cargo line: "Cargo 3/12 cells · Haul ~120 Cr". The text is rebuilt when a cheap
## cargo signature changes, and at most 4x a second otherwise (conditions and
## prices can move without the counts changing).
func _update_cargo_line(rdelta: float) -> void:
	_cargo_t -= rdelta
	var sig := [player.cargo_parts.size(), player.cargo_instances.size(), player.cargo_layout.size(),
		player.cargo_attachments.size(), player.field_owned.size(), player.part_instances.size(), player.cargo_capacity]
	if _cargo_t > 0.0 and sig == _cargo_sig:
		return
	_cargo_t = 0.25
	_cargo_sig = sig
	cargo_label.text = "Cargo %s · %s" % [player.cargo_cells_text(), HaulValue.haul_text(player)]  # C29: haul value


## Teach the next raid action while the player is learning the loop.
func _update_guide(rdelta: float) -> void:
	_guide_t -= rdelta
	if _guide_t > 0.0:
		return
	_guide_t = 0.5
	guide_label.hide()
	if not GameState.in_run():
		return
	if not FirstRun.is_marked("loot") and FirstRun.has_looted(player):
		FirstRun.mark("loot")
	match FirstRun.current():
		"link", "loot":
			var key := ControlHints.key_for("interact", ControlHints.PadInputScript.using_gamepad)
			guide_label.text = "[%s] Loot wrecks or containers" % key
		"extract":
			guide_label.text = "Stand on a green beacon to extract"
		_:
			return
	guide_label.show()


func _process(delta: float) -> void:
	if player == null:
		return
	# Wall-clock delta so hit-stop neither freezes the HUD nor (on the frame
	# it starts) fast-forwards it.
	var now := Time.get_ticks_usec()
	var rdelta := delta if _last_usec == 0 else clampf(float(now - _last_usec) / 1000000.0, 0.0, MAX_REAL_DELTA)
	_last_usec = now
	_update_reticle(rdelta)
	_hurt = maxf(0.0, _hurt - rdelta * 2.5)
	_damage_pulse_t += rdelta
	for slot in part_rows:
		var row: Dictionary = part_rows[slot]
		var f := maxf(0.0, float(row["flash"]) - rdelta)
		row["flash"] = f
		if f > 0.0:
			var flash_k := f / ROW_FLASH_TIME
			var blink := 1.0 if A11y.steady() or int(f * 16.0) % 2 == 0 else 0.4
			(row["row"] as Control).modulate = Color(1, 1, 1).lerp(Color(1.0, 0.3, 0.25) * blink, flash_k)
			row["c_flash_on"] = true
		elif row["c_flash_on"]:
			(row["row"] as Control).modulate = Color(1, 1, 1)
			row["c_flash_on"] = false
	for slot in part_rows:
		var p: Dictionary = player.parts[slot]
		var row: Dictionary = part_rows[slot]
		var dead: bool = p["destroyed"]
		var ratio := clampf(float(p["hp"]) / maxf(1.0, float(p["max_hp"])), 0.0, 1.0)
		var tag: Label = row["label"]
		var sev := _severity(slot)
		if ratio != float(row["c_ratio"]) or row["c_dead"] != dead:
			row["c_ratio"] = ratio
			row["c_dead"] = dead
			var bar: ProgressBar = row["bar"]
			bar.value = ratio * 100.0
			bar.modulate = Color(1.0, 0.25, 0.2).lerp(Color("79ead4"), ratio)
			(row["pct"] as Label).text = "%d%%" % int(round(ratio * 100.0)) if not dead else "0%"
			var slot_name := String(PART_TAGS.get(slot, slot.to_upper()))
			tag.text = slot_name + " ×" if dead else slot_name
		# C66: a part past its damage threshold pulses its tag amber (per frame only while it pulses).
		if dead:
			if float(row["c_sev"]) != -2.0:
				row["c_sev"] = -2.0
				tag.modulate = Color(1, 0.3, 0.3)
		elif sev > 0.0:
			row["c_sev"] = sev
			tag.modulate = Color.WHITE.lerp(Reticle.COL_DAMAGED, 0.55 + 0.45 * absf(sin(_damage_pulse_t * (3.0 + 4.0 * sev))))
		elif float(row["c_sev"]) != 0.0:
			row["c_sev"] = 0.0
			tag.modulate = Color.WHITE

	if player.heat > 1.0:
		_heat_seen = true
	heat_box.visible = _heat_seen or not minimal
	if player.heat != _heat_val:
		_heat_val = player.heat
		heat_bar.value = player.heat
		heat_bar.modulate = Color(1, 1, 1).lerp(Color(1, 0.3, 0.1), player.heat / 100.0)
	var venting := player.has_method("is_venting") and bool(player.call("is_venting"))
	var heat_text: String
	var heat_col: Color
	if venting:
		heat_text = "VENTING  %d%%" % int(player.heat)
		heat_col = Color(0.5, 0.9, 1.0)
	elif player.status.is_jammed():
		heat_text = "EMP: WEAPONS JAMMED %.1fs" % player.status.emp_timer  # shock special: arms locked, legs free
		heat_col = Color(0.45, 0.85, 1.0)
	elif player.shutdown_timer > 0.0:
		heat_text = "OVERHEAT: SHUTDOWN %.1fs" % player.shutdown_timer
		heat_col = Color(1, 0.3, 0.2)
	elif player.heat >= HEAT_REDLINE:
		heat_text = "HEAT %d%%  REDLINE" % int(player.heat)
		heat_col = Color(1, 0.55, 0.2)
	else:
		heat_text = "HEAT %d%%" % int(player.heat)
		heat_col = Color(1, 1, 1)
	if heat_text != _heat_text:
		_heat_text = heat_text
		heat_label.text = heat_text
	if heat_col != _heat_col:  # add_theme_color_override re-lays out and redraws the label: only on change
		_heat_col = heat_col
		heat_label.add_theme_color_override("font_color", heat_col)

	_update_cargo_line(rdelta)
	if inventory_screen != null and (player.dead or _run_over()):
		close_inventory()
	var obj := objective_text if objective_text != "" else ("Rogue bots: %d" % enemies_left if not GameState.in_run() else "")
	if objective_label.text != obj:
		objective_label.text = obj
	objective_label.visible = not obj.is_empty()
	_update_guide(rdelta)
	prompt_label.text = player.prompt_text
	show_log_history(InputMap.has_action(LOG_ACTION) and Input.is_action_pressed(LOG_ACTION) and not modal_open())
	if center_text != _last_center:
		_last_center = center_text
		var nl := center_text.find("\n")
		center_label.text = center_text if nl < 0 else center_text.left(nl)
		center_sub_label.text = "" if nl < 0 else center_text.substr(nl + 1)
		center_sub_label.visible = nl >= 0
		_banner_key = []  # new text: re-place the banner this frame
	_banner_t -= rdelta
	_place_banner()

	# Optics damage -> sensor static. Flicker scales with chassis damage.
	var glitch := 0.0
	if player.parts.has("chassis"):
		var c: Dictionary = player.parts["chassis"]
		var dmg := 1.0 - clampf(float(c["hp"]) / maxf(1.0, float(c["max_hp"])), 0.0, 1.0)
		glitch = dmg * 0.12 * (0.6 + 0.4 * sin(Time.get_ticks_msec() * 0.02))
	# Boot sequence: heavy static clearing over BOOT_TIME.
	var boot_static := 0.0
	if boot_t > 0.0:
		boot_t = maxf(0.0, boot_t - rdelta)
		var bk := boot_t / BOOT_TIME
		boot_static = bk * bk * 0.95
		boot_label.text = "ESTABLISHING LINK..." if bk > 0.45 else "LINK ESTABLISHED"
		boot_label.modulate.a = (1.0 if bk > 0.1 else bk * 10.0) * _hud_alpha
		boot_label.visible = (A11y.steady() or int(Time.get_ticks_msec() / 70) % 5 != 0 or bk < 0.45) and center_text == ""  # C16: never under a banner
	else:
		boot_label.visible = false
	var st_i := clampf(maxf(maxf(force_static, boot_static), glitch + player.hit_flash * 0.25) * A11y.flash_scale(), 0.0, 1.0)  # C55
	if st_i != _fx_static:
		_fx_static = st_i
		static_mat.set_shader_parameter("intensity", st_i)

	# Low integrity: chassis or core under LOW_INTEGRITY.
	integrity_critical = false
	if not player.dead:
		for slot in ["chassis", "core"]:
			if player.parts.has(slot):
				var pp: Dictionary = player.parts[slot]
				if float(pp["hp"]) / maxf(1.0, float(pp["max_hp"])) < LOW_INTEGRITY:
					integrity_critical = true
	var pulse := 0.6 if A11y.steady() else 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.008)  # C55: steady with Reduce flashing
	warn_label.visible = integrity_critical
	if integrity_critical:
		warn_label.modulate.a = (0.45 + 0.55 * pulse) * _hud_alpha
	var red := pulse * 0.8 if integrity_critical else 0.0
	if red != _fx_red:
		_fx_red = red
		headset_mat.set_shader_parameter("red_pulse", red)
	var hurt := _hurt * 0.6 * A11y.flash_scale()
	if hurt != _fx_hurt:
		_fx_hurt = hurt
		headset_mat.set_shader_parameter("hurt", hurt)
	var boot_k := boot_t / BOOT_TIME
	if boot_k != _fx_boot:
		_fx_boot = boot_k
		headset_mat.set_shader_parameter("boot", boot_k)


## Banner placement. Default: big, just above the reticle (hub, ring, range).
## Raid lane (banner_top_lane): smaller text, centred under the compass stack
## and the handler radio, never inside the middle third of the screen.
func _place_banner() -> void:
	if center_banner == null:
		return
	if not banner_top_lane:
		return
	# Only re-place (8 anchors/offsets + 2 font overrides, each of which makes the
	# banner redraw) when the viewport, the radio panel or the banner text changed,
	# or 4x a second for the rest of the compass stack.
	var radio := get_node_or_null("../HandlerRadio")
	var rp: Control = null
	if radio != null:
		rp = radio.get_node_or_null("RadioPanel") as Control
	var key := [get_viewport().get_visible_rect().size.x, rp != null and rp.visible,
		(rp.offset_top + rp.size.y) if rp != null else 0.0]
	if key == _banner_key and _banner_t > 0.0:
		return
	_banner_key = key
	_banner_t = 0.25
	var vw: float = key[0]
	var half := minf(CompassStrip.DEFAULTS["strip_width"], maxf(CompassStrip.MIN_WIDTH, vw - 2.0 * CompassStrip.SIDE_CLEAR)) * 0.5
	var top := CompassStrip.stack_end(self)
	if rp != null and rp.visible:
		top = maxf(top, rp.offset_top + rp.size.y + CompassStrip.GAP)
	center_banner.anchor_left = 0.5
	center_banner.anchor_right = 0.5
	center_banner.anchor_top = 0.0
	center_banner.anchor_bottom = 0.0
	center_banner.offset_left = -half
	center_banner.offset_right = half
	center_banner.offset_top = top
	center_banner.offset_bottom = top
	if center_label.get_theme_font_size("font_size") != 28:
		center_label.add_theme_font_size_override("font_size", 28)
	if center_sub_label.get_theme_font_size("font_size") != 18:
		center_sub_label.add_theme_font_size_override("font_size", 18)
