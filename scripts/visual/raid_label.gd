class_name RaidLabel
extends Node
## Keeps a floating raid label (billboarded Label3D) readable from far away but
## never swollen up close. A world label grows on screen as the camera walks
## towards it, so "WRECK: Brute" or "HACKING 41%" ended up filling the middle of
## the view. This node is a child of the label: each frame it caps the label's
## apparent height (in degrees of view) by shrinking its scale when the camera
## is closer than the distance where the label hits that cap. Past that distance
## the label keeps its full authored size, so distant landmarks read as before.
##
## Use RaidLabel.attach(label) once after the label is in the tree (or before).
## Raid UI rule: text stays out of the screen centre; this is the world-text half.

## How tall one line of label text may look, in degrees of vertical view.
const DEFAULT_MAX_DEG := 2.2
## Never shrink below this fraction (keeps a label from vanishing at 0 m).
const MIN_SCALE := 0.05

var label: Label3D
var max_deg: float = DEFAULT_MAX_DEG
var _base_scale: Vector3 = Vector3.ONE
var _last_scale: float = 1.0


## Add (or update) the cap on one label. `max_deg` is the largest apparent height
## of a text line; the default suits name tags, pass more for big landmark signs.
static func attach(l: Label3D, p_max_deg: float = DEFAULT_MAX_DEG) -> RaidLabel:
	if l == null:
		return null
	var existing := l.get_node_or_null("RaidLabel") as RaidLabel
	if existing != null:
		existing.max_deg = p_max_deg
		return existing
	var r := RaidLabel.new()
	r.name = "RaidLabel"
	r.label = l
	r.max_deg = p_max_deg
	r._base_scale = l.scale
	l.add_child(r)
	return r


## The scale factor (0..1) that keeps a label whose text line is `line_m` metres
## tall under `max_deg` degrees when seen from `dist` metres.
static func scale_for(dist: float, line_m: float, p_max_deg: float = DEFAULT_MAX_DEG) -> float:
	if line_m <= 0.0:
		return 1.0
	var full_dist := line_m / tan(deg_to_rad(p_max_deg))
	return clampf(dist / full_dist, MIN_SCALE, 1.0)


func _process(_delta: float) -> void:
	if label == null or not is_instance_valid(label) or not label.is_visible_in_tree():
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var line_m := float(label.font_size) * label.pixel_size * maxf(_base_scale.y, 0.001)
	var s := scale_for(cam.global_position.distance_to(label.global_position), line_m, max_deg)
	# Only touch the transform when it moves a visible amount.
	if absf(s - _last_scale) > 0.004 or (s >= 1.0 and _last_scale < 1.0):
		_last_scale = s
		label.scale = _base_scale * s
