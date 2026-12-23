extends Node
## Deterministic crowd, pose, pigment and resource-sharing checks.

const Scene := preload("res://tests/visual/pilot_crowd_review.gd")
const Appearance := Scene.Appearance
var scene: Scene
var failures := 0


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", message)


func _ready() -> void:
	GameState.save_path = "user://pilot_crowd_review_test_unused.json"
	get_window().size = Vector2i(1280, 720)
	_run.call_deferred()


func _run() -> void:
	var models := ""
	var profile := HubState.profile.duplicate(true)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--models="):
			models = arg.trim_prefix("--models=")
	scene = Scene.new()
	add_child(scene)
	if scene.stage(models) != OK:
		printerr("Cannot stage the pilot crowd.")
		get_tree().quit(1)
		return
	check(not scene.bay.can_process() and scene.bay.walkers.size() == 3, "seeded room")
	for id in Scene.LOOKS:
		var swatches := scene._palette(id)
		check(swatches.get_size() == Vector2i(8, 1) and swatches.get_pixel(0, 0) == Color.WHITE, id + " neutral slot")
	if models:
		_inspect_meshes(models)
		_test_timing()
	else:
		scene.set_traffic("pass")
		scene.seek_route(3.0)
		check(not scene.crowd and scene.bay.walkers[1].root.visible, "baseline without optional models")
	check(HubState.profile == profile, "no profile changes")
	print("Pilot crowd study: %d failure(s)" % failures)
	get_tree().quit(1 if failures else 0)


func _mesh(model: Node3D) -> MeshInstance3D:
	return model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D


func _inspect_meshes(models: String) -> void:
	var reference := scene._load_model(models.path_join("pilot_lod1.glb"))
	add_child(reference)
	var original := _mesh(reference).mesh as ArrayMesh
	var pilot := _mesh(scene.pilots[0])
	var shared := pilot.mesh as ArrayMesh
	var first_clip := scene.players[0].get_animation(Scene.WALK)
	var triangles := 0
	for surface in shared.get_surface_count():
		var before := original.surface_get_arrays(surface)
		var after := shared.surface_get_arrays(surface)
		triangles += int(after[Mesh.ARRAY_INDEX].size() / 3.0)
		for key in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_BONES, Mesh.ARRAY_INDEX]:
			check(before[key] == after[key], "source geometry and binds %d" % surface)
	check(shared.get_surface_count() == 3 and triangles == 13016, "three surfaces and one middle LOD")
	var all_slots := {}
	var arrays := shared.surface_get_arrays(0)
	var corners: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var per_face := true
	for i in range(0, corners.size(), 3):
		var slot := int(uv[corners[i]].x * Scene.STRIP)
		all_slots[slot] = true
		for j in [1, 2]:
			per_face = per_face and int(uv[corners[i + j]].x * Scene.STRIP) == slot
	check(per_face and all_slots.size() == 7, "one pigment per triangle, six dyes and neutral")
	for i in scene.pilots.size():
		var instance := scene.pilots[i]
		var part := _mesh(instance)
		var rig := scene.rigs[i]
		var id: String = Scene.LOOKS[i]
		check(part.mesh == shared and part.skin == pilot.skin and part.get_node(part.skeleton) == rig, id + " shared geometry, local rig")
		check(scene.players[i].get_animation(Scene.WALK) == first_clip and rig.find_bone("Radio") == -1, id + " shared walk, no radio")
		check(not instance.has_meta("review_asset") and part.get_meta("no_auto_surface"), id + " isolated from host avatar controls")
		for j in [1, 2]:
			check(part.get_active_material(j) == shared.surface_get_material(j), id + " headset and hardware unchanged")
		var cloth := part.get_active_material(0) as BaseMaterial3D
		check(cloth.vertex_color_use_as_albedo and cloth.albedo_texture.get_width() == Scene.STRIP and cloth.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST, id + " palette on cloth only")
		check(Appearance.apply([reference], id) == OK, "standing reference")
		var colors: PackedColorArray = _mesh(reference).mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		var base: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var swatches := scene._palette(id)
		var error := 0.0
		for k in base.size():
			var texel := swatches.get_pixel(int(uv[k].x * Scene.STRIP), 0)
			var diff := colors[k] - base[k] * texel.srgb_to_linear()
			error = maxf(error, maxf(absf(diff.r), maxf(absf(diff.g), absf(diff.b))))
		print(id, " linear palette difference ", error)
		check(error < 0.01, id + " matches standing reference")
	reference.free()


func _state() -> Array:
	var state := [scene.camera.transform, scene.visitor.transform, scene.walk.current_animation_position, scene.animation.current_animation_position, scene.service.current_animation_position]
	for i in scene.pilots.size():
		state.append(scene.pilots[i].transform)
		var rig := scene.rigs[i]
		for j in rig.get_bone_count():
			state.append(rig.get_bone_global_pose(j))
	return state


func _test_timing() -> void:
	check(scene.players[1].current_animation == Scene.IDLE, "waits in original place")
	var rig := scene.rigs[1]
	var boot := rig.find_bone("Boot.R")
	var rest := rig.get_bone_pose(boot)
	scene.seek_route(0.98)
	var blend := rig.get_bone_pose(boot)
	var transition := _state()
	check(not blend.is_equal_approx(rest), "eases into departure")
	var t := 2.35
	scene.seek_route(t)
	var start := scene.pilots[1].position
	var phase := scene.players[1].current_animation_position
	scene.seek_route(t + 0.3)
	var distance := start.distance_to(scene.pilots[1].position)
	var stride: float = Scene.METRES_PER_CYCLE * Scene.STATURE[1].z
	var step := fposmod(scene.players[1].current_animation_position - phase, 1.0)
	check(absf(step * stride - distance) < 0.001, "distance and individual stride drive the walk")
	# The second walker reaches the frame and waits at least 1.5 s.
	scene.seek_route(7.25)
	var standing := scene.pilots[1].position
	var clock := scene.players[1].current_animation_position
	scene.seek_route(7.7)
	check(scene.players[1].current_animation == Scene.IDLE and standing == scene.pilots[1].position, "waits in place")
	check(scene.players[1].current_animation_position != clock, "breathing during wait")
	scene.seek_route(0.98)
	check(transition == _state(), "walk and idle blend seeks deterministically")
	for mode in Scene.MODES:
		scene.set_traffic(mode)
		scene.set_view("follow")
		scene.seek_route(4.375)
		var shot := _state()
		scene.seek_route(12.0)
		scene.seek_route(0.98)
		scene.seek_route(4.375)
		check(shot == _state(), mode + " repeatable seek")
		scene.set_crowd(false)
		check(scene.proposal.visible and not scene.crowd.visible and scene.bay.walkers[0].root.visible and shot == _state(), mode + " isolated comparison")
		scene.set_crowd(true)
		scene.set_proposed(false)
		check(scene.bay.walkers[1].root.visible and not scene.crowd.visible, "procedural comparison")
		scene.set_proposed(true)
		var same := true
		var frozen_pose := scene.rigs[1].get_bone_global_pose(boot)
		for tick in 337:
			scene.seek_route(tick / 24.0)
			for i in scene.pilots.size():
				var walker := scene.bay.walkers[i].root as Node3D
				var actor := scene.pilots[i]
				same = same and not walker.visible and actor.is_visible_in_tree()
				same = same and actor.global_position.is_equal_approx(walker.global_position + Vector3.UP * Scene.FLOOR_Y)
				same = same and actor.global_basis.z.normalized().dot(-walker.global_basis.z) > 0.9999
		check(same, mode + " original positions and turns throughout")
		if mode == "frozen":
			check(frozen_pose == scene.rigs[1].get_bone_global_pose(boot), "frozen crowd keeps its pose")
	check(scene.animation.current_animation == "Radio_Check" and scene.service.current_animation == "Grid_Rounds" and scene.walk.current_animation == "Pilot_Walk", "three leads unchanged")
