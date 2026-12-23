extends "res://tests/visual/port_ground.gd"
## Stationary handling study. Both rigs sample one explicit clock, even when hidden.
## The seeded map and the static port stage remain unchanged.

const CLIP := "Pallet_Lift"
const DURATION := 10.0
var animation: AnimationPlayer
var pallet_animation: AnimationPlayer
var lift: Node3D
var pallet: Node3D


func _replace_model(folder: String, key: String) -> Node3D:
	var old := models.get_node(key) as Node3D
	var rig := load_model(folder.path_join(key + "_rig.glb"))
	if not rig:
		return null
	rig.name = key + "_rig"
	rig.transform = old.transform
	old.free()
	models.add_child(rig)
	return rig


static func player_for(rig: Node3D) -> AnimationPlayer:
	if rig:
		var players := rig.find_children("*", "AnimationPlayer", true, false)
		if players.size() == 1:
			var player := players[0] as AnimationPlayer
			if player.has_animation(CLIP) and is_equal_approx(player.get_animation(CLIP).length, DURATION):
				player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
				return player
	push_error("Expected a single player with the ten-second Pallet_Lift")
	return null


func setup(folder: String, hour: float = 15.25) -> bool:
	if not super.setup(folder, hour):
		return false
	lift = _replace_model(folder, "yard_lift")
	pallet = _replace_model(folder, "salvage_pallet")
	animation = player_for(lift)
	pallet_animation = player_for(pallet)
	if not animation or not pallet_animation:
		return false
	var seconds := 0.0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seconds="):
			seconds = arg.trim_prefix("--seconds=").to_float()
	return pose(CLIP, seconds)


func pose(clip: String, seconds: float) -> bool:
	if clip != CLIP or not is_finite(seconds):
		return false
	for player: AnimationPlayer in [animation, pallet_animation]:
		if player.assigned_animation != CLIP:
			player.play(CLIP)
		player.seek(fposmod(seconds, DURATION), true)
	return true


func set_view(view: String) -> void:
	if view == "detail":
		for arg in OS.get_cmdline_user_args():
			if arg in ["--focus=mast", "--focus=forks"]:
				view = arg.trim_prefix("--focus=")
	if view not in ["detail", "mast", "forks"]:
		super.set_view(view)
		return
	robot.visible = false
	match view:
		"detail":
			_frame(Vector3(4.60, 1.55, 2.25), Vector3(0, 1.39, 0.55), 49.0)
		"mast":
			_frame(Vector3(0.68, 3.04, 2.26), Vector3(0, 2.61, 0.68), 46.0)
		"forks":
			_frame(Vector3(-0.70, 0.58, 3.66), Vector3(0, 0.68, 2.18), 65.0)


func _frame(eye: Vector3, target: Vector3, fov: float) -> void:
	camera.position = lift.transform * eye + anchor
	camera.look_at(lift.transform * target + anchor)
	camera.fov = fov
