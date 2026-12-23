extends "res://tests/rustfield_field_test.gd"
## Old Foundry uses the same metric envelope and camera checks as the port.
## Standalone fixture boxes exercise import and placement without art files.

const FOUNDRY := preload("res://tests/visual/foundry_field_review.tscn")
const SIZES := {
	"yard_wreck": Vector3(2.281, 2.677, 4.611),
	"pipe_skid": Vector3(3.692, 2.452, 1.696),
}


func _fixture(folder: String) -> void:
	DirAccess.make_dir_recursive_absolute(folder)
	for key in SIZES:
		var root := Node3D.new()
		var model := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = SIZES[key]
		model.mesh = box
		model.position.y = box.size.y * 0.5
		root.add_child(model)
		model.owner = root
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		doc.append_from_scene(root, state)
		doc.write_to_filesystem(state, folder.path_join(key + ".glb"))
		root.free()


func _footprint(node: Node3D) -> PackedVector2Array:
	var corners := PackedVector2Array()
	var size: Vector3 = SIZES[String(node.name)]
	for s in [Vector2.ONE, Vector2(-1, 1), -Vector2.ONE, Vector2(1, -1)]:
		var p := node.to_global(Vector3(size.x * s.x, 0, size.z * s.y) * 0.5)
		corners.append(Vector2(p.x, p.z))
	return corners


func _run() -> void:
	var path := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--models="):
			path = arg.trim_prefix("--models=")
	var temporary := path.is_empty()
	if temporary:
		path = OS.get_user_data_dir().path_join("foundry_fixture_%d" % OS.get_process_id())
		_fixture(path)
	var stage = FOUNDRY.instantiate()
	add_child(stage)
	var ok: bool = stage.setup(path)
	if temporary:
		for key in SIZES:
			DirAccess.remove_absolute(path.path_join(key + ".glb"))
		DirAccess.remove_absolute(path)
	check(ok, "foundry imports the separate service set without starting capture")
	if not ok:
		get_tree().quit(1)
		return
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(stage.anchor.distance_to(Vector3(-362.408, 0, -65.737)) < 0.02,
		"maintenance area sits beside Old Foundry Hall")
	check(stage.weather.current == "clear" and not stage.weather.advance_time
		and not stage.weather.auto_cycle, "sun and sky stay fixed")
	check(stage.models.find_children("*", "CollisionObject3D", true, false).is_empty(),
		"no gameplay collision introduced")
	for key in SIZES:
		var node: Node3D = stage.models.get_node(key)
		var bounds := _measure(node)
		check(bounds.size.distance_to(SIZES[key]) < 0.02 and absf(bounds.position.y) < 0.005,
			"%s has metre-scale dimensions and floor pivot" % key)
		var protected := true
		for mesh in node.find_children("*", "MeshInstance3D", true, false):
			protected = protected and mesh.has_meta("no_auto_surface")
		check(protected, "%s preserves the packed paint atlas" % key)
		var surfaces := 0
		for mesh in node.find_children("*", "MeshInstance3D", true, false):
			surfaces += mesh.mesh.get_surface_count()
		check(surfaces == 1, "%s imports as one surface" % key)
		var level := _clear(node, SIZES[key])
		for p in _footprint(node):
			var point := Vector3(p.x, 0, p.y)
			level = level and WorldGen.is_walkable(stage.info, point)
			level = level and absf(WorldGen.ground_height(stage.info, point)) < 0.01
		check(level, "%s clears world collision and terrain across the footprint" % key)
	var tug := _footprint(stage.models.get_node("yard_wreck"))
	var skid := _footprint(stage.models.get_node("pipe_skid"))
	check(Geometry2D.intersect_polygons(tug, skid).is_empty(), "equipment envelopes are separate")
	var grid: PackedByteArray = stage.info.nav.grid.duplicate()
	for view in ["pilot", "hero", "detail", "skid"]:
		stage.set_view(view)
		stage.set_proposed(false)
		var camera: Transform3D = stage.camera.global_transform
		var fov: float = stage.camera.fov
		var hidden: bool = not stage.models.is_visible_in_tree()
		stage.set_proposed(true)
		var clear := true
		for key in SIZES:
			if (view == "detail" and key != "yard_wreck") or (view == "skid" and key != "pipe_skid"):
				continue
			var target: Vector3 = stage.models.get_node(key).global_position + Vector3.UP * SIZES[key].y * 0.5
			var query := PhysicsRayQueryParameters3D.create(camera.origin, target, 1)
			clear = clear and stage.camera.is_position_in_frustum(target)
			clear = clear and get_world_3d().direct_space_state.intersect_ray(query).is_empty()
		check(clear, "%s keeps each subject in frame and clear of world geometry" % view)
		check(hidden and stage.models.is_visible_in_tree() and camera == stage.camera.global_transform
			and fov == stage.camera.fov and stage.robot.visible == (view == "pilot"),
			"%s keeps the lens, camera pose and pilot fixed" % view)
	check(grid == stage.info.nav.grid, "toggling the models has no navigation effect")
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures else 0)
