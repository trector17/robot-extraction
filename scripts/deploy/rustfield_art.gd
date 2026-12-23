extends RefCounted
## One cached, static mesh per level per model. Imported nodes never enter
## the room, so GLB collision, cameras, scripts and animation cannot run.

const ASSETS := [
	"town_substation", "pike_filter", "redline_checkpoint", "scrap_winch",
	"crusher_rolls", "vault_lock", "yard_lift", "salvage_pallet", "freight",
	"yard_wreck", "pipe_skid", "breakers_heap", "dock_weeds", "foundry_annex",
]
const SUFFIX := [".glb", "_lod1.glb", "_lod2.glb"]
const TEXTURES := [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_ROUGHNESS,
	BaseMaterial3D.TEXTURE_METALLIC, BaseMaterial3D.TEXTURE_NORMAL, BaseMaterial3D.TEXTURE_EMISSION]
var parts := {}
var _images := {}


func prepare(folder: String) -> Error:
	if not folder.is_absolute_path() or not DirAccess.dir_exists_absolute(folder):
		return ERR_FILE_BAD_PATH
	# A missing pack must never leave a partly installed set.
	for stem in ASSETS:
		for suffix in SUFFIX:
			if not FileAccess.file_exists(folder.path_join(stem + suffix)):
				return ERR_FILE_NOT_FOUND
	for stem in ASSETS:
		var levels := []
		var bounds := AABB()
		for suffix in SUFFIX:
			var model := _read(folder.path_join(stem + suffix))
			if model.is_empty():
				return ERR_FILE_CORRUPT
			levels.append(model)
			var box: AABB = model.pose * model.mesh.get_aabb()
			if not box.has_volume() or absf(box.position.y) > 0.025:
				return ERR_INVALID_DATA
			bounds = bounds.merge(box) if bounds.has_volume() else box
		parts[stem] = {"levels": levels, "box": bounds}
	return OK


func _read(path: String) -> Dictionary:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_file(path, state) != OK:
		return {}
	var imported := document.generate_scene(state) as Node3D
	if imported == null:
		return {}
	var meshes := imported.find_children("*", "MeshInstance3D", true, false)
	if imported is MeshInstance3D:
		meshes.append(imported)
	if meshes.size() != 1 or not meshes[0].mesh:
		imported.free()
		return {}
	var item := meshes[0] as MeshInstance3D
	var pose := item.transform
	var node := item.get_parent() as Node3D
	while node != null:
		pose = node.transform * pose
		node = node.get_parent() as Node3D
	var result := {"mesh": item.mesh, "pose": pose}
	var ids := {}
	var images: Array = state.json.get("images", [])
	var textures := state.get_images()
	for i in images.size():
		if i >= textures.size() or not textures[i]:
			imported.free()
			return {}
		var uri := String(images[i].get("uri", ""))
		if not uri.is_empty() and not uri.begins_with("data:"):
			if not FileAccess.file_exists(path.get_base_dir().path_join(uri)):
				imported.free()
				return {}
			ids[textures[i]] = uri
	for i in item.mesh.get_surface_count():
		var mat := item.get_active_material(i) as BaseMaterial3D
		if mat:
			_share(mat, ids)
	imported.free()
	return result


func _share(mat: BaseMaterial3D, ids: Dictionary) -> void:
	for slot in TEXTURES:
		var tex := mat.get_texture(slot) as ImageTexture
		if not tex:
			continue
		var key: String = ids.get(tex, "")
		if key.is_empty():
			var pixels := tex.get_image()
			if not pixels or pixels.is_empty():
				continue
			var digest := HashingContext.new()
			digest.start(HashingContext.HASH_SHA256)
			digest.update(pixels.get_data())
			key = "%s_%s_%s" % [pixels.get_size(), pixels.get_format(), digest.finish().hex_encode()]
			ids[tex] = key
		if not _images.has(key):
			var image := tex.get_image()
			if image and not image.has_mipmaps() and image.generate_mipmaps() == OK:
				tex.set_image(image)
			_images[key] = tex
		mat.set_texture(slot, _images[key])


func place(parent: Node3D, id: String, stem: String, poses: Array) -> void:
	var art := Node3D.new()
	art.name = stem
	art.set_meta("district_id", id)
	art.set_meta("review_asset", stem)
	parent.add_child(art, true)
	var item: Dictionary = parts[stem]
	var ranges := [0.0, 23.0, 63.0, 154.0]
	if stem == "dock_weeds":
		ranges = [0.0, 12.0, 31.0, 65.0]
	elif stem == "foundry_annex":
		ranges = [0.0, 34.0, 96.0, 230.0]
	var box: AABB = poses[0] * item.box
	for p in poses:
		box = box.merge(p * item.box)
	for i in item.levels.size():
		var level: Dictionary = item.levels[i]
		var node: GeometryInstance3D
		if poses.size() == 1:
			var single := MeshInstance3D.new()
			single.mesh = level.mesh
			single.transform = poses[0] * level.pose
			node = single
		else:
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.mesh = level.mesh
			batch.instance_count = poses.size()
			for j in poses.size():
				batch.set_instance_transform(j, poses[j] * level.pose)
			var group := MultiMeshInstance3D.new()
			group.multimesh = batch
			node = group
		node.name = "Detail%d" % i
		node.set_meta("review_lod", i)
		node.set_meta("no_auto_surface", true)
		# Same conservative centre for all three levels avoids near/far gaps.
		node.custom_aabb = node.transform.affine_inverse() * box
		node.visibility_range_begin = ranges[i]
		node.visibility_range_end = ranges[i + 1]
		if i == 2 or stem == "dock_weeds":
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		art.add_child(node)
