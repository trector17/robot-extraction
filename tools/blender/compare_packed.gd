extends SceneTree
## Development check for the review pack. Uses the same runtime GLB path as
## the field stages, with no editor import or custom resource resolver.


func _image(texture: Texture2D) -> Array:
	var image := texture.get_image()
	if not image:
		return []
	return [image.get_size(), image.get_format(), image.has_mipmaps(), image.get_data()]


func _properties(resource: Resource) -> Dictionary:
	var result := {}
	for prop in resource.get_property_list():
		if prop.usage & PROPERTY_USAGE_STORAGE:
			var value = resource.get(prop.name)
			result[prop.name] = _image(value) if value is Texture2D else value
	return result


func _read(path: String) -> Dictionary:
	var gltf := GLTFDocument.new()
	var state := GLTFState.new()
	if gltf.append_from_file(path, state) != OK:
		return {}
	var scene := gltf.generate_scene(state)
	if not scene:
		return {}
	var images := []
	for texture in state.get_images():
		if not texture or not texture.get_image():
			scene.free()
			return {}
		images.append(_image(texture))
	var surfaces := []
	var materials := []
	var nodes := []
	var skeletons := []
	var clips := {}
	for node in [scene] + scene.find_children("*", "", true, false):
		if node is Node3D:
			nodes.append([scene.get_path_to(node), node.transform])
		if node is MeshInstance3D and node.mesh:
			var mesh: Mesh = node.mesh
			for i in mesh.get_surface_count():
				surfaces.append([scene.get_path_to(node), mesh.surface_get_primitive_type(i),
					mesh.surface_get_arrays(i), mesh.surface_get_blend_shape_arrays(i)])
				var mat: Material = node.get_active_material(i)
				materials.append(_properties(mat) if mat else {})
			if node.skin:
				skeletons.append([node.skeleton, _properties(node.skin)])
		elif node is Skeleton3D:
			for i in node.get_bone_count():
				skeletons.append([node.get_bone_name(i), node.get_bone_parent(i),
					node.get_bone_rest(i), node.get_bone_pose(i)])
		elif node is AnimationPlayer:
			for clip in node.get_animation_list():
				clips[clip] = _properties(node.get_animation(clip))
	scene.free()
	if surfaces.is_empty():
		return {}
	return {"nodes": nodes, "surfaces": surfaces, "materials": materials, "images": images,
		"skeletons": skeletons, "clips": clips}


func _initialize() -> void:
	# Godot 4.8 can start --script in a directory without a project,
	# but runtime glTF import there does not have a full resource context.
	if not FileAccess.file_exists("res://project.godot"):
		push_error("Use --path with an initialized Godot project for this comparison.")
		quit(1)
		return
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		push_error("Pass the packed directory followed by the original GLB paths.")
		quit(1)
		return
	var failed := false
	for i in range(1, args.size()):
		var original := _read(args[i])
		var file := args[i].get_file()
		var packed := _read(args[0].path_join(file))
		if original.is_empty() or packed.is_empty():
			push_error(file + " could not be loaded")
			failed = true
			continue
		for key in original:
			if original[key] != packed[key]:
				push_error(file + " changed " + key)
				failed = true
		print(file, " surfaces=", packed.surfaces.size(), " textures=", packed.images.size(),
			" clips=", packed.clips.keys())
	quit(1 if failed else 0)
