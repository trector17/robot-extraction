extends RefCounted
## One isolated set per review. Hosts retain ownership of the animated near
## model. Alternate skins sample its clock and never advance a second clock.

const Resources := preload("res://review/review_resources.gd")
const LABELS := ["Full", "Adaptive", "Middle", "Far"]
var groups: Array = []
var mode := 0
var totals := [0, 0, 0]


func _alternate(path: String, near_root: Node3D) -> Node3D:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_file(path, state) != OK:
		return null
	for texture in state.get_images():
		if texture is ImageTexture:
			var image := texture.get_image()
			if image and not image.has_mipmaps() and image.generate_mipmaps() == OK:
				texture.set_image(image)
	var root := document.generate_scene(state) as Node3D
	if root == null:
		return null
	var parts := root.find_children("*", "MeshInstance3D", true, false)
	if near_root is MultiMeshInstance3D:
		if parts.size() != 1:
			root.free()
			return null
		var batch := MultiMeshInstance3D.new()
		var instances: MultiMesh = near_root.multimesh
		batch.multimesh = MultiMesh.new()
		batch.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		batch.multimesh.mesh = parts[0].mesh
		batch.multimesh.instance_count = instances.instance_count
		for i in instances.instance_count:
			batch.multimesh.set_instance_transform(i, instances.get_instance_transform(i))
		batch.cast_shadow = near_root.cast_shadow
		batch.set_meta("no_auto_surface", true)
		root.free()
		return batch
	for mesh in parts:
		mesh.set_meta("no_auto_surface", true)
	return root


func attach(stage: Node3D, models: String) -> Error:
	var pool := Resources.new()
	for source: Node3D in stage.find_children("*", "Node3D", true, false):
		if not source.has_meta("review_asset"):
			continue
		var base := models.path_join(String(source.get_meta("review_asset")))
		var levels: Array[Node3D] = [source]
		var players: Array[AnimationPlayer] = []
		for level in range(3):
			if level > 0:
				var node := _alternate(base + "_lod%d.glb" % level, source)
				if not node:
					push_error("Missing or invalid level %d for %s" % [level, base.get_file()])
					return ERR_FILE_CANT_READ
				node.visible = false
				node.process_mode = Node.PROCESS_MODE_DISABLED
				node.transform = source.transform
				source.get_parent().add_child(node)
				levels.append(node)
			var candidates := levels[level].find_children("*", "AnimationPlayer", true, false)
			if candidates.size() > 1:
				return ERR_INVALID_DATA
			var player := candidates.front() as AnimationPlayer if candidates else null
			if player:
				player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
			players.append(player)
			if (player == null) != (players[0] == null):
				return ERR_INVALID_DATA
			if player:
				if player.get_animation_list() != players[0].get_animation_list():
					return ERR_INVALID_DATA
				for take in player.get_animation_list():
					if not is_equal_approx(player.get_animation(take).length, players[0].get_animation(take).length):
						return ERR_INVALID_DATA
			pool.share(levels[level])
		groups.append({"levels": levels, "players": players, "active": 0})
	return OK if not groups.is_empty() else ERR_DOES_NOT_EXIST


func _pick(group: Dictionary, camera: Camera3D) -> int:
	if mode != 1:
		return maxi(0, mode - 1)
	var distance := camera.global_position.distance_to(group.levels[0].global_position)
	# Half-metre deadband at each threshold prevents flapping during inspection.
	var close := 12.5 if group.active == 0 else 11.5
	var far := 31.5 if group.active == 2 else 32.5
	return 0 if distance < close else (1 if distance < far else 2)


func apply(camera: Camera3D) -> void:
	totals.fill(0)
	for group in groups:
		var active := _pick(group, camera)
		totals[active] += 1
		var target: Node3D = group.levels[active]
		if active != group.active:
			group.levels[group.active].visible = false
			if group.active > 0:
				group.levels[group.active].process_mode = Node.PROCESS_MODE_DISABLED
			group.active = active
			target.process_mode = Node.PROCESS_MODE_INHERIT
			target.visible = true
		if active == 0:
			continue
		target.transform = group.levels[0].transform
		var source: AnimationPlayer = group.players[0]
		if source and not source.assigned_animation.is_empty():
			var player: AnimationPlayer = group.players[active]
			if player.assigned_animation != source.assigned_animation:
				player.play(source.assigned_animation)
			player.seek(source.current_animation_position, true)


func check() -> bool:
	for group in groups:
		for i in 3:
			if group.levels[i].visible != (i == group.active):
				return false
			if i > 0 and group.levels[i].can_process() != (i == group.active):
				return false
		if group.active != 0 and group.players[0]:
			var source: AnimationPlayer = group.players[0]
			var active: AnimationPlayer = group.players[group.active]
			if active.assigned_animation != source.assigned_animation or not is_equal_approx(
					active.current_animation_position, source.current_animation_position):
				return false
	return true
