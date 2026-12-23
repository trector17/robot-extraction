extends Node3D
## Headless map, scale and before/after invariants for the visual review.
## --models=/absolute/path exercises real exports. The ordinary suite makes
## small disposable GLBs of matching dimensions, outside the project.

const REVIEW := preload("res://tests/visual/rustfield_field_review.tscn")
const DIMENSIONS := {
	"yard_lift": Vector3(1.777, 2.703, 4.964),
	"salvage_pallet": Vector3(1.448, 0.994, 1.292),
	"freight": Vector3(2.445, 2.602, 6.104),
}
var checks := 0
var failures := 0


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("  PASS  " if ok else "  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _fixture(folder: String) -> void:
	DirAccess.make_dir_recursive_absolute(folder)
	for key in DIMENSIONS:
		var root := Node3D.new()
		var item := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = DIMENSIONS[key]
		item.mesh = box
		item.position.y = box.size.y / 2
		root.add_child(item)
		item.owner = root
		var gltf := GLTFDocument.new()
		var state := GLTFState.new()
		gltf.append_from_scene(root, state)
		gltf.write_to_filesystem(state, folder.path_join(key + ".glb"))
		root.free()


func _measure(model: Node3D) -> AABB:
	var bounds := AABB()
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		var t: Transform3D = model.global_transform.affine_inverse() * mesh.global_transform
		var b: AABB = t * mesh.get_aabb()
		bounds = bounds.merge(b) if bounds.has_volume() else b
	return bounds


func _clear(site: Node3D, size: Vector3) -> bool:
	# Test the full metric envelope of each load against existing raid
	# geometry, leaving a few centimetres above the actual ground plane.
	var query := PhysicsShapeQueryParameters3D.new()
	var shape := BoxShape3D.new()
	shape.size = size - Vector3.UP * 0.08
	query.shape = shape
	query.collision_mask = 1
	query.transform = site.global_transform.translated_local(Vector3.UP * (size.y * 0.5 + 0.04))
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


func _run() -> void:
	var supplied := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--models="):
			supplied = arg.trim_prefix("--models=")
	var folder := supplied
	if supplied.is_empty():
		folder = OS.get_user_data_dir().path_join("port_fixture_%d" % OS.get_process_id())
		_fixture(folder)
	var stage = REVIEW.instantiate()
	add_child(stage)
	var ready: bool = stage.setup(folder)
	if supplied.is_empty():
		for key in DIMENSIONS:
			DirAccess.remove_absolute(folder.path_join(key + ".glb"))
		DirAccess.remove_absolute(folder)
	check(ready, "the fixture imports as a child without running the capture loop")
	if not ready:
		get_tree().quit(1)
		return
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(stage.gantries.size() == 2 and stage.anchor.distance_to(Vector3(301.583, 0, 168.067)) < 0.02,
		"the seeded port and its two gantries match the reviewed layout")
	check(stage.weather.current == "clear" and not stage.weather.auto_cycle and not stage.weather.advance_time,
		"the raid's sun and weather are held steady")
	check(stage.models.find_children("*", "CollisionObject3D", true, false).is_empty(),
		"the reviewed assets add no gameplay collision")
	for key in DIMENSIONS:
		var item: Node3D = stage.models.get_node(key)
		var size: Vector3 = DIMENSIONS[key]
		var bounds := _measure(item)
		check(bounds.size.distance_to(size) < 0.02 and absf(bounds.position.y) < 0.01,
			"%s retains its authored size and ground pivot" % key)
		check(_clear(item, size) and WorldGen.is_walkable(stage.info, item.global_position)
			and absf(WorldGen.ground_height(stage.info, item.global_position) - item.global_position.y) < 0.01,
			"%s fits a clear, level footprint in the generated yard" % key)
		var protected := true
		for mesh in item.find_children("*", "MeshInstance3D", true, false):
			protected = protected and mesh.has_meta("no_auto_surface")
		check(protected, "%s opts out of automatic material replacement" % key)
	var lift: Node3D = stage.models.get_node("yard_lift")
	var pallet: Node3D = stage.models.get_node("salvage_pallet")
	check(pallet.global_transform.is_equal_approx(lift.global_transform.translated_local(Vector3.BACK * 1.8)),
		"forks and stillage retain the Blender-verified fit")
	var grid: PackedByteArray = stage.info.nav.grid.duplicate()
	for name in stage.VIEWS:
		stage.set_view(name)
		stage.set_proposed(false)
		var pose: Transform3D = stage.camera.global_transform
		var lens: float = stage.camera.fov
		var hidden: bool = not stage.models.is_visible_in_tree()
		stage.set_proposed(true)
		check(hidden and stage.models.is_visible_in_tree() and stage.camera.global_transform == pose
			and stage.camera.fov == lens and stage.robot.visible == (name == "pilot"),
			"%s pair keeps the same camera, lens and operator" % name)
	check(stage.info.nav.grid == grid, "navigation was unchanged by toggling")
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures else 0)
