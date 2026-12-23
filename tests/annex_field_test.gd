extends "res://tests/rustfield_field_test.gd"
## Check a real export or a disposable open portal. The visual opening and
## the generated map's physics space must both accommodate a through route.

const ANNEX := preload("res://tests/visual/annex_field_review.tscn")
const EXTENT := Vector3(10.372, 7.929, 8.627)


func _fixture(folder: String) -> void:
	DirAccess.make_dir_recursive_absolute(folder)
	var root := Node3D.new()
	var model := MeshInstance3D.new()
	var tools := SurfaceTool.new()
	tools.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in [-1, 0, 1]:
		var part := BoxMesh.new()
		var at := Vector3(0, EXTENT.y - 0.3, 0)
		part.size = Vector3(EXTENT.x, 0.6, EXTENT.z)
		if side != 0:
			part.size = Vector3(3.0, EXTENT.y - 0.6, EXTENT.z)
			at = Vector3(side * (EXTENT.x - 3.0) * 0.5, part.size.y * 0.5, 0)
		tools.append_from(part, 0, Transform3D(Basis.IDENTITY, at))
	model.mesh = tools.commit()
	root.add_child(model)
	model.owner = root
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	doc.append_from_scene(root, state)
	doc.write_to_filesystem(state, folder.path_join("foundry_annex.glb"))
	root.free()


func _route(stage: Node3D, shell: Node3D) -> void:
	var faces := PackedVector3Array()
	var protected := true
	var count := 0
	for mesh in shell.find_children("*", "MeshInstance3D", true, false):
		protected = protected and mesh.has_meta("no_auto_surface")
		count += mesh.mesh.get_surface_count()
		var transform_local: Transform3D = stage.models.global_transform.affine_inverse() * mesh.global_transform
		faces.append_array(transform_local * mesh.mesh.get_faces())
	check(protected and count == 1, "one surface retains the authored finish")
	var triangles := TriangleMesh.new()
	var open: bool = triangles.create_from_faces(faces)
	var world := get_world_3d().direct_space_state
	for x in [-1.1, 0.0, 1.1]:
		for y in [0.31, 1.2, 2.2, 3.4]:
			var a := Vector3(x, y, -5.1)
			var b := Vector3(x, y, 5.1)
			open = open and triangles.intersect_segment(a, b).is_empty()
			var query := PhysicsRayQueryParameters3D.create(a + stage.anchor, b + stage.anchor, 1)
			open = open and world.intersect_ray(query).is_empty()
	check(open, "both service openings and the walk-through path clear the surrounding map")
	for x in [-3.3, 3.3]:
		var hit := triangles.intersect_segment(Vector3(x, 1.2, -5), Vector3(x, 1.2, -3))
		check(not hit.is_empty(), "the door leaf at x=%.1f flanks the open passage" % x)


func _run() -> void:
	var folder := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--models="):
			folder = arg.trim_prefix("--models=")
	var temporary := folder.is_empty()
	if temporary:
		folder = OS.get_user_data_dir().path_join("annex_fixture_%d" % OS.get_process_id())
		_fixture(folder)
	var stage = ANNEX.instantiate()
	add_child(stage)
	var loaded: bool = stage.setup(folder)
	if temporary:
		DirAccess.remove_absolute(folder.path_join("foundry_annex.glb"))
		DirAccess.remove_absolute(folder)
	check(loaded, "standalone annex loads with no port or vehicle files")
	if not loaded:
		get_tree().quit(1)
		return
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(stage.anchor.is_equal_approx(Vector3(-320, 0, -64)), "pinned to the Old Foundry district")
	var shell: Node3D = stage.models.get_node("foundry_annex")
	var bounds := _measure(shell)
	check(bounds.size.distance_to(EXTENT) < 0.02 and absf(bounds.position.y) < 0.005,
		"metric envelope and floor pivot survive glTF import")
	var clear := _clear(shell, EXTENT)
	for x in [-1, 0, 1]:
		for z in [-1, 0, 1]:
			var p := shell.to_global(Vector3(x * EXTENT.x, 0, z * EXTENT.z) * 0.5)
			clear = clear and WorldGen.is_walkable(stage.info, p)
			clear = clear and absf(WorldGen.ground_height(stage.info, p)) < 0.01
	check(clear, "level slab is clear of the generated raid's structures")
	check(shell.find_children("*", "CollisionObject3D", true, false).is_empty(),
		"visual study contributes no collision")
	_route(stage, shell)
	var grid: PackedByteArray = stage.info.nav.grid.duplicate()
	for view in ["pilot", "hero", "detail", "inside"]:
		stage.set_view(view)
		stage.set_proposed(false)
		var pose: Transform3D = stage.camera.global_transform
		var lens: float = stage.camera.fov
		var hidden: bool = not shell.is_visible_in_tree()
		stage.set_proposed(true)
		check(hidden and shell.is_visible_in_tree() and stage.camera.global_transform == pose
			and stage.camera.fov == lens and stage.robot.visible == (view == "pilot"),
			"%s changes the building only" % view)
	check(grid == stage.info.nav.grid and not stage.weather.advance_time, "navigation and time stay fixed")
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures else 0)
