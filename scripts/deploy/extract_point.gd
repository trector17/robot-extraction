class_name ExtractPoint
extends Node3D
## One extraction beacon. Two modes (set in data/maps.json):
##   fixed   - always open (Outer Yard). Hold on the pad to extract.
##   call_in - starts closed (Red Yard). Standing on the pad calls it in:
##             a flare goes up that everyone can see, it opens after
##             call_seconds, stays open for open_seconds, then closes.
## Raid clock (RaidClock): an Outer Yard beacon can be scheduled to close
## (closes_in counts down, the beacon flickers amber) and then goes dark
## for the rest of the raid (state "closed").
## The yard decides who is standing on it and runs the hold timer.
## C47 (real exit choice): an Outer Yard beacon can have a `kind` that keeps
## it "locked" until a condition is met (ExitPlan handles the player side):
##   hack  - hold Interact at its terminal for hack_seconds (raises alert)
##   toll  - press Interact to pay toll_credits (or toll_scrap) at the meter
##   crate - opens only while you carry a locked crate onto the pad

signal called(point: ExtractPoint, caller: Robot)
signal opened(point: ExtractPoint)
signal closed(point: ExtractPoint)

const COL_OPEN := Color(0.2, 1.0, 0.4)
const COL_CALLING := Color(1.0, 0.65, 0.1)
const COL_IDLE := Color(0.55, 0.2, 0.18)
const COL_CLOSING := Color(1.0, 0.8, 0.15)
const COL_CLOSED := Color(0.28, 0.28, 0.3)
## C47: locked special exits glow in their kind's colour.
const KIND_COL := {"hack": Color(0.3, 0.75, 1.0), "toll": Color(1.0, 0.82, 0.25), "crate": Color(0.85, 0.45, 1.0)}

var id: String = ""
var display_name: String = "Extract"
var zone: String = "outer"
var mode: String = "fixed"
var call_seconds: float = 60.0
var open_seconds: float = 30.0
var radius: float = 4.0
var state: String = "open"       # idle | calling | open | closed | locked (C47 special exits)
var kind: String = ""            # C47: "" (plain) | hack | toll | crate
var hack_seconds: float = 8.0    # C47 hack exit: hold time at the terminal
var hack_progress: float = 0.0
var hack_tick_msec: int = -100000  # last time a hack tick ran (the HUD chip shows only while it is recent)
var toll_credits: int = 0        # C47 toll exit: price in Credits ...
var toll_scrap: int = 0          # ... or in Scrap
var interact_armed: bool = false # C47: a hold only counts after a fresh press on the pad
var raid_clock: RaidClock = null  # set on Red Yard lifts: refuses calls that can't arrive before 0:00
var closes_in: float = -1.0      # raid clock: seconds until this beacon goes dark (-1 = not scheduled soon)
var timer: float = 0.0
var caller: Robot = null

var _pad_mat: StandardMaterial3D
var _beam: MeshInstance3D
var _beam_mat: StandardMaterial3D
var _light: OmniLight3D
var _label: Label3D
## C28: hold-progress ring on the pad (0 = hidden). Set by ExtractFeedback.
var hold_progress: float = 0.0
var _ring: MeshInstance3D
var _ring_mesh: ImmediateMesh
var _ring_mat: StandardMaterial3D
var _ring_shown: float = -1.0
var _ring_col: Color = Color.WHITE


func setup(cfg: Dictionary, p_radius: float) -> void:
	id = String(cfg.get("id", "extract"))
	display_name = String(cfg.get("name", id))
	zone = String(cfg.get("zone", "outer"))
	mode = String(cfg.get("mode", "fixed"))
	call_seconds = float(cfg.get("call_seconds", 60))
	open_seconds = float(cfg.get("open_seconds", 30))
	radius = p_radius
	state = "open" if mode == "fixed" else "idle"
	position = MapDB.v3(cfg["pos"])
	kind = String(cfg.get("kind", "")) if mode == "fixed" else ""
	if kind != "":
		hack_seconds = float(cfg.get("hack_seconds", 8))
		toll_credits = int(cfg.get("toll_credits", 120))
		toll_scrap = int(cfg.get("toll_scrap", 30))
		state = "locked"
		_build_kind_prop()


func _ready() -> void:
	add_to_group("extracts")
	var pad := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = 0.1
	pad.mesh = cm
	_pad_mat = RobotBuilder.make_mat(COL_OPEN, true, 1.0)
	# Status lamps ring a physical lift deck. Keep the progress arc clear.
	pad.material_override = BayKit.diamond_plate()
	var trim := BayKit.painted(Color("23282c"))
	for i in 24:
		var a := TAU * i / 24
		var axis := Vector3(sin(a), 0, cos(a))
		var rot := Vector3(0, a, 0)
		var at := axis * radius * 0.936
		BayKit.bb(self, Vector3(radius * 0.23, 0.085, radius * 0.11), at + Vector3.UP * 0.105, trim, rot)
		BayKit.bx(self, Vector3(radius * 0.18, 0.03, radius * 0.048), at + Vector3.UP * 0.15, _pad_mat, rot)
	BayKit.mi(self, BayKit.torus(radius * 0.47, radius * 0.503), Vector3.UP * 0.11, _pad_mat)
	for i in 3:
		for side in [-1, 1]:
			BayKit.bx(self, Vector3(0.95, 0.015, 0.14), Vector3(side * 0.4, 0.12, i * 0.5 - 0.6), _pad_mat, Vector3(0, -side * 0.48, 0))
	pad.position = Vector3(0, 0.05, 0)
	add_child(pad)

	_beam = MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.13
	bm.bottom_radius = 0.31
	bm.height = 60
	_beam.mesh = bm
	_beam_mat = RobotBuilder.make_mat(Color(COL_OPEN, 0.35), true, 2.5)
	_beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam.material_override = _beam_mat
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam.position = Vector3(0, 30, 0)
	add_child(_beam)

	_light = OmniLight3D.new()
	_light.omni_range = 10
	_light.light_energy = 2.0
	_light.position = Vector3(0, 2, 0)
	add_child(_light)

	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 72
	_label.pixel_size = 0.02
	_label.outline_size = 12
	_label.position = Vector3(0, 6, 0)
	add_child(_label)
	RaidLabel.attach(_label, 3.2)  # a landmark sign: big from afar, small up close
	_build_hold_ring()
	_refresh()


## C28: a steel track ring on the pad edge with a glowing arc that fills
## while the player holds the extract (red when the hold is broken).
func _build_hold_ring() -> void:
	var track := MeshInstance3D.new()
	track.name = "HoldTrack"
	var tm := TorusMesh.new()
	tm.inner_radius = radius * 0.80
	tm.outer_radius = radius * 0.96
	tm.rings = 48
	track.mesh = tm
	track.scale = Vector3(1, 0.25, 1)
	track.position = Vector3(0, 0.12, 0)
	track.material_override = RobotBuilder.metal_mat(Color(0.2, 0.22, 0.24))
	track.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(track)
	_ring_mesh = ImmediateMesh.new()
	_ring = MeshInstance3D.new()
	_ring.name = "HoldRing"
	_ring.mesh = _ring_mesh
	_ring_mat = RobotBuilder.make_mat(Color(0.85, 1.0, 0.9), true, 3.0)
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ring.material_override = _ring_mat
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.position = Vector3(0, 0.2, 0)
	_ring.visible = false
	add_child(_ring)


## C28: fill the pad ring to `frac` (0..1) in `col`; 0 hides it.
func set_hold(frac: float, col: Color = Color(0.85, 1.0, 0.9)) -> void:
	hold_progress = clampf(frac, 0.0, 1.0)
	if _ring == null:
		return
	if col != _ring_col:
		_ring_col = col
		_ring_mat.albedo_color = col
		_ring_mat.emission = col
	if absf(hold_progress - _ring_shown) < 0.004:
		return
	_ring_shown = hold_progress
	_ring.visible = hold_progress > 0.0
	_ring_mesh.clear_surfaces()
	if hold_progress <= 0.0:
		return
	var segs := maxi(2, ceili(64.0 * hold_progress))
	var r0 := radius * 0.78
	var r1 := radius * 0.98
	_ring_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in segs + 1:
		# Starts at the far side (-Z) and runs clockwise seen from above.
		var a := -PI * 0.5 + TAU * hold_progress * float(i) / float(segs)
		var d := Vector3(cos(a), 0, sin(a))
		_ring_mesh.surface_set_normal(Vector3.UP)
		_ring_mesh.surface_add_vertex(d * r0)
		_ring_mesh.surface_set_normal(Vector3.UP)
		_ring_mesh.surface_add_vertex(d * r1)
	_ring_mesh.surface_end()


func is_open() -> bool:
	return state == "open"


## Called by the yard when a robot is on a closed call-in pad.
func call_in(by: Robot) -> void:
	if mode != "call_in" or state != "idle":
		return
	if too_late():
		return
	state = "calling"
	timer = call_seconds
	caller = by
	called.emit(self, by)
	_refresh()


## Raid clock: warn that this beacon closes in `seconds` (-1 clears it).
func set_closing(seconds: float) -> void:
	if state == "closed":
		return
	var was := closes_in
	closes_in = seconds
	if (was < 0.0) != (seconds < 0.0):
		_refresh()


## Raid clock: the beacon goes dark for the rest of the raid.
func close_for_good() -> void:
	if state == "closed":
		return
	state = "closed"
	closes_in = -1.0
	caller = null
	closed.emit(self)
	_refresh()


## Raid clock: a lift called now would not arrive (and be held) before 0:00.
func too_late() -> bool:
	return mode == "call_in" and state == "idle" and raid_clock != null and is_instance_valid(raid_clock) and not raid_clock.can_call(self)


func is_closed() -> bool:
	return state == "closed"


## C47: a special exit still waiting for its hack / toll / crate.
func is_locked() -> bool:
	return state == "locked"


## C47: the hack finished, the toll was paid or a crate is on the pad.
func unlock() -> void:
	if state != "locked":
		return
	state = "open"
	hack_progress = 0.0
	_refresh()


## Seconds a crate has sat on this crate-only pad (Tyler 12/16: it lifts
## the crate to base storage, never the pilot).
var crate_hold: float = 0.0


## C47: a crate-only exit seals again when you step on it without a crate.
func relock() -> void:
	if state != "open" or kind != "crate":
		return
	state = "locked"
	_refresh()


## C47: what a locked exit wants, short ("HACK 8s", "TOLL 120 Cr", "CRATE ONLY").
func lock_label() -> String:
	match kind:
		"hack":
			return "HACK %ds" % ceili(hack_seconds) if hack_progress <= 0.0 else "HACKING %d%%" % int(hack_progress / hack_seconds * 100.0)
		"toll":
			return "TOLL %d Cr / %d Scrap" % [toll_credits, toll_scrap]
		"crate":
			return "CRATE LIFT: bring a locked crate"
	return "LOCKED"


## C47: one line for the briefing / map ("hack terminal", ...).
static func kind_text(k: String) -> String:
	match k:
		"hack":
			return "hack the terminal"
		"toll":
			return "pay the toll"
		"crate":
			return "crate lift only: sends a crate home, you stay"
	return ""


func tick(delta: float) -> void:
	if mode != "call_in" or state == "idle" or state == "closed":
		return
	timer -= delta
	if timer > 0.0:
		return
	if state == "calling":
		state = "open"
		timer = open_seconds
		opened.emit(self)
	else:
		state = "idle"
		caller = null
		closed.emit(self)
	_refresh()


func contains(pos: Vector3) -> bool:
	return Vector2(pos.x - global_position.x, pos.z - global_position.z).length() < radius


func status_text() -> String:
	if state == "closed":
		return "%s: CLOSED" % display_name
	if state == "locked":
		return "%s: %s%s" % [display_name, lock_label(), "" if closes_in < 0.0 else ", closes in %s" % RaidClock.fmt(closes_in)]
	if closes_in >= 0.0 and state == "open":
		return "%s: OPEN, closes in %s" % [display_name, RaidClock.fmt(closes_in)]
	match state:
		"calling":
			return "%s: opens in %ds" % [display_name, ceili(timer)]
		"open":
			return "%s: OPEN" % display_name if mode == "fixed" else "%s: OPEN, closes in %ds" % [display_name, ceili(timer)]
		_:
			if too_late():
				return "%s: too late to call" % display_name
			return "%s: call in" % display_name


func _process(_delta: float) -> void:
	if _label == null:
		return
	if state != "idle" and state != "closed" and mode == "call_in":
		_label.text = _label_text()
	elif state == "idle" and raid_clock != null:
		_label.text = _label_text()
	elif state == "locked":
		_label.text = _label_text()
	elif closes_in >= 0.0 and state == "open":
		_label.text = _label_text()
		# Flicker the beam faster as the close gets near.
		var rate := 3.0 if closes_in > 20.0 else 9.0
		var on := sin(Time.get_ticks_msec() * 0.001 * rate * TAU) > -0.3
		_beam.visible = on
		_light.light_energy = 2.0 if on else 0.5


func _label_text() -> String:
	if kind == "crate" and state != "closed":  # Tyler 12/16: a crate lift, never a pilot exit
		return "%s\nCRATE LIFT\n%s" % [display_name.to_upper(), "LIFTING CRATE" if state == "open" else "BRING A LOCKED CRATE"]
	if state == "closed":
		return "%s\nCLOSED" % display_name.to_upper()
	if state == "locked":
		return "%s\n%s%s" % [display_name.to_upper(), lock_label(), "" if closes_in < 0.0 else "\nCLOSES %s" % RaidClock.fmt(closes_in)]
	if closes_in >= 0.0 and state == "open":
		return "EXTRACT\nCLOSES %s" % RaidClock.fmt(closes_in)
	match state:
		"calling":
			return "%s\nCALLED %ds" % [display_name.to_upper(), ceili(timer)]
		"open":
			return "EXTRACT" if mode == "fixed" else "EXTRACT\n%ds" % ceili(timer)
		_:
			if too_late():
				return "%s\nTOO LATE TO CALL" % display_name.to_upper()
			return "%s\nCALL IN" % display_name.to_upper()


func _refresh() -> void:
	if _pad_mat == null:
		return
	var c := COL_OPEN
	if state == "calling":
		c = COL_CALLING
	elif state == "idle":
		c = COL_IDLE
	elif state == "closed":
		c = COL_CLOSED
	elif state == "locked":
		c = KIND_COL.get(kind, COL_IDLE)
	elif closes_in >= 0.0:
		c = COL_CLOSING
	_pad_mat.albedo_color = c
	_pad_mat.emission = c
	_beam_mat.albedo_color = Color(c, 0.35)
	_beam_mat.emission = c
	_beam.visible = state != "idle" and state != "closed"
	_light.visible = state != "closed"
	_pad_mat.emission_enabled = state != "closed"
	_light.light_color = c
	_label.modulate = c.lightened(0.2)
	_label.text = _label_text()


## C47: the prop that tells a special exit apart from far off: a hack
## terminal, a toll meter with a boom gate, or a crate cradle with clamps.
## Built in setup() (before _ready) so it never touches the pad/ring code.
func _build_kind_prop() -> void:
	var root := Node3D.new()
	root.name = "KindProp"
	root.position = Vector3(radius + 0.9, 0, 0)
	add_child(root)
	var col: Color = KIND_COL.get(kind, COL_IDLE)
	var steel := RobotBuilder.metal_mat(Color(0.32, 0.34, 0.37))
	var dark := RobotBuilder.make_mat(Color(0.12, 0.13, 0.15), false, 2.0, "rubber")
	var paint := RobotBuilder.make_mat(col.darkened(0.45), false, 2.0, "paint")
	var glow := RobotBuilder.make_mat(col, true, 2.5)
	_prop_box(root, Vector3(1.4, 0.25, 1.4), Vector3(0, 0.125, 0), dark)
	match kind:
		"hack":
			_prop_box(root, Vector3(0.9, 1.6, 0.7), Vector3(0, 1.05, 0), paint)
			_prop_box(root, Vector3(0.7, 0.5, 0.06), Vector3(-0.46, 1.45, 0), glow, Vector3(0, PI / 2, 0))
			_prop_box(root, Vector3(0.6, 0.08, 0.5), Vector3(-0.5, 1.05, 0), steel, Vector3(0, 0, 0.35))
			_prop_box(root, Vector3(0.08, 1.6, 0.08), Vector3(0.25, 2.6, 0.2), steel)
			_prop_box(root, Vector3(0.18, 0.18, 0.18), Vector3(0.25, 3.45, 0.2), glow)
		"toll":
			_prop_box(root, Vector3(0.6, 1.4, 0.6), Vector3(0, 0.95, 0), paint)
			_prop_box(root, Vector3(0.45, 0.3, 0.06), Vector3(-0.31, 1.35, 0), glow, Vector3(0, PI / 2, 0))
			_prop_box(root, Vector3(0.1, 0.25, 0.04), Vector3(-0.31, 0.95, 0), steel, Vector3(0, PI / 2, 0))
			# Boom gate across the pad edge, striped steel and paint.
			_prop_box(root, Vector3(0.25, 1.2, 0.25), Vector3(0, 0.85, -1.0), steel)
			for i in 6:
				_prop_box(root, Vector3(0.12, 0.12, 0.7), Vector3(0, 1.4, -1.5 - i * 0.7), glow if i % 2 == 0 else paint)
		"crate":
			for z in [-0.9, 0.9]:
				_prop_box(root, Vector3(0.15, 1.6, 0.15), Vector3(0, 0.9, z), steel)
				_prop_box(root, Vector3(0.5, 0.15, 0.25), Vector3(-0.3, 1.5, z), paint)
			_prop_box(root, Vector3(0.15, 0.15, 2.0), Vector3(0, 1.75, 0), steel)
			_prop_box(root, Vector3(0.5, 0.35, 0.5), Vector3(-0.1, 0.42, 0), paint)
			_prop_box(root, Vector3(0.06, 0.25, 0.4), Vector3(-0.36, 0.45, 0), glow)


func _prop_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi
