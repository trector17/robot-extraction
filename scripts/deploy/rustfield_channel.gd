extends RefCounted
## Continuous edges at the sampled bends avoid overlapping reflective boxes.
## The separate movement barrier and bridge colliders remain in TerrainFeatures.
const RIPPLE := preload("res://scripts/visual/rustfield_river.gdshader")


static func _edge(points: Array, index: int, half_width: float) -> Vector3:
	var before: Vector3 = points[maxi(index - 1, 0)]
	var after: Vector3 = points[mini(index + 1, points.size() - 1)]
	var along := (after - before).normalized()
	return Vector3(-along.z, 0, along.x) * (half_width + 0.09)


static func reach(geo, points: Array, i: int, width: float, tint: Color) -> void:
	var a: Vector3 = points[i] + Vector3.UP * 0.06
	var b: Vector3 = points[i + 1] + Vector3.UP * 0.06
	var x := _edge(points, i, width * 0.5)
	var y := _edge(points, i + 1, width * 0.5)
	# Opaque vertex alpha carries distance to the bank for the normal pass.
	# Vertex colours alone provide a dark, muddy edge on Low.
	var profile := [-1.0, -0.85, -0.60, 0.0, 0.60, 0.85, 1.0]
	var shore := Color("433528")
	for j in profile.size() - 1:
		var left: float = profile[j]
		var right: float = profile[j + 1]
		var base := tint.darkened(0.09)
		var c0 := base.lerp(shore, smoothstep(0.62, 1.0, absf(left)))
		var c1 := base.lerp(shore, smoothstep(0.62, 1.0, absf(right)))
		c0.a = (left + 1.0) * 0.5
		c1.a = (right + 1.0) * 0.5
		var u0 := a + x * left
		var u1 := a + x * right
		var v0 := b + y * left
		var v1 := b + y * right
		geo.v.append_array(PackedVector3Array([u0, v0, v1, u0, v1, u1]))
		geo.c.append_array(PackedColorArray([c0, c0, c1, c0, c1, c1]))
		for corner in 6:
			geo.n.append(Vector3.UP)


static func material(detail: bool) -> Material:
	if not detail:
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.roughness = 0.53
		mat.metallic_specular = 0.15
		return mat
	var ripple := ShaderMaterial.new()
	ripple.shader = RIPPLE
	ripple.set_shader_parameter("ripples", SurfaceMats.dent_normal())
	return ripple
