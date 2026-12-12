extends MeshInstance3D
## A short-lived glowing line showing a shot's path. Starts bright and
## thick, then thins and fades. Colour is picked by the caller from the
## damage type (see scripts/combat/combat_fx.gd).

const LIFETIME := 0.14
const START_ENERGY := 6.0

var _t := 0.0
var _mat: StandardMaterial3D
var _base_basis: Basis


func setup(from: Vector3, to: Vector3, color: Color, width: float = 0.07) -> void:
	var length := from.distance_to(to)
	var bm := BoxMesh.new()
	bm.size = Vector3(width, width, maxf(0.05, length))
	mesh = bm
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.albedo_color = color
	_mat.emission_enabled = true
	_mat.emission = color
	_mat.emission_energy_multiplier = START_ENERGY
	material_override = _mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mid := (from + to) * 0.5
	var dir := (to - from).normalized()
	if dir.length() < 0.5:
		dir = Vector3.FORWARD
	var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.FORWARD
	_base_basis = Basis.looking_at(dir, up)
	transform = Transform3D(_base_basis, mid)


func _process(delta: float) -> void:
	_t += delta
	var k := clampf(1.0 - _t / LIFETIME, 0.0, 1.0)
	_mat.albedo_color.a = k * k
	_mat.emission_energy_multiplier = START_ENERGY * k
	var w := lerpf(0.25, 1.0, k)
	transform.basis = _base_basis.scaled(Vector3(w, w, 1.0))
	if _t >= LIFETIME:
		queue_free()
