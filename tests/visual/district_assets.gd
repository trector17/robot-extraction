extends RefCounted
## Index once after the host has built its shared placements. This is an
## inventory of installed art, separate from the renderer's whole-frame counts.
const Pool := preload("res://tests/visual/review_resources.gd")
const MODES := ["auto", "full", "middle", "far"]
var mode := 0
var areas := {}
var _tiers := []
var _cache := {}


func attach(assets: Node3D, districts: Array, pool_materials: bool) -> Error:
	if not assets:
		return ERR_DOES_NOT_EXIST
	var pool := Pool.new()
	var shared := {}
	for area in districts:
		if areas.has(area.id) or area.views.size() < 2:
			return ERR_INVALID_DATA
		areas[area.id] = {"placements": 0, "models": {}, "triangles": [0, 0, 0], "surfaces": [0, 0, 0]}
	for node in assets.find_children("*", "Node3D", true, false):
		if not node.has_meta("review_asset"):
			continue
		var district := String(node.get_meta("district_id", ""))
		var name := String(node.get_meta("review_asset"))
		if name.is_empty() or not areas.has(district):
			push_error("Unassigned district asset: " + str(node.get_path()))
			return ERR_INVALID_DATA
		# The outdoor host already shares its decoded images. The hub also
		# shares meshes between actors but loads the three levels separately.
		if pool_materials and not shared.has(name):
			pool.share(node)
			shared[name] = true
		var result := _placement(node, areas[district], name)
		if result != OK:
			return result
	if pool_materials:
		return pool.build_mipmaps()
	return OK


func _measure(mesh: ArrayMesh) -> Dictionary:
	if not _cache.has(mesh):
		var tris := 0
		for i in mesh.get_surface_count():
			if mesh.surface_get_primitive_type(i) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var n := mesh.surface_get_array_index_len(i)
			tris += int((n if n > 0 else mesh.surface_get_array_len(i)) / 3.0)
		_cache[mesh] = {"surfaces": mesh.get_surface_count(), "triangles": tris}
	return _cache[mesh]


func _placement(node: Node3D, counts: Dictionary, asset: String) -> Error:
	var parts := node.find_children("*", "GeometryInstance3D", true, false)
	if node is GeometryInstance3D:
		parts.append(node)
	var levels := [0, 0, 0]
	var group := []
	var cutoff := 0.0
	for part in parts:
		if not part.has_meta("review_lod"):
			continue
		var level := int(part.get_meta("review_lod"))
		var mesh: ArrayMesh
		var copies := 1
		if part is MultiMeshInstance3D and part.multimesh:
			mesh = part.multimesh.mesh as ArrayMesh
			copies = part.multimesh.instance_count
		elif part is MeshInstance3D:
			mesh = part.mesh as ArrayMesh
		if not mesh or level < 0 or level > 2 or copies < 1:
			return ERR_INVALID_DATA
		var cost := _measure(mesh)
		levels[level] = maxi(levels[level], copies)
		counts.triangles[level] += cost.triangles * copies
		counts.surfaces[level] += cost.surfaces
		if level == 2:
			cutoff = maxf(cutoff, part.visibility_range_end)
		group.append({"part": part, "tier": level, "start": part.visibility_range_begin,
			"end": part.visibility_range_end, "visible": part.visible})
	if levels[0] == 0 or levels[0] != levels[1] or levels[0] != levels[2]:
		return ERR_INVALID_DATA
	for entry in group:
		entry.cutoff = cutoff
		_tiers.append(entry)
	counts.placements += levels[0]
	counts.models[asset] = counts.models.get(asset, 0) + levels[0]
	return OK


func select(detail: int) -> void:
	mode = detail
	for entry in _tiers:
		var part := entry.part as GeometryInstance3D
		# Keep each placement's outer limit even while inspecting a fixed tier.
		part.visibility_range_begin = entry.start if detail == 0 else 0.0
		part.visibility_range_end = entry.end if detail == 0 else entry.cutoff
		part.visible = entry.visible if detail == 0 else entry.tier == detail - 1


func check() -> bool:
	for entry in _tiers:
		var part := entry.part as GeometryInstance3D
		if mode == 0:
			if part.visible != entry.visible or part.visibility_range_begin != entry.start or part.visibility_range_end != entry.end:
				return false
		elif part.visible != (entry.tier == mode - 1) or part.visibility_range_begin != 0.0 or part.visibility_range_end != entry.cutoff:
			return false
	return not _tiers.is_empty()


## Optional --verify audit only. Reading texture data can stall a GPU.
## Include active per-actor overrides as well as the batched vegetation.
func resources() -> Dictionary:
	var materials := {}
	var textures := {}
	var size := 0
	var mips := 0
	for entry in _tiers:
		var part := entry.part as GeometryInstance3D
		var mesh: ArrayMesh = part.multimesh.mesh if part is MultiMeshInstance3D else part.mesh
		for i in mesh.get_surface_count():
			var material := part.material_override
			if not material:
				material = part.get_active_material(i) if part is MeshInstance3D else mesh.surface_get_material(i)
			if not material or materials.has(material):
				continue
			materials[material] = true
			for prop in material.get_property_list():
				if not (prop.usage & PROPERTY_USAGE_STORAGE) or prop.type != TYPE_OBJECT:
					continue
				var texture := material.get(prop.name) as Texture2D
				if not texture or textures.has(texture):
					continue
				var image := texture.get_image()
				if image and not image.is_empty():
					textures[texture] = true
					size += image.get_data_size()
					if image.has_mipmaps():
						mips += 1
	return {"meshes": _cache.size(), "materials": materials.size(), "textures": textures.size(),
		"mipmapped": mips, "image_bytes": size}
