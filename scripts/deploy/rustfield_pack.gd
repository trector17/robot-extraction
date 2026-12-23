extends RefCounted
## Only the bundled catalogue uses scenes. External overrides still pass
## through the bounded GLB reader and cannot supply resource paths.

const Bundled := preload("res://scripts/visual/district_model.gd")
const MAX_FILE := 24 * 1024 * 1024
const MAX_JSON := 2 * 1024 * 1024
const MAX_TOTAL := 640 * 1024 * 1024
const MAX_PIXELS := 54 * 1024 * 1024
const TEXTURES := [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_ROUGHNESS,
	BaseMaterial3D.TEXTURE_METALLIC, BaseMaterial3D.TEXTURE_NORMAL, BaseMaterial3D.TEXTURE_EMISSION]

var _bundled := false
var _dir: DirAccess
var _bytes := 0
var _pixels := 0
var _checked := {}
var _textures := {}
var _materials := {}


func open(folder: String) -> Error:
	_bundled = folder == Bundled.RUSTFIELD
	if _bundled:
		return OK
	var path := folder.replace("\\", "/")
	if not path.is_absolute_path() or "://" in path or path.begins_with("//") or ".." in path.split("/"):
		return ERR_INVALID_PARAMETER
	path = path.simplify_path().trim_suffix("/")
	if path.is_empty() or path.ends_with(":") or path.get_file().is_empty():
		return ERR_INVALID_PARAMETER
	_dir = DirAccess.open(path)
	return OK if _dir else ERR_FILE_BAD_PATH


func contains(file: String) -> bool:
	if _bundled:
		return ResourceLoader.exists(Bundled.RUSTFIELD.path_join(file), "PackedScene")
	return _dir.file_exists(file) and not _dir.is_link(file)


func _read(file: String) -> PackedByteArray:
	if not contains(file):
		return PackedByteArray()
	var input := FileAccess.open(_dir.get_current_dir().path_join(file), FileAccess.READ)
	if not input or input.get_length() > MAX_FILE:
		return PackedByteArray()
	_bytes += input.get_length()
	if _bytes > MAX_TOTAL:
		return PackedByteArray()
	return input.get_buffer(input.get_length())


static func _index(value: Variant, size: int) -> bool:
	return (value is float or value is int) and value >= 0 and value < size and int(value) == value


# Check the envelope before glTF can resolve a URI or allocate geometry.
# The shipped batches have one untransformed node, one mesh and a single BIN.
static func declaration(data: PackedByteArray) -> Dictionary:
	if data.size() < 28 or data.size() > MAX_FILE or data.decode_u32(0) != 0x46546c67 or data.decode_u32(4) != 2:
		return {}
	var n := data.decode_u32(12)
	if n > MAX_JSON or n % 4 != 0 or n + 28 > data.size() or data.decode_u32(16) != 0x4e4f534a:
		return {}
	var length := data.decode_u32(n + 20)
	if data.decode_u32(8) != data.size() or data.decode_u32(n + 24) != 0x004e4942 or length + n + 28 != data.size():
		return {}
	var doc: Variant = JSON.parse_string(data.slice(20, 20 + n).get_string_from_utf8())
	if not doc is Dictionary or not doc.get("asset") is Dictionary or doc.asset.get("version") != "2.0":
		return {}
	for field in ["animations", "skins", "extensionsRequired", "cameras", "extensions"]:
		if doc.has(field):
			return {}
	for field in ["buffers", "meshes", "nodes", "scenes"]:
		if not doc.get(field) is Array or doc[field].size() != 1 or not doc[field][0] is Dictionary:
			return {}
	for field in ["images", "textures", "materials", "accessors", "bufferViews", "samplers"]:
		if not doc.get(field, []) is Array or doc.get(field, []).size() > 128:
			return {}
		for value in doc.get(field, []):
			if not value is Dictionary:
				return {}
	var buffer: Dictionary = doc.buffers[0]
	if buffer.has("uri") or not _index(buffer.get("byteLength"), length + 1) or length - buffer.byteLength > 3:
		return {}
	var node: Dictionary = doc.nodes[0]
	if not _index(node.get("mesh"), 1) or not doc.scenes[0].get("nodes") is Array or doc.scenes[0].nodes.size() != 1:
		return {}
	if not _index(doc.scenes[0].nodes[0], 1) or not _index(doc.get("scene", 0), 1):
		return {}
	for key in node:
		if key not in ["mesh", "name"]:
			return {}
	if not _valid_mesh(doc, int(buffer.byteLength)):
		return {}
	return doc


static func _valid_mesh(doc: Dictionary, length: int) -> bool:
	for view in doc.get("bufferViews", []):
		if (not _index(view.get("buffer"), 1) or not _index(view.get("byteOffset", 0), length)
				or not _index(view.get("byteLength"), length + 1) or view.byteLength < 1
				or view.get("byteOffset", 0) + view.byteLength > length):
			return false
	var views: Array = doc.get("bufferViews", [])
	var accessors: Array = doc.get("accessors", [])
	for acc in accessors:
		if (not _index(acc.get("bufferView"), views.size()) or not _index(acc.get("count"), 250001)
				or acc.count < 1 or acc.has("sparse") or not _index(acc.get("componentType"), 5127)):
			return false
		var width := 0
		if acc.get("type") == "SCALAR" and int(acc.componentType) in [5123, 5125]:
			width = 2 if int(acc.componentType) == 5123 else 4
		elif acc.get("type") in ["VEC2", "VEC3"] and int(acc.componentType) == 5126:
			width = 8 if acc.type == "VEC2" else 12
		var view: Dictionary = views[acc.bufferView]
		var stride: Variant = view.get("byteStride", width)
		if (width == 0 or not _index(stride, 253) or stride < width or not _index(acc.get("byteOffset", 0), length)
				or acc.get("byteOffset", 0) + (acc.count - 1) * stride + width > view.byteLength):
			return false
	var primitives: Variant = doc.meshes[0].get("primitives")
	if not primitives is Array or primitives.is_empty() or primitives.size() > 64:
		return false
	for p in primitives:
		if (not p is Dictionary or not p.get("attributes") is Dictionary or p.has("targets")
				or not _index(p.get("indices"), accessors.size()) or not _index(p.get("material"), doc.get("materials", []).size())
				or not p.attributes.has("POSITION")):
			return false
		for index in p.attributes.values():
			if not _index(index, accessors.size()):
				return false
	return true


static func _big_u32(data: PackedByteArray, start: int) -> int:
	return (data[start] << 24) | (data[start + 1] << 16) | (data[start + 2] << 8) | data[start + 3]


func _png(data: PackedByteArray) -> String:
	# The authored library uses PNG throughout. Bound the decompressed
	# dimensions too, including when the image was embedded in the BIN.
	if (data.size() < 33 or data.decode_u32(0) != 0x474e5089 or data.decode_u32(4) != 0x0a1a0a0d
			or data.decode_u32(12) != 0x52444849):
		return ""
	var w := _big_u32(data, 16)
	var h := _big_u32(data, 20)
	if w < 1 or h < 1 or w > 2048 or h > 2048:
		return ""
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(data)
	var key := digest.finish().hex_encode()
	if not _checked.has(key):
		_pixels += w * h
		if _pixels > MAX_PIXELS:
			return ""
		_checked[key] = true
	return key


func _image_id(image: Dictionary, views: Array, data: PackedByteArray) -> String:
	if image.get("mimeType") != "image/png":
		return ""
	if image.has("uri"):
		if not image.uri is String or image.has("bufferView"):
			return ""
		var uri: String = image.uri
		var name := uri.get_file().get_basename()
		if uri != "Textures/" + name + ".png" or name.length() != 64 or not name.is_valid_hex_number(false):
			return ""
		if not _checked.has(uri):
			if _dir.is_link("Textures") or _png(_read(uri)) != name:
				return ""
			_checked[uri] = true
		return name
	if not _index(image.get("bufferView"), views.size()):
		return ""
	var view: Dictionary = views[image.bufferView]
	var start := 28 + data.decode_u32(12) + int(view.get("byteOffset", 0))
	return _png(data.slice(start, start + int(view.byteLength)))


# The engine can still open and decode external PNGs in discard mode.
# For a full material-cache hit, retain the same primitive slots but omit
# images and sampler references before importing the geometry.
static func _geometry_only(data: PackedByteArray, doc: Dictionary) -> PackedByteArray:
	for key in ["images", "textures", "samplers"]:
		doc.erase(key)
	for i in doc.materials.size():
		doc.materials[i] = {}
	var bytes := data.slice(0, 20)
	bytes.append_array(JSON.stringify(doc, "", false, true).to_utf8_buffer())
	while bytes.size() % 4:
		bytes.append(32)
	bytes.encode_u32(12, bytes.size() - 20)
	bytes.append_array(data.slice(20 + data.decode_u32(12)))
	bytes.encode_u32(8, bytes.size())
	return bytes


static func _take_mesh(imported: Node3D) -> ArrayMesh:
	if not imported:
		return null
	var parts := imported.find_children("*", "MeshInstance3D", true, false)
	if imported is MeshInstance3D:
		parts.append(imported)
	var mesh := parts[0].mesh as ArrayMesh if parts.size() == 1 else null
	imported.free()
	return mesh


func read_mesh(file: String, required_textures: int = 0) -> ArrayMesh:
	if file != file.get_file() or not file.ends_with(".glb"):
		return null
	if _bundled:
		return _take_mesh(Bundled.instantiate(Bundled.RUSTFIELD.path_join(file), required_textures))
	var data := _read(file)
	var doc := declaration(data)
	if doc.is_empty():
		return null
	var images := []
	for entry in doc.get("images", []):
		var id := _image_id(entry, doc.bufferViews, data)
		if id.is_empty():
			return null
		images.append(id)
	# Material reuse is only valid with matching maps, sampler, parameters
	# and vertex-colour mode. Keep the comparison exact, including floats.
	var layout := [images, doc.get("textures", []), doc.get("samplers", [])]
	var keys := []
	var reuse := true
	for p in doc.meshes[0].primitives:
		var key := JSON.stringify([layout, doc.materials[p.material], p.attributes.has("COLOR_0")], "", true, true)
		keys.append(key)
		reuse = reuse and _materials.has(key)
	var gltf := GLTFDocument.new()
	var state := GLTFState.new()
	if reuse:
		if not images.is_empty():
			data = _geometry_only(data, doc)
		state.handle_binary_image = GLTFState.HANDLE_BINARY_IMAGE_MODE_DISCARD_TEXTURES
	else:
		state.handle_binary_image = GLTFState.HANDLE_BINARY_IMAGE_MODE_EMBED_AS_UNCOMPRESSED
	if gltf.append_from_buffer(data, _dir.get_current_dir().path_join(file), state) != OK:
		return null
	var mesh := _take_mesh(gltf.generate_scene(state) as Node3D)
	if not mesh or keys.size() != mesh.get_surface_count():
		return null
	var ids := {}
	if not reuse:
		var textures := state.get_images()
		if textures.size() != images.size():
			return null
		for i in images.size():
			if not textures[i] is ImageTexture:
				return null
			ids[textures[i]] = images[i]
	for i in keys.size():
		if not _materials.has(keys[i]):
			var mat := mesh.surface_get_material(i) as BaseMaterial3D
			if not mat or not _share(mat, ids):
				return null
			_materials[keys[i]] = mat
		mesh.surface_set_material(i, _materials[keys[i]])
	return mesh


func _share(mat: BaseMaterial3D, ids: Dictionary) -> bool:
	for slot in TEXTURES:
		var tex := mat.get_texture(slot) as ImageTexture
		if not tex:
			continue
		if not ids.has(tex):
			return false
		var key: String = ids[tex]
		if not _textures.has(key):
			var image := tex.get_image()
			if not image or image.is_empty():
				return false
			if not image.has_mipmaps() and image.generate_mipmaps() == OK:
				tex.set_image(image)
			_textures[key] = tex
		mat.set_texture(slot, _textures[key])
	return true
