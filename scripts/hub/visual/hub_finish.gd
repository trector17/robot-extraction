extends RefCounted
## Static architectural details in local metres. Use one batch per room, facade
## or fixture, so whole assemblies cull together. No collision or live lights.
## WorldGen's builder merges by shared material, including the low preset.

var _geo := WorldGen._Geo.new()
static var _diffuser: StandardMaterial3D


func box(size: Vector3, pos: Vector3, color: Color, rot := Vector3.ZERO, family := "paint") -> void:
	_geo.use(family).box(Transform3D(Basis.from_euler(rot), pos), size, color, true)


func cyl(radius: float, height: float, pos: Vector3, color: Color, rot := Vector3.ZERO,
		family := "steel", top_radius := -1.0) -> void:
	_geo.use(family).cyl(Transform3D(Basis.from_euler(rot), pos), radius,
		radius if top_radius < 0.0 else top_radius, height, color, 16)


func beam(a: Vector3, b: Vector3, width: float, color: Color, family := "steel") -> void:
	var axis := b - a
	var xf := Transform3D(Basis(Quaternion(Vector3.UP, axis.normalized())), (a + b) * 0.5)
	_geo.use(family).box(xf, Vector3(width, axis.length(), width), color, true)


## Horizontal paving panel or inlaid trim, specified as a rect in XZ.
func paving(rect: Rect2, y: float, color: Color, family := "pavement") -> void:
	_geo.use(family).quad(rect.position.x, rect.position.y, rect.end.x, rect.end.y, y, color)


static func _material(family: String) -> Material:
	if family != "lamp":
		return SurfaceMats.family(family)
	# Low-output diffusers and indicator lamps. Colour stays legible in
	# a deep recess without adding another light or a bloom hotspot.
	if _diffuser == null:
		_diffuser = StandardMaterial3D.new()
		_diffuser.vertex_color_use_as_albedo = true
		_diffuser.vertex_color_is_srgb = true
		_diffuser.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return _diffuser


func bake() -> ArrayMesh:
	return _geo.to_mesh(_material)


func build(parent: Node3D, label: String) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.name = label
	mesh.mesh = bake()
	mesh.set_meta("no_auto_surface", true)
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mesh)
	return mesh
