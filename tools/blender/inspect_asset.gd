extends SceneTree
## Runs in a temporary Godot project after the standard editor GLB import.
## No project autoloads, player state or production resources are involved.

var errors: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _inspect(model: String) -> Dictionary:
	var packed := load("res://" + model) as PackedScene
	if not packed:
		errors.append("Could not load " + model)
		return {}
	var instance := packed.instantiate()
	root.add_child(instance)
	var meshes := 0
	var surfaces := 0
	var bones := 0
	var skinned := 0
	var triangles := 0
	var constant_uv_triangles := 0
	var clips := {}
	var bounds := AABB()
	var materials := {}
	for child in instance.find_children("*", "", true, false) + [instance]:
		if child is Light3D or child is Camera3D:
			errors.append(model + " contains stage objects")
		elif child is Skeleton3D:
			bones += child.get_bone_count()
		elif child is AnimationPlayer:
			for animation in child.get_animation_list():
				if animation == "RESET":
					continue
				var clip: Animation = child.get_animation(animation)
				if not clip.get_track_count() or clip.length <= 0.0:
					errors.append(model + " has an empty animation " + animation)
				clips[animation] = clip.length
				var base: Node = child.get_node(child.root_node)
				for track in clip.get_track_count():
					var track_path := clip.track_get_path(track)
					var path := NodePath(track_path.get_concatenated_names())
					var target := base.get_node_or_null(path)
					if not target:
						errors.append(model + " missing track target " + str(path))
					elif target is Skeleton3D and track_path.get_subname_count() == 1 and clip.track_get_type(track) in [Animation.TYPE_ROTATION_3D, Animation.TYPE_POSITION_3D, Animation.TYPE_SCALE_3D]:
						if target.find_bone(track_path.get_subname(0)) < 0:
							errors.append(model + " missing animated bone " + str(track_path))
				child.play(animation)
				child.seek(clip.length * 0.5, true)
				child.stop()
		elif child is MeshInstance3D and child.mesh:
			var mesh: Mesh = child.mesh
			var box: AABB = child.global_transform * child.get_aabb()
			bounds = box if meshes == 0 else bounds.merge(box)
			meshes += 1
			if child.skin:
				skinned += 1
				if not (child.get_node_or_null(child.skeleton) is Skeleton3D):
					errors.append(model + " has an unbound skin")
			for i in mesh.get_surface_count():
				surfaces += 1
				var material: Material = child.get_active_material(i)
				if material:
					materials[material.get_instance_id()] = true
				else:
					errors.append(model + " has a missing material")
				var arrays := mesh.surface_get_arrays(i)
				var indices = arrays[Mesh.ARRAY_INDEX]
				var count: int = indices.size() if indices != null else arrays[Mesh.ARRAY_VERTEX].size()
				triangles += int(count / 3.0)
				if material is BaseMaterial3D and material.albedo_texture and not material.uv1_triplanar:
					constant_uv_triangles += _constant_uvs(arrays[Mesh.ARRAY_TEX_UV], indices, count)
	if not meshes or not triangles or not bounds.is_finite() or bounds.size.length() <= 0.0:
		errors.append(model + " has no usable geometry")
	instance.free()
	return {"mesh_instances": meshes, "materials": materials.size(), "surfaces": surfaces,
		"triangles": triangles, "constant_uv_triangles": constant_uv_triangles,
		"bones": bones, "skinned_meshes": skinned, "animations": clips,
		"size_m": [bounds.size.x, bounds.size.y, bounds.size.z], "min_y_m": bounds.position.y}


# Anisotropic filtering on triangles with three identical UVs produced
# bright spots in the pilot study. Check the coordinates Godot imports.
func _constant_uvs(uv: Variant, indices: Variant, count: int) -> int:
	if uv == null or uv.is_empty():
		return int(count / 3.0)
	var collapsed := 0
	for i in range(0, count, 3):
		var a: int = indices[i] if indices != null else i
		var b: int = indices[i + 1] if indices != null else i + 1
		var c: int = indices[i + 2] if indices != null else i + 2
		if uv[a] == uv[b] and uv[a] == uv[c]:
			collapsed += 1
	return collapsed


func _run() -> void:
	var results := {}
	for model in OS.get_cmdline_user_args():
		results[model] = _inspect(model)
	for error in errors:
		push_error(error)
	print("GODOT_REVIEW ", JSON.stringify({"version": Engine.get_version_info().string, "models": results}))
	quit(0 if errors.is_empty() else 1)
