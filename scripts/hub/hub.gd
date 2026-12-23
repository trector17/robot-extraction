class_name Hub
extends Node3D
## The overworld hub: the pilot's private Base (link rig, robot display
## stand, mirror) and the Plaza outside its door (arena, casino, vendors,
## arcade, crowd). The original geometry stays as a fallback for district art.
##
## Feature modules live in scripts/hub/modules/*.gd. Each is a Node3D with
##   func setup(hub: Hub) -> void
## that builds its geometry inside its zone (see ZONES) and adds
## HubInteractables. The hub loads every module that exists, so modules can
## be added or removed without touching this file.
##
## Interactions happen IN the world, not in popup windows: a module calls
## focus_view() to pan the camera onto its table / counter / machine, then
## the player clicks HubClickables (scripts/hub/interact/clickable.gd) placed
## on real 3D objects. Use HubChips for physical chips, HubFX for floating
## text, speech bubbles and markers, and announce() for a dealer's call.
## open_panel() remains for the few things that are genuinely menus.
##
## Layout (metres, +X east, -Z north). The Base door is at (0, 0, 12).
## The hub is a district map (C-HUB2): the Plaza commons sits in the middle,
## by the Base door, and three streets run out from it to the venues, each
## ~55-60 m long with its own gathering spot, so the pipe network is the
## quick way across:
##   north: RING ROAD (Screen Square halfway) to The Ring
##   west:  NEON STRIP (night market) to the Lucky Bolt casino
##   east:  MARKET STREET (tinker yard) to Vendor Row and the arcade
##   south: the Base, its hangar and the public Pilot Bay (home + arrivals)
## Streets, city blocks and their dressing are scripts/hub/modules/districts.gd.

const MAX_CLICK_PASSES := 8   # pick_clickable: how many disabled clickables it can look past
const ZONES := {
	"base": Rect2(-14, 12, 28, 24),        # x, z, width, depth (private Base interior)
	"plaza": Rect2(-18, -22, 36, 30),      # the commons: open central square
	"arena": Rect2(-18, -118, 36, 34),     # north, at the top of Ring Road: ring + stands + betting window
	"casino": Rect2(-100, -30, 26, 34),    # west, at the end of the Neon Strip
	"vendors": Rect2(74, -30, 26, 24),     # east, at the end of Market Street: the row of shops
	"arcade": Rect2(74, -4, 26, 12),       # east, south of Vendor Row
	"hangar": Rect2(-34, 12, 20, 24),      # home: robot hangar wing west of the Base
	"pilot_bay": Rect2(20, 12, 28, 26),    # public Pilot Bay hangar (starter pilots), south-east
	"ring_road": Rect2(-18, -84, 36, 62),  # street: Plaza -> Ring forecourt (Screen Square halfway)
	"neon_strip": Rect2(-74, -30, 56, 38), # street: Plaza -> Lucky Bolt forecourt (night market)
	"market": Rect2(18, -30, 56, 38),      # street: Plaza -> Vendor Row / arcade forecourt (tinker yard)
}
## Zone names on the HUD as you walk in.
const ZONE_NAMES := {"base": "YOUR BASE", "plaza": "SCRAPLINE PLAZA", "arena": "THE RING", "casino": "LUCKY BOLT CASINO",
	"vendors": "VENDOR ROW", "arcade": "ARCADE", "hangar": "YOUR HANGAR", "pilot_bay": "PILOT BAY",
	"ring_road": "RING ROAD", "neon_strip": "NEON STRIP", "market": "MARKET STREET"}
## Venue modules that are built in their own design space (the old, compact
## layout) and pushed out to the end of their street by moving the module
## node. Everything they build is a child of the module, so it moves along;
## their world zones above are already shifted. (The arena builds straight
## from ZONES["arena"], so it needs no shift.)
const MODULE_SHIFT := {
	"casino": Vector3(-54, 0, 0),
	"vendors": Vector3(54, 0, 0),
	"arcade": Vector3(54, 0, 0),
}
## Hub bounds (outer walls), x0, z0, x1, z1.
const BOUNDS := Rect2(-104, -122, 208, 164)
const RIG_POS := Vector3(-6, 0, 26)
const SPAWN_POS := Vector3(-6, 0, 24.3)
## Where pilots without a home base appear (in the Pilot Bay, by the link pods).
const BAY_SPAWN := Vector3(31, 0, 30)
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

# In-world focus (camera pans to a table / counter / machine; see focus_view)
signal focus_changed(focused: bool)

const RANK_UP_DELAY := 2.0   # seconds after the Fame lands (lets "Redeemed"/purse lines read first)
signal focus_wheel(step: int)
var focus_cam: Camera3D
var focus_owner: Object
var _focus_exit: Callable
var _focus_tween: Tween
var _focusing: bool = false
var hovered_clickable: HubClickable
var tooltip_label: Label
var hint_label: Label
## Bottom-left "WASD walk ..." line; hidden during close-ups (SCREEN-8).
var walk_hint: Label
var announce_label: Label
var rank_banner: RankUpBanner  # Fame rank-up card (ECON-5)
var _moon: HubMoon
var _rank_banner_shown := -1
var _announce_tween: Tween


## Build timings in ms, by stage (profiling aid; read by tests/lag_probes).
var build_ms: Dictionary = {}


func _tick(stage: String, from_usec: int) -> void:
	build_ms[stage] = (Time.get_ticks_usec() - from_usec) / 1000.0


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var t0 := Time.get_ticks_usec()
	_build_environment()
	_tick("environment", t0); t0 = Time.get_ticks_usec()
	_build_ground()
	_tick("ground", t0); t0 = Time.get_ticks_usec()
	_build_base()
	_tick("base", t0); t0 = Time.get_ticks_usec()
	_build_ui()
	_tick("ui", t0); t0 = Time.get_ticks_usec()
	pilot = HubPilot.new()
	pilot.name = "Pilot"
	pilot.position = spawn_point()
	add_child(pilot)
	focus_cam = Camera3D.new()
	focus_cam.name = "FocusCamera"
	focus_cam.fov = 60
	focus_cam.near = 0.02
	focus_cam.far = 300
	add_child(focus_cam)
	_tick("pilot+camera", t0); t0 = Time.get_ticks_usec()
	_load_modules()
	t0 = Time.get_ticks_usec()
	_install_district_art()
	_tick("district art", t0)
	t0 = Time.get_ticks_usec()
	_trim_shadows.call_deferred()   # after the modules finish building
	HubOcclusion.build.call_deferred(self)   # walls and shells hide what stands behind them
	DrawDistance.attach(self, 0.4)  # C52: small props fade past ~30-55 m, big ones at the draw distance
	HubState.wallet_changed.connect(_refresh_wallet)
	HubState.fame_rank_up.connect(_on_fame_rank_up)
	HubState.profile_changed.connect(_refresh_wallet)  # callsign + rank line
	_refresh_wallet()
	_tick("after modules", t0)
	if HubState.flags.has("pending_rank_up"):  # ranked up out in the yard
		_on_fame_rank_up(int(HubState.flags["pending_rank_up"]))
	if GameState.last_report != "" and GameState.runs > 0:
		toast(GameState.hub_report(), 6.0)  # short; full text on the base LAST RUN board
	for note in SafeSave.take_notices():  # C35: a damaged save was restored
		toast("SAVE RESTORED: " + note, 10.0)


func _install_district_art() -> void:
	const Bundled := preload("res://scripts/visual/district_model.gd")
	var directory := Bundled.HUB
	for option in OS.get_cmdline_user_args():
		if option.begins_with("--hub-art="):
			directory = option.trim_prefix("--hub-art=")
			break
	if directory.is_empty():
		return
	var layer: Node3D = load("res://scripts/hub/visual/hub_district_art.gd").new()
	add_child(layer)
	if layer.install(self, directory) != OK or layer.get_child_count() == 0:
		layer.free()


## Labels, sprites and tiny props cast no shadow: nobody sees theirs, and the
## hub's shadow pass is about half of its draw calls (lag report 12/22).
func _trim_shadows() -> void:
	ShadowTrim.trim(self)


# ------------------------------------------------------------ public API
## Opens a modal panel (from HubUI.window or any Control). Frees the mouse
## and stops the pilot until it closes.
func open_panel(root: Control) -> void:
	close_panel(true)
	current_panel = root
	panel_holder.add_child(root)
	if root.has_user_signal("close_requested"):
		root.connect("close_requested", close_panel)
	pilot.controls_enabled = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	UiMotion.open(root)  # C106: whoosh + fade/settle in


## `quiet`: no close sound (a panel swapping straight to another one).
func close_panel(quiet: bool = false) -> void:
	if current_panel and is_instance_valid(current_panel):
		var p := current_panel
		UiMotion.close(p, p.queue_free, not quiet)  # C106: the panel fades out, then goes
	current_panel = null
	var still_focused := is_focused()
	if pilot:
		pilot.controls_enabled = not still_focused
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if still_focused else Input.MOUSE_MODE_CAPTURED


func is_panel_open() -> bool:
	return current_panel != null and is_instance_valid(current_panel)


## Short message stacked at the top-left.
func toast(text: String, seconds: float = 3.5) -> void:
	var l := HubUI.wrap_label(text, 16, HubUI.CYAN)
	l.custom_minimum_size = Vector2(520, 0)
	toast_box.add_child(l)
	get_tree().create_timer(seconds).timeout.connect(l.queue_free)  # bound to l: dies with it (C119)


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


## Home owners wake up in their Base; everyone else in the public Pilot Bay.
static func spawn_point() -> Vector3:
	return SPAWN_POS if HomeBase.is_unlocked() else BAY_SPAWN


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



# ------------------------------------------------------- in-world focus
## Pans the camera from the pilot's view to `target` (a camera transform:
## origin = eye, looking down -Z) and frees the mouse so the player can
## click HubClickables in the scene. `owner` is the module running the
## interaction (check hub.focus_owner == self before handling keys).
## `hint` shows a one-line control hint at the bottom. `on_exit` runs when
## the player leaves (Esc) or end_focus() is called. Calling it again while
## already focused just pans to the new view (same as move_focus).
func focus_view(owner: Object, target: Transform3D, hint: String = "", on_exit: Callable = Callable(), duration: float = 0.8) -> void:
	close_panel()
	if not is_focused():
		focus_cam.global_transform = pilot.camera.global_transform
		focus_cam.fov = pilot.camera.fov
		focus_cam.current = true
	# close_panel() re-enables controls, so lock the pilot on every focus request.
	pilot.controls_enabled = false
	pilot.model_root.visible = false
	pilot.velocity = Vector3.ZERO
	focus_owner = owner
	_focus_exit = on_exit
	set_hint(hint)
	if walk_hint:
		walk_hint.visible = false  # you can't walk in a close-up; the venue hint owns the bottom
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	move_focus(target, duration)
	focus_changed.emit(true)


## Pans the focus camera to another view (e.g. table -> wheel -> table).
func move_focus(target: Transform3D, duration: float = 0.8, fov: float = 60.0) -> void:
	if _focus_tween and _focus_tween.is_valid():
		_focus_tween.kill()
	if duration <= 0.0:
		focus_cam.global_transform = target
		focus_cam.fov = fov
		_focusing = false
		return
	_focusing = true
	var from := focus_cam.global_transform
	var fov_from := focus_cam.fov
	_focus_tween = create_tween()
	_focus_tween.tween_method(func(t: float) -> void:
		var e := ease(t, -2.2)  # ease in-out
		focus_cam.global_transform = from.interpolate_with(target, e)
		focus_cam.fov = lerpf(fov_from, fov, e), 0.0, 1.0, duration)
	_focus_tween.tween_callback(func() -> void: _focusing = false)


## Leaves the focused view and pans back to the pilot.
func end_focus(duration: float = 0.6) -> void:
	if not is_focused():
		return
	var cb := _focus_exit
	_focus_exit = Callable()
	focus_owner = null
	_set_hover(null)
	set_hint("")
	if cb.is_valid():
		cb.call()
	if _focus_tween and _focus_tween.is_valid():
		_focus_tween.kill()
	var finish := func() -> void:
		pilot.camera.current = true
		pilot.controls_enabled = true
		pilot.model_root.visible = true
		_focusing = false
		if walk_hint:
			walk_hint.visible = true
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		focus_changed.emit(false)
	if duration <= 0.0:
		finish.call()
		return
	_focusing = true
	var from := focus_cam.global_transform
	_focus_tween = create_tween()
	_focus_tween.tween_method(func(t: float) -> void:
		focus_cam.global_transform = from.interpolate_with(pilot.camera.global_transform, ease(t, -2.2)), 0.0, 1.0, duration)
	_focus_tween.tween_callback(finish)


func is_focused() -> bool:
	return focus_cam != null and focus_cam.current


## A transform for a camera at `eye` looking at `look_at`.
static func view(eye: Vector3, look_at: Vector3) -> Transform3D:
	return Transform3D(Basis(), eye).looking_at(look_at, Vector3.UP)


## One-line control hint at the bottom of the screen ("" hides it).
func set_hint(text: String) -> void:
	if hint_label:
		hint_label.text = text
		hint_label.visible = text != ""


## Big centred line, like a dealer's call ("No more bets!").
func announce(text: String, seconds: float = 2.5, color: Color = HubUI.ACCENT, size: int = 34) -> void:
	announce_label.text = text
	announce_label.add_theme_color_override("font_color", color)
	announce_label.add_theme_font_size_override("font_size", size)
	announce_label.modulate.a = 1.0
	if _announce_tween and _announce_tween.is_valid():
		_announce_tween.kill()
	_announce_tween = create_tween()
	_announce_tween.tween_interval(seconds)
	_announce_tween.tween_property(announce_label, "modulate:a", 0.0, 0.4)


func _set_hover(c: HubClickable) -> void:
	if c == hovered_clickable:
		return
	if hovered_clickable and is_instance_valid(hovered_clickable):
		hovered_clickable.set_hovered(false)
	hovered_clickable = c
	if c:
		c.set_hovered(true)


## Clickable under a screen point while focused, and the hit position.
## The clickable under `screen_pos` in the focused close-up. Disabled or
## hidden clickables don't block: the ray looks past them to the next one,
## so e.g. the blackjack betting circle works even though the (disabled)
## collect-winnings box around it is hit first (C8 / playtest H-5).
func pick_clickable(screen_pos: Vector2) -> Dictionary:
	if not is_focused() or is_panel_open():
		return {}
	var from := focus_cam.project_ray_origin(screen_pos)
	var dir := focus_cam.project_ray_normal(screen_pos)
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * 30.0, HubClickable.CLICK_LAYER)
	q.collide_with_areas = true
	q.collide_with_bodies = false
	var skip: Array[RID] = []
	var space := get_world_3d().direct_space_state
	for i in MAX_CLICK_PASSES:
		q.exclude = skip
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			return {}
		var c := hit["collider"] as HubClickable
		if c != null and c.enabled and c.is_visible_in_tree():
			return {"clickable": c, "position": hit["position"]}
		skip.append(hit["rid"])
	return {}


func _update_hover() -> void:
	if not is_focused() or _focusing:
		_set_hover(null)
		tooltip_label.visible = false
		return
	var mp := get_viewport().get_mouse_position()
	var hit := pick_clickable(mp)
	var c: HubClickable = hit.get("clickable") if not hit.is_empty() else null
	_set_hover(c)
	tooltip_label.visible = c != null and c.tooltip != ""
	if tooltip_label.visible:
		tooltip_label.text = c.tooltip
		tooltip_label.position = mp + Vector2(18, 14)

# ------------------------------------------------------------- building
func _build_environment() -> void:
	var env := Environment.new()
	PostFX.apply(env, "night_city")
	# Night sky with stars, moon and city glow (also feeds reflections).
	env.background_mode = Environment.BG_SKY
	env.sky = NightSky.make()
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.5, 0.7)   # brighter night fill: streets must stay readable
	env.ambient_light_energy = 1.1
	env.tonemap_exposure = 1.3
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_bloom = 0.12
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
	moon.light_energy = 0.8
	add_child(moon)
	_moon = HubMoon.new()   # short shadows, and off indoors (lag report 12/22)
	_moon.name = "HubMoon"
	add_child(_moon)
	_moon.setup(moon)
	_reflection_probes()
	_fill_lights()


## Soft fill lights for the two big dim interiors (casino floor, arcade), so
## the room reads without losing its neon mood. Warm for the casino, pink for
## the arcade. No shadows: they are only there to lift the floor.
func _fill_lights() -> void:
	for f in [["casino", Color(1.0, 0.82, 0.6)], ["arcade", Color(1.0, 0.7, 0.9)]]:
		var r: Rect2 = ZONES[f[0]]
		var l := light(self, Vector3(r.position.x + r.size.x * 0.5, 4.6, r.position.y + r.size.y * 0.5), f[1], 2.6, maxf(r.size.x, r.size.y) * 0.7)
		l.shadow_enabled = false
		l.name = "Fill_" + String(f[0])


## Baked reflection probes for the main spaces, so metal, chrome and the
## glossy floors reflect the neon and lamps around them instead of only the
## night sky. Rendered once; skipped on low quality. (The casino and the
## fitting room bring their own.)
func _reflection_probes() -> void:
	if PostFX.quality() == "low":
		return
	for zone in ["plaza", "base", "hangar", "pilot_bay", "arcade", "vendors"]:
		var r: Rect2 = ZONES[zone]
		var probe := ReflectionProbe.new()
		probe.name = "Probe_" + zone
		var h := 14.0 if zone == "plaza" else 9.0
		probe.position = Vector3(r.position.x + r.size.x * 0.5, 2.0, r.position.y + r.size.y * 0.5)
		probe.size = Vector3(r.size.x, h, r.size.y)
		probe.box_projection = true
		probe.interior = zone != "plaza"
		probe.update_mode = ReflectionProbe.UPDATE_ONCE
		probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
		probe.max_distance = 60.0
		probe.origin_offset = Vector3(0, 1.5, 0)   # above people's heads
		add_child(probe)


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
	var c := BOUNDS.get_center()
	var slab := solid_box(self, Vector3(BOUNDS.size.x + 6, 0.4, BOUNDS.size.y + 6), Vector3(c.x, -0.2, c.y), Color(0.24, 0.24, 0.27))
	_glossy(slab.get_child(1) as MeshInstance3D, 0.35)
	var paving := RobotBuilder.add_box(self, Vector3(36, 0.02, 30), Vector3(0, 0.01, -7), Color(0.32, 0.3, 0.28))  # plaza paving
	_glossy(paving, 0.16)
	var x0 := BOUNDS.position.x
	var x1 := BOUNDS.end.x
	var z0 := BOUNDS.position.y
	var z1 := BOUNDS.end.y
	for w in [
		[Vector3(BOUNDS.size.x + 2, 8, 1), Vector3(c.x, 4, z0)], [Vector3(BOUNDS.size.x + 2, 8, 1), Vector3(c.x, 4, z1)],
		[Vector3(1, 8, BOUNDS.size.y + 2), Vector3(x0, 4, c.y)], [Vector3(1, 8, BOUNDS.size.y + 2), Vector3(x1, 4, c.y)],
	]:
		solid_box(self, w[0], w[1], Color(0.1, 0.1, 0.13))
	# City backdrop towers beyond the walls, with lit windows (one shared
	# box mesh per material, so the ring of towers costs a few draw calls).
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var tower_mat := RobotBuilder.make_mat(Color(0.07, 0.07, 0.1))
	var unit := BoxMesh.new()
	for i in 48:
		var ang := float(i) / 48.0 * TAU
		var d := rng.randf_range(1.0, 1.25)
		var h := rng.randf_range(24, 70)
		# An ellipse just outside the walls (the hub is wider than it is deep).
		var p := Vector3(c.x + cos(ang) * (x1 - c.x + 22) * d, h / 2, c.y + sin(ang) * (z1 - c.y + 22) * d)
		var tw := MeshInstance3D.new()
		tw.mesh = unit
		tw.material_override = tower_mat
		tw.scale = Vector3(rng.randf_range(10, 20), h, rng.randf_range(10, 20))
		tw.position = p
		add_child(tw)
		var wc := Color.from_hsv(rng.randf_range(0.05, 0.6), 0.6, 1.0)
		var to_c := (Vector3(c.x, p.y, c.y) - p).normalized()
		var strip := RobotBuilder.add_box(self, Vector3(1.2, h * 0.8, 0.1), p + to_c * (minf(tw.scale.x, tw.scale.z) / 2 + 0.2), wc, true)
		strip.rotation.y = atan2(to_c.x, to_c.z)   # flat face toward the hub
	# Street lamps around the plaza.
	for x in [-16, 16]:
		for z in [-20, -8, 4]:
			if x == 16 and z == -20:
				continue   # would stand in front of the commons notice wall (districts.gd)
			RobotBuilder.add_cylinder(self, 0.08, 4.5, Vector3(x, 2.25, z), Vector3.ZERO, Color(0.2, 0.2, 0.22))
			RobotBuilder.add_box(self, Vector3(0.5, 0.15, 0.5), Vector3(x, 4.5, z), Color(1.0, 0.85, 0.6), true)
			light(self, Vector3(x, 4.2, z), Color(1.0, 0.8, 0.55), 2.4, 14)


func _build_base() -> void:
	# The Base room and its props live in scripts/hub/base/ (HubBaseRoom).
	var room := HubBaseRoom.new()
	room.name = "BaseRoom"
	add_child(room)
	room.build(self)


func _enter_rig() -> void:
	var room := get_node_or_null("BaseRoom") as HubBaseRoom
	if room and room.rig:
		room.rig.start()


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
		var tl := Time.get_ticks_usec()
		var scr: Script = load(MODULE_DIR + f)
		_tick("load:" + f.get_basename(), tl)
		if scr == null:
			push_error("Hub: failed to load module %s" % f)
			continue
		var m: Node = scr.new()
		var mname := f.get_basename()
		m.name = mname.to_pascal_case()
		if m is Node3D and MODULE_SHIFT.has(mname):
			(m as Node3D).position = MODULE_SHIFT[mname]
		var tm := Time.get_ticks_usec()
		add_child(m)
		modules[mname] = m
		if m.has_method("setup"):
			m.setup(self)
		_tick("module:" + mname, tm)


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
	wallet_label.offset_left = -560  # room for the currency icons (C26)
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
	help.name = "WalkHint"
	help.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	help.offset_left = 16
	help.offset_top = -30
	hud_root.add_child(help)
	walk_hint = help

	announce_label = HubUI.label("", 34, HubUI.ACCENT)
	announce_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	announce_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	announce_label.offset_left = -700
	announce_label.offset_right = 700
	announce_label.offset_top = -260
	announce_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_root.add_child(announce_label)

	hint_label = HubUI.label("", 16, HubUI.DIM)
	hint_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_label.offset_left = -700
	hint_label.offset_right = 700
	hint_label.offset_top = -40
	hint_label.visible = false
	hud_root.add_child(hint_label)

	tooltip_label = HubUI.label("", 16, Color.WHITE)
	tooltip_label.visible = false
	tooltip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_root.add_child(tooltip_label)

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


## Fame rank up (D6): the announcer calls it and says what it opened.
func _on_fame_rank_up(rank: int) -> void:
	# Shown a beat later so the reward/result line that caused it (arcade
	# redeem, ring purse) doesn't overwrite the banner in the same frame.
	var tm := get_tree().create_timer(RANK_UP_DELAY)
	tm.timeout.connect(_show_rank_up.bind(rank))


func _show_rank_up(rank: int) -> void:
	if not is_inside_tree():
		return
	# Several rank-ups before the banner shows (one big purse, or ranks
	# crossed out in the yard) make one card listing every unlock (ECON-5).
	var pend := int(HubState.flags.get("pending_rank_up", -1))
	if pend < 0 and rank <= _rank_banner_shown:
		return  # this rank-up's card is already up
	var to_rank := maxi(rank, pend)
	var from_rank := int(HubState.flags.get("pending_rank_from", to_rank - 1))
	HubState.flags.erase("pending_rank_up")
	HubState.flags.erase("pending_rank_from")
	HubState.save_game()
	_rank_banner_shown = to_rank
	if rank_banner and is_instance_valid(rank_banner):
		rank_banner.queue_free()
	rank_banner = RankUpBanner.make(from_rank, to_rank)
	add_child(rank_banner)
	toast("%s rank: %s" % [FameRank.rank_name(to_rank), ", ".join(FameRank.unlock_lines(from_rank, to_rank))], 6.0)


func _refresh_wallet() -> void:
	# Each amount has its currency icon (C26, scripts/ui/currency.gd).
	wallet_label.clear()
	wallet_label.push_paragraph(HORIZONTAL_ALIGNMENT_RIGHT)
	var amounts := {"credits": HubState.credits, "chips": HubState.chips, "fame": HubState.fame, "scrap": GameState.scrap}
	var cols := {"credits": Color("#ffd27a"), "chips": Color("#7ff0ff"), "fame": Color("#d9a6ff"), "scrap": Color("#cccccc")}
	# A new career pilot sees Credits first; the other currencies and the Fame
	# bar appear once they have some (Onboarding).
	var lean := Onboarding.stage() < 1
	var shown: Array[String] = []
	for cur in ["credits", "chips", "fame", "scrap"]:
		if not lean or cur == "credits" or int(amounts[cur]) > 0:
			shown.append(cur)
	for i in shown.size():
		var cur := shown[i]
		Currency.rich(wallet_label, cur, HubUI.money(int(amounts[cur]), cur) + ("   " if i < shown.size() - 1 else ""), cols[cur])
	wallet_label.push_color(Color("#aaaaaa"))
	var show_fame := not (lean and HubState.fame <= 0)
	wallet_label.add_text("\n" + String(HubState.profile.get("callsign", "")) + ("  -  " if show_fame else ""))
	wallet_label.pop()
	# Fame progress (C122): "REGULAR [bar] 32/75" in the rank's colour.
	if not show_fame:
		wallet_label.pop_all()
		wallet_label.tooltip_text = ""
		return
	var fb := FameRank.bar()
	var rc := FameRank.color(int(fb["rank"]))
	wallet_label.push_color(rc.lightened(0.25))
	wallet_label.add_text(String(fb["name"]).to_upper() + " ")
	wallet_label.pop()
	wallet_label.add_image(fame_bar_texture(float(fb["ratio"]), rc), 120, 10, Color.WHITE, INLINE_ALIGNMENT_CENTER)
	wallet_label.push_color(Color("#aaaaaa"))
	var tail := ("%d FAME (TOP)" % int(fb["fame"])) if bool(fb["top"]) else ("%d/%d FAME" % [int(fb["fame"]), int(fb["next"])])
	wallet_label.add_text(" " + tail)
	wallet_label.pop_all()
	wallet_label.tooltip_text = FameRank.progress_text()


## A small progress-bar image for the wallet's Fame line (C122): dark
## trough, rank-coloured fill, light rim.
static func fame_bar_texture(ratio: float, col: Color, w: int = 120, h: int = 10) -> ImageTexture:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.4, 0.4, 0.44, 0.9))
	img.fill_rect(Rect2i(1, 1, w - 2, h - 2), Color(0.06, 0.06, 0.08, 0.95))
	var fw := int(round((w - 2) * clampf(ratio, 0.0, 1.0)))
	if fw > 0:
		img.fill_rect(Rect2i(1, 1, fw, h - 2), col)
		img.fill_rect(Rect2i(1, 1, fw, 2), col.lightened(0.4))
	return ImageTexture.create_from_image(img)


func _unhandled_input(event: InputEvent) -> void:
	if is_panel_open():
		if event.is_action_pressed("release_mouse"):
			close_panel()
			get_viewport().set_input_as_handled()
		return
	if not is_focused():
		return
	if event.is_action_pressed("release_mouse"):
		get_viewport().set_input_as_handled()
		end_focus()
	elif event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			focus_wheel.emit(1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1)
			get_viewport().set_input_as_handled()
		elif not _focusing:
			var hit := pick_clickable(mb.position)
			if not hit.is_empty():
				get_viewport().set_input_as_handled()
				(hit["clickable"] as HubClickable).click(mb.button_index, hit["position"])


var _prompt_bad := false


func _set_prompt(text: String, bad: bool) -> void:
	if prompt_label.text != text:
		prompt_label.text = text
	if bad != _prompt_bad or (text != "" and not prompt_label.has_theme_color_override("font_color")):
		_prompt_bad = bad
		prompt_label.add_theme_color_override("font_color", HubUI.BAD if bad else Color.WHITE)


func _process(_delta: float) -> void:
	if pilot == null:
		return
	_update_hover()
	var z := zone_at(pilot.global_position)
	if z != _last_zone:
		_last_zone = z
		_moon.enter_zone(z)
		zone_label.text = String(ZONE_NAMES.get(z, z.to_upper()))
		zone_label.modulate.a = 1.0
		create_tween().tween_property(zone_label, "modulate:a", 0.0, 2.5).set_delay(1.5)
	# Only touch the label when something changed: a theme override per frame
	# re-lays-out and redraws the label every frame while standing near a prompt.
	if is_panel_open() or not pilot.controls_enabled or is_focused():
		_set_prompt("", false)
	elif pilot.nearest:
		var lock := pilot.nearest.lock_text()
		_set_prompt(lock if lock != "" else "[E]  " + pilot.nearest.prompt, lock != "")
	else:
		_set_prompt("", false)
