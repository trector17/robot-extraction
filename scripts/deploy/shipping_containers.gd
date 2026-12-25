class_name ShippingContainers
extends RefCounted
## The raid maps' shipping containers: one model per length (6.1 m and
## 12.2 m), ten company liveries, and rust, wear and fading of their own for
## every box. Models and textures come from tools/blender/build_containers.py
## and tools/blender/paint_containers.py (see docs/shipping-containers.md).
##
## WorldGen records each box with add() while it lays out the map and calls
## commit() at the end. The livery is picked then, when all neighbours are
## known, so touching boxes never match. Nothing here uses the layout's random
## streams. If a file is missing, available() is false and WorldGen draws its
## old code-built boxes.

const DIR := "res://art/containers/"
const SHADER := preload("res://scripts/visual/shipping_container.gdshader")
const STEMS := {6.1: "container_20", 12.2: "container_40"}
const SUFFIXES := ["", "_lod1", "_lod2"]
const MAPS := {"base_map": "_base.webp", "fields_map": "_fields.webp", "orm_map": "_orm.webp", "normal_map": "_normal.png"}
const HEIGHT_M := 2.6

## Same order as LIVERIES in paint_containers.py: name, body paint, how far
## rust and wear have got on this company's boxes (0..1).
const LIVERIES := [
	["rustfield", Color8(47, 48, 50), 0.80, 0.74],
	["oxbow", Color8(31, 64, 112), 0.62, 0.58],
	["tallowgate", Color8(190, 187, 174), 0.54, 0.50],
	["brackwater", Color8(122, 50, 32), 0.72, 0.70],
	["greenmast", Color8(40, 86, 55), 0.60, 0.56],
	["selene", Color8(30, 102, 106), 0.54, 0.50],
	["hollis", Color8(192, 139, 30), 0.66, 0.66],
	["pike", Color8(172, 80, 36), 0.64, 0.62],
	["nullport", Color8(136, 143, 147), 0.58, 0.54],
	["cinderhook", Color8(94, 35, 52), 0.62, 0.58],
]
## The Red Yard's dust, on top of the livery.
const RED_DUST := Color(0.93, 0.76, 0.70)

const CELL_M := 16.0
const NEAR_M := 26.0
const MID_M := 60.0
## Boxes with this little between their centres count as side by side.
const CLOSE_M := 7.0

static var _meshes := {}
static var _materials := {}
static var _available := -1

var _boxes: Array[Dictionary] = []   # pose, length, tint


static func _exists(path: String) -> bool:
	# A stale editor import can survive deletion of its source file.
	if FileAccess.file_exists("res://project.godot") and not FileAccess.file_exists(path):
		return false
	return ResourceLoader.exists(path)


static func available() -> bool:
	if _available < 0:
		_available = 1 if _exists(DIR + "liveries.webp") else 0
		for stem: String in STEMS.values():
			for suffix: String in SUFFIXES:
				if not _exists(DIR + stem + suffix + ".glb"):
					_available = 0
			for file: String in MAPS.values():
				if not _exists(DIR + stem + file):
					_available = 0
	return _available == 1


static func mesh(length_m: float, level: int) -> Mesh:
	var key: String = STEMS[length_m] + SUFFIXES[level]
	if not _meshes.has(key):
		var scene := (load(DIR + key + ".glb") as PackedScene).instantiate()
		_meshes[key] = (scene.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
		scene.free()
	return _meshes[key]


static func material(length_m: float) -> ShaderMaterial:
	var stem: String = STEMS[length_m]
	if not _materials.has(stem):
		var m := ShaderMaterial.new()
		m.shader = SHADER
		for map: String in MAPS:
			m.set_shader_parameter(map, load(DIR + stem + String(MAPS[map])))
		m.set_shader_parameter("liveries", load(DIR + "liveries.webp"))
		var paints := PackedColorArray()
		for livery: Array in LIVERIES:
			paints.append(livery[1])
		m.set_shader_parameter("paints", paints)
		m.set_shader_parameter("wetness", SurfaceMats.wetness)
		SurfaceMats._world_mats.append(weakref(m))   # follows the rain
		_materials[stem] = m
	return _materials[stem]


## A steady 0..1 value for a spot on the map.
static func _roll(p: Vector3, salt: int) -> float:
	return float(absi(hash([roundi(p.x * 10.0), roundi(p.y * 10.0), roundi(p.z * 10.0), salt])) % 1000) / 999.0


## `pose` is the centre of the box with its length along local X.
func add(pose: Transform3D, length_m: float, zone: String = "") -> void:
	# Either end can face the lane.
	if int(floor(pose.origin.x + pose.origin.z)) % 2 != 0:
		pose = pose.rotated_local(Vector3.UP, PI)
	_boxes.append({"pose": pose, "length": length_m, "tint": RED_DUST if zone == "red" else Color.WHITE})


## The least-used livery that no box near `at` wears.
static func pick_livery(at: Vector3, others: Array) -> int:
	var cost := PackedFloat32Array()
	for i in LIVERIES.size():
		cost.append(_roll(at, i) * 0.6)
	for other: Array in others:
		var d := at.distance_to(other[0])
		cost[other[1]] += 0.12 + (1000.0 if d < CLOSE_M else 60.0 / d if d < 32.0 else 0.0)
	var best := 0
	for i in cost.size():
		if cost[i] < cost[best]:
			best = i
	return best


## livery, rust, wear, fade
static func look_of(livery: int, at: Vector3) -> Color:
	return Color(livery, clampf(float(LIVERIES[livery][2]) + (_roll(at, 71) - 0.5) * 0.30, 0.0, 1.0),
		clampf(float(LIVERIES[livery][3]) + (_roll(at, 72) - 0.5) * 0.30, 0.0, 1.0), _roll(at, 73))


## Adds the batches under `root` and leaves the picks in its meta
## "shipping_containers" as [centre, livery] pairs. Call once.
func commit(root: Node3D) -> void:
	if _boxes.is_empty():
		return
	var picks := []
	var cells := {}
	for box in _boxes:
		var at: Vector3 = box.pose.origin
		box.livery = pick_livery(at, picks)
		picks.append([at, box.livery])
		var key := [box.length, Vector2i(floori(at.x / CELL_M), floori(at.z / CELL_M))]
		if not cells.has(key):
			cells[key] = []
		cells[key].append(box)
	root.set_meta("shipping_containers", picks)
	var holder := Node3D.new()
	holder.name = "ShippingContainers"
	root.add_child(holder)
	var ends := [NEAR_M, MID_M, maxf(MID_M + 40.0, DrawDistance.end_for(DrawDistance.LARGE_M, DrawDistance.meters()))]
	for key: Array in cells:
		var length: float = key[0]
		var boxes: Array = cells[key]
		var hull: AABB = boxes[0].pose * mesh(length, 0).get_aabb()
		for box in boxes:
			hull = hull.merge(box.pose * mesh(length, 0).get_aabb())
		var middle := hull.get_center()
		for level in 3:
			var batch := MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.use_colors = true
			batch.use_custom_data = true
			batch.mesh = mesh(length, level)
			batch.instance_count = boxes.size()
			for i in boxes.size():
				var pose: Transform3D = boxes[i].pose
				batch.set_instance_transform(i, Transform3D(pose.basis, pose.origin - middle))
				batch.set_instance_color(i, boxes[i].tint)
				batch.set_instance_custom_data(i, look_of(boxes[i].livery, pose.origin))
			var node := MultiMeshInstance3D.new()
			node.name = "%s_%d_%d_L%d" % [STEMS[length], key[1].x, key[1].y, level]
			node.multimesh = batch
			node.material_override = material(length)
			node.position = middle
			node.custom_aabb = AABB(hull.size * -0.5, hull.size)
			node.visibility_range_begin = 0.0 if level == 0 else ends[level - 1]
			node.visibility_range_end = ends[level]
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if level < 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.set_meta("no_auto_surface", true)
			node.set_meta("container_length", length)
			holder.add_child(node, true)
	_boxes.clear()


## One box of the 6.1 m kind as a district prop, in the place of
## art/rustfield/freight.glb: floor pivot, length along local Z. The node looks
## like the ones rustfield_art.gd places, so the camera clearance finds it.
static func place_prop(parent: Node3D, id: String, stem: String, pose: Transform3D, at: Vector3, others: Array) -> Node3D:
	var art := Node3D.new()
	art.name = stem
	art.set_meta("district_id", id)
	art.set_meta("review_asset", stem)
	parent.add_child(art, true)
	var look := look_of(pick_livery(at, others), at)
	var paint := material(6.1).duplicate() as ShaderMaterial
	paint.set_shader_parameter("single", Vector4(look.r, look.g, look.b, look.a))
	SurfaceMats._world_mats.append(weakref(paint))
	art.set_meta("livery", int(look.r))
	art.set_meta("paint", paint)   # the wetness list holds weak references only
	var ranges := [0.0, NEAR_M, MID_M, 154.0]
	for level in 3:
		var node := MeshInstance3D.new()
		node.name = "Detail%d" % level
		node.mesh = mesh(6.1, level)
		node.material_override = paint
		node.transform = pose * Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3.UP * HEIGHT_M * 0.5)
		node.visibility_range_begin = ranges[level]
		node.visibility_range_end = ranges[level + 1]
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if level < 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.set_meta("review_lod", level)
		node.set_meta("no_auto_surface", true)
		art.add_child(node)
	return art
