class_name HomePipe
extends Node3D
## Travel pipe between the Plaza and your home base. Two glass capsules:
## one on the Plaza just outside the Base's north wall, one inside the Base.
## Step in, press E: the hatch slides shut, the capsule launches up the pipe
## (rings streak past the camera), and you come down in the other capsule.
##
## The Plaza capsule has a HOME LOTS kiosk beside it. Pilots without a home
## base buy their lot there (HomeBase.unlock); the camera then turns to the
## Base while construction drones finish the shell.

const PLAZA_POS := Vector3(0, 0, 9.4)    # capsule centre on the plaza side (north of the wall at z 12)
const HOME_POS := Vector3(0, 0, 14.6)    # capsule centre inside the Base
const KIOSK_POS := Vector3(-3.2, 0, 9.6)
const R := 0.95                          # capsule radius
const H := 3.0                           # glass height
## Height of the overhead pipe run. Kept under the Base facade's news ticker
## (bottom edge 6.17) and SCRAPLINE neon so the pipe never cuts across them.
const PIPE_Y := 5.0
const RISE_X := 9.0                      # east run climbs here, past the ticker's east end
const ROOF_Y := 9.8                      # ... to run over the roofs above the signs
const RIDE_TIME := 1.6

var hub: Hub
var room: Node3D
var debug_fast: bool = false             # tests: rides and construction finish instantly
var riding: bool = false
var rides: int = 0
var plaza_it: HubInteractable
var home_it: HubInteractable
var kiosk_it: HubInteractable
var buy_click: HubClickable
var kiosk_screen: Label3D
var _plate_mat: StandardMaterial3D   # BUY LOT plate: green when you can buy, grey when not
var _hatch := {}                         # "plaza"/"home" -> Node3D (sliding hatch)
var _glow := {}                          # "plaza"/"home" -> StandardMaterial3D (ring glow)
var _fade: ColorRect
var _drones: Array[Node3D] = []
var _t: float = 0.0

var _glass: StandardMaterial3D
var _metal: StandardMaterial3D
var _dark: StandardMaterial3D


func setup(p_hub: Hub, p_room: Node3D) -> void:
	hub = p_hub
	room = p_room
	_glass = StandardMaterial3D.new()
	_glass.albedo_color = Color(0.6, 0.85, 1.0, 0.16)
	_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_glass.metallic = 0.5
	_glass.roughness = 0.04
	_glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	_metal = StandardMaterial3D.new()
	_metal.albedo_color = Color(0.55, 0.58, 0.62)
	_metal.metallic = 0.6
	_metal.roughness = 0.3
	_metal.emission_enabled = true
	_metal.emission = Color(0.08, 0.09, 0.1)
	_dark = StandardMaterial3D.new()
	_dark.albedo_color = Color(0.1, 0.11, 0.13)
	_dark.roughness = 0.5
	_build_capsule("plaza", PLAZA_POS, PI)
	_build_capsule("home", HOME_POS, 0.0)
	_build_overhead_pipe()
	_build_kiosk()
	plaza_it = HubInteractable.make("Ride the pipe home", func() -> void: ride(true), 1.8)
	plaza_it.position = PLAZA_POS + Vector3(0, 1.0, -1.1)
	plaza_it.locked_reason = func() -> String:
		return "" if HomeBase.is_unlocked() else "Home pipe: buy a home lot at the kiosk first"
	add_child(plaza_it)
	home_it = HubInteractable.make("Ride the pipe to the Plaza", func() -> void: ride(false), 1.8)
	home_it.position = HOME_POS + Vector3(0, 1.0, 1.1)
	add_child(home_it)
	HomeBase.events.changed.connect(_refresh)
	_refresh()


func _exit_tree() -> void:
	if HomeBase.events.changed.is_connected(_refresh):
		HomeBase.events.changed.disconnect(_refresh)


# ------------------------------------------------------------- geometry
func _mi(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.position = pos
	m.rotation = rot
	m.material_override = mat
	parent.add_child(m)
	return m


func _cyl(r_top: float, r_bot: float, h: float, seg: int = 32) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r_top
	c.bottom_radius = r_bot
	c.height = h
	c.radial_segments = seg
	return c


func _torus(inner: float, outer: float) -> TorusMesh:
	var t := TorusMesh.new()
	t.inner_radius = inner
	t.outer_radius = outer
	t.rings = 32
	t.ring_segments = 8
	return t


func _build_capsule(side: String, pos: Vector3, face: float) -> void:
	var cap := Node3D.new()
	cap.name = "Capsule_" + side
	cap.position = pos
	cap.rotation.y = face
	add_child(cap)
	var glow := StandardMaterial3D.new()
	glow.albedo_color = HubUI.CYAN
	glow.emission_enabled = true
	glow.emission = HubUI.CYAN
	glow.emission_energy_multiplier = 1.6
	_glow[side] = glow
	# Floor pad with a glowing ring and hazard chevrons.
	_mi(cap, _cyl(R + 0.25, R + 0.35, 0.16), Vector3(0, 0.08, 0), _dark)
	_mi(cap, _torus(R - 0.05, R + 0.05), Vector3(0, 0.17, 0), glow)
	_mi(cap, _cyl(R - 0.1, R - 0.1, 0.02), Vector3(0, 0.17, 0), _metal)
	# Glass tube (open cylinder) with metal hoops.
	var tube := _cyl(R, R, H, 40)
	tube.cap_top = false
	tube.cap_bottom = false
	_mi(cap, tube, Vector3(0, 0.16 + H / 2, 0), _glass)
	for y in [0.2, 1.1, 2.0, H + 0.12]:
		_mi(cap, _torus(R - 0.02, R + 0.07), Vector3(0, y, 0), _metal)
	_mi(cap, _torus(R + 0.02, R + 0.08), Vector3(0, 1.55, 0), glow)
	# Upright struts.
	for a in [PI * 0.25, PI * 0.75, PI * 1.25, PI * 1.75]:
		_mi(cap, _cyl(0.05, 0.05, H), Vector3(cos(a) * (R + 0.06), 0.16 + H / 2, sin(a) * (R + 0.06)), _metal)
	# Cap and the pipe rising out of it.
	_mi(cap, _cyl(R * 0.55, R + 0.12, 0.35), Vector3(0, H + 0.34, 0), _metal)
	var rise := PIPE_Y - (H + 0.5)
	_mi(cap, _cyl(0.55, 0.55, rise), Vector3(0, H + 0.5 + rise / 2, 0), _metal)
	_mi(cap, SphereMesh.new(), Vector3(0, PIPE_Y, 0), _metal).scale = Vector3.ONE * 1.1   # elbow
	# Sliding hatch: a curved glass panel that closes the opening (front = +z local).
	var hatch := Node3D.new()
	hatch.name = "Hatch"
	cap.add_child(hatch)
	var panel := _cyl(R + 0.04, R + 0.04, H - 0.1, 40)
	panel.cap_top = false
	panel.cap_bottom = false
	var hm := StandardMaterial3D.new()
	hm.albedo_color = Color(0.4, 0.75, 0.95, 0.28)
	hm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hm.roughness = 0.05
	hm.cull_mode = BaseMaterial3D.CULL_DISABLED
	var pm := _mi(hatch, panel, Vector3(0, 0.2 + H / 2, 0), hm)
	pm.scale = Vector3(1, 1, 1)
	hatch.rotation.y = PI * 0.9        # open: panel tucked round the back
	_hatch[side] = hatch
	# A little destination sign over the opening.
	var sign := HubFX.text(cap, Vector3(0, H + 0.75, R + 0.1), "PLAZA" if side == "home" else "HOME", HubUI.CYAN, 64, 0.004)
	sign.outline_size = 8
	var floor_light := OmniLight3D.new()
	floor_light.position = Vector3(0, 0.6, 0)
	floor_light.light_color = HubUI.CYAN
	floor_light.light_energy = 0.8
	floor_light.omni_range = 3.0
	cap.add_child(floor_light)


## The two capsule pipes join above the wall and run off over the roofs.
func _build_overhead_pipe() -> void:
	var y := PIPE_Y
	_mi(self, _cyl(0.55, 0.55, HOME_POS.z - PLAZA_POS.z + 1.1), Vector3(0, y, (PLAZA_POS.z + HOME_POS.z) / 2), _metal, Vector3(PI / 2, 0, 0))
	# East run toward the Pilot Bay: low along the facade (under the ticker),
	# then up past the ticker's east end and over the roofs, so it never
	# crosses the ticker, the SCRAPLINE neon or the Pilot Bay blade sign.
	var g := StandardMaterial3D.new()
	g.albedo_color = HubUI.CYAN
	g.emission_enabled = true
	g.emission = HubUI.CYAN
	g.emission_energy_multiplier = 1.2
	var low_a := Vector3(0.5, y, 12.0)
	var bend_lo := Vector3(RISE_X, y, 12.0)
	var bend_hi := Vector3(RISE_X, ROOF_Y, 12.0)
	var far := Vector3(30.5, ROOF_Y, 12.0)
	for seg in [[low_a, bend_lo], [bend_lo, bend_hi], [bend_hi, far]]:
		_pipe_run(seg[0], seg[1], 0.5, g)
	for e in [bend_lo, bend_hi]:
		_mi(self, SphereMesh.new(), e, _metal).scale = Vector3.ONE * 1.05
	for x in [3.0, 6.5]:
		_mi(self, _torus(0.5, 0.66), Vector3(x, y, 12.0), _dark, Vector3(0, 0, PI / 2))
	for x in [13.0, 18.0, 23.0, 28.0]:
		_mi(self, _torus(0.5, 0.66), Vector3(x, ROOF_Y, 12.0), _dark, Vector3(0, 0, PI / 2))
	_mi(self, _torus(0.5, 0.66), Vector3(RISE_X, (y + ROOF_Y) / 2, 12.0), _dark)
	# HOME PIPE placard hangs on the plaza side of the riser, so the pipe sits
	# behind the board instead of cutting through the letters.
	var sp := PLAZA_POS + Vector3(0, H + 1.35, -0.75)
	var board := _mi(self, BoxMesh.new(), sp, _dark)
	board.scale = Vector3(2.5, 0.62, 0.08)
	var trim := _mi(self, BoxMesh.new(), sp + Vector3(0, 0.33, 0), g)
	trim.scale = Vector3(2.5, 0.03, 0.09)
	for bx in [-0.5, 0.5]:
		_mi(self, BoxMesh.new(), sp + Vector3(bx, 0.0, 0.4), _metal).scale = Vector3(0.06, 0.08, 0.72)   # clamps to the riser
	var sign := hub.add_sign("HOME PIPE", sp + Vector3(0, -0.02, -0.05), HubUI.ACCENT, 64, self)
	sign.rotation.y = PI
	sign.font_size = BayKit.fit_size("HOME PIPE", 2.3, 0.5, 64, 0.01)
	sign.outline_size = 8


func _build_kiosk() -> void:
	var k := Node3D.new()
	k.name = "LotKiosk"
	k.position = KIOSK_POS
	k.rotation.y = PI       # screen faces north, onto the plaza
	add_child(k)
	Hub.solid_box(k, Vector3(1.1, 1.1, 0.6), Vector3(0, 0.55, 0), Color(0.16, 0.17, 0.2))
	_mi(k, BoxMesh.new(), Vector3(0, 1.75, -0.05), _dark).scale = Vector3(1.3, 1.25, 0.12)
	var scr := StandardMaterial3D.new()
	scr.albedo_color = Color(0.03, 0.08, 0.1)
	scr.emission_enabled = true
	scr.emission = Color(0.05, 0.25, 0.3)
	_mi(k, BoxMesh.new(), Vector3(0, 1.75, 0.02), scr).scale = Vector3(1.14, 1.08, 0.02)
	var top := StandardMaterial3D.new()
	top.albedo_color = HubUI.ACCENT
	top.emission_enabled = true
	top.emission = HubUI.ACCENT
	_mi(k, BoxMesh.new(), Vector3(0, 2.42, -0.05), top).scale = Vector3(1.3, 0.06, 0.14)
	var title := HubFX.text(k, Vector3(0, 2.2, 0.04), "HOME LOTS", HubUI.ACCENT, 44, 0.0035)
	title.outline_size = 6
	kiosk_screen = HubFX.text(k, Vector3(0, 1.75, 0.04), "", Color(0.75, 0.95, 1.0), 26, 0.0028)
	kiosk_screen.outline_size = 4
	kiosk_screen.width = 360
	kiosk_screen.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# The BUY plate (clickable while focused on the kiosk).
	var plate := StandardMaterial3D.new()
	plate.albedo_color = Color(0.2, 0.5, 0.25)
	plate.emission_enabled = true
	plate.emission = Color(0.1, 0.5, 0.2)
	_mi(k, BoxMesh.new(), Vector3(0, 1.12, 0.22), plate, Vector3(-0.5, 0, 0)).scale = Vector3(0.7, 0.16, 0.05)
	_plate_mat = plate
	var bl := HubFX.text(k, Vector3(0, 1.13, 0.255), "BUY LOT", Color(0.9, 1, 0.9), 34, 0.0025)
	bl.rotation.x = -0.5
	buy_click = HubClickable.make(k, Vector3(0.75, 0.22, 0.12), Vector3(0, 1.12, 0.22), "Buy a home lot", func(_b: int, _p: Vector3) -> void: buy_lot())
	kiosk_it = HubInteractable.make("Home lots kiosk", open_kiosk, 1.8)
	kiosk_it.position = Vector3(0, 1.0, 0.9)
	k.add_child(kiosk_it)


# --------------------------------------------------------------- kiosk
func _refresh() -> void:
	if kiosk_screen == null:
		return
	if HomeBase.is_unlocked():
		kiosk_screen.text = "LOT OWNED\n%s\n\nRide the pipe home." % String(HubState.profile.get("callsign", "pilot")).to_upper()
		buy_click.tooltip = "You own a home lot"
		buy_click.enabled = false
		_set_plate(false)
	else:
		var why := HomeBase.unlock_block_reason()
		# ECON-10: don't repeat the price; say how short you are instead.
		var status := "READY TO BUY"
		if why != "":
			var level_ok := HomeBase.ignore_level or HomeBase.pilot_level() >= HomeBase.unlock_level()
			status = why if not level_ok else HomeBase.have_text(HomeBase.lot_cost()) + "."
		kiosk_screen.text = "Private hangar + quarters\nRobot Assembly Mk I (tier %d parts)\nLink rig, planner\n\n%s\n%s" % [
			int(HomeBase.level_def("assembly", 1).get("max_tier", 3)), HomeBase.cost_text(HomeBase.lot_cost()), status]
		buy_click.tooltip = "Buy a home lot: %s" % HomeBase.cost_text(HomeBase.lot_cost()) if why == "" else why
		buy_click.enabled = true
		_set_plate(why == "")


## Lit green when the lot can be bought now, dull grey otherwise (ECON-10).
## The plate stays clickable so a click still says why not.
func _set_plate(ready: bool) -> void:
	if _plate_mat == null:
		return
	_plate_mat.albedo_color = Color(0.2, 0.5, 0.25) if ready else Color(0.28, 0.29, 0.3)
	_plate_mat.emission = Color(0.1, 0.5, 0.2) if ready else Color(0.05, 0.05, 0.06)


func kiosk_view() -> Transform3D:
	return Hub.view(to_global(KIOSK_POS + Vector3(0, 1.8, -1.7)), to_global(KIOSK_POS + Vector3(0, 1.6, 0)))


func open_kiosk() -> void:
	_refresh()
	hub.focus_view(self, kiosk_view(), "Click BUY LOT to buy your home lot   Esc: leave")


## Buys the lot (if allowed) and plays the construction beat. Returns "" or why not.
func buy_lot() -> String:
	var why := HomeBase.unlock()
	if why != "":
		if hub:
			hub.announce(why, 3.0, HubUI.BAD)
		return why
	_refresh()
	_construction()
	return ""


## Drones weld the shell while the camera looks at the Base from the plaza.
func _construction() -> void:
	if hub == null:
		return
	hub.announce("Home lot purchased - construction drones inbound", 3.0, HubUI.GOOD)
	if debug_fast:
		hub.announce("HOME BASE READY - ride the pipe home", 3.0, HubUI.GOOD)
		return
	if not hub.is_focused():
		hub.focus_view(self, kiosk_view(), "")
	hub.move_focus(Hub.view(Vector3(-14, 5.5, -2), Vector3(-6, 3, 12)), 1.4)
	hub.set_hint("")  # playtest 1 (HUB-10): the "Click BUY LOT" hint is done
	for i in 4:
		var d := _make_drone()
		d.position = Vector3(-30 + i * 4, 12, -6)
		add_child(d)
		_drones.append(d)
		var tw := d.create_tween()
		var spot := Vector3(-11 + i * 3.5, 4.5 + (i % 2) * 1.2, 11.2)
		tw.tween_property(d, "position", spot, 1.2 + i * 0.2).set_trans(Tween.TRANS_SINE)
		for j in 3:
			tw.tween_callback(func() -> void:
				if is_instance_valid(d):
					HubFX.float_text(self, d.position + Vector3(0, -0.4, 0), "*", Color(1, 0.8, 0.3), 64, 0.4, 0.4))
			tw.tween_property(d, "position", spot + Vector3(0.6, -0.3 * j, 0), 0.4)
		tw.tween_property(d, "position", Vector3(30, 14, -10), 1.4)
		tw.tween_callback(d.queue_free)
	get_tree().create_timer(4.2).timeout.connect(func() -> void:
		if hub and is_instance_valid(hub):
			hub.announce("HOME BASE READY - ride the pipe home", 3.5, HubUI.GOOD)
			if hub.focus_owner == self:
				hub.end_focus())


func _make_drone() -> Node3D:
	var d := Node3D.new()
	_mi(d, BoxMesh.new(), Vector3.ZERO, _metal).scale = Vector3(0.5, 0.16, 0.5)
	var g := _glow["plaza"] as StandardMaterial3D
	for s in [Vector3(-0.35, 0.05, -0.35), Vector3(0.35, 0.05, -0.35), Vector3(-0.35, 0.05, 0.35), Vector3(0.35, 0.05, 0.35)]:
		_mi(d, _cyl(0.16, 0.16, 0.02, 12), s, g)
	return d


# ----------------------------------------------------------------- ride
## Rides from one capsule to the other. to_home: plaza -> home.
func ride(to_home: bool) -> bool:
	if riding or hub == null:
		return false
	if to_home and not HomeBase.is_unlocked():
		hub.announce("Buy a home lot at the kiosk first.", 2.5, HubUI.BAD)
		return false
	riding = true
	rides += 1
	var from_side := "plaza" if to_home else "home"
	var to_side := "home" if to_home else "plaza"
	var from_pos := PLAZA_POS if to_home else HOME_POS
	var to_pos := HOME_POS if to_home else PLAZA_POS
	# Step out of the far capsule: south into the Base, or north onto the Plaza.
	var arrive := to_pos + Vector3(0, 0, (1.0 if to_home else -1.0) * 1.6)
	if debug_fast:
		_set_hatch(from_side, false)
		_set_hatch(to_side, false)
		hub.pilot.global_position = arrive
		hub.pilot.velocity = Vector3.ZERO
		riding = false
		return true
	var inside := Hub.view(to_global(from_pos + Vector3(0, 1.6, 0.01)), to_global(from_pos + Vector3(0, 6.0, 0.4)))
	hub.focus_view(self, Hub.view(to_global(from_pos + Vector3(0, 1.7, (1.0 if to_home else -1.0) * -2.4)), to_global(from_pos + Vector3(0, 1.4, 0))), "", Callable(), 0.4)
	_set_hatch(from_side, true)
	var tw := create_tween()
	tw.tween_interval(0.5)
	tw.tween_callback(func() -> void:
		hub.move_focus(inside, 0.35))
	tw.tween_interval(0.35)
	tw.tween_callback(func() -> void:
		(_glow[from_side] as StandardMaterial3D).emission_energy_multiplier = 5.0
		hub.move_focus(Hub.view(to_global(from_pos + Vector3(0, 6.4, 0.01)), to_global(from_pos + Vector3(0, 12, 0.4))), 0.5, 75.0))
	tw.tween_method(_set_fade, 0.0, 1.0, 0.45)
	tw.tween_callback(func() -> void:
		(_glow[from_side] as StandardMaterial3D).emission_energy_multiplier = 1.6
		_set_hatch(from_side, false)
		hub.pilot.global_position = to_pos + Vector3(0, 0.1, 0)
		hub.pilot.velocity = Vector3.ZERO
		hub.move_focus(Hub.view(to_global(to_pos + Vector3(0, 6.4, 0.01)), to_global(to_pos + Vector3(0, 0, 0.4))), 0.0, 75.0)
		hub.move_focus(Hub.view(to_global(to_pos + Vector3(0, 1.6, 0.01)), to_global(to_pos + Vector3(0, 1.5, (1.0 if to_home else -1.0) * 3.0))), 0.55, 62.0))
	tw.tween_method(_set_fade, 1.0, 0.0, 0.35)
	tw.tween_callback(func() -> void: _set_hatch(to_side, false))
	tw.tween_interval(0.3)
	tw.tween_callback(func() -> void:
		hub.pilot.global_position = arrive
		riding = false
		if hub.focus_owner == self:
			hub.end_focus(0.4)
		hub.announce("YOUR BASE" if to_home else "SCRAPLINE PLAZA", 1.8, HubUI.CYAN))
	return true


func _set_hatch(side: String, closed: bool) -> void:
	var h := _hatch.get(side) as Node3D
	if h == null:
		return
	var target := 0.0 if closed else PI * 0.9
	if debug_fast:
		h.rotation.y = target
		return
	h.create_tween().tween_property(h, "rotation:y", target, 0.35).set_trans(Tween.TRANS_SINE)


func hatch_closed(side: String) -> bool:
	var h := _hatch.get(side) as Node3D
	return h != null and absf(h.rotation.y) < 0.05


func _set_fade(a: float) -> void:
	if _fade == null and hub and hub.ui_layer:
		_fade = ColorRect.new()
		_fade.color = Color(0.75, 0.95, 1.0, 0.0)
		_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
		hub.ui_layer.add_child(_fade)
	if _fade:
		_fade.color.a = a


func _process(delta: float) -> void:
	_t += delta
	for side in _glow:
		var m := _glow[side] as StandardMaterial3D
		if not riding:
			m.emission_energy_multiplier = 1.4 + 0.4 * sin(_t * 2.5 + (0.0 if side == "home" else 1.5))


## Straight pipe from a to b (axis-aligned runs) with a cyan glow strip underneath.
func _pipe_run(a: Vector3, b: Vector3, r: float, glow: Material) -> void:
	var d := b - a
	var len := d.length()
	if len < 0.01:
		return
	var m := _mi(self, _cyl(r, r, len), (a + b) / 2, _metal)
	if absf(d.x) > 0.01:
		m.rotation = Vector3(0, 0, PI / 2)
	elif absf(d.z) > 0.01:
		m.rotation = Vector3(PI / 2, 0, 0)
	if absf(d.y) < 0.01:
		var strip := _mi(self, BoxMesh.new(), (a + b) / 2 + Vector3(0, -r - 0.02, 0), glow)
		strip.scale = Vector3(absf(d.x) + 0.08, 0.04, absf(d.z) + 0.08)
