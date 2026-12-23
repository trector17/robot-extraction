extends Node3D
## Preview of one static prop or single-player skeletal rig with two lighter
## variants. The caller supplies distance, e.g. from a gameplay camera.

var levels: Array[Node3D] = []
var players: Array[AnimationPlayer] = []
var active := -1
var file_bytes := 0
var thresholds := Vector2(12.0, 32.0)


func load_set(base: String) -> String:
	for suffix: String in ["", "_lod1", "_lod2"]:
		var path := base + suffix + ".glb"
		if not FileAccess.file_exists(path):
			return "Missing " + path
		file_bytes += FileAccess.get_size(path)
		var document := GLTFDocument.new()
		var state := GLTFState.new()
		var error := document.append_from_file(path, state)
		if error != OK:
			return "Cannot load %s (%s)" % [path, error_string(error)]
		var model := document.generate_scene(state) as Node3D
		if not model:
			return "Invalid scene " + path
		model.visible = false
		model.process_mode = Node.PROCESS_MODE_DISABLED
		for part in model.find_children("*", "MeshInstance3D", true, false):
			part.set_meta("no_auto_surface", true)
		add_child(model)
		levels.append(model)
		var animation_players := model.find_children("*", "AnimationPlayer", true, false)
		if animation_players.size() > 1:
			return "Expected at most one animation player in " + path
		var player := animation_players.front() as AnimationPlayer if animation_players else null
		players.append(player)
		if (player == null) != (players[0] == null):
			return "Animation player mismatch in " + path
		if player and player.get_animation_list() != players[0].get_animation_list():
			return "Animation clips differ in " + path
	return show_distance(0.0)


func show_distance(meters: float) -> String:
	var next := 0 if meters < thresholds.x else (1 if meters < thresholds.y else 2)
	if next == active:
		return ""
	var source := players[active] if active >= 0 else null
	var target := players[next]
	if source and not source.assigned_animation.is_empty():
		var clip := source.assigned_animation
		if not is_equal_approx(source.get_animation(clip).length, target.get_animation(clip).length):
			return "Clip duration changed for " + clip
		target.play(clip)
		target.seek(source.current_animation_position, true)
		if not source.is_playing():
			target.pause()
	if active >= 0:
		levels[active].visible = false
		levels[active].process_mode = Node.PROCESS_MODE_DISABLED
	active = next
	levels[active].visible = true
	levels[active].process_mode = Node.PROCESS_MODE_INHERIT
	return ""


func pose() -> Dictionary:
	var result := {}
	for skeleton: Skeleton3D in levels[active].find_children("*", "Skeleton3D", true, false):
		for i in skeleton.get_bone_count():
			result[skeleton.get_bone_name(i)] = skeleton.global_transform * skeleton.get_bone_global_pose(i)
	return result
