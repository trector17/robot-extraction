extends Node
## The player's own pilot wears the new pilot body in the hub: it follows the
## walker, takes its colours from the profile, runs at running pace, and gives
## way to the original figure whenever the hub camera is focused on a scene.

const Art := preload("res://scripts/hub/visual/hub_district_art.gd")
var failures := 0


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	print("  PASS  " if ok else "  FAIL  ", label)
	if not ok:
		failures += 1


func _level_mesh(figure: Node3D) -> Mesh:
	var part := _piece(figure, "outfit_jacket", 0)
	return part.mesh if part else null


## The piece mesh with this file id on one distance level (null if absent).
func _piece(figure: Node3D, id: String, level: int = 0) -> MeshInstance3D:
	for part: MeshInstance3D in figure.find_children("*", "MeshInstance3D", true, false):
		if String(part.get_meta("pilot_piece", "")) == id and int(part.get_meta("pilot_level", -1)) == level:
			return part
	return null


func _blend(part: MeshInstance3D, shape: String) -> float:
	return part.get_blend_shape_value(part.find_blend_shape_by_name(shape))


func _run() -> void:
	GameState.save_path = "user://player_pilot_game.json"
	HubState.save_path = "user://player_pilot_hub.json"
	LootVault.save_path = "user://player_pilot_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile.created = true
	var hub := Hub.new()
	add_child(hub)
	await get_tree().process_frame
	await get_tree().process_frame
	var layer := hub.get_node_or_null("DistrictAssets") as Art
	_check(layer != null, "the hub installs its art")
	if layer == null:
		_finish(hub)
		return
	var figure := layer._player_art as Node3D
	_check(figure != null and figure.get_meta("district_id") == "player", "the player's pilot has the new body")
	if figure == null:
		_finish(hub)
		return
	var pilot := hub.pilot
	_check(figure.get_child_count() == 3, "three levels of detail")
	_check(figure.is_visible_in_tree(), "the new body shows while walking the hub")
	_check(not pilot._stock_holder.visible, "the original figure is hidden")
	layer.set_process(false)  # step it by hand below

	# Follows the walker, on the floor, facing the way the original faces.
	pilot.global_position += Vector3(3.0, 0.0, -2.0)
	layer._process(1.0 / 60.0)
	var gap := Vector2(figure.global_position.x - pilot.global_position.x, figure.global_position.z - pilot.global_position.z)
	_check(gap.length() < 0.01, "follows the pilot's position")
	_check(absf(figure.global_position.y - pilot.global_position.y - 0.02) < 0.01, "stands on the floor")

	# Running (7.5 m/s) still plays the walk clip, and standing still rests.
	# On a 120 Hz display the pilot only moves every other rendered frame, so
	# the gait follows its velocity, not the per-frame displacement.
	var player := figure.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	for i in 8:
		pilot.velocity = Vector3(7.5, 0.0, 0.0)
		if i % 2 == 0:
			pilot.global_position += Vector3(7.5 / 60.0, 0.0, 0.0)
		layer._process(1.0 / 120.0)
		if i >= 2:
			_check(player.current_animation == "Pilot_Walk", "plays the walk clip at running pace (frame %d)" % i)
	pilot.velocity = Vector3.ZERO
	for i in 4:
		layer._process(1.0 / 60.0)
	_check(player.current_animation == "At_Rest", "rests when the pilot stops")
	# Fast travel (a jump in position with no speed) is not a run.
	pilot.global_position += Vector3(40.0, 0.0, 0.0)
	layer._process(1.0 / 60.0)
	_check(player.current_animation == "At_Rest", "a teleport does not play the walk clip")

	# Profile colours: a new jacket changes the mesh, and the saved choices stay.
	var before := _level_mesh(figure)
	HubState.profile.jacket = 3
	HubState.profile.hair = 4
	HubState.profile.outfit = 2
	HubState.profile_changed.emit()
	_check(_level_mesh(figure) != before, "a new jacket colour recolours the body")
	_check(int(HubState.profile.hair) == 4 and int(HubState.profile.outfit) == 2, "unused creator choices stay saved")
	await get_tree().process_frame
	_check(not pilot._stock_holder.visible, "the rebuilt original figure stays hidden")

	# The pilot is assembled from pieces on all three distance levels.
	for level in 3:
		for id in ["base", "outfit_jacket", "trousers_cargo", "boots_laced", "gloves_fingerless", "hair_swept", "headset_visor"]:
			_check(_piece(figure, id, level) != null, "level %d has the %s piece" % [level, id])
	_check(_piece(figure, "outfit_hoodie", 0) == null, "an outfit with no piece yet (Vest) shows the jacket")
	_check(layer._player_motion._meshes.size() == 3, "the walk and sit pose code still sees one mesh per level")
	_check(not (figure.find_children("*", "MeshInstance3D", true, false).filter(func(m): return String(m.name).begins_with("Pilot_Jacket") and m.visible)).size(), "the single-mesh pilot is hidden")
	var skin_before := _piece(figure, "base", 1).mesh
	var hair_before := _piece(figure, "hair_swept", 1).mesh
	HubState.profile.skin = 4
	HubState.profile.hair_color = 5
	HubState.profile_changed.emit()
	_check(_piece(figure, "base", 1).mesh != skin_before, "a new skin tone recolours the body at distance")
	_check(_piece(figure, "hair_swept", 1).mesh != hair_before, "a new hair colour recolours the hair at distance")
	_check(_piece(figure, "base", 0).get_surface_override_material(0) == null, "colours never edit the shared imported materials")

	# Body width: Slim, Average and Broad drive the blend shapes of the pieces
	# that follow the body (not hair or headset), on every level.
	for body in [0, 1, 2]:
		HubState.profile.body = body
		HubState.profile_changed.emit()
		for level in 3:
			var want_slim := 1.0 if body == 0 else 0.0
			var want_broad := 1.0 if body == 2 else 0.0
			var ok := true
			for id in ["base", "outfit_jacket", "trousers_cargo", "boots_laced", "gloves_fingerless"]:
				var part := _piece(figure, id, level)
				ok = ok and absf(_blend(part, "Body_Slim") - want_slim) < 0.001 and absf(_blend(part, "Body_Broad") - want_broad) < 0.001
			_check(ok, "body %d sets the width shapes on level %d" % [body, level])
	HubState.profile.body = 1
	# Hoodie, bald and no headset swap pieces in and out.
	HubState.profile.outfit = 1
	HubState.profile.hair = 6
	HubState.profile.headset = -1
	HubState.profile_changed.emit()
	_check(_piece(figure, "outfit_hoodie", 0) != null and _piece(figure, "outfit_jacket", 0) == null, "the Hoodie replaces the jacket")
	_check(_piece(figure, "hair_swept", 2) == null, "Bald shows no hair piece")
	_check(_piece(figure, "headset_visor", 1) == null, "no headset shows no headset piece")
	var hoodie_cloth := _piece(figure, "outfit_hoodie", 0).mesh
	HubState.profile.jacket = 1
	HubState.profile_changed.emit()
	_check(_piece(figure, "outfit_hoodie", 0).mesh != hoodie_cloth, "the hoodie takes the top colour")
	HubState.profile.outfit = 0
	HubState.profile.hair = 4
	HubState.profile.headset = 2
	HubState.profile_changed.emit()
	_check(_piece(figure, "outfit_jacket", 0) != null and _piece(figure, "hair_swept", 0) != null and _piece(figure, "headset_visor", 0) != null, "saved choices with no piece show the nearest one")
	_check(int(HubState.profile.hair) == 4 and int(HubState.profile.headset) == 2, "and they stay saved")

	# Conversations: the camera is focused, the pilot stands facing the other
	# person, and it is still the new body.
	hub.focus_view(hub, pilot.camera.global_transform, "", Callable(), 0.0)
	pilot.model_root.visible = true
	layer._process(1.0 / 60.0)
	_check(figure.visible and not pilot._stock_holder.visible, "the new body stays in a focused scene")

	# Bench: the body sits when asked, hands on its thighs, and stands again.
	var rig := figure.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var knee_gap := func() -> Vector3:
		return rig.get_bone_global_pose(rig.find_bone("Shin.R")).origin - rig.get_bone_global_pose(rig.find_bone("Thigh.R")).origin
	layer._process(1.0 / 60.0)
	_check((knee_gap.call() as Vector3).z < 0.15, "standing: the knee is not out in front")
	pilot.seat_style = &"bench"
	pilot.seat_target = 1.0
	for i in 4:
		layer._process(0.1)
	var seated: Vector3 = knee_gap.call()
	_check(seated.z > 0.3 and absf(seated.y) < 0.15, "seated: the thigh points forward")
	var knee := rig.get_bone_global_pose(rig.find_bone("Shin.R")).origin
	var foot := rig.get_bone_global_pose(rig.find_bone("Boot.R")).origin
	_check(foot.y < knee.y - 0.2 and absf(foot.z - knee.z) < 0.2, "seated: the shin hangs down from the knee")
	pilot.seat_target = 0.0
	for i in 4:
		layer._process(0.1)
	_check((knee_gap.call() as Vector3).z < 0.15, "standing again afterwards")
	# Walking off cancels a stuck seat request.
	pilot.seat_target = 1.0
	pilot.velocity = Vector3(3.0, 0.0, 0.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(pilot.seat_target == 0.0, "moving cancels the seat request")
	hub.end_focus(0.0)

	# The link rig dresses its clone with the new body and cleans up after.
	var stand_in := Node3D.new()
	hub.add_child(stand_in)
	var follower = layer.dress_follower(stand_in)
	_check(follower != null and follower.root.get_parent() == layer, "a stand-in gets the new body")
	if follower:
		stand_in.visible = false
		stand_in.global_position = pilot.global_position + Vector3(1.0, 0.0, 1.0)
		layer._process(1.0 / 60.0)
		_check(follower.root.visible and follower.root.global_position.distance_to(stand_in.global_position) < 0.05, "it follows even though the stand-in is hidden")
		follower.sit_style = &"chair"
		follower.sit = 1.0
		follower.head_hidden = true
		layer._process(1.0 / 60.0)
		var fr := follower.root.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
		var chair_gap := fr.get_bone_global_pose(fr.find_bone("Shin.R")).origin - fr.get_bone_global_pose(fr.find_bone("Thigh.R")).origin
		_check(chair_gap.z > 0.3, "reclined: legs out in front")
		_check(fr.get_bone_pose_scale(fr.find_bone("Head")).x < 0.01, "the head can be hidden")
		layer.release_follower(follower)
		await get_tree().process_frame
		_check(not is_instance_valid(follower.root), "released figures are freed")
	stand_in.queue_free()

	# Without the layer the original figure is the one you see.
	layer.set_proposed(false)
	_check(pilot._stock_holder.visible, "set_proposed(false) restores the original figure")
	_finish(hub)


func _finish(hub: Hub) -> void:
	hub.queue_free()
	await get_tree().process_frame
	for path in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(path)
	print("Player pilot model: %d failure(s)" % failures)
	get_tree().quit(1 if failures else 0)
