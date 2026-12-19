class_name MissionSite
extends Node3D
## A mission objective in the yard (MissionRun spawns them):
##   "cache"   recover: a sealed courier case on a pallet. Hold interact to
##             crack it and take the mission item.
##   "beacon"  plant: an empty beacon socket. Hold interact to plant the
##             beacon; the mast lights up.
##   "marker"  reach / scan / survive: a ground ring and a light beam only.
## Interaction goes through EventInteract (group "event_interactables", the
## raid events' hands on the player), so there's no new input code.
## Few nodes, every part its own material family (rubber pallet, steel
## case, painted lid, glowing seals).

signal used

const GROUP := "mission_sites"
const COL := Color(0.45, 1.0, 0.85)   # mission teal (minimap / compass / ring)

var kind: String = "marker"
var label_text: String = ""
var hold: float = 2.5
var radius: float = 12.0
var done: bool = false
var progress: float = 0.0
var _ring: MeshInstance3D
var _beam: MeshInstance3D
var _mast_glow: MeshInstance3D
var _label: Label3D


static func create(p_kind: String, text: String, p_radius: float = 12.0, p_hold: float = 2.5) -> MissionSite:
	var s := MissionSite.new()
	s.kind = p_kind
	s.label_text = text
	s.radius = p_radius
	s.hold = p_hold
	s.name = "MissionSite"
	return s


func _ready() -> void:
	add_to_group(GROUP)
	match kind:
		"cache":
			_build_cache()
			add_to_group(EventInteract.GROUP)
		"beacon":
			_build_beacon()
			add_to_group(EventInteract.GROUP)
	_ring = EventFx.ground_ring(self, radius if kind == "marker" else 2.2, COL, 0.35 if kind == "marker" else 0.25)
	_beam = EventFx.beam(self, COL, 40.0, 0.25, 0.22)
	_label = EventFx.label(self, label_text.to_upper(), COL, 3.6 if kind != "marker" else 5.0, 48, 160.0)
	for n: Node3D in [_beam, _label]:
		if n is GeometryInstance3D:
			(n as GeometryInstance3D).visibility_range_end = 400.0


func _box(size: Vector3, pos: Vector3, col: Color, fam: String, glow: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = MeshKit.bevel_box(size, minf(minf(minf(size.x, size.y), size.z) * 0.12, 0.04))
	mi.material_override = RobotBuilder.make_mat(col, glow, 2.2, "" if glow else fam)
	mi.position = pos
	mi.visibility_range_end = 220.0
	add_child(mi)
	return mi


func _build_cache() -> void:
	_box(Vector3(1.6, 0.16, 1.2), Vector3(0, 0.08, 0), Color(0.18, 0.18, 0.2), "rubber")           # pallet
	_box(Vector3(1.3, 0.62, 0.9), Vector3(0, 0.47, 0), Color(0.36, 0.4, 0.42), "steel")           # case
	_box(Vector3(1.34, 0.1, 0.94), Vector3(0, 0.82, 0), Color(0.12, 0.42, 0.38), "paint")         # lid
	for sx in [-0.45, 0.45]:
		_box(Vector3(0.12, 0.66, 0.96), Vector3(sx, 0.47, 0), Color(0.55, 0.32, 0.16), "rust")    # straps
	_box(Vector3(0.5, 0.06, 0.04), Vector3(0, 0.6, 0.47), COL, "", true)                          # seal strip
	_box(Vector3(0.08, 0.08, 0.08), Vector3(0.2, 0.9, 0.2), Color(1.0, 0.85, 0.3), "", true)      # status lamp


func _build_beacon() -> void:
	_box(Vector3(1.2, 0.2, 1.2), Vector3(0, 0.1, 0), Color(0.3, 0.3, 0.3), "concrete")          # footing
	_box(Vector3(0.5, 0.5, 0.5), Vector3(0, 0.45, 0), Color(0.55, 0.42, 0.12), "paint")         # socket housing
	_box(Vector3(0.14, 2.6, 0.14), Vector3(0, 1.9, 0), Color(0.4, 0.42, 0.45), "steel")         # mast
	for k in 3:
		_box(Vector3(0.7, 0.05, 0.05), Vector3(0, 1.1 + k * 0.7, 0), Color(0.2, 0.2, 0.22), "rubber")  # rungs
	_mast_glow = _box(Vector3(0.24, 0.24, 0.24), Vector3(0, 3.3, 0), Color(0.25, 0.25, 0.25), "steel")


func mark_done() -> void:
	if done:
		return
	done = true
	remove_from_group(EventInteract.GROUP)
	if _ring:
		_ring.visible = false
	if _beam:
		_beam.visible = false
	if _label:
		_label.visible = false
	if kind == "beacon" and _mast_glow:
		_mast_glow.material_override = RobotBuilder.make_mat(COL, true, 3.0)
		EventFx.light(self, COL, 10.0, 1.5, Vector3(0, 3.3, 0))
	if kind == "cache":
		for c in get_children():
			if c is MeshInstance3D and c.position.y > 0.75:
				(c as Node3D).visible = false   # lid off, the case is empty


# ------------------------------------------------- EventInteract interface
func ev_can_interact(_p: Robot) -> bool:
	return not done


func ev_position() -> Vector3:
	return global_position


func ev_range() -> float:
	return 3.2


func ev_hold_time() -> float:
	return hold


func ev_prompt(p: float) -> String:
	if done:
		return ""
	var verb := "crack the case" if kind == "cache" else "plant the beacon"
	if p > 0.0:
		return "%s... %d%%" % [verb.capitalize(), int(minf(p / hold, 1.0) * 100.0)]
	return "Hold [E] to %s · %s" % [verb, label_text]


func ev_progress(p: float) -> void:
	progress = p


func ev_interact(_p: Robot) -> void:
	if done:
		return
	mark_done()
	used.emit()
