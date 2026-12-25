class_name WorldProps
extends RefCounted
## Hand-modelled props that WorldGen scatters many times (car wrecks, tyres,
## drums). Models come from tools/blender/ as
##   art/props/<stem>.glb, _lod1.glb, _lod2.glb        geometry and UVs
##   art/props/<stem>_albedo.webp, _orm.webp, _normal.png
## and are drawn as MultiMesh batches, one per CELL_M square and detail level.
## Each instance can recolour the paint without a new material.
##
## WorldGen keeps its old code-built shape when has(stem) is false.

const DIR := "res://art/props/"
const SUFFIXES := ["", "_lod1", "_lod2"]
const SHADER := preload("res://scripts/visual/world_prop.gdshader")
## Distance is measured to the middle of the cell, so cells stay small.
const CELL_M := 16.0
const NEAR_M := 26.0
const MID_M := 62.0

static var _meshes := {}
static var _materials := {}
static var _present := {}

var _groups := {}   # [stem, Vector2i cell] -> {"poses": Array, "tints": Array}


static func _exists(path: String) -> bool:
	# A stale editor import can survive deletion of its source file.
	if FileAccess.file_exists("res://project.godot") and not FileAccess.file_exists(path):
		return false
	return ResourceLoader.exists(path)


## Is the complete model (three levels, three textures) in the build?
static func has(stem: String) -> bool:
	if not _present.has(stem):
		var ok := true
		for suffix: String in SUFFIXES:
			ok = ok and _exists(DIR + stem + suffix + ".glb")
		for map: String in ["_albedo.webp", "_orm.webp", "_normal.png"]:
			ok = ok and _exists(DIR + stem + map)
		_present[stem] = ok
	return _present[stem]


static func mesh(stem: String, level: int) -> Mesh:
	var key := stem + String(SUFFIXES[level])
	if not _meshes.has(key):
		var scene := (load(DIR + key + ".glb") as PackedScene).instantiate()
		var found := scene.find_children("*", "MeshInstance3D", true, false)
		_meshes[key] = (found[0] as MeshInstance3D).mesh if not found.is_empty() else null
		scene.free()
	return _meshes[key]


## `skin` swaps the colour map only: <stem>_<skin>_albedo.webp.
static func material(stem: String, skin: String = "") -> ShaderMaterial:
	var key := stem + "/" + skin
	if not _materials.has(key):
		var m := ShaderMaterial.new()
		m.shader = SHADER
		m.set_shader_parameter("albedo_map", load(DIR + stem + ("_" + skin if skin != "" else "") + "_albedo.webp"))
		m.set_shader_parameter("orm_map", load(DIR + stem + "_orm.webp"))
		m.set_shader_parameter("normal_map", load(DIR + stem + "_normal.png"))
		m.set_shader_parameter("wetness", SurfaceMats.wetness)
		SurfaceMats._world_mats.append(weakref(m))   # follows the rain
		_materials[key] = m
	return _materials[key]


func add(stem: String, pose: Transform3D, tint: Color = Color.WHITE, skin: String = "") -> void:
	var cell := Vector2i(floori(pose.origin.x / CELL_M), floori(pose.origin.z / CELL_M))
	var key := [stem, skin, cell]
	if not _groups.has(key):
		_groups[key] = {"poses": [], "tints": []}
	_groups[key].poses.append(pose)
	_groups[key].tints.append(tint)


func count(stem: String) -> int:
	var n := 0
	for key: Array in _groups:
		if key[0] == stem:
			n += (_groups[key].poses as Array).size()
	return n


## Adds every batch under `root`. Call once, when the layout is final.
func commit(root: Node3D) -> void:
	if _groups.is_empty():
		return
	var holder := Node3D.new()
	holder.name = "WorldProps"
	root.add_child(holder)
	for key: Array in _groups:
		var stem: String = key[0]
		var poses: Array = _groups[key].poses
		var tints: Array = _groups[key].tints
		var box: AABB = poses[0] * mesh(stem, 0).get_aabb()
		for pose: Transform3D in poses:
			box = box.merge(pose * mesh(stem, 0).get_aabb())
		var size := mesh(stem, 0).get_aabb().get_longest_axis_size()
		var far := maxf(MID_M + 20.0, DrawDistance.end_for(size, DrawDistance.meters()))
		var ends := [NEAR_M, MID_M, far]
		for level in 3:
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.use_colors = true
			batch.mesh = mesh(stem, level)
			batch.instance_count = poses.size()
			for i in poses.size():
				# Batch origin sits in the cell, so distances are per cell.
				batch.set_instance_transform(i, Transform3D((poses[i] as Transform3D).basis, (poses[i] as Transform3D).origin - box.get_center()))
				batch.set_instance_color(i, tints[i])
			var node := MultiMeshInstance3D.new()
			node.name = "%s_%d_%d_L%d" % [stem, key[2].x, key[2].y, level]
			node.multimesh = batch
			node.material_override = material(stem, key[1])
			node.position = box.get_center()
			node.custom_aabb = AABB(box.size * -0.5, box.size)
			node.visibility_range_begin = 0.0 if level == 0 else ends[level - 1]
			node.visibility_range_end = ends[level]
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if level < 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.set_meta("no_auto_surface", true)
			node.set_meta("world_prop", stem)
			holder.add_child(node, true)
	_groups.clear()
