extends Node
## Hub integration checks use production placement, pilot and physics, including
## the close turns that put the Phase 7 camera inside a cabinet and a pipe.

const POSES := "res://tests/visual/hub_environment_cameras.json"

var checks := 0
var failures := 0
var hub: Hub
var pilot: HubPilot
var art: Node3D
var space: PhysicsDirectSpaceState3D


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	GameState.save_path = "user://place_game.json"
	HubState.save_path = "user://place_hub.json"
	LootVault.save_path = "user://place_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	GameState.companion = {"enabled": false}
	HubState.profile.created = true
	HubState.flags["first_run"] = {"done": ["link", "loot", "extract", "crack", "sell", "home"]}
	NemesisRoster.reset()
	hub = Hub.new()
	add_child(hub)
	pilot = hub.pilot
	art = hub.get_node("DistrictAssets")
	space = hub.get_world_3d().direct_space_state
	await _cameras()
	await _turns()
	_casino()
	_plaza()
	_arcade()
	await _workshop()
	_lanes()
	hub.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	print("Hub placement checks ", checks, " failures ", failures)
	get_tree().quit(1 if failures else 0)


func _pose(feet: Vector3, yaw: float, pitch: float) -> void:
	pilot.position = feet
	pilot.yaw = yaw
	pilot.pitch = pitch
	pilot.model_root.rotation.y = yaw
	pilot.velocity = Vector3.ZERO
	pilot._update_camera()
	pilot.reset_physics_interpolation()
	for i in 3:
		await get_tree().physics_frame


func _cameras() -> void:
	var poses: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(POSES))
	for key: String in poses:
		if key.get_slice("-", 0) not in ["plaza", "arcade", "base", "casino"]:
			continue
		var pose: Array = poses[key]
		art.set_proposed(pose[5])
		await _pose(Vector3(pose[0], pose[1], pose[2]), pose[3], pose[4])
		var eye := pilot.camera.global_position
		var expected := Vector3(pose[7][0], pose[7][1], pose[7][2])
		_check(eye.distance_to(expected) < 0.002 and is_equal_approx(pilot.camera.fov, 63.0),
				"%s camera %s expected %s" % [key, eye, expected])
		if key.ends_with("obstruction"):
			print(key, " camera ", eye, " arm ", pilot.spring.get_hit_length())
			_check(pilot.spring.get_hit_length() < pilot.spring.spring_length, key + " uses the real camera spring")
	art.set_proposed(true)


func _turns() -> void:
	# The old bad camera points must actually be inside our protected
	# volumes. A missing guard must not be able to pass an empty-world test.
	var point := PhysicsPointQueryParameters3D.new()
	point.collision_mask = HubPilot.CAMERA_LAYER
	for eye in [Vector3(11.60944, 2.042935, -12.846017), Vector3(91.473396, 2.07495, -3.344)]:
		point.position = eye
		_check(not space.intersect_point(point, 1).is_empty(), "known obstructed lens " + str(eye))
	var lens := SphereShape3D.new()
	lens.radius = 0.12
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = lens
	query.collision_mask = HubPilot.CAMERA_LAYER
	var stools := [Vector3(90.4, 0, -2.2), Vector3(95.2, 0, -2.25)]
	var standing := [Vector3(8, 0, -12), Vector3(10.4, 0, -12.25),
			Vector3(90, 0, -1.3), Vector3(93.6, 0, -1.3),
			Vector3(87, 0, -2.34), Vector3(91, 0, -2.34),
			Vector3(89.5, 0, 6.34), Vector3(93.6, 0, 6.25)]
	for feet: Vector3 in standing + stools:
		var seated := feet in stools
		pilot.seat_target = 1.0 if seated else 0.0
		for i in 32:
			await _pose(feet, TAU * i / 32, 0.095 if seated else -0.19)
			var eye := pilot.camera.global_position
			query.transform = Transform3D(Basis.IDENTITY, eye)
			_check(space.intersect_shape(query, 1).is_empty() and
					_guard_clear(eye, feet + Vector3.UP * (1.16 if seated else 1.5)),
					"clear lens and pilot from %s yaw step %d, eye %s" % [feet, i, eye])
			if feet.x > 80 and absf(feet.z + 2.34) < 0.01 and i == 16:
				_check(eye.y > 1.90, "camera clears the pilot's head when backed up to the control shelf")
		if seated:
			_check(pilot.spring.position.x < 0.05, "close orbit retracts beside cabinet")
	pilot.seat_target = 0.0
	var arcade := hub.module("arcade")
	for item in arcade.cabinets.values():
		await _pose(item.global_position * Vector3(1, 0, 1), 0, -0.1)
		_check(pilot.find_nearest_interactable() == item, "in reach " + item.prompt)
	var prize := arcade.prize_it as HubInteractable
	await _pose(prize.global_position * Vector3(1, 0, 1), -PI / 2, -0.1)
	_check(pilot.find_nearest_interactable() == prize, "prize counter in reach")
	_check(is_equal_approx(pilot.spring.position.x, 0.5), "restored shoulder away from guards")
	var stop := hub.module("pipe_network").interactables.plaza as HubInteractable
	await _pose(stop.global_position * Vector3(1, 0, 1), -PI / 2, 0.0)
	_check(pilot.find_nearest_interactable() == stop, "pipe stop remains in reach")


func _tiers(stem: String, expected := 1) -> Array[MeshInstance3D]:
	var levels: Array[MeshInstance3D] = []
	for model in art.get_children():
		if model.get_meta("review_asset", "") != stem:
			continue
		var parts := model.find_children("*", "MeshInstance3D", true, false)
		_check(parts.size() == 3, stem + " retains all three detail levels")
		for i in parts.size():
			_check(parts[i].get_meta("review_lod") == i, stem + " detail level " + str(i))
			levels.append(parts[i])
	_check(levels.size() == expected * 3, stem + " installation count")
	return levels


func _bounds(part: MeshInstance3D) -> AABB:
	return part.global_transform * part.mesh.get_aabb()


# Triangle bounds preserve openings inside the large assembly AABBs.
func _outside(mesh: MeshInstance3D, box: AABB, label: String) -> void:
	var faces := mesh.global_transform * mesh.mesh.get_faces()
	for i in range(0, faces.size(), 3):
		var triangle := AABB(faces[i], Vector3.ZERO).expand(faces[i + 1]).expand(faces[i + 2])
		if triangle.intersects(box):
			_check(false, "%s crosses %s at %s" % [mesh.name, label, triangle.get_center()])
			return
	_check(true, label)


func _sight(mesh: MeshInstance3D, origin: Vector3, target: Vector3, label: String) -> void:
	var faces := mesh.global_transform * mesh.mesh.get_faces()
	for i in range(0, faces.size(), 3):
		if Geometry3D.segment_intersects_triangle(origin, target, faces[i], faces[i + 1], faces[i + 2]) != null:
			_check(false, label + " covered by " + mesh.name)
			return
	_check(true, label)


func _workshop() -> void:
	var cases := _tiers("parts_case")
	var room := hub.get_node("BaseRoom") as HubBaseRoom
	var board := hub.module("wanted_board")
	_check(board.posters.is_empty(), "initial Wanted board empty")
	_notice(cases, board)
	var state := HomeBase.state()
	state.unlocked = true
	for slot: HomeStationSlot in room.quarters.slots.values():
		state.stations[slot.station_id] = HomeBase.max_station_level(slot.station_id)
		slot.refresh()
	for rival in ["hunter", "duelist", "ambusher"]:
		var record := NemesisRoster.new_pilot(rival)
		record.grudge = 1
		record.grudge_kind = "revenge"
	board.build()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(board.posters.size() == 3, "three active rivals")
	_notice(cases, board)
	for part in cases:
		var box := _bounds(part)
		_check(box.position.x > 8.95 and box.end.x < 11.75 and box.position.y > 1.11 and
				box.end.y < 2.86 and box.position.z > 35.55 and box.end.z < 35.79, "case seated in tool recess")
		_outside(room.get_node("WorkshopServiceBay"), box, "service opening")
		for slot: HomeStationSlot in room.quarters.slots.values():
			var s := slot.footprint
			var limit := slot.global_transform * AABB(Vector3(-s.x / 2, 0, -s.z / 2), s)
			_check(slot.level > 0 and slot.content.get_child_count() > 0 and not limit.intersects(box.grow(0.08)),
					"clear upgraded " + slot.station_id)
			var clear := true
			for mesh in slot.content.find_children("*", "MeshInstance3D", true, false):
				if _bounds(mesh).intersects(box):
					clear = false
			_check(clear, "built station equipment clears rack " + slot.station_id)
	await _pose(Vector3(0, 0, 33.62), PI, 0.013)
	var action := pilot.find_nearest_interactable()
	_check(action != null and action.get_parent() == board, "Wanted prompt still reached from normal reading distance")


func _notice(cases: Array[MeshInstance3D], board: Node3D) -> void:
	for part in cases:
		var box := _bounds(part)
		var ok := true
		for item in board.find_children("*", "MeshInstance3D", true, false):
			if box.intersects(_bounds(item)):
				ok = false
		_check(ok, "clear backing, cork, pins and poster art")
		for eye in [Vector3(0, 1.6, 12.65), Vector3(-6, 1.6, 26), Vector3(0, 1.6, 33.62)]:
			for label: Label3D in board.labels:
				_check(box.intersects_segment(eye, label.global_position) == null, "clear Wanted text from " + str(eye))


func _casino() -> void:
	var casino := hub.module("casino")
	var trim := casino.get_node("PortalJambs") as MeshInstance3D
	var opening := AABB(Vector3(-74.7, 0.065, -14), Vector3(1.5, 3.535, 4))
	_outside(trim, opening, "full casino passage")
	var tubes: Array[MeshInstance3D] = []
	for piece in casino.get_children():
		if piece is MeshInstance3D and piece.position.y < 4.0 and absf(piece.position.z - casino.DOOR_Z) < 2.2 and is_equal_approx(piece.position.x, casino.X1 + 0.25):
			tubes.append(piece)
	_check(tubes.size() == 3 and casino._bulbs.size() == 54, "old lights retained")
	for item in tubes:
		_outside(trim, _bounds(item), "recessed neon clear of jambs")
	var signs := 0
	var portals := _tiers("casino_portal")
	var approach := Vector3(-72.65, 1.6, -12)
	for item in casino.find_children("*", "Label3D", true, false):
		if item.text in ["BLACKJACK 1", "BLACKJACK 2", "ROULETTE"]:
			signs += 1
			_sight(trim, approach, item.global_position, item.text)
			for part in portals:
				_sight(part, approach, item.global_position, item.text)
	_check(signs == 3, "all three table signs")
	for part in portals:
		_outside(part, opening, "4 m door including top corners")
		var box := _bounds(part)
		for tube in tubes:
			_check(tube.visible and not box.intersects(_bounds(tube).grow(0.01)), "clear neon upright and lintel")
		for bulb in casino._bulbs:
			_check(bulb.visible and not box.intersects(_bounds(bulb).grow(0.04)), "marquee and crest separated")
	var forecourt := hub.module("districts").get_node("Paving_casino_forecourt") as MeshInstance3D
	_check(float(forecourt.material_override.get_shader_parameter("rough_base")) > 0.6, "arrow on rougher forecourt")


func _plaza() -> void:
	var frame := hub.find_child("CommonsPaving", true, false) as MeshInstance3D
	for dial in _tiers("station_clock", 2):
		var box := _bounds(dial)
		_outside(frame, box, "post clear of the clock")
		var east := box.get_center().x > 0.0
		var lamp := hub.find_child("ClockLampEast" if east else "ClockLampWest", true, false) as OmniLight3D
		_check(lamp != null and absf(lamp.global_position.z - box.get_center().z) > 1.1, "lamp offset from clock crown")
		_sight(frame, Vector3(0, 1.6, -7.2), box.get_center(), "view from the plaza")
		# A stem can miss the model but still hide PLAZA on the reverse face.
		# Use the saved reverse camera and its mirror at the opposite fork.
		var side := 1.0 if east else -1.0
		var eye := Vector3(side * 18.003, 2.299, -8.0 + side * 0.569)
		var face_x := box.get_center().x + 0.39 * side
		_sight(frame, eye, Vector3(face_x, 3.21, -8.0), "clock from the reverse approach")
		for offset in [-0.25, 0.0, 0.25]:
			var label := Vector3(face_x, 2.415, -8.0 + offset)
			_sight(frame, eye, label, "reverse PLAZA plate")
			_sight(frame, Vector3(0, 1.6, -7.2), label - Vector3.RIGHT * side * 0.78, "front PLAZA plate")
	# A clear dial can still put the lamp shade in front of the street
	# name beyond it. Check the actual lettering at the saved approach.
	var district := hub.module("districts")
	var approach := Vector3(-11.051326, 0.864924, -8.098091)
	for key in ["ArchTitle", "ArchSub"]:
		var sign_node := district.get_node("Arch_NEONSTRIP/" + key) as Label3D
		var span := SignKit.text_size(sign_node)
		for i in 17:
			for j in [-1, 0, 1]:
				var offset := Vector3(span.x * (i - 8) / 16.0, span.y * j * 0.4, 0)
				_sight(frame, approach, sign_node.to_global(offset), sign_node.text)
	var pipes := hub.module("pipe_network")
	var eye: Transform3D = pipes.board_view("plaza")
	var panel := pipes.stops.plaza.board as Node3D
	_check(_guard_clear(eye.origin, panel.to_global(Vector3.UP * pipes.BOARD_CY)), "pipe destination board readable")


func _guard_clear(a: Vector3, b: Vector3) -> bool:
	return space.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, HubPilot.CAMERA_LAYER)).is_empty()


func _arcade() -> void:
	var arcade := hub.module("arcade")
	var wires := arcade.get_node("CabinetFeeds") as MeshInstance3D
	_outside(wires, AABB(Vector3(74, 0, -2.6), Vector3(26, 4, 9.21)), "full arcade aisle")
	_check(arcade.cabinets.size() == 3 and arcade.all_cabinets.size() == 7, "three playable and four decorative machines")
	for cabinet: Node3D in arcade.all_cabinets:
		var guard := cabinet.get_node("CameraGuard") as StaticBody3D
		_check(guard.collision_layer == HubPilot.CAMERA_LAYER and guard.collision_mask == 0 and
				not guard.input_ray_pickable, "guard cannot intercept a click or pilot")
	for part in _tiers("arcade_cabinet", 2):
		var box := _bounds(part)
		_outside(wires, box, "feed ends outside cabinet")
		var matching := false
		for cab: Node3D in arcade.all_cabinets:
			if cab.global_position.distance_to(part.global_position) < 0.2:
				var shape := cab.get_node("CameraGuard").get_child(0) as CollisionShape3D
				var size := (shape.shape as BoxShape3D).size
				var volume := shape.global_transform * AABB(-size * 0.5, size)
				box.position.y = 1.15
				box.size.y = _bounds(part).end.y - box.position.y
				matching = volume.encloses(box)
		_check(matching, "camera guard covers the visible cabinet above the walking collider")
	for cab in arcade.cabinet_nodes.values():
		var screen: Transform3D = cab.screen_view()
		var ticket: Transform3D = cab.ticket_view()
		_check(_guard_clear(screen.origin, ticket.origin), "screen and ticket camera pan unobstructed")
		_check(cab.screen_click.enabled and cab.coin_click.enabled, "interactive screen and coin slot")
		var scores: Label3D = arcade.score_labels[cab.game_id]
		_sight(wires, cab.to_global(Vector3(0, 1.6, 1.5)), scores.global_position, "high scores visible")
		_check(scores.text.length() > 0 and _guard_clear(cab.to_global(Vector3(0, 1.6, 2.5)), scores.global_position),
				"score board over the cabinet")
	var signs := 0
	for item in arcade.prizes.find_children("*", "Label3D", true, false):
		if item.text == "PRIZES":
			signs += 1
			_check(_guard_clear(Vector3(90, 1.6, 1.2), item.global_position), "Prizes visible when leaving the cabinets")
	_check(signs == 1, "prize counter retains its sign")


func _lanes() -> void:
	var capsule := pilot.find_children("*", "CollisionShape3D", true, false)[0] as CollisionShape3D
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule.shape
	query.collision_mask = pilot.collision_mask
	query.collide_with_areas = false
	_check(pilot.collision_mask == 1 and pilot.spring.collision_mask == (1 | HubPilot.CAMERA_LAYER),
			"camera guards do not change collision for players")
	for visible in [false, true]:
		art.set_proposed(visible)
		for lane in [[Vector3(9.25, 0, 34.4), Vector3(11.45, 0, 34.4)],
				[Vector3(8, 0, -14), Vector3(8, 0, -8)],
				[Vector3(-14.6, 0, -9), Vector3(-14.6, 0, -7)],
				[Vector3(89.9, 0, -1.3), Vector3(95.4, 0, -1.3)],
				[Vector3(90, 0, 1.45), hub.module("arcade").prize_it.global_position * Vector3(1, 0, 1)],
				[Vector3(-72, 0, -13.59), Vector3(-76, 0, -13.59)],
				[Vector3(-72, 0, -12), Vector3(-76, 0, -12)],
				[Vector3(-72, 0, -10.41), Vector3(-76, 0, -10.41)]]:
			query.transform = Transform3D(Basis.IDENTITY, lane[0] + capsule.position + Vector3.UP * 0.01)
			query.motion = Vector3.ZERO
			var free := space.intersect_shape(query, 1).is_empty()
			query.motion = lane[1] - lane[0]
			_check(free and space.cast_motion(query)[0] >= 1.0, "pilot lane %s -> %s" % lane)
	query.motion = Vector3.ZERO
	query.transform = Transform3D(Basis.IDENTITY, Vector3(-74.2, 0.91, -15))
	_check(not space.intersect_shape(query, 1).is_empty(), "known blocker beside casino door")
	query.transform = Transform3D(Basis.IDENTITY, Vector3(96.6, 0.91, 2.2))
	_check(not space.intersect_shape(query, 1).is_empty(), "prize counter remains solid behind the approach")
