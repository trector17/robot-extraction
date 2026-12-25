extends Node3D
## Visual layer shared by the real Hub and the review stage. The
## original scripts and colliders stay live, including busy/free pod swaps.

const Models := preload("res://scripts/hub/visual/district_models.gd")
const Motion := preload("res://scripts/hub/visual/district_motion.gd")
const Appearance := preload("res://scripts/hub/visual/pilot_appearance.gd")
const Pieces := preload("res://scripts/hub/visual/pilot_pieces.gd")
# The player's pilot walks and runs far faster than a bystander, so its gait
# clip advances less per metre and still reads as walking at running pace.
const PLAYER_STRIDE := 2.0
const PLAYER_TOP_SPEED := 9.0

var _models := Models.new()
var _motion: Array[Motion] = []
var _covered: Array[Node3D] = []
var _pod: BayPod
var _pod_art: Node3D
var _pod_meshes: Array[Node3D] = []
var _pod_figure: Node3D
var _elapsed := 0.0
var _hub: Hub
var _clearance: Array[Dictionary] = []
var _player_art: Node3D
var _player_motion: Motion


func install(hub: Hub, directory: String, manual: bool = false) -> Error:
	if _hub:
		return ERR_ALREADY_IN_USE
	name = "DistrictAssets"
	set_meta("draw_lod", false)
	set_process(not manual)
	_hub = hub
	if not directory.is_empty():
		var result := _models.open(directory)
		if result != OK:
			return result
		_workshop()
		_streets()
		_venues()
		_pilot_bay()
		_player()
		_models.close()
	seek(0.0)
	set_proposed(true)
	return OK


func _add(zone: String, stem: String, xf: Transform3D, clip: StringName = &"", phase := 0.0, look := "original", parent: Node3D = null) -> Node3D:
	var model := _models.make(stem, clip, look)
	if not model:
		return null
	model.set_meta("district_id", zone)
	(parent if parent else self).add_child(model, true)
	model.transform = xf
	if model.get_meta("district_clip") != &"":
		_motion.append(Motion.new(model, phase))
	return model


func _at(point: Vector3, yaw := 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw), point)


func _local(node: Node3D) -> Transform3D:
	return global_transform.affine_inverse() * node.global_transform


func _cover(node: Node3D) -> void:
	if node.visible:
		_covered.append(node)


func _visitor(zone: String, old: Node3D, look: String, floor_y: float, phase: float) -> void:
	if not old or not _add(zone, "pilot", _local(old), &"At_Rest", phase, look):
		return
	# Keep the parent visible. Its owner can still hide it near the camera
	# or add speech bubbles. Only replace the original mesh descendants.
	for mesh: MeshInstance3D in old.find_children("*", "MeshInstance3D", true, false):
		_cover(mesh)
	_motion.back().follow = old
	_motion.back().offset_y = floor_y


## The player's own pilot. The original figure stays built (it carries the
## sitting, talking and rig poses and every saved creator choice) but is hidden
## while this one follows it. The look comes from the profile through
## pilot_pieces.gd (body width, jacket or hoodie, swept or no hair, headset,
## colours); creator choices without a piece yet stay saved and are not shown.
func _player() -> void:
	var pilot := _hub.pilot
	if not pilot or not pilot.model_root:
		return
	var figure := _add("player", "pilot", Transform3D.IDENTITY, &"At_Rest")
	if not figure:
		return
	# Assembled from separate pieces (body width, jacket or hoodie, colours).
	# If a piece is missing, fall back to the single-mesh pilot.
	if not Pieces.dress(figure, HubState.profile) and Appearance.apply_profile(figure.get_children(), HubState.profile) != OK:
		figure.queue_free()
		_motion.pop_back()
		return
	var motion: Motion = _motion.back()
	motion.follow = pilot.model_root
	motion.offset_y = 0.02
	motion.stride = PLAYER_STRIDE
	motion.max_speed = PLAYER_TOP_SPEED
	motion.gate = _player_shown
	motion.speed_source = _player_speed
	_player_art = figure
	_player_motion = motion
	HubState.profile_changed.connect(_recolor_player)


# The pilot moves on the physics tick; its velocity is steady between ticks.
func _player_speed() -> float:
	var pilot := _hub.pilot
	return Vector2(pilot.velocity.x, pilot.velocity.z).length() if pilot else 0.0


func _player_shown() -> bool:
	return visible and _hub != null


func _recolor_player() -> void:
	if _player_art:
		if not Pieces.dress(_player_art, HubState.profile):
			Appearance.apply_profile(_player_art.get_children(), HubState.profile)


# The original figure stays hidden whenever this layer is showing. Scenes
# that sit the pilot down (bench) ask through HubPilot.seat_target.
func _sync_player(delta := 0.0) -> void:
	if not _player_art or not _hub.pilot:
		return
	var pilot := _hub.pilot
	pilot.set_stock_figure_visible(not _player_shown())
	var motion := _player_motion
	if motion:
		motion.sit_style = pilot.seat_style
		motion.sit = pilot.seat_target if delta <= 0.0 else move_toward(motion.sit, pilot.seat_target, delta * 4.0)


## Dress a node that walks and sits as a pilot (the link rig's stand-in clone)
## with the player's new body. The source keeps driving position and pose
## amounts; call release_follower() when it goes away. Null if there is no art.
func dress_follower(source: Node3D, stride: float = PLAYER_STRIDE) -> Motion:
	if not _player_art or not visible or not is_instance_valid(source):
		return null
	var figure := _player_art.duplicate() as Node3D
	add_child(figure, true)
	var motion := Motion.new(figure, 0.0)
	motion.follow = source
	motion.stride = stride
	motion.max_speed = PLAYER_TOP_SPEED
	motion.ignore_follow_visibility = true
	_motion.append(motion)
	return motion


func release_follower(motion: Motion) -> void:
	if motion == null:
		return
	_motion.erase(motion)
	if is_instance_valid(motion.root):
		motion.root.queue_free()


func _workshop() -> void:
	var base := _hub.get_node_or_null("BaseRoom") as HubBaseRoom
	if not base:
		return
	_add("base", "parts_case", _local(base) * _at(HubBaseRoom.WorkshopBay.CASE_MOUNT, PI))
	var crane := base.get_node_or_null("Hangar/Crane") as Node3D
	if crane:
		# Preserve both rails and the full-width travelling bridge.
		for child in crane.get_children():
			if child is Node3D and child.position.is_equal_approx(Vector3(2.0, -0.35, 0.0)):
				var mark := _local(crane).translated_local(Vector3(2.0, -0.21, 0))
				if _add("hangar", "bridge_hoist", mark):
					_cover(child)
				break


func _streets() -> void:
	var streets := _hub.module("districts")
	if not streets:
		return
	# Keep the upper badge below the original lamp at 4.2 m.
	for x in [-16.0, 16.0]:
		_add("plaza", "station_clock", _at(Vector3(x, 2.30, -8), -signf(x) * PI / 2.0))
	var plaza := _hub.module("plaza_life")
	if plaza:
		# Leave rivals, named talkers and pilots carrying purchases alone.
		for i in [0, 1, 2]:
			if i < plaza.crowd.walkers.size():
				var w: PlazaCrowd.Walker = plaza.crowd.walkers[i]
				if w.carry.is_empty() and not w.quiet:
					_visitor("plaza", w.node, ["navy", "original", "moss"][i], 0.02, i * 1.9)
	# The first Neon Strip pedestrian crosses the plaza approach.
	var neon := streets.get_node_or_null("Crowd_neon_strip") as PlazaCrowd
	if neon and not neon.walkers.is_empty():
		var visitor: PlazaCrowd.Walker = neon.walkers[0]
		if visitor.carry.is_empty() and not visitor.quiet:
			_visitor("neon_strip", visitor.node, "moss", 0.02, 2.72)
	var truck := streets.get_node_or_null("FoodTruck") as Node3D
	if truck and _add("market", "food_truck", _local(truck).rotated_local(Vector3.UP, PI)):
		_cover(truck)
	for key in ["ring_road", "neon_strip"]:
		var path := "Stall_SKEWERSTAND" if key == "ring_road" else "Stall_SPARKSKEWERS"
		var stall := streets.get_node_or_null(path) as Node3D
		var phase := 1.2 if key == "ring_road" else 3.4
		if stall and _add(key, "skewer_stand", _local(stall), &"Grill_Service", phase):
			# Preserve the original cook if the pilot package is absent.
			var cook := stall.get_node_or_null("Cook") as Node3D
			for item in stall.get_children():
				if item != cook and item is Node3D:
					_cover(item)
			var pose := _local(stall).translated_local(Vector3(0, 0, -0.15))
			if cook and _add(key, "pilot", pose, &"At_Rest", phase, "bone" if key == "ring_road" else "navy"):
				_cover(cook)
				_motion.back().task = "grill"
	var tv := streets.get_node_or_null("RingTV") as Node3D
	if tv:
		for side in [-4.3, 4.3]:
			var mark := _local(tv).translated_local(Vector3(side, 0.605, 2.6))
			if _add("ring_road", "speaker_stack", mark):
				for box in tv.get_children():
					if box is MeshInstance3D and is_equal_approx(box.position.x, side) and box.position.z > 2.5:
						_cover(box)
	# Market walkers already have a route past the food truck.
	var street := streets.get_node_or_null("Crowd_market_street") as PlazaCrowd
	if street and street.walkers.size() >= 3:
		_visitor("market", street.walkers[2].node, "moss", 0.02, 1.8)


func _venues() -> void:
	if _hub.module("arena"):
		for side in [-1.0, 1.0]:
			_add("arena", "ring_emblem", _at(Vector3(7.1 * side, 1.4, -83.79)))
			var box := _add("arena", "speaker_stack", _at(Vector3(10.0 * side, 3.2, -83.31)))
			if box:
				_shelf(box)
	var casino := _hub.module("casino")
	if casino:
		_add("casino", "casino_portal", _local(casino) * _at(casino.portal_mount(), PI / 2))
		for i in casino._walkers.size():
			_visitor("casino", casino._walkers[i].root, "navy" if i == 0 else "bone", 0.044, 2.5 * i)
	var vendors := _hub.module("vendors")
	if vendors and vendors.shop_roots.has("quartermaster"):
		var shop: Node3D = vendors.shop_roots.quartermaster
		for side in [-1.0, 1.0]:
			# Shop space is +X into the building. Keep glass, plinth,
			# hanging window sign and Sarge's interactive counter intact.
			var top := Vector3(31.62, 0.762, side * 2.475)
			if _add("vendors", "vendor_rack", _local(shop) * _at(top, -PI / 2.0)):
				# Only the old merchandise's tag hangs inside the new case.
				# Restore the string and card together with the original stock.
				var tag := shop.get_node_or_null("StockTagL" if side < 0 else "StockTagR") as Node3D
				if tag:
					_cover(tag)
				# The old split pane had a decorative centre strip straight
				# over both labels. Keep the perimeter and transom intact.
				var mullion := Vector3(31.08, 1.575, top.z)
				for item in shop.get_children():
					if not item is MeshInstance3D:
						continue
					if item.position.is_equal_approx(mullion):
						_cover(item)
					elif is_equal_approx(item.position.x, top.x) and absf(item.position.z - top.z) < 0.35 and item.position.y > 0.80 and item.position.y < 1.05:
						_cover(item)
	var arcade := _hub.module("arcade")
	if arcade:
		for cab in arcade.all_cabinets:
			# Interactive cabinets have live screens, token slots and
			# ticket printouts. Dress only the decorative row.
			if cab.playable or cab.position.z > 0.0:
				continue
			var mark := _local(cab).translated_local(Vector3.UP * 0.04)
			var phase := fposmod(cab.position.x, 4.0)
			if _add("arcade", "arcade_cabinet", mark, &"", phase):
				var pos := mark * _at(Vector3(0, 0, 0.85), PI)
				if _add("arcade", "pilot", pos, &"At_Rest", phase, "moss" if cab.position.x < 39 else "bone"):
					_cover(cab)
					_motion.back().task = "play"
				else:
					# Keep the human player attached to this cabinet.
					for item in cab.get_children():
						if item is Node3D and not item.position.is_equal_approx(Vector3(0, 0, 0.85)):
							_cover(item)


# Arena PA boxes bolt to a raised shelf. The brackets sit entirely above
# the pilot capsule and to either side of the gateway.
func _shelf(speaker: Node3D) -> void:
	var shelf := Node3D.new()
	shelf.name = "WallSupport"
	shelf.transform = speaker.transform
	add_child(shelf)
	var steel := BayKit.steel(Color("444858"))
	var orange := BayKit.painted(Color("bd6027"))
	BayKit.bb(shelf, Vector3(1.18, 0.085, 1.06), Vector3(0, -0.043, 0.02), steel)
	BayKit.bx(shelf, Vector3(1.1, 0.032, 0.014), Vector3(0, -0.041, 0.556), orange)
	for side in [-0.39, 0.39]:
		BayKit.bb(shelf, Vector3(0.105, 0.73, 0.10), Vector3(side, -0.405, -0.45), steel)
		BayKit.rod(shelf, Vector3(side, -0.67, -0.44), Vector3(side, -0.067, 0.38), 0.042, steel)
	for part in shelf.get_children():
		part.visibility_range_end = 30.0
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _pilot_bay() -> void:
	var bay := _hub.module("pilot_bay")
	if not bay:
		return
	var bay_floor := 0.012
	var bench := _add("pilot_bay", "relay_bench", _at(Vector3(44.65, bay_floor, 27.22)))
	var tech := _add("pilot_bay", "shift_tech", _at(Vector3(42.88, bay_floor, 27.98), -0.25), &"Radio_Check", 1.45)
	_allow_passage(bench)
	_allow_passage(tech)
	var stance := _at(Vector3(39.83, bay_floor, 16.08), -PI / 2)
	var post := stance.translated_local(Vector3(-1.22, 0, 0.055))
	var charger := _add("pilot_bay", "charge_post", post)
	if charger:
		_allow_passage(charger)
		_allow_passage(_add("pilot_bay", "grid_mechanic", stance, &"Grid_Rounds", 4.25))
	for i in mini(3, bay.walkers.size()):
		_visitor("pilot_bay", bay.walkers[i].root, ["moss", "original", "bone"][i], bay_floor, 1.65 * i)
	_pod = bay.pod(5)
	if not _pod:
		return
	var station := Node3D.new()
	station.name = "Pod05"
	station.transform = _local(_pod)
	add_child(station)
	var mark := _at(Vector3.ZERO, PI)
	var count := _motion.size()
	var chair := _add("pilot_bay", "link_chair", mark, &"Pod_Link", 0.0, "original", station)
	if not chair or not _add("pilot_bay", "seated_pilot", mark, &"Pod_Link", 0.0, "navy", station):
		_motion.resize(count)
		station.free()
		return
	_pod_art = station
	var jackets := [BayKit.rubber(), BayKit.rubber(Color("161b29")), BayKit.rubber(Color("6f2e1c"))]
	for i in 3:
		var x := (i - 1) * 0.07
		BayKit.cable(station, Vector3(x, 2.2, 1.24), Vector3(x * 2.0, 4.3, 2.35), -0.15, 0.025, jackets[i], 9)
		BayKit.cable(station, Vector3(x, 0.35, 1.24), Vector3(x * 1.5 + 0.5, 0.05, 1.7), 0.05, 0.022, jackets[i], 6)


# Never hide the pod parent. HubPilot searches visible interactables and
# must still see pod 05's locked reason. Its free seat stays fully original.
func _sync_pod() -> void:
	if not _pod_art:
		return
	var use := visible and _pod.occupied and _pod.state == "idle"
	_pod_art.visible = use
	if not use or _pod_figure != _pod.figure:
		for node in _pod_meshes:
			if is_instance_valid(node):
				node.show()
		_pod_meshes.clear()
		_pod_figure = null
	if use and _pod_meshes.is_empty():
		_pod_figure = _pod.figure
		for item in _pod.find_children("*", "GeometryInstance3D", true, false):
			if item.visible and item != _pod.status_label:
				_pod_meshes.append(item)
				item.hide()


func set_proposed(enabled: bool) -> void:
	visible = enabled
	for node in _covered:
		if is_instance_valid(node):
			node.visible = not enabled
	_sync_pod()
	_sync_player()


func seek(seconds: float) -> void:
	_elapsed = seconds
	_sync_pod()
	for actor in _motion:
		actor.sample(seconds, 0, Vector3.ZERO)


# Only the two Pilot Bay service stations occupy previously open floor.
# Keep them visual-only: protect the pilot silhouette and spring-arm line
# without adding a collider, rerouting paths or changing camera controls.
func _allow_passage(item: Node3D) -> void:
	if item:
		var parts := item.find_children("*", "MeshInstance3D", true, false)
		var bounds: AABB = item.transform * parts[0].mesh.get_aabb()
		_clearance.append({"root": item, "meshes": parts, "box": bounds, "fade": 0.0})


func _clear_view(eye: Vector3, delta: float) -> void:
	var torso := to_local(_hub.pilot.global_position) + Vector3.UP
	var origin := to_local(eye)
	for prop in _clearance:
		var box: AABB = prop.box
		var next := 0.0
		if box.get_center().distance_squared_to(torso) < 64.0 or box.has_point(origin):
			# Only once the pilot is walking into it: standing next to a
			# station or its crew must not make them vanish.
			var distance := torso.distance_to(torso.clamp(box.position, box.end))
			next = 1.0 - smoothstep(0.0, 0.2, distance)
			if box.has_point(origin):
				next = 1.0
			elif box.intersects_segment(origin, torso) != null:
				next = maxf(next, 0.7)
		if prop.fade == next:
			continue
		prop.fade = maxf(next, move_toward(prop.fade, next, 5.0 * delta))
		prop.root.visible = prop.fade < 1.0
		for mesh in prop.meshes:
			mesh.transparency = prop.fade


func _process(delta: float) -> void:
	if not visible:
		return
	_sync_pod()
	_sync_player(delta)
	_elapsed += delta
	var camera := get_viewport().get_camera_3d()
	var eye := camera.global_position if camera else _hub.global_position
	_clear_view(eye, delta)
	for actor in _motion:
		actor.sample(_elapsed, delta, eye)


func _exit_tree() -> void:
	if is_instance_valid(_hub) and _hub.is_inside_tree():
		set_proposed(false)
