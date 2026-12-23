extends RefCounted
## A missing or incompatible tier leaves that whole prop in its original
## state. Only the bundled catalogue can supply imported Godot scenes.

const Bundled := preload("res://scripts/visual/district_model.gd")
const Appearance := preload("res://scripts/hub/visual/pilot_appearance.gd")
# Number of distinct PNGs referenced by the full, middle and far GLBs.
const ASSETS := {
	"pilot": [7, 0, 0], "shift_tech": [4, 0, 0], "relay_bench": [14, 14, 14],
	"grid_mechanic": [4, 0, 0], "charge_post": [6, 0, 0], "link_chair": [8, 2, 0],
	"seated_pilot": [7, 0, 0], "parts_case": [4, 4, 4], "bridge_hoist": [4, 4, 4],
	"station_clock": [4, 4, 4], "ring_emblem": [4, 4, 4], "casino_portal": [4, 4, 4],
	"vendor_rack": [4, 4, 4], "arcade_cabinet": [4, 4, 4], "speaker_stack": [4, 4, 4],
	"skewer_stand": [4, 4, 4], "food_truck": [4, 4, 4],
}
const SUFFIXES := ["", "_lod1", "_lod2"]
const MAX_FILE_BYTES := 24 * 1024 * 1024
const MAX_JSON_BYTES := 2 * 1024 * 1024
const MAX_TOTAL_BYTES := 640 * 1024 * 1024

var _bundled := false
var _dir: DirAccess
var _templates := {}
var _missing := {}
var _bytes := 0
var _materials := {}
var _declaration := {}


func open(folder: String) -> Error:
	_bundled = folder == Bundled.HUB
	if _bundled:
		return OK
	var path := folder.replace("\\", "/")
	if not path.is_absolute_path() or "://" in path or path.begins_with("//") or ".." in path.split("/"):
		return ERR_INVALID_PARAMETER
	path = path.simplify_path()
	if path == "/" or path.ends_with(":/"):
		return ERR_INVALID_PARAMETER
	path = path.trim_suffix("/")
	if path.get_file().is_empty() or not DirAccess.dir_exists_absolute(path):
		return ERR_FILE_BAD_PATH
	_dir = DirAccess.open(path)
	return OK if _dir else ERR_CANT_OPEN


# Check the fixed Blender binary envelope before handing any bytes to glTF.
# pack_review.py also supports content-addressed PNG/JPEG files under Textures.
func _valid(data: PackedByteArray) -> bool:
	if data.size() < 28 or data.decode_u32(0) != 0x46546c67 or data.decode_u32(4) != 2:
		return false
	var n := data.decode_u32(12)
	if n > MAX_JSON_BYTES or n + 28 > data.size() or data.decode_u32(16) != 0x4e4f534a:
		return false
	if data.decode_u32(8) != data.size() or data.decode_u32(n + 24) != 0x004e4942 or data.decode_u32(n + 20) + n + 28 != data.size():
		return false
	var doc: Variant = JSON.parse_string(data.slice(20, 20 + n).get_string_from_utf8())
	if not doc is Dictionary or not doc.get("buffers") is Array or doc.buffers.size() != 1:
		return false
	if not doc.buffers[0] is Dictionary or doc.buffers[0].has("uri") or not doc.get("images", []) is Array:
		return false
	for image in doc.get("images", []):
		if not image is Dictionary:
			return false
		if not image.has("uri"):
			continue
		if not image.uri is String or not _local_image(image.uri):
			return false
	_declaration = doc
	return true


func _local_image(uri: String) -> bool:
	var file := uri.get_file()
	if uri != "Textures/" + file or file.get_extension() not in ["png", "jpg"]:
		return false
	if file.get_basename().length() != 64 or not file.get_basename().is_valid_hex_number(false):
		return false
	if _dir.is_link("Textures") or _dir.is_link(uri):
		return false
	var texture := FileAccess.open(_dir.get_current_dir().path_join(uri), FileAccess.READ)
	if not texture or texture.get_length() > MAX_FILE_BYTES:
		return false
	_bytes += texture.get_length()
	return _bytes <= MAX_TOTAL_BYTES


# The district models share two atlases at all three distances. Compare
# the encoded image content (or the validated pack filename), sampler and
# material declarations and the surface layout before reusing a material.
func _material_keys(data: PackedByteArray) -> Array:
	var images := []
	for image in _declaration.get("images", []):
		if image.has("uri"):
			images.append(image.uri)
			continue
		var index := int(image.get("bufferView", -1))
		var views: Variant = _declaration.get("bufferViews")
		if not views is Array or index < 0 or index >= views.size() or not views[index] is Dictionary:
			return []
		var start := 28 + data.decode_u32(12) + int(views[index].get("byteOffset", 0))
		var end := start + int(views[index].get("byteLength", 0))
		if start < 28 or end > data.size() or end <= start:
			return []
		var digest := HashingContext.new()
		digest.start(HashingContext.HASH_SHA256)
		digest.update(data.slice(start, end))
		images.append(digest.finish().hex_encode())
	if images.is_empty():
		return []
	var meshes: Variant = _declaration.get("meshes")
	var materials: Variant = _declaration.get("materials")
	if not meshes is Array or meshes.size() != 1 or not meshes[0] is Dictionary or not materials is Array:
		return []
	var layout := [images, _declaration.get("textures", []), _declaration.get("samplers", [])]
	var keys := []
	for surface in meshes[0].get("primitives", []):
		if not surface is Dictionary or not surface.get("attributes") is Dictionary:
			return []
		var index := int(surface.get("material", -1))
		if index < 0 or index >= materials.size():
			return []
		keys.append([layout, materials[index], surface.attributes.has("COLOR_0")])
	return keys


func _read(file: String, required_textures: int) -> Node3D:
	if _bundled:
		return Bundled.instantiate(Bundled.HUB.path_join(file), required_textures)
	if not _dir.file_exists(file) or _dir.is_link(file):
		return null
	var input := FileAccess.open(_dir.get_current_dir().path_join(file), FileAccess.READ)
	if not input or input.get_length() > MAX_FILE_BYTES:
		return null
	_bytes += input.get_length()
	if _bytes > MAX_TOTAL_BYTES:
		return null
	var bytes := input.get_buffer(input.get_length())
	if not _valid(bytes):
		return null
	var keys := _material_keys(bytes)
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	state.handle_binary_image = GLTFState.HANDLE_BINARY_IMAGE_MODE_EMBED_AS_UNCOMPRESSED
	if not keys.is_empty() and keys.all(func(k: Array) -> bool: return _materials.has(k)):
		state.handle_binary_image = GLTFState.HANDLE_BINARY_IMAGE_MODE_DISCARD_TEXTURES
	if doc.append_from_buffer(bytes, _dir.get_current_dir().path_join(file), state) != OK:
		return null
	for texture in state.get_images():
		if texture is ImageTexture:
			var image := texture.get_image()
			if image and not image.has_mipmaps() and image.generate_mipmaps() == OK:
				texture.set_image(image)
	var level := doc.generate_scene(state) as Node3D
	if not level:
		return null
	# An artist's export cannot introduce extra lights, cameras, collisions
	# or click targets into the live hub.
	for node in level.find_children("*", "", true, false):
		if node.get_class() not in ["Node3D", "MeshInstance3D", "Skeleton3D", "AnimationPlayer", "BoneAttachment3D"]:
			level.free()
			return null
	if not keys.is_empty():
		var parts := level.find_children("*", "MeshInstance3D", true, false)
		if parts.size() != 1 or not parts[0].mesh or parts[0].mesh.get_surface_count() != keys.size():
			level.free()
			return null
		var mesh := parts[0].mesh as Mesh
		for i in keys.size():
			var material := mesh.surface_get_material(i)
			mesh.surface_set_material(i, _materials.get_or_add(keys[i], material))
	return level


func _load_all(stem: String, clip: StringName) -> Node3D:
	var result := Node3D.new()
	result.name = stem.to_pascal_case()
	var bounds := AABB()
	var chosen := clip
	for tier in SUFFIXES.size():
		var level := _read(stem + SUFFIXES[tier] + ".glb", ASSETS[stem][tier])
		if not level:
			result.free()
			return null
		level.name = "Level%d" % tier
		result.add_child(level)
		var players := level.find_children("*", "AnimationPlayer", true, false)
		var parts := level.find_children("*", "MeshInstance3D", true, false)
		# Each level is one joined mesh on a common origin. Requiring a
		# common centre keeps Godot's distance cutovers coincident.
		if parts.size() != 1 or not parts[0].mesh or players.size() > 1:
			result.free()
			return null
		if tier == 0 and chosen == &"" and players.size() == 1:
			var clips: PackedStringArray = players[0].get_animation_list()
			if clips.size() == 1:
				chosen = clips[0]
		if players.size() != int(chosen != &"") or (chosen != &"" and not players[0].has_animation(chosen)):
			result.free()
			return null
		if stem in ["pilot", "grid_mechanic"] and not _valid_rig(level, stem):
			result.free()
			return null
		if stem == "grid_mechanic" and not players[0].has_animation("Off_Duty"):
			result.free()
			return null
		if stem == "pilot" and not players[0].has_animation("Pilot_Walk"):
			result.free()
			return null
		var part := parts[0] as MeshInstance3D
		var box := part.mesh.get_aabb()
		bounds = box if tier == 0 else bounds.merge(box)
		part.set_meta("review_lod", tier)
		part.set_meta("no_auto_surface", true)
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if tier < 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Allow for the travelling inspector, raised hoods and moving hooks.
	if chosen != &"":
		bounds = bounds.grow(0.35)
	var ranges := [0.0, 6.0, 15.0, 55.0] if stem in ["pilot", "seated_pilot", "shift_tech", "grid_mechanic"] else [0.0, 9.0, 24.0, 85.0]
	for part: MeshInstance3D in result.find_children("*", "MeshInstance3D", true, false):
		var tier: int = part.get_meta("review_lod")
		part.custom_aabb = bounds
		part.visibility_range_begin = ranges[tier]
		part.visibility_range_end = ranges[tier + 1]
		part.visibility_range_begin_margin = 0.0
		part.visibility_range_end_margin = 0.0
	result.set_meta("review_asset", stem)
	result.set_meta("district_clip", chosen)
	return result


# The cook and arcade poses depend on these specific arm chains.
func _valid_rig(level: Node3D, stem: String) -> bool:
	var rigs := level.find_children("*", "Skeleton3D", true, false)
	if rigs.size() != 1:
		return false
	if stem == "pilot":
		for bone in ["Head", "UpperArm.R", "Forearm.R", "Hand.R", "UpperArm.L", "Forearm.L", "Hand.L"]:
			if rigs[0].find_bone(bone) < 0:
				return false
	return true


# Instances share geometry, skin, maps and animation tracks. Only the
# playback cursor and skeleton pose are per placement.
func make(stem: String, clip: StringName = &"", look: String = "original") -> Node3D:
	if (not _bundled and not _dir) or stem not in ASSETS or stem in _missing:
		return null
	if not _templates.has(stem):
		var scene := _load_all(stem, clip)
		if not scene:
			_missing[stem] = true
			return null
		_templates[stem] = scene
	var key := stem
	if look != "original":
		key += "_" + look
		if not _templates.has(key):
			var variation := _templates[stem].duplicate() as Node3D
			if Appearance.apply(variation.get_children(), look) != OK:
				variation.free()
				return null
			_templates[key] = variation
	return _templates[key].duplicate() as Node3D


func close() -> void:
	for scene in _templates.values():
		scene.free()
	_templates.clear()
	_materials.clear()
	_declaration.clear()
	_bundled = false
	_dir = null
