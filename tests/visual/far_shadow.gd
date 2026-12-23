extends RefCounted
## Shadow-only proxy for the review's imported, two-sided opaque LOD2 props.
## Call on a fresh instance before lighting overrides. Keep this handle for detach().
## The original mesh, surfaces and skin can be shared by other instances.

var caster: MeshInstance3D
var _source: MeshInstance3D


func attach(part: MeshInstance3D) -> Error:
	if is_instance_valid(_source):
		return ERR_ALREADY_IN_USE
	if not is_instance_valid(part) or not part.is_inside_tree():
		return ERR_INVALID_PARAMETER
	var mesh := part.mesh as ArrayMesh
	if not mesh or mesh.shadow_mesh or mesh.get_surface_count() < 2 or mesh.get_blend_shape_count():
		return ERR_UNAVAILABLE
	if part.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_ON or part.material_override \
			or part.material_overlay or part.transparency or part.visibility_range_begin or part.visibility_range_end:
		return ERR_UNAVAILABLE
	var rig := part.get_node_or_null(part.skeleton) as Skeleton3D
	if part.skin and not rig:
		return ERR_UNAVAILABLE
	var vertices := PackedVector3Array()
	var joints := PackedInt32Array()
	var weights := PackedFloat32Array()
	var indices := PackedInt32Array()
	var unique := {}
	for i in mesh.get_surface_count():
		var mat := mesh.surface_get_material(i) as StandardMaterial3D
		if not mat or part.get_surface_override_material(i) or mat.next_pass \
				or mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or mat.cull_mode != BaseMaterial3D.CULL_DISABLED \
				or mat.billboard_mode != BaseMaterial3D.BILLBOARD_DISABLED or mat.fixed_size or mat.grow \
				or mat.distance_fade_mode != BaseMaterial3D.DISTANCE_FADE_DISABLED or mat.proximity_fade_enabled:
			return ERR_UNAVAILABLE
		if mesh.surface_get_primitive_type(i) != Mesh.PRIMITIVE_TRIANGLES:
			return ERR_UNAVAILABLE
		var arrays := mesh.surface_get_arrays(i)
		var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if arrays[Mesh.ARRAY_INDEX] == null or arrays[Mesh.ARRAY_NORMAL] == null or arrays[Mesh.ARRAY_TEX_UV] == null:
			return ERR_UNAVAILABLE
		var skinned := part.skin != null
		if skinned != (arrays[Mesh.ARRAY_BONES] != null) or skinned != (arrays[Mesh.ARRAY_WEIGHTS] != null):
			return ERR_UNAVAILABLE
		if skinned and (arrays[Mesh.ARRAY_BONES].size() != 4 * positions.size() \
				or arrays[Mesh.ARRAY_WEIGHTS].size() != 4 * positions.size()):
			return ERR_UNAVAILABLE
		var remap := PackedInt32Array()
		for j in positions.size():
			# Normals and UV seams don't affect opaque depth. Rigid skinning
			# does, so never weld coincident points bound to different joints.
			var key: Variant = positions[j]
			if skinned:
				var offset := j * 4
				var joint: int = arrays[Mesh.ARRAY_BONES][offset]
				var influence: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS].slice(offset, offset + 4)
				if joint < 0 or joint >= part.skin.get_bind_count() or influence != PackedFloat32Array([1, 0, 0, 0]):
					return ERR_UNAVAILABLE
				key = [positions[j], joint]
			if not unique.has(key):
				unique[key] = vertices.size()
				vertices.append(positions[j])
				if skinned:
					joints.append_array(arrays[Mesh.ARRAY_BONES].slice(j * 4, j * 4 + 4))
					weights.append_array(arrays[Mesh.ARRAY_WEIGHTS].slice(j * 4, j * 4 + 4))
			remap.append(unique[key])
		for j in arrays[Mesh.ARRAY_INDEX]:
			indices.append(remap[j])

	var merged := []
	merged.resize(Mesh.ARRAY_MAX)
	merged[Mesh.ARRAY_VERTEX] = vertices
	merged[Mesh.ARRAY_INDEX] = indices
	if part.skin:
		merged[Mesh.ARRAY_BONES] = joints
		merged[Mesh.ARRAY_WEIGHTS] = weights
	var depth := ArrayMesh.new()
	depth.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, merged)
	var opaque := StandardMaterial3D.new()
	opaque.cull_mode = BaseMaterial3D.CULL_DISABLED
	depth.surface_set_material(0, opaque)
	caster = MeshInstance3D.new()
	caster.name = "FarShadowOnly"
	caster.set_meta("no_auto_surface", true)
	caster.mesh = depth
	caster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	caster.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	caster.layers = part.layers
	caster.extra_cull_margin = part.extra_cull_margin
	caster.custom_aabb = part.custom_aabb
	if part.skin:
		caster.skin = part.skin
		caster.skeleton = NodePath("../" + str(part.get_path_to(rig)))
	part.add_child(caster)
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_source = part
	return OK


func detach() -> void:
	if is_instance_valid(caster):
		caster.free()
	if is_instance_valid(_source):
		_source.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	caster = null
	_source = null
