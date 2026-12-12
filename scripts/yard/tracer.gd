extends MeshInstance3D
## A short-lived glowing line showing a shot's path.

const LIFETIME := 0.07

var _t := 0.0
var _mat: StandardMaterial3D


func setup(from: Vector3, to: Vector3, color: Color) -> void:
	var length := from.distance_to(to)
	var bm := BoxMesh.new()
	bm.size = Vector3(0.05, 0.05, maxf(0.05, length))
	mesh = bm
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.albedo_color = color
	_mat.emission_enabled = true
	_mat.emission = color
	_mat.emission_energy_multiplier = 4.0
	material_override = _mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mid := (from + to) * 0.5
	var dir := (to - from).normalized()
	var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.FORWARD
	transform = Transform3D(Basis.looking_at(dir, up), mid)


func _process(delta: float) -> void:
	_t += delta
	_mat.albedo_color.a = clampf(1.0 - _t / LIFETIME, 0.0, 1.0)
	if _t >= LIFETIME:
		queue_free()
