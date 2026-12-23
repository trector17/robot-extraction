extends RefCounted
## Review-only colours for the unhelmeted pilot. Pass the GLTFDocument roots
## of the active figure, including any hidden distance levels. No saved data.

const LOOKS := ["original", "navy", "moss", "bone"]
const PROFILES := {
	"navy": {"skin": 5, "hair_color": 0, "jacket": 1},
	"moss": {"skin": 1, "hair_color": 2, "jacket": 3},
	"bone": {"skin": 3, "hair_color": 4, "jacket": 5},
}
const SOURCE := &"_pilot_appearance_source"
const PARTS := ["Pilot_Jacket", "Pilot_Jacket_LOD1", "Pilot_Jacket_LOD2"]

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
	var palette := {} if look_id == "original" else _pigments(PROFILES[look_id])
	var changes := {}
	for root: Node3D in roots:
		if not is_instance_valid(root):
			return ERR_INVALID_PARAMETER
		var parts := root.find_children("*", "MeshInstance3D", true, false)
		if parts.size() != 1:
			return ERR_INVALID_DATA
		var part := parts[0] as MeshInstance3D
		var level := PARTS.find(String(part.name))
		if level < 0 or not part.skin or part.material_override or changes.has(part):
			return ERR_INVALID_DATA
		var source := part.get_meta(SOURCE, part.mesh) as ArrayMesh
		if not source or source.get_surface_count() != [22, 3, 2][level]:
			return ERR_INVALID_DATA
		var replacement := source if palette.is_empty() else _variant(source, palette, level)
		if not replacement:
			return ERR_INVALID_DATA
		changes[part] = replacement
	for part: MeshInstance3D in changes:
		_swap(part, changes[part])
	return OK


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


static func _jacket(y: float) -> bool:
	# Only base-mesh coordinates matter. Both the shoulder-to-cuff panels and
	# the jacket hem lie between the leg pockets and the headset cushions.
	return y > 0.83 and y < 1.56


static func _cloth(arrays: Array, mat: BaseMaterial3D, color: Color) -> void:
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
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors := PackedColorArray()
	colors.resize(positions.size())
	for i in positions.size():
		colors[i] = coat if _jacket(positions[i].y) else trim
	arrays[Mesh.ARRAY_COLOR] = colors


static func _crowd(arrays: Array, palette: Dictionary) -> bool:
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var found := {}
	for i in colors.size():
		var dye := colors[i].to_rgba32() >> 8
		if palette.has(dye) and (dye != COAT or _jacket(positions[i].y)):
			colors[i] = palette[dye]
			found[dye] = true
	arrays[Mesh.ARRAY_COLOR] = colors
	return found.size() == palette.size()


static func _variant(source: ArrayMesh, palette: Dictionary, level: int) -> ArrayMesh:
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
					_cloth(arrays, mat, target)
				SKIN, LOCK:
					var base := Color("cf936c") if dye == SKIN else Color("503025")
					mat.albedo_color = (target / base.srgb_to_linear()).linear_to_srgb()
				_:
					mat.albedo_color = target.linear_to_srgb()
			found += 1
		elif level > 0 and label == "ST_Crowd cloth":
			if not _crowd(arrays, palette):
				return null
			found += 1
		mesh.add_surface_from_arrays(source.surface_get_primitive_type(i), arrays)
		mesh.surface_set_material(i, mat)
		mesh.surface_set_name(i, label)
	if found != (DYES.size() if level == 0 else 1):
		return null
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
