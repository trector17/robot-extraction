extends RefCounted
## Optional colours for the unhelmeted pilot. Pass the GLTFDocument roots
## of the active figure, including any hidden distance levels. No saved data.

const LOOKS := ["original", "navy", "moss", "bone"]
const PROFILES := {
	"navy": {"skin": 5, "hair_color": 0, "jacket": 1},
	"moss": {"skin": 1, "hair_color": 2, "jacket": 3},
	"bone": {"skin": 3, "hair_color": 4, "jacket": 5},
}
const SOURCE := &"_pilot_appearance_source"
const PARTS := ["Pilot_Jacket", "Pilot_Jacket_LOD1", "Pilot_Jacket_LOD2"]
const SEATED := ["Seated_Pilot", "Seated_Pilot_LOD1", "Seated_Pilot_LOD2"]
const JACKET_JOINTS := [&"Hips", &"Spine", &"Chest", &"UpperArm.L", &"UpperArm.R", &"Forearm.L", &"Forearm.R"]

# The GLB stores lower-level pigments as linear RGB bytes, not sRGB swatches.
const COAT := 0xb22002
const SKIN := 0x9b4220
const BROW := 0x080100
const ROOT := 0x090201
const LOCK := 0x130603
const CREASE := 0x230604
const DYES := {
	"Pilot_Waxed cotton": COAT,
	"Pilot_Complexion": SKIN,
	"Pilot_Brows": BROW,
	"Pilot_Hair": ROOT,
	"Pilot_Chestnut": LOCK,
	"Pilot_Crease": CREASE,
}


## Change all levels together. Return an error without changing any model
## if the set contains an unknown mesh, incompatible revision or other actor.
static func apply(roots: Array, look_id: String) -> Error:
	if look_id not in LOOKS or roots.is_empty() or roots.size() > 3:
		return ERR_INVALID_PARAMETER
	return _apply(roots, {} if look_id == "original" else _pigments(PROFILES[look_id]))


## Colour the figure from a saved pilot profile: jacket, skin and hair colour.
## The other creator choices (body width, outfit, hair style, headset and so
## on) have no mesh on this model yet and stay saved in the profile.
static func apply_profile(roots: Array, profile: Dictionary) -> Error:
	if roots.is_empty() or roots.size() > 3:
		return ERR_INVALID_PARAMETER
	return _apply(roots, _pigments(profile))


static func _apply(roots: Array, palette: Dictionary) -> Error:
	var changes := {}
	var family := []
	for root: Node3D in roots:
		if not is_instance_valid(root):
			return ERR_INVALID_PARAMETER
		var parts := root.find_children("*", "MeshInstance3D", true, false)
		if parts.size() != 1:
			return ERR_INVALID_DATA
		var part := parts[0] as MeshInstance3D
		if family.is_empty():
			family = SEATED if String(part.name) in SEATED else PARTS
		var level := family.find(String(part.name))
		if level < 0 or not part.skin or part.material_override or changes.has(part):
			return ERR_INVALID_DATA
		var source := part.get_meta(SOURCE, part.mesh) as ArrayMesh
		if not source or source.get_surface_count() != [22, 3, 2][level]:
			return ERR_INVALID_DATA
		var binds := _jacket_binds(part)
		if binds.is_empty():
			return ERR_INVALID_DATA
		var replacement := source if palette.is_empty() else _variant(source, palette, level, binds)
		if not replacement:
			return ERR_INVALID_DATA
		changes[part] = replacement
	for part: MeshInstance3D in changes:
		_swap(part, changes[part])
	return OK


## Colour the separate pieces of the player's assembled pilot (see
## pilot_pieces.gd). Each part is a MeshInstance3D carrying the meta
## `pilot_piece` (its file id) and `pilot_level` (0 to 2). The shared coat
## dye follows the top (jacket: the cloth only, the trim keeps its orange;
## hoodie: all of its cloth). Trousers, boots, gloves and headset keep the
## look they were authored with.
const PIECE_ID := &"pilot_piece"
const PIECE_LEVEL := &"pilot_level"
const COAT_ALL := ["outfit_hoodie"]
const COAT_MASKED := ["outfit_jacket"]
const SKIN_PIECES := ["base"]
const HAIR_PIECES := ["hair_swept"]
static var _piece_cache := {}


static func apply_pieces(parts: Array, profile: Dictionary) -> Error:
	var palette := _pigments(profile)
	var signature := ""
	for key in palette:
		signature += "%x=%s;" % [key, (palette[key] as Color).to_html()]
	for part: MeshInstance3D in parts:
		var id := String(part.get_meta(PIECE_ID, ""))
		var level := int(part.get_meta(PIECE_LEVEL, 0))
		var source := part.mesh as ArrayMesh
		if id == "" or source == null or part.skin == null:
			return ERR_INVALID_DATA
		var recolour := id in COAT_ALL or id in COAT_MASKED or id in SKIN_PIECES or id in HAIR_PIECES
		if not recolour:
			continue
		var key := "%s|%d|%s" % [id, level, signature]
		if not _piece_cache.has(key):
			var binds := PackedByteArray()
			if id in COAT_MASKED:
				binds = _jacket_binds(part)
			elif id in COAT_ALL:
				binds.resize(part.skin.get_bind_count())
				binds.fill(1)
			if (id in COAT_MASKED or id in COAT_ALL) and binds.is_empty():
				return ERR_INVALID_DATA
			var made := _piece_variant(source, id, level, palette, binds)
			if made == null:
				return ERR_INVALID_DATA
			_piece_cache[key] = made
		part.mesh = _piece_cache[key]
	return OK


static func _piece_variant(source: ArrayMesh, id: String, level: int, palette: Dictionary, binds: PackedByteArray) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	mesh.resource_name = source.resource_name
	for b in source.get_blend_shape_count():
		mesh.add_blend_shape(source.get_blend_shape_name(b))
	mesh.blend_shape_mode = source.blend_shape_mode
	var keys: Array = []
	if id in COAT_ALL or id in COAT_MASKED:
		keys = [COAT]
	elif id in SKIN_PIECES:
		keys = [SKIN, BROW, CREASE]
	else:
		keys = [ROOT, LOCK]
	for i in source.get_surface_count():
		var arrays := source.surface_get_arrays(i)
		var mat := source.surface_get_material(i) as BaseMaterial3D
		var label := source.surface_get_name(i)
		if mat == null:
			return null
		if level == 0:
			match label:
				"Pilot_Waxed cotton":
					if id in COAT_ALL or id in COAT_MASKED:
						mat = mat.duplicate() as BaseMaterial3D
						if not _cloth(arrays, mat, palette[COAT], binds):
							return null
				"Pilot_Complexion":
					mat = _scaled(mat, palette[SKIN], "cf936c")
				"Pilot_Chestnut":
					mat = _scaled(mat, palette[LOCK], "503025")
				"Pilot_Brows":
					mat = _flat(mat, palette[BROW])
				"Pilot_Hair":
					mat = _flat(mat, palette[ROOT])
				"Pilot_Crease":
					mat = _flat(mat, palette[CREASE])
		elif label == "ST_Crowd cloth":
			if not _piece_crowd(arrays, palette, keys, binds, id in COAT_ALL or id in COAT_MASKED):
				return null
		mesh.add_surface_from_arrays(source.surface_get_primitive_type(i), arrays, source.surface_get_blend_shape_arrays(i))
		mesh.surface_set_material(i, mat)
		mesh.surface_set_name(i, label)
	return mesh


static func _scaled(mat: BaseMaterial3D, target: Color, base_hex: String) -> BaseMaterial3D:
	var out := mat.duplicate() as BaseMaterial3D
	out.albedo_color = (target / Color(base_hex).srgb_to_linear()).linear_to_srgb()
	return out


static func _flat(mat: BaseMaterial3D, target: Color) -> BaseMaterial3D:
	var out := mat.duplicate() as BaseMaterial3D
	out.albedo_color = target.linear_to_srgb()
	return out


static func _piece_crowd(arrays: Array, palette: Dictionary, keys: Array, binds: PackedByteArray, masked: bool) -> bool:
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var jacket := PackedByteArray()
	if masked:
		jacket = _jacket_mask(arrays, binds)
		if jacket.size() != colors.size():
			return false
	for i in colors.size():
		var dye := colors[i].to_rgba32() >> 8
		if dye in keys and (not masked or jacket[i]):
			colors[i] = palette[dye]
	arrays[Mesh.ARRAY_COLOR] = colors
	return true


static func _pigments(profile: Dictionary) -> Dictionary:
	var look := PilotModel.look_from_profile(profile)
	var skin: Color = look.skin
	var hair: Color = look.hair_color
	# Keep the roots, brow and lip seam darker than their surroundings.
	return {
		COAT: look.jacket.srgb_to_linear(),
		SKIN: skin.srgb_to_linear(),
		ROOT: hair.darkened(0.18).srgb_to_linear(),
		LOCK: hair.lightened(0.045).srgb_to_linear(),
		BROW: hair.darkened(0.43).srgb_to_linear(),
		CREASE: (skin * Color(0.5, 0.34, 0.33)).srgb_to_linear(),
	}


# In the seated bind, pocket tops reach the waist and the headset overlaps
# the sleeves in height. Resolve the imported skin's own joint indices.
static func _jacket_binds(part: MeshInstance3D) -> PackedByteArray:
	var mask := PackedByteArray()
	var rig := part.get_node_or_null(part.skeleton) as Skeleton3D
	for index in part.skin.get_bind_count():
		var joint := part.skin.get_bind_name(index)
		if joint.is_empty():
			var bone := part.skin.get_bind_bone(index)
			if not rig or bone < 0 or bone >= rig.get_bone_count():
				return PackedByteArray()
			joint = rig.get_bone_name(bone)
		mask.append(1 if joint in JACKET_JOINTS else 0)
	return mask if mask.count(1) == JACKET_JOINTS.size() else PackedByteArray()


static func _jacket_mask(arrays: Array, binds: PackedByteArray) -> PackedByteArray:
	# All six review exports use four influences. The elbow blends between
	# two sleeve bones, so sum all jacket influences at each vertex.
	var count: int = arrays[Mesh.ARRAY_VERTEX].size()
	var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var mask := PackedByteArray()
	if joints.size() != count * 4 or weights.size() != joints.size():
		return mask
	mask.resize(count)
	for i in count:
		var cloth := 0.0
		for k in range(i * 4, i * 4 + 4):
			if joints[k] < 0 or joints[k] >= binds.size():
				return PackedByteArray()
			if binds[joints[k]]:
				cloth += weights[k]
		mask[i] = 1 if cloth > 0.5 else 0
	return mask


static func _cloth(arrays: Array, mat: BaseMaterial3D, color: Color, binds: PackedByteArray) -> bool:
	var jacket := _jacket_mask(arrays, binds)
	if jacket.is_empty():
		return false
	# The jacket, knee pockets and headset trim share one orange weave.
	# Put a per-channel gain on the material, then mask it at each vertex.
	# Quantize the reciprocal to the mesh's 8-bit colour grid so the trim
	# resolves back to the exact authored texture, even for a blue jacket.
	var ratio := color / Color("d96421").srgb_to_linear()
	var trim := Color.WHITE
	for i in 3:
		trim[i] = floorf(255.0 / maxf(1.0, ratio[i])) / 255.0
	var coat := ratio * trim
	mat.albedo_color = (Color.WHITE / trim).linear_to_srgb()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = false
	var colors := PackedColorArray()
	colors.resize(jacket.size())
	for i in jacket.size():
		colors[i] = coat if jacket[i] else trim
	arrays[Mesh.ARRAY_COLOR] = colors
	return true


static func _crowd(arrays: Array, palette: Dictionary, binds: PackedByteArray) -> bool:
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var jacket := _jacket_mask(arrays, binds)
	if jacket.size() != colors.size():
		return false
	var found := {}
	for i in colors.size():
		var dye := colors[i].to_rgba32() >> 8
		if palette.has(dye) and (dye != COAT or jacket[i]):
			colors[i] = palette[dye]
			found[dye] = true
	arrays[Mesh.ARRAY_COLOR] = colors
	return found.size() == palette.size()


static func _variant(source: ArrayMesh, palette: Dictionary, level: int, binds: PackedByteArray) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	mesh.resource_name = source.resource_name
	var found := 0
	for i in source.get_surface_count():
		var arrays := source.surface_get_arrays(i)
		var mat := source.surface_get_material(i) as BaseMaterial3D
		var label := source.surface_get_name(i)
		if not mat:
			return null
		if level == 0 and DYES.has(label):
			var dye: int = DYES[label]
			var target: Color = palette[dye]
			mat = mat.duplicate() as BaseMaterial3D
			match dye:
				COAT:
					if not _cloth(arrays, mat, target, binds):
						return null
				SKIN, LOCK:
					var base := Color("cf936c") if dye == SKIN else Color("503025")
					mat.albedo_color = (target / base.srgb_to_linear()).linear_to_srgb()
				_:
					mat.albedo_color = target.linear_to_srgb()
			found += 1
		elif level > 0 and label == "ST_Crowd cloth":
			if not _crowd(arrays, palette, binds):
				return null
			found += 1
		mesh.add_surface_from_arrays(source.surface_get_primitive_type(i), arrays)
		mesh.surface_set_material(i, mat)
		mesh.surface_set_name(i, label)
	if found != (DYES.size() if level == 0 else 1):
		return null
	mesh.shadow_mesh = source.shadow_mesh
	return mesh


static func _swap(part: MeshInstance3D, replacement: ArrayMesh) -> void:
	if part.mesh == replacement:
		return
	var source := part.get_meta(SOURCE, part.mesh) as ArrayMesh
	if replacement == source:
		part.remove_meta(SOURCE)
	else:
		part.set_meta(SOURCE, source)
	# Optional review lighting supplies per-instance texture filters. Keep
	# those filters while changing the underlying pigment, even mid-clip.
	var overrides := {}
	for i in source.get_surface_count():
		var current := part.get_surface_override_material(i) as BaseMaterial3D
		if not current:
			continue
		var next := replacement.surface_get_material(i) as BaseMaterial3D
		if current.albedo_texture and DYES.has(source.surface_get_name(i)):
			next = next.duplicate() as BaseMaterial3D
			next.texture_filter = current.texture_filter
			overrides[i] = next
		else:
			overrides[i] = current
	part.mesh = replacement
	for i in overrides:
		part.set_surface_override_material(i, overrides[i])
