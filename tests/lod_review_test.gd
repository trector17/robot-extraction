extends Node
## Entirely generated fixtures. No production assets or external art needed.
const Pool := preload("res://tests/visual/review_resources.gd")
const Distance := preload("res://tests/visual/review_distance.gd")
var checks := 0
var failed := 0


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failed += 1
	print("  PASS  " if ok else "  FAIL  ", what)


func _image(color: Color) -> ImageTexture:
	var image := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return ImageTexture.create_from_image(image)


func _part() -> MeshInstance3D:
	var mat := StandardMaterial3D.new()
	mat.resource_name = "Paint"
	mat.albedo_texture = _image(Color.ORANGE)
	mat.normal_enabled = true
	mat.normal_scale = 0.63
	mat.normal_texture = _image(Color(0.5, 0.5, 1))
	mat.emission_enabled = true
	mat.emission_texture = _image(Color.CYAN)
	mat.emission_energy_multiplier = 2.5
	var packed := _image(Color(0.8, 0.2, 0.1))
	mat.ao_enabled = true
	mat.ao_texture = packed
	mat.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	mat.roughness_texture = packed
	mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	mat.metallic_texture = packed
	mat.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, BoxMesh.new().get_mesh_arrays())
	mesh.surface_set_material(0, mat)
	var part := MeshInstance3D.new()
	part.mesh = mesh
	return part


func _materials() -> void:
	var group := Node3D.new()
	var base := _part()
	var twin := _part()
	var variant := _part()
	var different := _part()
	for item in [base, twin, variant, different]:
		group.add_child(item)
	var channel := variant.get_active_material(0) as StandardMaterial3D
	channel.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	var blue := different.get_active_material(0) as StandardMaterial3D
	blue.albedo_texture = _image(Color.BLUE)
	var old: WeakRef = weakref(twin.get_active_material(0))
	var original := Pool.measure([group])
	var pool := Pool.new()
	pool.share(group)
	var shared := Pool.measure([group])
	var ref := base.get_active_material(0) as StandardMaterial3D
	check(ref == twin.get_active_material(0) and not old.get_ref(), "identical materials share one live mesh resource")
	check(ref != channel and ref != blue and blue.albedo_texture != ref.albedo_texture, "a different channel or different pixels keep a distinct material despite matching names")
	check(original.textures == 16 and shared.textures == 5 and shared.materials == 3, "shared resources counted by identity")
	check(original.surfaces == shared.surfaces and original.triangles == shared.triangles, "sharing leaves all four source surfaces intact")
	check(shared.image_bytes == 5 * 64 and original.image_bytes == 16 * 64, "decoded RGBA bytes before and after sharing")
	check(ref.ao_enabled and ref.ao_texture == ref.metallic_texture and ref.roughness_texture == ref.metallic_texture, "packed occlusion, roughness and metallic map stays shared")
	check(ref.ao_texture_channel == 0 and ref.roughness_texture_channel == 1 and ref.metallic_texture_channel == 2 and channel.roughness_texture_channel == 2, "authored texture channels stay intact")
	check(blue.normal_texture == ref.normal_texture and blue.normal_enabled and is_equal_approx(blue.normal_scale, 0.63), "normal texture and strength survive")
	check(blue.emission_texture == ref.emission_texture and blue.emission_enabled and is_equal_approx(blue.emission_energy_multiplier, 2.5), "emissive texture and energy survive")
	var batch := MultiMeshInstance3D.new()
	batch.multimesh = MultiMesh.new()
	batch.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	var plant := _part()
	batch.multimesh.mesh = plant.mesh
	plant.free()
	batch.multimesh.instance_count = 16
	batch.multimesh.set_instance_transform(6, Transform3D(Basis.IDENTITY, Vector3.FORWARD))
	# The dummy headless renderer does not back an instance transform buffer.
	var initial := batch.multimesh.get_instance_transform(6)
	if DisplayServer.get_name() != "headless":
		check(initial.origin == Vector3.FORWARD, "rendered batch has the expected offset")
	pool.share(batch)
	check(batch.multimesh.mesh.surface_get_material(0) == ref, "instanced vegetation joins the same resource pool")
	check(batch.multimesh.instance_count == 16 and batch.multimesh.get_instance_transform(6) == initial,
		"sharing a batch leaves its instance transforms intact")
	batch.free()
	var original_bytes := ref.albedo_texture.get_image().get_data()
	check(pool.build_mipmaps() == OK, "optional mip generation succeeds")
	var with_mips := Pool.measure([group])
	check(with_mips.mipmapped == 5 and with_mips.image_bytes == 5 * (64 + 16 + 4), "mip bytes include all actual levels")
	check(ref.albedo_texture.get_image().get_data().slice(0, 64) == original_bytes, "base-level pixels stay identical")
	group.free()
	var multiuse := Node3D.new()
	multiuse.add_child(_part())
	var mat := multiuse.get_child(0).get_active_material(0) as StandardMaterial3D
	mat.normal_texture = mat.albedo_texture
	var role_pool := Pool.new()
	role_pool.share(multiuse)
	check(role_pool.build_mipmaps() == OK and mat.normal_texture != mat.albedo_texture, "normal mipmaps stay separate even for a dual-purpose source image")
	multiuse.free()


func _add_rig(asset: Distance) -> void:
	var model := Node3D.new()
	model.visible = false
	model.process_mode = Node.PROCESS_MODE_DISABLED
	var skeleton := Skeleton3D.new()
	skeleton.name = "Rig"
	skeleton.add_bone("Arm")
	model.add_child(skeleton)
	var player := AnimationPlayer.new()
	model.add_child(player)
	var clip := Animation.new()
	var track := clip.add_track(Animation.TYPE_POSITION_3D)
	clip.track_set_path(track, "Rig:Arm")
	clip.position_track_insert_key(track, 0.0, Vector3.ZERO)
	clip.position_track_insert_key(track, 1.0, Vector3.UP)
	var library := AnimationLibrary.new()
	library.add_animation("Lift", clip)
	player.add_animation_library("", library)
	asset.add_child(model)
	asset.levels.append(model)
	asset.players.append(player)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_materials()
	var asset := Distance.new()
	add_child(asset)
	for i in 3:
		_add_rig(asset)
	asset.show_distance(1.0)
	asset.players[0].play("Lift")
	asset.players[0].seek(0.4, true)
	for step: Array in [[11.9, 0], [12.0, 1], [32.0, 2], [31.9, 1], [0.0, 0]]:
		var error := asset.show_distance(step[0])
		var exclusive := true
		for i in 3:
			exclusive = exclusive and asset.levels[i].visible == (i == step[1]) and asset.levels[i].can_process() == (i == step[1])
		check(error.is_empty() and asset.active == step[1] and exclusive, "one visible, updating level at %.1f m" % step[0])
		var pose: Transform3D = asset.pose()["Arm"]
		check(pose.origin.is_equal_approx(Vector3.UP * 0.4) and asset.players[asset.active].is_playing(), "playing arm pose follows the switch")
	asset.players[0].pause()
	asset.show_distance(48.0)
	check(not asset.players[2].is_playing() and is_equal_approx(asset.players[2].current_animation_position, 0.4), "paused pose stays paused across a direct near-to-far switch")
	asset.players[1].get_animation("Lift").length = 2.0
	check(not asset.show_distance(16.0).is_empty() and asset.active == 2, "mismatched clip durations fail without replacing the current level")
	asset.free()
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)
