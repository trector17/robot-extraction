extends RefCounted
## Solid collision for the big Rustfield props (forklift, container, wreck,
## substation, pipe skid, scrap heaps, annex walls ...).
##
## The GLB art itself never carries physics (rustfield_art.gd draws bare
## meshes). Boxes baked offline by tools/rustfield_colliders.gd are stored
## per model in data/deploy/rustfield_colliders.json, in the model's local
## space, and placed here with the same poses as the art. One static body
## per site, plain box shapes (no nodes), same layer as the world's walls so
## robots, bots, shots and cover checks all treat the props like any wall.
## Small dressing (weeds) has no entry and stays walk-through.

const DATA := "res://data/deploy/rustfield_colliders.json"
const BODY := "Colliders"
const LAYER := 1

static var _table: Dictionary = {}
static var _shapes := {}


static func table() -> Dictionary:
	if _table.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA))
		if parsed is Dictionary and parsed.get("parts") is Dictionary:
			_table = parsed.parts
	return _table


static func has_stem(stem: String) -> bool:
	return table().has(stem)


static func _shape(size: Vector3) -> BoxShape3D:
	var key := "%.2f_%.2f_%.2f" % [size.x, size.y, size.z]
	if not _shapes.has(key):
		var s := BoxShape3D.new()
		s.size = size
		_shapes[key] = s
	return _shapes[key]


## Add (or extend) the site's Colliders body with every box of `stem` at
## each pose. Returns how many shapes were added.
static func add(group: Node3D, stem: String, poses: Array) -> int:
	var rows: Array = table().get(stem, [])
	if rows.is_empty():
		return 0
	var body := group.get_node_or_null(BODY) as StaticBody3D
	if body == null:
		body = StaticBody3D.new()
		body.name = BODY
		body.collision_layer = LAYER
		body.collision_mask = 0
		group.add_child(body)
	var count := 0
	for pose: Transform3D in poses:
		var scale := pose.basis.get_scale()
		for r in rows:
			var size := Vector3(r[3], r[4], r[5])
			var centre := Vector3(r[0], r[1], r[2]) + size * 0.5
			var owner := body.create_shape_owner(body)
			body.shape_owner_add_shape(owner, _shape(size * scale))
			body.shape_owner_set_transform(owner, Transform3D(pose.basis.orthonormalized(), pose * centre))
			count += 1
	return count


## Review views hide the art; the invisible bodies must go with it.
static func set_enabled(root: Node, enabled: bool) -> void:
	for body in root.find_children(BODY, "StaticBody3D", true, false):
		(body as StaticBody3D).collision_layer = LAYER if enabled else 0


static func is_collider(node: Node) -> bool:
	return node is StaticBody3D and node.name == BODY
