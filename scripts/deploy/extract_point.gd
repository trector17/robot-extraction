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

signal called(point: ExtractPoint, caller: Robot)
signal opened(point: ExtractPoint)
signal closed(point: ExtractPoint)

const COL_OPEN := Color(0.2, 1.0, 0.4)
const COL_CALLING := Color(1.0, 0.65, 0.1)
const COL_IDLE := Color(0.55, 0.2, 0.18)
const COL_CLOSING := Color(1.0, 0.8, 0.15)
const COL_CLOSED := Color(0.28, 0.28, 0.3)

var id: String = ""
var display_name: String = "Extract"
var zone: String = "outer"
var mode: String = "fixed"
var call_seconds: float = 60.0
var open_seconds: float = 30.0
var radius: float = 4.0
var state: String = "open"       # idle | calling | open | closed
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


func _ready() -> void:
	add_to_group("extracts")
	var pad := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = 0.1
	pad.mesh = cm
	_pad_mat = RobotBuilder.make_mat(COL_OPEN, true, 1.0)
	pad.material_override = _pad_mat
	pad.position = Vector3(0, 0.05, 0)
	add_child(pad)

	_beam = MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.5
	bm.bottom_radius = 0.5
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
	elif closes_in >= 0.0 and state == "open":
		_label.text = _label_text()
		# Flicker the beam faster as the close gets near.
		var rate := 3.0 if closes_in > 20.0 else 9.0
		var on := sin(Time.get_ticks_msec() * 0.001 * rate * TAU) > -0.3
		_beam.visible = on
		_light.light_energy = 2.0 if on else 0.5


func _label_text() -> String:
	if state == "closed":
		return "%s\nCLOSED" % display_name.to_upper()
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
