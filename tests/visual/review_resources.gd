extends RefCounted
## Intern identical, read-only resources of fresh GLTFDocument instances.
## Never apply to editor-loaded meshes, customized parts or animated materials.

var _images := {}
var _materials := {}
var _roles := {}


func _texture(source: ImageTexture, normal: bool) -> ImageTexture:
	var image := source.get_image()
	var data := image.get_data()
	# Hashes only limit the search. The complete byte sequence must match.
	var key := [normal, source.get_size(), image.get_size(), image.get_format(), image.has_mipmaps(), hash(data)]
	var bucket: Array = _images.get_or_add(key, [])
	for candidate: ImageTexture in bucket:
		if candidate == source or candidate.get_image().get_data() == data:
			return candidate
	# A single source image can be used as both a colour map and a normal
	# map. Only the latter may have its vectors renormalized in the mip chain.
	if _roles.has(source) and _roles[source] != normal:
		source = ImageTexture.create_from_image(image)
	_roles[source] = normal
	bucket.append(source)
	return source


func _material(material: BaseMaterial3D) -> BaseMaterial3D:
	var key := [material.get_class()]
	# Preserve every stored property, including channel selectors, UV transforms,
	# material names and extensions. Never infer equality from the name alone.
	for prop in material.get_property_list():
		if not (prop.usage & PROPERTY_USAGE_STORAGE):
			continue
		var value: Variant = material.get(prop.name)
		if value is ImageTexture:
			var shared := _texture(value, prop.name in [&"normal_texture", &"bent_normal_texture", &"detail_normal"])
			if shared != value:
				material.set(prop.name, shared)
				value = shared
		key.append([prop.name, value])
	return _materials.get_or_add(key, material)


func share(model: Node) -> void:
	# The clumps on the apron use one mesh for an entire MultiMesh batch.
	if model is MultiMeshInstance3D and model.multimesh:
		_share_mesh(model.multimesh.mesh)
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		_share_mesh(part.mesh)


func _share_mesh(mesh: Mesh) -> void:
	if not mesh:
		return
	for index in mesh.get_surface_count():
		var current := mesh.surface_get_material(index)
		if current is BaseMaterial3D:
			# A per-instance override would keep the original material and
			# all of its images alive on the mesh.
			mesh.surface_set_material(index, _material(current))


## Optional one-time step after all models have joined the pool. Normal
## textures use a separate bucket so lower levels can be renormalized.
func build_mipmaps() -> Error:
	for key: Array in _images:
		for texture: ImageTexture in _images[key]:
			var image := texture.get_image()
			if image.has_mipmaps():
				continue
			var error := image.generate_mipmaps(key[0])
			if error != OK:
				return error
			texture.set_image(image)
	return OK


## Count unique resources still reachable from the selected model roots.
## Decoded image payload includes actual mip levels and excludes renderer overhead.
static func measure(models: Array) -> Dictionary:
	var materials := {}
	var textures := {}
	var byte_count := 0
	var mip_count := 0
	var vertices := 0
	var surfaces := 0
	var triangles := 0
	for model: Node in models:
		for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			if not part.mesh:
				continue
			for index in part.mesh.get_surface_count():
				surfaces += 1
				var arrays := part.mesh.surface_get_arrays(index)
				var count: int = arrays[Mesh.ARRAY_VERTEX].size()
				vertices += count
				var indices: Variant = arrays[Mesh.ARRAY_INDEX]
				triangles += int((indices.size() if indices != null else count) / 3.0)
				var material := part.get_active_material(index)
				if not material or materials.has(material):
					continue
				materials[material] = true
				for prop in material.get_property_list():
					if not (prop.usage & PROPERTY_USAGE_STORAGE) or prop.type != TYPE_OBJECT:
						continue
					var value: Variant = material.get(prop.name)
					if value is Texture2D and not textures.has(value):
						textures[value] = true
						var image: Image = value.get_image()
						byte_count += image.get_data_size()
						if image.has_mipmaps():
							mip_count += 1
	return {"materials":materials.size(), "textures":textures.size(), "image_bytes":byte_count,
		"mipmapped":mip_count, "vertices":vertices, "surfaces":surfaces, "triangles":triangles}
