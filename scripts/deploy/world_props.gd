class_name WorldProps
extends RefCounted
## Hand-modelled props that WorldGen scatters many times (car wrecks, tyres,
## drums). Models come from tools/blender/ as
##   art/props/<stem>.glb, _lod1.glb, _lod2.glb        geometry and UVs
##   art/props/<stem>_albedo.webp, _orm.webp, _normal.png
## and are drawn as MultiMesh batches, one per CELL_M square and detail level (View).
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
## Tyres are small, many and all tread: they hand over sooner than a car.
const SOONER := {"tyre": 0.62, "wheel": 0.62, "drum": 0.8}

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
	_groups[key].tints.append(tint.srgb_to_linear())   # instance colours are read as they are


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
	var view := View.new()
	view.name = "WorldProps"
	for key: Array in _groups:
		var stem: String = key[0]
		var poses: Array = _groups[key].poses
		var tints: Array = _groups[key].tints
		var box: AABB = poses[0] * mesh(stem, 0).get_aabb()
		for pose: Transform3D in poses:
			box = box.merge(pose * mesh(stem, 0).get_aabb())
		var size := mesh(stem, 0).get_aabb().get_longest_axis_size()
		var far := maxf(MID_M + 20.0, DrawDistance.end_for(size, DrawDistance.meters()))
		var near: float = SOONER.get(stem, 1.0)
		var ends := [0.0, NEAR_M * near, MID_M * near, far]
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
			view.batches.append({"stem": stem, "level": level, "multimesh": batch, "material": material(stem, key[1]),
				"at": box.get_center(), "box": AABB(box.size * -0.5, box.size), "from": ends[level], "to": ends[level + 1]})
	root.add_child(view)
	_groups.clear()


## Draws the batches straight through the RenderingServer. A big map has about
## a thousand cells times three levels: as nodes they would double the size of
## the raid's scene tree for props that never move.
class View extends Node3D:
	var batches: Array[Dictionary] = []
	var _rids: Array[RID] = []

	func count(stem: String) -> int:
		var n := 0
		for b in batches:
			if b.stem == stem and b.level == 0:
				n += (b.multimesh as MultiMesh).instance_count
		return n

	func _enter_tree() -> void:
		for b in batches:
			var rid := RenderingServer.instance_create2((b.multimesh as MultiMesh).get_rid(), get_world_3d().scenario)
			RenderingServer.instance_set_transform(rid, global_transform * Transform3D(Basis(), b.at))
			RenderingServer.instance_set_custom_aabb(rid, b.box)
			RenderingServer.instance_geometry_set_material_override(rid, (b.material as Material).get_rid())
			RenderingServer.instance_geometry_set_visibility_range(rid, b.from, b.to, 0.0, 0.0, RenderingServer.VISIBILITY_RANGE_FADE_DISABLED)
			RenderingServer.instance_geometry_set_cast_shadows_setting(rid,
				RenderingServer.SHADOW_CASTING_SETTING_ON if b.level < 2 else RenderingServer.SHADOW_CASTING_SETTING_OFF)
			_rids.append(rid)
		_show()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_VISIBILITY_CHANGED:
			_show()

	func _show() -> void:
		for rid in _rids:
			RenderingServer.instance_set_visible(rid, is_visible_in_tree())

	func _exit_tree() -> void:
		for rid in _rids:
			RenderingServer.free_rid(rid)
		_rids.clear()
