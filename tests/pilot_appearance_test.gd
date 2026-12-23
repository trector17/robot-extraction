extends Node
## Baseline contract checks run without binaries. --models= exercises all
## imported levels in the Pilot Bay and --dir= adds optional comparison shots.

const Appearance := preload("res://tests/visual/pilot_appearance.gd")
const Review := preload("res://tests/visual/pilot_field_review.gd")
const Pod := preload("res://tests/visual/pod_field_review.gd")
const FILTER := BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
var failures := 0


func _ready() -> void:
	GameState.save_path = "user://pilot_appearance_test_unused.json"
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	if ok:
		print("  PASS  ", label)
	else:
		failures += 1
		printerr("  FAIL  ", label)


func _run() -> void:
	var profile := HubState.profile.duplicate(true)
	var models := ""
	var dir := ""
	var views := PackedStringArray(["medium", "portrait"])
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--models="):
			models = arg.trim_prefix("--models=")
		elif arg.begins_with("--dir="):
			dir = arg.trim_prefix("--dir=")
		elif arg.begins_with("--views="):
			views = arg.trim_prefix("--views=").split(",")
	if "--pod" in OS.get_cmdline_user_args():
		_check_pod(models)
		_finish(profile)
		return
	var review := Review.new()
	add_child(review)
	if review.stage(models) != OK:
		printerr("Could not stage the Pilot Bay.")
		get_tree().quit(1)
		return
	check(Appearance.apply([review.hub.pilot], "navy") == ERR_INVALID_DATA, "reject procedural player")
	check(Appearance.apply([], "navy") == ERR_INVALID_PARAMETER, "reject empty level set")
	for id in Appearance.PROFILES:
		var p: Dictionary = Appearance.PROFILES[id]
		var swatches := Appearance._pigments(p)
		check(swatches[Appearance.SKIN] == HubState.SKIN_TONES[p.skin].srgb_to_linear() and swatches[Appearance.COAT] == HubState.JACKET_COLORS[p.jacket].srgb_to_linear(), id + " game swatches")
	if not models.is_empty():
		var roots := [review.tech]
		for level in ["pilot_lod1", "pilot_lod2"]:
			var model := review._load_model(models.path_join(level + ".glb"))
			if not model:
				get_tree().quit(1)
				return
			model.remove_meta("review_asset")
			review.proposal.add_child(model)
			model.transform = review.tech.transform
			model.hide()
			roots.append(model)
		_exercise(review, roots)
		if failures == 0 and not dir.is_empty():
			await _shoot(review, roots, dir, views)
	_finish(profile)


func _finish(profile: Dictionary) -> void:
	check(HubState.profile == profile, "saved appearance remains unchanged")
	print("Pilot appearance: %d failure(s)" % failures)
	get_tree().quit(1 if failures else 0)


func _exercise(review: Review, roots: Array) -> void:
	var parts: Array[MeshInstance3D] = []
	var originals: Array[ArrayMesh] = []
	var skins: Array[Skin] = []
	for root: Node3D in roots:
		var part := root.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		parts.append(part)
		originals.append(part.mesh)
		skins.append(part.skin)
	var other := parts[0].duplicate() as MeshInstance3D
	check(Appearance.apply(roots, "missing") == ERR_INVALID_PARAMETER, "unknown look rejected")
	check(Appearance.apply([roots[0], review.hub.pilot], "moss") == ERR_INVALID_DATA and parts[0].mesh == originals[0], "invalid set leaves hero untouched")
	check(Appearance.apply(roots, "original") == OK and parts[0].mesh == originals[0], "authored look has no changes")
	review.pose("Preflight", 1.75)
	var skeleton := roots[0].find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var head := skeleton.find_bone("Head")
	var original_pose := skeleton.get_bone_global_pose(head)
	var filtered := originals[0].surface_get_material(13).duplicate() as BaseMaterial3D
	filtered.texture_filter = FILTER
	parts[0].set_surface_override_material(13, filtered)
	for id: String in Appearance.PROFILES:
		var start := Time.get_ticks_usec()
		var result := Appearance.apply(roots, id)
		print("  Applied ", id, " in ", Time.get_ticks_usec() - start, " us")
		check(result == OK, id + " accepted across all levels")
		if result != OK:
			continue
		check(review.animation.current_animation_position == 1.75 and skeleton.get_bone_global_pose(head) == original_pose, id + " pose preserved")
		var palette := Appearance._pigments(Appearance.PROFILES[id])
		for level in parts.size():
			var part := parts[level]
			var original := originals[level]
			var mesh := part.mesh as ArrayMesh
			var same := mesh.get_surface_count() == original.get_surface_count() and part.skin == skins[level]
			for i in mesh.get_surface_count():
				var src := original.surface_get_arrays(i)
				var dst := mesh.surface_get_arrays(i)
				for field in [Mesh.ARRAY_INDEX, Mesh.ARRAY_VERTEX, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_BONES]:
					same = same and src[field] == dst[field]
				var before: PackedFloat32Array = src[Mesh.ARRAY_WEIGHTS]
				var after: PackedFloat32Array = dst[Mesh.ARRAY_WEIGHTS]
				for k in before.size():
					if absf(before[k] - after[k]) > 0.00002:
						same = false
						break
			check(same, id + " geometry and skinning level " + str(level))
			if level == 0:
				_check_hero(part, original, palette, id)
			else:
				_check_crowd(mesh, original, palette, id + " level " + str(level))
		if id == "navy":
			for level in roots.size():
				_check_motion(roots[level], level)
		check(other.mesh == originals[0] and other.get_active_material(13) == originals[0].surface_get_material(13), id + " shared resources preserved")
	parts[0].set_surface_override_material(13, null)
	check(Appearance.apply(roots, "original") == OK, "restore default")
	for level in parts.size():
		check(parts[level].mesh == originals[level] and not parts[level].has_meta(Appearance.SOURCE), "original mesh restored level " + str(level))
	review.pose("Pilot_Walk", 0.25)
	check(skeleton.get_bone_global_pose(head) != original_pose, "animation still responds")
	other.free()


func _check_motion(root: Node3D, level: int) -> void:
	var player := root.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	var rig := root.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var boot := rig.find_bone("Boot.R")
	var lid := rig.find_bone("UpperLid.L")
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	player.play("Pilot_Walk")
	player.seek(0.0, true)
	var planted := rig.get_bone_global_pose(boot)
	player.seek(0.5, true)
	check(planted.origin.distance_to(rig.get_bone_global_pose(boot).origin) > 0.45, "walk level " + str(level))
	player.play("Preflight")
	player.seek(0.0, true)
	var open := rig.get_bone_pose_rotation(lid)
	player.seek(21.5 / 24.0, true)
	check(open.angle_to(rig.get_bone_pose_rotation(lid)) > 0.35, "blink level " + str(level))
	player.seek(1.75, true)


func _check_hero(part: MeshInstance3D, original: ArrayMesh, palette: Dictionary, id: String) -> void:
	var skin := part.get_active_material(13) as BaseMaterial3D
	check(skin.texture_filter == FILTER and skin.albedo_texture == original.surface_get_material(13).albedo_texture, id + " filtered skin keeps original texture")
	var value := skin.albedo_color.srgb_to_linear() * Color("cf936c").srgb_to_linear()
	check(value.is_equal_approx(palette[Appearance.SKIN]), id + " skin matches profile")
	var cloth := part.get_active_material(0) as BaseMaterial3D
	var arrays := part.mesh.surface_get_arrays(0)
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var jacket := true
	var gear := true
	var fabric := Color("d96421").srgb_to_linear()
	for i in colors.size():
		var c := colors[i] * cloth.albedo_color.srgb_to_linear() * fabric
		if positions[i].y < 0.8 or positions[i].y > 1.60:
			gear = gear and _close(c, fabric)
		else:
			jacket = jacket and _close(c, palette[Appearance.COAT])
	check(jacket and gear and colors.size() == positions.size(), id + " jacket only, trim preserved")
	for i in original.get_surface_count():
		var mat := part.get_active_material(i) as BaseMaterial3D
		gear = gear and mat.albedo_texture == original.surface_get_material(i).albedo_texture
		if not Appearance.DYES.has(original.surface_get_name(i)):
			gear = gear and mat == original.surface_get_material(i)
	check(gear, id + " eyes, equipment and fabric panels intact")


func _close(a: Color, b: Color) -> bool:
	return maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b))) < 0.005


func _check_crowd(mesh: ArrayMesh, original: ArrayMesh, palette: Dictionary, label: String, rider: Skeleton3D = null) -> void:
	var before := original.surface_get_arrays(0)
	var after := mesh.surface_get_arrays(0)
	var source: PackedColorArray = before[Mesh.ARRAY_COLOR]
	var current: PackedColorArray = after[Mesh.ARRAY_COLOR]
	var vertices: PackedVector3Array = after[Mesh.ARRAY_VERTEX]
	var ok := current.size() == source.size()
	for i in source.size():
		var key := source[i].to_rgba32() >> 8
		var target: Color = palette.get(key, source[i])
		if key == Appearance.COAT:
			var gear := vertices[i].y < 0.8 or vertices[i].y > 1.6
			if rider:
				var joint := rider.get_bone_name(before[Mesh.ARRAY_BONES][i * 4])
				gear = joint in [&"Head", &"Thigh.L", &"Thigh.R", &"Shin.L", &"Shin.R"]
			if gear:
				target = source[i]
		if not _close(current[i], target):
			ok = false
			break
	check(ok, label + " skin, hair, cloth and equipment")


func _shoot(review: Review, roots: Array, dir: String, views: PackedStringArray) -> void:
	if DisplayServer.get_name() == "headless" or not dir.is_absolute_path() or DirAccess.make_dir_recursive_absolute(dir) != OK:
		check(false, "captures need an offscreen renderer and absolute --dir")
		return
	review.pose("Preflight", 0.0)
	for view in views:
		if view not in Review.PILOT_VIEWS:
			check(false, "invalid view " + view)
			return
		review.set_view(view)
		for id in Appearance.LOOKS:
			check(Appearance.apply(roots, id) == OK, "stage " + id)
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			var path := dir.path_join(view + "_" + id + ".png")
			check(get_viewport().get_texture().get_image().save_png(path) == OK, "save " + path)


func _part(root: Node3D) -> MeshInstance3D:
	return root.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D


func _press_state(players: Array[AnimationPlayer]) -> Array:
	var state := []
	for player in players:
		var model := player.get_parent()
		var rig := model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
		state.append([model.transform, model.visible, player.current_animation, player.current_animation_position])
		for i in rig.get_bone_count():
			state.append(rig.get_bone_global_pose(i))
	return state


func _check_pod(models: String) -> void:
	# Exercise the real GLTFDocument imports and manual clocks without
	# building another copy of the Pilot Bay in the headless process.
	var pod := Pod.new()
	add_child(pod)
	pod.proposal = Node3D.new()
	pod.add_child(pod.proposal)
	var seated := []
	var standing := []
	var originals: Array[ArrayMesh] = []
	var players: Array[AnimationPlayer] = []
	for suffix in ["", "_lod1", "_lod2"]:
		var rider := pod._load_model(models.path_join("seated_pilot" + suffix + ".glb"))
		var pilot := pod._load_model(models.path_join("pilot" + suffix + ".glb"))
		if not rider or not pilot:
			check(false, "missing pilot pair " + suffix)
			return
		pod.proposal.add_child(pilot)
		players.append(pod._attach(rider))
		if suffix:
			rider.remove_meta("review_asset")
			rider.hide()
		seated.append(rider)
		standing.append(pilot)
		originals.append(_part(rider).mesh)
	pod.tech = seated[0]
	pod.animation = players[0]
	pod.bench = pod._load_model(models.path_join("link_chair.glb"))
	var visitor := pod._load_model(models.path_join("shift_tech_lod1.glb"))
	if not pod.bench or not visitor:
		check(false, "missing chair or technician")
		return
	pod.proposal.add_child(visitor)
	pod.chair_animation = pod._attach(pod.bench)
	players.append(pod.chair_animation)
	var chair_mesh := _part(pod.bench).mesh
	var visitor_mesh := _part(visitor).mesh
	var reference_meshes: Array[ArrayMesh] = []
	for pilot in standing:
		reference_meshes.append(_part(pilot).mesh)
	for other in [pod.bench, visitor, standing[0]]:
		check(Appearance.apply([seated[0], other], "moss") == ERR_INVALID_DATA and _part(seated[0]).mesh == originals[0], "reject mixed set with " + String(other.get_meta("review_asset")))
	var hold := 41.0 / 24.0
	check(pod.pose(Pod.LINK, hold), "held press")
	for level in [1, 2]:
		players[level].play(Pod.LINK)
		players[level].seek(hold, true)
	var pressed := _press_state(players)
	var filtered := originals[0].surface_get_material(13).duplicate() as BaseMaterial3D
	filtered.texture_filter = FILTER
	_part(seated[0]).set_surface_override_material(13, filtered)
	var standing_skin := reference_meshes[0].surface_get_material(13).duplicate() as BaseMaterial3D
	standing_skin.texture_filter = FILTER
	_part(standing[0]).set_surface_override_material(13, standing_skin)
	for id: String in Appearance.PROFILES:
		var ok := Appearance.apply(seated, id) == OK
		check(ok, id + " seated levels accepted")
		if not ok:
			continue
		check(pressed == _press_state(players), id + " fingers, plunger and both clocks held")
		check(_part(standing[0]).mesh == reference_meshes[0] and _part(pod.bench).mesh == chair_mesh and _part(visitor).mesh == visitor_mesh, id + " no changes to standing pilot, link station or radio technician")
		var palette := Appearance._pigments(Appearance.PROFILES[id])
		# The near jacket has the same topology in both poses. The distance
		# exports reorder glove and hair seams during triangulation, so test
		# each vertex against that asset's own pigments.
		check(Appearance.apply(standing, id) == OK, id + " standing reference")
		for level in seated.size():
			var rider := _part(seated[level])
			var reference := _part(standing[level])
			var before := originals[level]
			var after := rider.mesh as ArrayMesh
			var label := id + " LOD" + str(level)
			var intact := after.shadow_mesh == before.shadow_mesh
			for i in after.get_surface_count():
				if not Appearance.DYES.has(before.surface_get_name(i)):
					intact = intact and after.surface_get_material(i) == before.surface_get_material(i)
				var src := before.surface_get_arrays(i)
				var dst := after.surface_get_arrays(i)
				for field in [Mesh.ARRAY_INDEX, Mesh.ARRAY_VERTEX, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_BONES]:
					intact = intact and src[field] == dst[field]
			check(intact, label + " equipment, geometry and shadow mesh")
			if level == 0:
				_check_hero(reference, reference_meshes[0], palette, id)
				var actual := after.surface_get_arrays(0)
				var target := reference.mesh.surface_get_arrays(0)
				check(actual[Mesh.ARRAY_COLOR] == target[Mesh.ARRAY_COLOR], label + " same coat, headset and pockets")
				var skin := rider.get_active_material(13) as BaseMaterial3D
				var value := skin.albedo_color.srgb_to_linear() * Color("cf936c").srgb_to_linear()
				check(value.is_equal_approx(palette[Appearance.SKIN]) and skin.texture_filter == FILTER and skin.albedo_texture == filtered.albedo_texture, id + " filtered hand and face shading")
			else:
				var rig := rider.get_node(rider.skeleton) as Skeleton3D
				_check_crowd(reference.mesh, reference_meshes[level], palette, "standing " + label)
				_check_crowd(after, before, palette, "seated " + label, rig)
			_check_fingers(rider, before, palette, label, level)
		check(Appearance.apply(standing, "original") == OK, id + " standing restored")
	check(Appearance.apply(seated, "original") == OK, "restore rider at hold")
	for level in seated.size():
		check(_part(seated[level]).mesh == originals[level] and not _part(seated[level]).has_meta(Appearance.SOURCE), "exact restoration level " + str(level))
	check(pressed == _press_state(players), "no drift on restore")
	check(pod.pose(Pod.LINK, 5.0) and pressed != _press_state(players), "reader still docks")


func _check_fingers(rider: MeshInstance3D, source: ArrayMesh, palette: Dictionary, label: String, level: int) -> void:
	var surface := 13 if level == 0 else 0
	var original := source.surface_get_arrays(surface)
	var result := rider.mesh.surface_get_arrays(surface)
	var rig := rider.get_node(rider.skeleton) as Skeleton3D
	var finger := rig.find_bone("Index.L")
	var count := 0
	var correct := true
	var bones: PackedInt32Array = result[Mesh.ARRAY_BONES]
	for i in result[Mesh.ARRAY_VERTEX].size():
		if bones[i * 4] != finger:
			continue
		if level > 0:
			var color: Color = original[Mesh.ARRAY_COLOR][i]
			if color.to_rgba32() >> 8 != Appearance.SKIN:
				continue
			correct = correct and _close(result[Mesh.ARRAY_COLOR][i], palette[Appearance.SKIN])
		count += 1
	check(count > 0 and correct, label + " plunger finger has the selected skin tone")
