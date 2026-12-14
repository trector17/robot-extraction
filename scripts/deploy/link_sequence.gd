class_name LinkSequence
extends Node3D
## C60 (H4): the link is physical. Three short, skippable beats:
##   drop_in    a heavy-lift drone lowers your bot on a cable into the drop
##              zone, the clamps let go, it lands in a dust burst and the HUD
##              boots as the drone climbs away.
##   hoist_out  on extract the drone drops onto the pad, clamps the bot and
##              hauls it into the sky. The C27 debrief opens when it is gone.
##   wake       back in the mech bay the pilot wakes in the pod chair (lids
##              open, a blink, LINK CLOSED) while the haul cart rolls into
##              the bay beside the turntable.
## Any key, click or pad button skips a beat. Timings: data/link_sequence.json.
##
## Tests stay instant: a beat only plays when `enabled` (set by main.gd, so
## only in the real game) and the display is not headless, or when `force`
## is set (tests/c60_* drive the beats directly).
##
## DeployWorld hooks (marked "# C60"): drop_in(world) at the end of _ready,
## hoist_out(world) in end_run instead of the beam flash, note_run_end(...).
## Garage hook: wake_in_garage(garage) at the end of _ready.

signal finished

const DATA_PATH := "res://data/link_sequence.json"
const CABLE := 4.2          # metres from the cradle up to the drone's belly
const PAINT := Color(0.86, 0.62, 0.12)
const DARK := Color(0.13, 0.14, 0.16)
const STEEL := Color(0.46, 0.48, 0.52)
const THRUST := Color(1.0, 0.55, 0.2)

static var enabled: bool = false       # main.gd: the real game plays the beats
static var force: bool = false         # tests / shots: play even headless
static var pending_wake: Dictionary = {}  # set by the yard at run end, used by the mech bay
static var _cfg: Dictionary = {}

var kind: String = ""
var world: Node = null
var player: Node3D = null
var t: float = 0.0
var done: bool = false
var handed_back: bool = false   # drop_in: control returned to the pilot
var rig: Node3D = null
var cam: Camera3D = null
var clamps: Array[Node3D] = []
var cable: MeshInstance3D = null
var cart: Node3D = null
var overlay: Control = null
var _lids: Array[ColorRect] = []
var _title: Label = null
var _sub: Label = null
var _start: Vector3
var _height_robot: float = 2.4
var _back: Vector3 = Vector3(0, 0, 1)
var _wake: Dictionary = {}


# ------------------------------------------------------------------ config
static func cfg(section: String) -> Dictionary:
	if _cfg.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
		_cfg = d if d is Dictionary else {"_": {}}
	var s: Variant = _cfg.get(section, {})
	return s if s is Dictionary else {}


static func num(section: String, key: String, fallback: float) -> float:
	return float(cfg(section).get(key, fallback))


static func active(section: String = "") -> bool:
	if section != "" and not bool(cfg(section).get("enabled", true)):
		return false
	return force or (enabled and DisplayServer.get_name() != "headless")


func total() -> float:
	match kind:
		"drop":
			return num("drop_in", "descend", 1.9) + num("drop_in", "release", 0.35) + num("drop_in", "climb", 1.5)
		"hoist":
			return num("hoist", "descend", 0.6) + num("hoist", "clamp", 0.25) + num("hoist", "lift", 1.3)
		_:
			return maxf(num("wake", "seconds", 2.6), num("wake", "cart_roll", 1.8) + 0.6)


# ----------------------------------------------------------------- drop in
## Starts the drop-in over a freshly built DeployWorld. Returns null (and
## changes nothing) when the beat is off: headless, tests, or disabled.
static func drop_in(w: Node) -> LinkSequence:
	var p: Node3D = w.get("player")
	if p == null or not active("drop_in"):
		return null
	var s := LinkSequence.new()
	s.name = "LinkDropIn"
	s.kind = "drop"
	s.world = w
	s.player = p
	w.add_child(s)
	s._begin_drop()
	return s


func _begin_drop() -> void:
	_start = player.global_position
	_height_robot = robot_height(player)
	_back = Vector3(0, 0, 1).rotated(Vector3.UP, player.rotation.y)
	player.process_mode = Node.PROCESS_MODE_DISABLED   # no gravity, no input while it hangs
	player.set("controls_enabled", false)
	_set_hud(false)
	rig = build_rig(self)
	_set_clamps(1.0)
	cam = Camera3D.new()
	cam.name = "DropCam"
	cam.fov = 62.0
	add_child(cam)
	cam.top_level = true
	cam.global_position = _start + _back * 9.5 + _back.cross(Vector3.UP) * -5.0 + Vector3(0, 2.0, 0)
	cam.current = true
	_tick_drop()


func _tick_drop() -> void:
	var d1 := num("drop_in", "descend", 1.9)
	var d2 := num("drop_in", "release", 0.35)
	var hang := _height_robot + 0.15
	var feet_y := _start.y
	var cradle_y := 0.0
	if t < d1:
		var k := 1.0 - pow(1.0 - t / d1, 3.0)   # ease out: fast from the sky, slow to the ground
		feet_y = _start.y + lerpf(num("drop_in", "height", 24.0), 0.6, k)
		cradle_y = feet_y + hang
		rig.rotation.z = sin(t * 3.1) * 0.05 * (1.0 - k)
	elif t < d1 + d2:
		var k := (t - d1) / d2
		feet_y = _start.y + 0.6 * (1.0 - k * k)    # let go: it falls the last bit
		cradle_y = _start.y + 0.6 + hang
		_set_clamps(1.0 - minf(1.0, k * 3.0))
	else:
		var k := clampf((t - d1 - d2) / num("drop_in", "climb", 1.5), 0.0, 1.0)
		cradle_y = _start.y + 0.6 + hang + k * k * 40.0
		rig.global_position = Vector3(_start.x - _back.x * k * k * 30.0, cradle_y, _start.z - _back.z * k * k * 30.0)
		rig.rotation.z = -k * 0.25
		_set_clamps(0.0)
		if not handed_back:
			_land()
	if t < d1 + d2:
		rig.global_position = Vector3(_start.x, cradle_y, _start.z)
		player.global_position = Vector3(_start.x, feet_y, _start.z)
	if cam and cam.current:
		cam.look_at(player.global_position + Vector3(0, _height_robot * 0.55, 0) + (rig.global_position - player.global_position) * 0.25, Vector3.UP)


## Feet on the ground: dust, thud, and the pilot has the bot.
func _land() -> void:
	handed_back = true
	player.global_position = _start
	VfxKit.puffs(world, _start + Vector3(0, 0.2, 0), 22, 1.6, VfxKit.dust_ramp(Color(0.55, 0.5, 0.42)), 7.0, 1.6, 0.3)
	_sound("step_quad", -2.0, 0.6)
	_sound("gate_unseal", -8.0)
	player.process_mode = Node.PROCESS_MODE_INHERIT
	player.set("velocity", Vector3.ZERO)
	player.set("controls_enabled", true)
	player.set("hold_fire_until_release", true)   # a fire press that skipped the drop must not shoot
	var pc: Variant = player.get("camera")
	if pc is Camera3D:
		(pc as Camera3D).current = true
	if cam:
		cam.queue_free()
		cam = null
	_set_hud(true)


# --------------------------------------------------------------- hoist out
## Extract: the lift takes the bot. Returns null when the beat is off (the
## caller falls back to the old beam flash). Emits finished when it is gone.
static func hoist_out(w: Node) -> LinkSequence:
	var p: Node3D = w.get("player")
	if p == null or not active("hoist"):
		return null
	var s := LinkSequence.new()
	s.name = "LinkHoist"
	s.kind = "hoist"
	s.world = w
	s.player = p
	w.add_child(s)
	s._begin_hoist()
	return s


func _begin_hoist() -> void:
	_start = player.global_position
	_height_robot = robot_height(player)
	if player.has_method("link_out"):
		player.call("link_out")
	player.process_mode = Node.PROCESS_MODE_DISABLED
	_set_hud(false)   # a clean shot of the lift; the debrief follows
	VfxKit.flash_quad(world, _start + Vector3(0, 1.5, 0), Color(0.4, 1.0, 0.6), 5.0, 0.5)
	rig = build_rig(self)
	_set_clamps(1.0)
	var pc: Variant = player.get("camera")
	var fwd := Vector3(0, 0, -1)
	if pc is Camera3D:
		fwd = -(pc as Camera3D).global_transform.basis.z
	fwd.y = 0.0
	_back = -fwd.normalized() if fwd.length() > 0.01 else Vector3(0, 0, 1)
	cam = Camera3D.new()
	cam.name = "HoistCam"
	cam.fov = 64.0
	add_child(cam)
	cam.top_level = true
	cam.global_position = _start + _back * 12.0 + _back.cross(Vector3.UP) * 4.0 + Vector3(0, 3.2, 0)
	cam.current = true
	_tick_hoist()


func _tick_hoist() -> void:
	var d1 := num("hoist", "descend", 0.6)
	var d2 := num("hoist", "clamp", 0.25)
	var d3 := num("hoist", "lift", 1.3)
	var grip_y := _start.y + _height_robot + 0.15
	var y := grip_y
	if t < d1:
		var k := t / d1
		y = grip_y + num("hoist", "height", 34.0) * pow(1.0 - k, 2.0)
	elif t < d1 + d2:
		_set_clamps(1.0 - (t - d1) / d2)
		if not handed_back:
			handed_back = true
			_sound("gate_seal", -4.0)
	else:
		_set_clamps(0.0)
		var k := clampf((t - d1 - d2) / d3, 0.0, 1.0)
		y = grip_y + num("hoist", "height", 34.0) * k * k
		rig.rotation.z = sin(k * 5.0) * 0.04
		player.global_position = Vector3(_start.x, y - _height_robot - 0.15, _start.z)
	rig.global_position = Vector3(_start.x, y, _start.z)
	if cam:
		cam.look_at(player.global_position + Vector3(0, _height_robot * 0.6, 0), Vector3.UP)


# -------------------------------------------------------------------- wake
## Remembers the run's end for the mech bay wake-up (not after a quit).
static func note_run_end(extracted: bool, haul: Array, scrap: int, crate: String) -> void:
	var tiers: Array = []
	for part in haul:
		var id := String(part.get("id", "")) if part is Dictionary else String(part)
		tiers.append([id, int(PartDB.get_part(id).get("tier", 1))])
	pending_wake = {"extracted": extracted, "parts": tiers, "scrap": scrap, "crate": crate}


## The pilot wakes in the pod chair; the haul cart rolls into the bay.
## Consumes pending_wake either way.
static func wake_in_garage(g: Node) -> LinkSequence:
	var info := pending_wake
	pending_wake = {}
	if info.is_empty() or not active("wake"):
		return null
	var s := LinkSequence.new()
	s.name = "LinkWake"
	s.kind = "wake"
	s.world = g
	s._wake = info
	g.add_child(s)
	s._begin_wake(g)
	return s


func _begin_wake(g: Node) -> void:
	var ok := bool(_wake.get("extracted", false))
	var layer := CanvasLayer.new()
	layer.layer = 40
	add_child(layer)
	overlay = Control.new()
	overlay.name = "WakeOverlay"
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(overlay)
	var vig := ColorRect.new()
	vig.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = "shader_type canvas_item;\nuniform float fade = 1.0;\nuniform vec4 tint : source_color = vec4(0.0);\n" \
		+ "void fragment() {\n\tvec2 d = UV - 0.5;\n\tfloat v = smoothstep(0.25, 0.75, length(d * vec2(1.4, 1.0)));\n" \
		+ "\tfloat n = fract(sin(dot(floor(UV * vec2(320.0, 180.0)) + TIME * 37.0, vec2(12.9898, 78.233))) * 43758.5453);\n" \
		+ "\tCOLOR = vec4(mix(vec3(0.0), tint.rgb, 0.35) + n * 0.08, (v * 0.85 + n * 0.12) * fade);\n}\n"
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("tint", Color(0.1, 0.45, 0.3) if ok else Color(0.5, 0.05, 0.05))
	vig.material = m
	vig.name = "Vignette"
	overlay.add_child(vig)
	for top in [true, false]:
		var lid := ColorRect.new()
		lid.color = Color(0.01, 0.01, 0.012)
		lid.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lid.anchor_right = 1.0
		lid.anchor_top = 0.0 if top else 0.5
		lid.anchor_bottom = 0.5 if top else 1.0
		overlay.add_child(lid)
		_lids.append(lid)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(box)
	_title = _label("LINK CLOSED" if ok else "LINK SEVERED", 40, Color(0.55, 1.0, 0.75) if ok else Color(1.0, 0.4, 0.35))
	box.add_child(_title)
	_sub = _label(wake_line(_wake), 18, Color(0.85, 0.88, 0.92))
	box.add_child(_sub)
	var hint := _label("Any key to skip", 13, Color(0.6, 0.62, 0.66))
	box.add_child(hint)
	# The haul cart rolls into the bay beside the turntable.
	var bay: Variant = g.get("bay")
	if ok and bay is SubViewportContainer and (bay as SubViewportContainer).get_child_count() > 0:
		var vp := (bay as SubViewportContainer).get_child(0)
		if vp.get_child_count() > 0 and vp.get_child(0) is Node3D:
			cart = build_haul_cart(vp.get_child(0) as Node3D, _wake.get("parts", []), String(_wake.get("crate", "")), int(_wake.get("scrap", 0)))
	_tick_wake()


static func wake_line(info: Dictionary) -> String:
	var n := (info.get("parts", []) as Array).size()
	if not bool(info.get("extracted", false)):
		return "Headset off. The bay crew recovers the frame."
	var bits: Array[String] = ["%d part%s" % [n, "" if n == 1 else "s"], "%d Scrap" % int(info.get("scrap", 0))]
	if String(info.get("crate", "")) != "":
		bits.append(String(info["crate"]))
	return "Headset off. Haul cart inbound: " + ", ".join(bits)


func _label(text: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Lids: shut, open halfway, blink, open. The text fades in, then the whole
## overlay fades out at the end.
func _tick_wake() -> void:
	var dur := num("wake", "seconds", 2.6)
	var o := 0.0   # 0 = shut, 1 = open
	if t < 0.35:
		o = 0.0
	elif t < 0.9:
		o = smoothstep(0.35, 0.9, t) * 0.55
	elif t < 1.15:
		o = 0.55 * (1.0 - smoothstep(0.9, 1.15, t))
	else:
		o = smoothstep(1.15, 1.75, t)
	for i in _lids.size():
		var lid := _lids[i]
		var top := i == 0
		lid.anchor_top = (0.0 if top else 0.5 + 0.5 * o)
		lid.anchor_bottom = (0.5 - 0.5 * o if top else 1.0)
		lid.offset_top = 0
		lid.offset_bottom = 0
	var fade := 1.0 - smoothstep(dur - 0.5, dur, t)
	if overlay:
		overlay.modulate.a = fade
		var vig := overlay.get_node_or_null("Vignette") as ColorRect
		if vig:
			(vig.material as ShaderMaterial).set_shader_parameter("fade", 1.0 - smoothstep(1.2, dur, t) * 0.6)
	if _title:
		_title.modulate.a = smoothstep(0.5, 1.0, t)
		_sub.modulate.a = smoothstep(1.2, 1.6, t)
	if cart:
		var k := clampf((t - 0.6) / num("wake", "cart_roll", 1.8), 0.0, 1.0)
		var e := 1.0 - pow(1.0 - k, 3.0)
		var to: Vector3 = cart.get_meta("park")
		cart.position = to + Vector3(7.0 * (1.0 - e), 0, 0)
		for wh in cart.get_meta("wheels", []):
			(wh as Node3D).rotation.z = -cart.position.x / 0.16


# ------------------------------------------------------------------ common
func _process(delta: float) -> void:
	if done:
		return
	t += delta
	match kind:
		"drop": _tick_drop()
		"hoist": _tick_hoist()
		"wake": _tick_wake()
	if t >= total():
		finish()


func _input(event: InputEvent) -> void:
	if done or (kind == "drop" and handed_back):
		return
	var pressed: bool = (event is InputEventKey and event.pressed and not event.echo) \
		or (event is InputEventMouseButton and event.pressed) \
		or (event is InputEventJoypadButton and event.pressed)
	if not pressed:
		return
	get_viewport().set_input_as_handled()   # a skip never fires, pauses or clicks the UI
	skip()


## Jumps to the end state (a key press, or tests).
func skip() -> void:
	if done:
		return
	t = total()
	finish()


func finish() -> void:
	if done:
		return
	done = true
	match kind:
		"drop":
			if not handed_back:
				_land()
		"hoist":
			if is_instance_valid(player):
				player.visible = false
		"wake":
			if cart:
				cart.position = cart.get_meta("park")
	finished.emit()
	if kind == "wake" and cart:
		# the cart stays parked in the bay; only the overlay goes
		cart = null
	queue_free()


func _set_hud(on: bool) -> void:
	var hud: Variant = world.get("hud")
	if hud is CanvasItem or hud is CanvasLayer:
		hud.set("visible", on)
		if on and hud.get("boot_t") != null:
			hud.set("boot_t", Hud.BOOT_TIME)   # the HUD boots as the link settles
	var mm: Variant = world.get("minimap")
	if mm is CanvasItem:
		(mm as CanvasItem).visible = on


func _set_clamps(open: float) -> void:
	for i in clamps.size():
		clamps[i].rotation.z = (1.0 if i == 0 else -1.0) * lerpf(0.0, 0.75, open)


func _sound(sound: String, db: float, pitch: float = 1.0) -> void:
	var sk := get_node_or_null("/root/SoundKit")
	if sk:
		sk.call("play", sound, "SFX", db, pitch)


## Height of a robot's visual model above its feet.
static func robot_height(r: Node3D) -> float:
	var top := 0.0
	var vis: Variant = r.get("visual_root")
	var root: Node3D = vis if vis is Node3D else r
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null or not m.visible:
			continue
		var ab := (r.global_transform.affine_inverse() * m.global_transform) * m.get_aabb()
		top = maxf(top, ab.end.y)
	return clampf(top, 1.2, 5.0) if top > 0.0 else 2.4


# ------------------------------------------------------------------ models
## The heavy-lift drone: a painted airframe with four ducted thrusters, a
## winch, a cable down to a yoke with two clamp arms, a LIFT plate and a
## downlight. Its origin is the yoke (where the bot hangs from).
func build_rig(parent: Node3D) -> Node3D:
	var r := Node3D.new()
	r.name = "LiftRig"
	parent.add_child(r)
	r.top_level = true
	var paint := RobotBuilder.make_mat(PAINT, false, 2.0, "paint")
	var dark := RobotBuilder.make_mat(DARK, false, 2.0, "rubber")
	var steel := RobotBuilder.metal_mat(STEEL)
	var glow := RobotBuilder.make_mat(THRUST, true, 3.0)
	var frame := Node3D.new()
	frame.position = Vector3(0, CABLE, 0)
	r.add_child(frame)
	_box(frame, Vector3(3.2, 0.8, 2.0), Vector3(0, 0.5, 0), paint)
	_box(frame, Vector3(2.6, 0.35, 1.6), Vector3(0, 0.02, 0), dark)
	_box(frame, Vector3(1.4, 0.4, 1.0), Vector3(0, 1.08, -0.1), steel)
	# hazard chevrons on the nose and tail
	for side in [-1.0, 1.0]:
		for i in 5:
			_box(frame, Vector3(0.22, 0.5, 0.04), Vector3(-0.9 + i * 0.45, 0.5, side * 1.02), dark if i % 2 == 0 else paint, Vector3(0, 0, 0.5))
	# four thrusters on struts
	for cx in [-2.0, 2.0]:
		for cz in [-1.3, 1.3]:
			var a := Vector3(cx * 0.55, 0.5, cz * 0.6)
			var b := Vector3(cx, 0.55, cz)
			RobotBuilder.add_strut(frame, a, b, 0.14, STEEL)
			var duct := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.62
			cm.bottom_radius = 0.52
			cm.height = 0.5
			cm.radial_segments = 18
			duct.mesh = cm
			duct.material_override = dark
			duct.position = b
			frame.add_child(duct)
			var ring := MeshInstance3D.new()
			var rm := CylinderMesh.new()
			rm.top_radius = 0.46
			rm.bottom_radius = 0.46
			rm.height = 0.05
			ring.mesh = rm
			ring.material_override = glow
			ring.position = b + Vector3(0, -0.26, 0)
			frame.add_child(ring)
			var flame := VfxKit.flash_quad(frame, Vector3.ZERO, THRUST, 1.2, 99.0)
			if flame:
				flame.position = b + Vector3(0, -0.6, 0)
	# winch drum and cable
	RobotBuilder.add_rod(frame, 0.22, 1.2, Vector3(0, -0.25, 0), Vector3(0, 0, PI / 2), STEEL)
	cable = MeshInstance3D.new()
	var cbl := CylinderMesh.new()
	cbl.top_radius = 0.045
	cbl.bottom_radius = 0.045
	cbl.height = CABLE - 0.2
	cable.mesh = cbl
	cable.material_override = steel
	cable.position = Vector3(0, CABLE * 0.5, 0)
	r.add_child(cable)
	# yoke with two clamp arms
	_box(r, Vector3(2.0, 0.22, 0.5), Vector3(0, 0.1, 0), paint)
	_box(r, Vector3(0.4, 0.35, 0.4), Vector3(0, 0.35, 0), steel)
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var pv := Node3D.new()
		pv.position = Vector3(side * 0.95, 0.05, 0)
		r.add_child(pv)
		_box(pv, Vector3(0.18, 1.1, 0.42), Vector3(0, -0.55, 0), steel)
		_box(pv, Vector3(0.36, 0.14, 0.42), Vector3(-side * 0.12, -1.1, 0), dark)
		clamps.append(pv)
	# LIFT plate (SignKit) on the airframe side, and a downlight
	var plate := _box(frame, Vector3(1.3, 0.42, 0.05), Vector3(0, 0.55, 1.03), dark)
	SignKit.on_board(frame, plate.transform, Vector2(1.3, 0.42), 0.05, "LIFT 07", {"color": Color(1.0, 0.85, 0.4), "font_size": 64})
	var sign_back := _box(frame, Vector3(1.3, 0.42, 0.05), Vector3(0, 0.55, -1.03), dark)
	sign_back.rotation.y = PI
	SignKit.on_board(frame, sign_back.transform, Vector2(1.3, 0.42), 0.05, "LIFT 07", {"color": Color(1.0, 0.85, 0.4), "font_size": 64})
	var lamp := SpotLight3D.new()
	lamp.rotation.x = -PI / 2
	lamp.spot_range = 40.0
	lamp.spot_angle = 30.0
	lamp.light_energy = 3.0
	lamp.light_color = Color(1.0, 0.9, 0.7)
	lamp.position = Vector3(0, -0.1, 0)
	frame.add_child(lamp)
	return r


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = MeshKit.bevel_box(size, minf(minf(minf(size.x, size.y), size.z) * 0.12, 0.04))
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


## The haul cart for the mech bay: a flatbed on four wheels with a push bar.
## One parts crate per hauled part (up to 6), each dressed for its rarity by
## TierStyle, a Scrap sack when Scrap came home, and the carried locked
## crate on top. Parks beside the turntable (meta "park").
static func build_haul_cart(parent: Node3D, parts: Array, crate: String, scrap: int) -> Node3D:
	var c := Node3D.new()
	c.name = "HaulCart"
	parent.add_child(c)
	var park := Vector3(2.7, 0, -1.9)
	c.set_meta("park", park)
	c.position = park + Vector3(7, 0, 0)
	c.rotation.y = -0.15
	var paint := RobotBuilder.make_mat(Color(0.2, 0.36, 0.3), false, 2.0, "paint")
	var steel := RobotBuilder.metal_mat(STEEL)
	var rubber := RobotBuilder.make_mat(Color(0.06, 0.06, 0.07), false, 2.0, "rubber")
	var bed := MeshInstance3D.new()
	bed.mesh = MeshKit.bevel_box(Vector3(1.9, 0.12, 1.1), 0.03)
	bed.material_override = paint
	bed.position = Vector3(0, 0.36, 0)
	c.add_child(bed)
	var rail := MeshInstance3D.new()
	rail.mesh = MeshKit.bevel_box(Vector3(1.9, 0.08, 0.06), 0.02)
	rail.material_override = steel
	rail.position = Vector3(0, 0.46, 0.55)
	c.add_child(rail)
	var wheels: Array = []
	for wx in [-0.75, 0.75]:
		for wz in [-0.5, 0.5]:
			var wh := RobotBuilder.add_cylinder(c, 0.16, 0.1, Vector3(wx, 0.16, wz), Vector3(PI / 2, 0, 0), Color(0.06, 0.06, 0.07))
			wh.material_override = rubber
			RobotBuilder.add_rod(wh, 0.06, 0.12, Vector3.ZERO, Vector3.ZERO, STEEL)
			wheels.append(wh)
	c.set_meta("wheels", wheels)
	for side in [-1.0, 1.0]:
		RobotBuilder.add_strut(c, Vector3(0.95, 0.42, side * 0.45), Vector3(1.15, 1.15, side * 0.45), 0.05, STEEL)
	RobotBuilder.add_rod(c, 0.04, 0.95, Vector3(1.15, 1.15, 0), Vector3(PI / 2, 0, 0), STEEL)
	var n := mini(parts.size(), 6)
	for i in n:
		var entry: Variant = parts[i]
		var id := String(entry[0]) if entry is Array else String(entry)
		var tier := int(entry[1]) if entry is Array else 1
		var holder := Node3D.new()
		holder.position = Vector3(-0.6 + (i % 3) * 0.6, 0.42 + 0.22 + (i / 3) * 0.44, -0.22 + (i / 3) * 0.1 + (i % 2) * 0.2)
		holder.rotation.y = (i * 0.37) - 0.5
		c.add_child(holder)
		var box := RobotBuilder.add_box(holder, Vector3(0.48, 0.42, 0.42), Vector3.ZERO, Color(0.3, 0.27, 0.22))
		RobotBuilder.add_glow(holder, Vector3(0.5, 0.05, 0.44), Vector3(0, 0.08, 0), TierStyle.seam_color(tier), 2.5)
		box.set_meta("part_id", id)
		TierStyle.apply(holder, tier, id, true, tier >= 3)
	if scrap > 0:
		var sack := RobotBuilder.add_sphere(c, 0.26, Vector3(0.55, 0.62, 0.3), Color(0.38, 0.33, 0.24))
		sack.scale = Vector3(1.2, 0.8, 1.0)
	if crate != "":
		var lc := RobotBuilder.add_box(c, Vector3(0.8, 0.5, 0.55), Vector3(0.0, 0.42 + 0.25 + (0.44 if n > 3 else 0.0) + (0.44 if n > 0 else 0.0), 0.05), Color(0.32, 0.34, 0.3))
		RobotBuilder.add_glow(lc, Vector3(0.12, 0.12, 0.04), Vector3(0, 0.05, 0.29), Color(1.0, 0.45, 0.2), 3.0)
		lc.name = "HaulCrate"
	return c
