class_name PlazaProps
extends Node3D
## Things in the plaza you use in-world, without any panel:
##  - the statue plaque: the camera moves in and you read the lore engraved
##    on the bronze itself, with a slow push-in and a light glint;
##  - the Fizz-o-Mat vending machine: click a drink button, 3 Credits are
##    charged, a can rolls off its shelf and drops into the tray; click the
##    can to take it;
##  - benches: press E to sit; the camera does a slow cinematic orbit of the
##    plaza until you move (or press E / Esc).

const VEND_POS := Vector3(-6.2, 0, 11.05)
const VEND_PRICE := 3
const DRINKS: Array[Dictionary] = [
	{"name": "VOLT COLA", "color": Color(0.85, 0.12, 0.15), "quip": "Ahh. Volt Cola. Tastes like a fuse blowing, in a good way."},
	{"name": "RUST ROOT", "color": Color(0.75, 0.42, 0.12), "quip": "Rust Root. Earthy. Very earthy. Possibly actual earth."},
	{"name": "GLOW TEA", "color": Color(0.25, 0.85, 0.55), "quip": "Glow Tea. Your fingertips tingle slightly. That's normal. Probably."},
]
const PLAQUE_HINT := "Reading the plaque    Esc / E: step back"
const VEND_HINT := "Click a button to buy (3 Credits)    1-3: buy    click the can to take it    Esc: leave"
const SIT_HINT := "Sitting    move / E / Esc: get up"
const ORBIT_RADIUS := 15.5
const ORBIT_HEIGHT := 6.5
const ORBIT_SPEED := 0.07

var hub: Hub
var decor: PlazaDecor
var crowd: PlazaCrowd
var debug_fast: bool = false
var mode: String = ""          # "" | plaque | vending | sitting

# plaque
var _glint: MeshInstance3D

# vending
var vend_root: Node3D
var vend_screen: Label3D
var vend_buttons: Array[HubClickable] = []
var tray_cans: Array[Node3D] = []
var cans_dropped: int = 0
var vend_busy: bool = false
var vend_light: OmniLight3D
var shelf_cans: Array = []     # per drink row: Array[Node3D] (hidden = sold, restocks later)
var _screen_t: float = 0.0

# benches
var sit_bench: Dictionary = {}
var _orbit_angle: float = 0.0
var _orbit_t: float = 0.0
var _orbiting: bool = false
var _stand_guard: float = 0.0


func build(p_hub: Hub, p_decor: PlazaDecor, p_crowd: PlazaCrowd) -> void:
	hub = p_hub
	decor = p_decor
	crowd = p_crowd
	process_physics_priority = 100   # pose the seated pilot after it animates
	_build_plaque()
	_build_vending()
	_build_benches()


# ================================================================ plaque
func _build_plaque() -> void:
	var it := HubInteractable.make("Read the plaque", open_plaque, 1.9)
	it.position = PlazaDecor.STATUE_POS + Vector3(0, 0, 2.6)
	add_child(it)
	_glint = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.12, 0.8)
	_glint.mesh = q
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(1.0, 0.85, 0.55, 0.0)
	_glint.material_override = m
	_glint.rotation.z = -0.35
	_glint.visible = false
	add_child(_glint)


## Moves the camera onto the plaque. The lore is the Label3D engraved on it.
func open_plaque() -> void:
	if hub.is_focused():
		return
	mode = "plaque"
	_plinth_cubes(false)
	var c := decor.plaque_center
	hub.focus_view(self, Hub.view(c + Vector3(0, 0.38, 2.1), c + Vector3(0, 0.02, 0)), PLAQUE_HINT, _on_exit, 0.0 if debug_fast else 1.0)
	if not debug_fast:
		# Slow push-in once we arrive.
		var tw := create_tween()
		tw.tween_interval(1.0)
		tw.tween_callback(func() -> void:
			if mode == "plaque":
				hub.move_focus(Hub.view(c + Vector3(0, 0.16, 1.5), c + Vector3(0, -0.01, 0)), 5.0, 56.0))
	# A glint of light sweeps across the bronze.
	_glint.visible = true
	_glint.global_position = c + Vector3(-1.5, 0, 0.02)
	var gm := _glint.material_override as StandardMaterial3D
	var g := create_tween()
	g.tween_interval(1.2)
	g.tween_callback(func() -> void: gm.albedo_color.a = 0.35)
	g.tween_property(_glint, "global_position", c + Vector3(1.5, 0, 0.02), 1.6).set_trans(Tween.TRANS_SINE)
	g.tween_callback(func() -> void:
		gm.albedo_color.a = 0.0
		_glint.visible = false)
	HubState.bump_stat("plaza_plaque_reads")


# ============================================================== vending
func _build_vending() -> void:
	vend_root = Node3D.new()
	vend_root.name = "VendingMachine"
	vend_root.position = VEND_POS
	add_child(vend_root)
	var body_c := Color(0.12, 0.32, 0.42)
	Hub.solid_box(vend_root, Vector3(1.1, 2.1, 0.75), Vector3(0, 1.05, 0), body_c)
	RobotBuilder.add_box(vend_root, Vector3(1.16, 0.1, 0.8), Vector3(0, 2.13, 0), body_c.darkened(0.4))
	RobotBuilder.add_box(vend_root, Vector3(1.16, 0.08, 0.8), Vector3(0, 0.04, 0), Color(0.08, 0.08, 0.09))
	# Lit top sign.
	var sign_box := RobotBuilder.add_box(vend_root, Vector3(1.0, 0.22, 0.04), Vector3(0, 2.0, -0.39), Color(1.0, 0.45, 0.2), true)
	(sign_box.material_override as StandardMaterial3D).emission_energy_multiplier = 1.2
	var s := HubFX.text(vend_root, Vector3(0, 2.0, -0.415), "FIZZ-O-MAT", Color(1, 1, 0.95), 44, 0.0034)
	s.rotation.y = PI
	s.outline_size = 8
	s.outline_modulate = Color(0.5, 0.1, 0.0)
	# Display case on the front with shelves of cans behind glass.
	var case_c := body_c.darkened(0.35)
	RobotBuilder.add_box(vend_root, Vector3(0.72, 1.06, 0.02), Vector3(-0.17, 1.27, -0.385), Color(0.05, 0.07, 0.1))   # back
	RobotBuilder.add_box(vend_root, Vector3(0.76, 0.05, 0.2), Vector3(-0.17, 1.82, -0.47), case_c)   # top
	RobotBuilder.add_box(vend_root, Vector3(0.76, 0.05, 0.2), Vector3(-0.17, 0.72, -0.47), case_c)   # bottom
	RobotBuilder.add_box(vend_root, Vector3(0.04, 1.12, 0.2), Vector3(-0.55, 1.27, -0.47), case_c)   # sides
	RobotBuilder.add_box(vend_root, Vector3(0.04, 1.12, 0.2), Vector3(0.21, 1.27, -0.47), case_c)
	for r in DRINKS.size():
		var y := shelf_y(r)
		RobotBuilder.add_box(vend_root, Vector3(0.7, 0.015, 0.16), Vector3(-0.17, y - 0.072, -0.47), Color(0.55, 0.55, 0.6))
		var col: Color = DRINKS[r]["color"]
		var row: Array[Node3D] = []
		for k in 4:
			row.append(_make_can(vend_root, Vector3(can_x(k), y, -0.47), col))
		shelf_cans.append(row)
		var price := HubFX.text(vend_root, Vector3(-0.17, y - 0.095, -0.552), "%s  %d CR" % [String(DRINKS[r]["name"]), VEND_PRICE], Color(0.85, 0.95, 1.0), 16, 0.0012)
		price.rotation.y = PI
		price.outline_size = 2
	var glass := MeshInstance3D.new()
	var gq := QuadMesh.new()
	gq.size = Vector2(0.72, 1.06)
	glass.mesh = gq
	glass.position = Vector3(-0.17, 1.27, -0.565)
	glass.rotation.y = PI
	var gm := StandardMaterial3D.new()
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.albedo_color = Color(0.6, 0.85, 1.0, 0.08)
	gm.metallic = 0.6
	gm.roughness = 0.05
	glass.material_override = gm
	vend_root.add_child(glass)
	# Cool strip lights along the inside of the case.
	for sx in [-0.52, 0.18]:
		var strip := RobotBuilder.add_box(vend_root, Vector3(0.015, 1.0, 0.015), Vector3(sx, 1.27, -0.545), Color(0.7, 0.95, 1.0), true)
		(strip.material_override as StandardMaterial3D).emission_energy_multiplier = 1.2
	vend_light = Hub.light(vend_root, Vector3(0, 1.4, -1.0), Color(0.75, 0.92, 1.0), 0.9, 3.0)
	vend_light.shadow_enabled = false
	# Control panel: price screen and three drink buttons.
	RobotBuilder.add_box(vend_root, Vector3(0.28, 0.2, 0.02), Vector3(0.36, 1.66, -0.38), Color(0.02, 0.05, 0.03))
	vend_screen = HubFX.text(vend_root, Vector3(0.36, 1.66, -0.395), "", Color(0.4, 1.0, 0.5), 28, 0.0016)
	vend_screen.rotation.y = PI
	vend_screen.outline_size = 0
	vend_screen.width = 160
	vend_screen.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_screen_idle()
	for i in DRINKS.size():
		var col: Color = DRINKS[i]["color"]
		var y := 1.45 - i * 0.15
		var btn := RobotBuilder.add_box(vend_root, Vector3(0.1, 0.07, 0.03), Vector3(0.28, y, -0.385), col, true)
		(btn.material_override as StandardMaterial3D).emission_energy_multiplier = 0.6
		var lbl := HubFX.text(vend_root, Vector3(0.42, y, -0.395), String(DRINKS[i]["name"]), Color(0.95, 0.95, 0.95), 22, 0.0013)
		lbl.rotation.y = PI
		lbl.outline_size = 3
		var idx := i
		var c := HubClickable.make(vend_root, Vector3(0.26, 0.11, 0.06), Vector3(0.35, y, -0.4),
			"%s  -  %d Credits" % [String(DRINKS[i]["name"]), VEND_PRICE], func(_b: int, _p: Vector3) -> void: buy(idx))
		c.highlight = btn
		c.highlight_color = col.lightened(0.4)
		c.payload = btn
		vend_buttons.append(c)
	# Coin slot and the tray at the bottom.
	RobotBuilder.add_box(vend_root, Vector3(0.05, 0.1, 0.02), Vector3(0.36, 1.0, -0.385), Color(0.6, 0.6, 0.65))
	RobotBuilder.add_box(vend_root, Vector3(0.7, 0.3, 0.04), Vector3(-0.1, 0.38, -0.37), Color(0.02, 0.02, 0.03))
	RobotBuilder.add_box(vend_root, Vector3(0.74, 0.04, 0.2), Vector3(-0.1, 0.22, -0.47), Color(0.35, 0.35, 0.38))   # tray floor
	RobotBuilder.add_box(vend_root, Vector3(0.74, 0.1, 0.02), Vector3(-0.1, 0.27, -0.565), Color(0.3, 0.3, 0.33))    # tray lip
	RobotBuilder.add_box(vend_root, Vector3(0.74, 0.05, 0.2), Vector3(-0.1, 0.55, -0.47), case_c)                   # hood
	var pull := HubFX.text(vend_root, Vector3(-0.1, 0.55, -0.573), "PUSH", Color(0.8, 0.8, 0.8), 20, 0.0015)
	pull.rotation.y = PI
	crowd.add_obstacle(VEND_POS, 0.9)
	var it := HubInteractable.make("Use the vending machine", open_vending, 1.8)
	it.position = Vector3(0, 0, -1.0)
	vend_root.add_child(it)


static func shelf_y(row: int) -> float:
	return 1.6 - row * 0.33


static func can_x(slot: int) -> float:
	return -0.44 + slot * 0.18


func _make_can(parent: Node3D, pos: Vector3, col: Color) -> Node3D:
	var can := Node3D.new()
	can.position = pos
	parent.add_child(can)
	RobotBuilder.add_cylinder(can, 0.045, 0.13, Vector3.ZERO, Vector3.ZERO, col)
	RobotBuilder.add_cylinder(can, 0.046, 0.03, Vector3(0, 0.0, 0), Vector3.ZERO, Color(0.92, 0.92, 0.95))
	RobotBuilder.add_cylinder(can, 0.038, 0.012, Vector3(0, 0.068, 0), Vector3.ZERO, Color(0.75, 0.75, 0.8))
	return can


func _screen_idle() -> void:
	vend_screen.text = "%d CR\nPICK ONE" % VEND_PRICE
	vend_screen.modulate = Color(0.4, 1.0, 0.5)


func open_vending() -> void:
	if hub.is_focused():
		return
	mode = "vending"
	var o := vend_root.global_position
	hub.focus_view(self, Hub.view(o + Vector3(0.0, 1.3, -2.25), o + Vector3(0.0, 1.1, -0.4)), VEND_HINT, _on_exit, 0.0 if debug_fast else 0.9)
	_screen_idle()


## Buys drink i: charges 3 Credits and drops a can into the tray.
## Returns false if busy or you can't afford it.
func buy(i: int) -> bool:
	if vend_busy or i < 0 or i >= DRINKS.size():
		return false
	var btn := vend_buttons[i].payload as MeshInstance3D
	if btn:
		var bt := btn.create_tween()
		bt.tween_property(btn, "position:z", -0.372, 0.06)
		bt.tween_property(btn, "position:z", -0.385, 0.1)
	if not HubState.change("credits", -VEND_PRICE, "plaza_vending"):
		vend_screen.text = "NEED %d CR" % VEND_PRICE
		vend_screen.modulate = HubUI.BAD
		_screen_t = 1.6
		HubFX.float_text(vend_root, Vector3(0.36, 1.85, -0.45), "Not enough Credits", HubUI.BAD, 30, 0.15, 1.2)
		return false
	vend_busy = true
	vend_screen.text = "THANK\nYOU!"
	vend_screen.modulate = Color(1.0, 0.9, 0.3)
	var col: Color = DRINKS[i]["color"]
	var y := shelf_y(i)
	# The can that drops is one from the shelf; its slot restocks a bit later.
	var slot := cans_dropped % 4
	var row: Array = shelf_cans[i]
	for k in row.size():
		if (row[k] as Node3D).visible:
			slot = k
			break
	var shelf_can := row[slot] as Node3D
	shelf_can.visible = false
	get_tree().create_timer(12.0).timeout.connect(shelf_can.set.bind("visible", true))  # dies with the can
	var can := _make_can(vend_root, Vector3(can_x(slot), y, -0.47), col)
	var land := Vector3(-0.1 + randf_range(-0.18, 0.18), 0.3, -0.45)
	var done := func() -> void:
		can.position = land
		can.rotation = Vector3(0, 0, PI / 2)
		cans_dropped += 1
		tray_cans.append(can)
		vend_busy = false
		_screen_t = 1.2
		HubFX.float_text(vend_root, land + Vector3(0, 0.12, -0.05), "clunk", Color(0.9, 0.9, 0.95), 26, 0.12, 0.9)
		var c := HubClickable.make(can, Vector3(0.16, 0.12, 0.12), Vector3.ZERO, "Take the %s" % String(DRINKS[i]["name"]).to_lower(),
			func(_b: int, _p: Vector3) -> void: take_can(can, i))
		c.payload = i
		c.highlight = can.get_child(0) as MeshInstance3D
	if debug_fast:
		done.call()
		return true
	var tw := can.create_tween()
	tw.tween_property(can, "position:z", -0.53, 0.35).set_trans(Tween.TRANS_SINE)       # spiral pushes it out
	tw.tween_property(can, "rotation:x", 0.5, 0.12)                                    # tips over the edge
	tw.tween_property(can, "position", land + Vector3(0, 0.08, -0.04), 0.42).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tw.parallel().tween_property(can, "rotation", Vector3(-PI, 0.4, PI / 2), 0.42)
	tw.tween_property(can, "position", land + Vector3(0, 0.04, 0), 0.08).set_ease(Tween.EASE_OUT)
	tw.tween_property(can, "position", land, 0.08).set_ease(Tween.EASE_IN)
	tw.tween_callback(done)
	return true


## Takes a can from the tray and drinks it.
func take_can(can: Node3D, drink: int) -> void:
	if not tray_cans.has(can):
		return
	tray_cans.erase(can)
	for c in can.get_children():
		if c is HubClickable:
			(c as HubClickable).enabled = false
	HubState.bump_stat("vending_cans")
	hub.toast(String(DRINKS[drink]["quip"]))
	if debug_fast:
		can.queue_free()
		return
	var tw := can.create_tween().set_parallel(true)
	tw.tween_property(can, "position", can.position + Vector3(0, 0.7, -0.6), 0.45).set_trans(Tween.TRANS_SINE)
	tw.tween_property(can, "scale", Vector3.ONE * 0.2, 0.45)
	tw.chain().tween_callback(can.queue_free)


# =============================================================== benches
func _build_benches() -> void:
	for b in decor.benches:
		var bn := b["node"] as Node3D
		var it := HubInteractable.make("Sit on the bench", sit.bind(b), 1.7)
		it.position = Vector3(0, 0, -0.85)
		bn.add_child(it)


func is_sitting() -> bool:
	return mode == "sitting"


## Sits the pilot on a bench and starts the cinematic.
func sit(bench: Dictionary) -> void:
	if hub.is_focused():
		return
	mode = "sitting"
	sit_bench = bench
	var bn := bench["node"] as Node3D
	var fwd := -bn.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var pilot := hub.pilot
	var stand_pos := bn.global_position + fwd * 0.85
	pilot.global_position = Vector3(stand_pos.x, pilot.global_position.y, stand_pos.z)
	pilot.velocity = Vector3.ZERO
	# First a close shot of the pilot settling in, then the slow orbit.
	var seat := bn.global_position + Vector3(0, 0.9, 0)
	var right := fwd.cross(Vector3.UP)
	var close := Hub.view(seat + fwd * 3.2 + right * 1.6 + Vector3(0, 0.5, 0), seat + Vector3(0, -0.05, 0))
	hub.focus_view(self, close, SIT_HINT, _on_exit, 0.0 if debug_fast else 1.1)
	pilot.model_root.visible = true
	pilot.model_root.rotation.y = atan2(-fwd.x, -fwd.z)
	pilot.model_root.position = Vector3(-fwd.x * 0.82, -0.32, -fwd.z * 0.82)
	pilot.seat_style = &"bench"
	pilot.seat_target = 1.0
	var to := bn.global_position - PlazaDecor.STATUE_POS
	_orbit_angle = atan2(to.z, to.x)
	_orbit_t = 0.0
	_orbiting = false
	_stand_guard = 0.4
	HubState.bump_stat("plaza_bench_sits")


func orbit_xform(angle: float) -> Transform3D:
	var c := PlazaDecor.STATUE_POS + Vector3(0, 0, 2.0)
	var eye := c + Vector3(cos(angle) * ORBIT_RADIUS, ORBIT_HEIGHT + sin(angle * 2.0) * 0.8, sin(angle) * ORBIT_RADIUS)
	return Hub.view(eye, c + Vector3(0, 2.2, 0))


func stand() -> void:
	if mode != "sitting":
		return
	if hub.focus_owner == self:
		hub.end_focus()
	else:
		_on_exit()


func _restore_pilot_pose() -> void:
	var pilot := hub.pilot
	pilot.model_root.position = Vector3.ZERO
	pilot.seat_target = 0.0
	for k in ["leg_l", "leg_r", "arm_l", "arm_r", "torso"]:
		var p := pilot.model_parts.get(k) as Node3D
		if p:
			p.rotation = Vector3.ZERO


# ================================================================ common
## The statue's orbiting plinth lights would sweep through the plaque
## close-up; hide their glowing cubes (the light stays) while reading.
func _plinth_cubes(on: bool) -> void:
	if decor.plinth_lights == null:
		return
	for c in decor.plinth_lights.get_children():
		if c is MeshInstance3D:
			(c as MeshInstance3D).visible = on


func _on_exit() -> void:
	if mode == "plaque":
		_plinth_cubes(true)
	if mode == "sitting":
		_restore_pilot_pose()
		_orbiting = false
		sit_bench = {}
	elif mode == "vending":
		# Anything left in the tray goes in your pocket.
		for can in tray_cans.duplicate():
			take_can(can, 0)
		_screen_idle()
	mode = ""


func _unhandled_input(event: InputEvent) -> void:
	if hub == null or hub.focus_owner != self:
		return
	if event is InputEventKey and event.pressed and not event.is_echo():
		var k := (event as InputEventKey).physical_keycode
		if k == KEY_E and mode in ["plaque", "sitting"]:
			if mode == "sitting":
				stand()
			else:
				hub.end_focus()
			get_viewport().set_input_as_handled()
		elif mode == "vending" and k >= KEY_1 and k <= KEY_3:
			buy(int(k - KEY_1))
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _screen_t > 0.0:
		_screen_t -= delta
		if _screen_t <= 0.0 and not vend_busy:
			_screen_idle()
	if mode != "sitting":
		return
	_stand_guard -= delta
	if _stand_guard <= 0.0 and Input.get_vector("move_left", "move_right", "move_forward", "move_back").length() > 0.3:
		stand()
		return
	_orbit_t += delta
	if not _orbiting and _orbit_t > 3.0:
		_orbiting = true
		hub.move_focus(orbit_xform(_orbit_angle), 3.5, 55.0)
	elif _orbiting and _orbit_t > 6.6 and hub.focus_owner == self:
		_orbit_angle += delta * ORBIT_SPEED
		hub.focus_cam.global_transform = orbit_xform(_orbit_angle)


func _physics_process(_delta: float) -> void:
	if mode != "sitting":
		return
	var parts := hub.pilot.model_parts
	for k in ["leg_l", "leg_r"]:
		var p := parts.get(k) as Node3D
		if p:
			p.rotation = Vector3(1.15, 0, 0)
	var al := parts.get("arm_l") as Node3D
	var ar := parts.get("arm_r") as Node3D
	var t := Time.get_ticks_msec() * 0.001
	if al:
		al.rotation = Vector3(0.55, 0, -0.08)
	if ar:
		ar.rotation = Vector3(0.55 + sin(t * 0.7) * 0.03, 0, 0.08)
	var torso := parts.get("torso") as Node3D
	if torso:
		torso.rotation.x = 0.06 + sin(t * 1.1) * 0.015
