extends Node3D
## Aiming aid for thrown gadgets: a glowing dotted arc and a ground ring at
## the landing spot sized to the gadget's effect radius. top_level, so it
## stays in world space while the robot moves.

const DOTS := 40

var _dots: MultiMeshInstance3D
var _ring: MeshInstance3D
var _ring_mat: StandardMaterial3D
var _dot_mat: StandardMaterial3D
var _center: MeshInstance3D
var landing := Vector3.ZERO


func _ready() -> void:
	top_level = true
	name = "TrajectoryPreview"
	var sm := SphereMesh.new()
	sm.radius = 0.06
	sm.height = 0.12
	sm.radial_segments = 8
	sm.rings = 4
	_dot_mat = GadgetFx.glow_mat(Color(1, 1, 1, 0.85), 3.0)
	_dot_mat.no_depth_test = true
	sm.material = _dot_mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = sm
	mm.instance_count = DOTS
	mm.visible_instance_count = 0
	_dots = MultiMeshInstance3D.new()
	_dots.multimesh = mm
	_dots.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_dots)
	_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.93
	tm.outer_radius = 1.0
	tm.rings = 48
	tm.ring_segments = 4
	_ring.mesh = tm
	_ring_mat = GadgetFx.glow_mat(Color(1, 1, 1, 0.8), 3.0)
	_ring.material_override = _ring_mat
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring)
	_center = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 0.02
	cm.radial_segments = 32
	_center.mesh = cm
	var fill := GadgetFx.glow_mat(Color(1, 1, 1, 0.12), 1.0)
	_center.material_override = fill
	_center.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_center)
	visible = false


## points: arc positions (from GadgetThrowable.predict); radius: effect size.
func show_arc(points: Array, radius: float, c: Color) -> void:
	visible = true
	global_transform = Transform3D.IDENTITY
	var mm := _dots.multimesh
	var n := mini(DOTS, points.size())
	var stride := maxf(1.0, float(points.size()) / DOTS)
	var count := 0
	for i in DOTS:
		var idx := int(i * stride)
		if idx >= points.size():
			break
		mm.set_instance_transform(i, Transform3D(Basis(), points[idx]))
		count += 1
	mm.visible_instance_count = count
	_dot_mat.albedo_color = Color(c.r, c.g, c.b, 0.9)
	_dot_mat.emission = c
	landing = points[points.size() - 1] if n > 0 else Vector3.ZERO
	_ring.global_position = landing + Vector3(0, 0.08, 0)
	_ring.scale = Vector3(radius, 1.0, radius)
	_ring_mat.albedo_color = Color(c.r, c.g, c.b, 0.85)
	_ring_mat.emission = c
	_center.global_position = landing + Vector3(0, 0.04, 0)
	_center.scale = Vector3(radius, 1.0, radius)
	(_center.material_override as StandardMaterial3D).albedo_color = Color(c.r, c.g, c.b, 0.12)


func hide_arc() -> void:
	visible = false
