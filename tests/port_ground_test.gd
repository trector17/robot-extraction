extends Node3D
## Surface and batching invariants. Use --models= for a real seeded placement.

const Yard := preload("res://tests/visual/port_ground.gd")
var checks := 0
var failures := 0


func check(test: bool, label: String) -> void:
	checks += 1
	if not test:
		failures += 1
		printerr("FAIL ", label)


func _ready() -> void:
	GameState.save_path = "user://ground_review_unused.json"
	_run.call_deferred()


func _run() -> void:
	var image := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.2, 0.6, 0.9, 0.0))
	var overlay := Yard.surface(image)
	check(image.has_mipmaps(), "mip chain on the four data channels")
	check(overlay.mesh.size == Vector2(16, 16), "metre scale")
	check(overlay.position.y > 0 and overlay.position.y < 0.02, "slab clearance")
	check(overlay.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no planar shadow")
	check(overlay.get_meta("no_auto_surface", false), "exempt from surface replacement")
	check(overlay.mesh.material.get_shader_parameter("mask") is Texture2D, "data texture bound")
	overlay.free()
	var plant := MeshInstance3D.new()
	plant.mesh = BoxMesh.new()
	var batch := Yard.scatter(plant)
	check(batch.multimesh.instance_count == Yard.CLUMPS.size(), "all tufts in one batch")
	check(plant.mesh == batch.multimesh.mesh, "shared mesh")
	for i in batch.multimesh.instance_count:
		var point: Vector4 = Yard.CLUMPS[i]
		check(absf(point.x) < 8.0 and absf(point.y) < 8.0 and point.w > 0, "tuft inside tile")
	batch.free()
	plant.free()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--models="):
			await _check_scene(arg.trim_prefix("--models="))
	print("Port ground: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)


func _check_scene(dir: String) -> void:
	var yard := Yard.new()
	add_child(yard)
	var ok := yard.setup(dir)
	check(ok, "real model inputs")
	if not ok:
		return
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(yard.ground.global_position.is_equal_approx(yard.anchor), "mask and models use the same origin")
	check(yard.ground.find_children("*","CollisionObject3D",true,false).is_empty(), "no gameplay collision")
	check(yard.weeds.multimesh.mesh.get_surface_count() == 1, "one batch surface")
	check(yard.heap.get_meta("review_asset") == "breakers_heap", "heap identification")
	check(yard.weeds.get_meta("review_asset") == "dock_weeds", "vegetation identification")
	for key in ["yard_lift", "salvage_pallet", "freight"]:
		check(yard.models.get_node(key).get_meta("review_asset") == key, key + " identification")
	var volume := BoxShape3D.new()
	volume.size = Vector3(2.51, 0.88, 1.57)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = volume
	query.collision_mask = 1
	query.transform = yard.heap.global_transform.translated_local(Vector3.UP * 0.51)
	check(get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty(), "scrap clear of port geometry")
	yard.set_view("scrap")
	var frame := yard.camera.transform
	check(yard.camera.is_position_in_frustum(yard.heap.global_position + Vector3.UP * 0.5), "scrap in lens")
	yard.set_proposed(false)
	check(not yard.weeds.is_visible_in_tree() and not yard.heap.is_visible_in_tree(), "original has no ground additions")
	yard.set_proposed(true)
	check(yard.camera.transform == frame and yard.ground.is_visible_in_tree(), "restore without camera movement")
