extends Node
## Headless city review. Without models this checks the unmodified location
## and all 11 camera moves. With --models= it enforces the full 51-GLB pack.

const Stage := preload("res://tests/visual/hub_district_review.gd")
const Models := preload("res://scripts/hub/visual/district_models.gd")
const Broker := preload("res://scripts/hub/vendors/broker_counter.gd")
const HEROES := {
	"plaza": "station_clock", "base": "parts_case", "hangar": "bridge_hoist",
	"pilot_bay": "relay_bench", "ring_road": "speaker_stack", "arena": "ring_emblem",
	"neon_strip": "skewer_stand", "casino": "casino_portal", "market": "food_truck",
	"vendors": "vendor_rack", "arcade": "arcade_cabinet",
}
var failures := 0
var stage: Stage


func _ready() -> void:
	GameState.save_path = "user://hub_district_test_game_unused.json"
	HubState.save_path = "user://hub_district_test_hub_unused.json"
	LootVault.save_path = "user://hub_district_test_loot_unused.json"
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		printerr("  FAIL  ", label)
		failures += 1


func _run() -> void:
	var models := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--models="):
			models = arg.trim_prefix("--models=")
	_paths()
	for tier in 7:
		var pips := Broker.shelf_pips(tier)
		check(pips.length() == A11y.pip_count(tier), "shelf displays the rarity count")
		for dot in pips:
			check(ThemeDB.fallback_font.has_char(dot.unicode_at(0)), "shelf pips use the bundled font")
	var mouse := Input.mouse_mode
	var flags := HubState.flags.duplicate(true)
	var profile := HubState.profile.duplicate(true)
	stage = Stage.new()
	add_child(stage)
	if stage.setup(models) != OK:
		printerr("Hub district setup failed.")
		get_tree().quit(1)
		return
	var ranges := stage.hub.get_node("DrawDistance") as DrawDistance
	var initial_count := ranges.ranged_count()
	check(HubState.flags == flags, "room build leaves original flags")
	check(initial_count > 10000, "world geometry ranged before first draw")
	check(stage._screens_pending, "distant arcade screens wait")
	await get_tree().process_frame
	await get_tree().process_frame
	check(ranges.ranged_count() == initial_count, "initial ranges retained for future settings changes")
	check(HubState.flags == flags, "deferred drawing leaves original flags")
	check(stage.hub.get_node("BaseRoom/Quarters/Decor/Socket_rug_lounge").get_child_count() > 0, "decor built and retained")
	_frozen_screens()
	check(not stage.hub.can_process() and not stage.hub.pilot.controls_enabled, "no active player or game logic")
	check(not get_tree().paused and Input.mouse_mode == mouse, "viewer retains input")
	check(stage.hub.modules.size() == 8 and stage.areas.size() == Hub.ZONES.size(), "all 11 real districts")
	check(stage.proposal.name == "DistrictAssets", "viewer root")
	_cameras()
	_world()
	await _lanes()
	if not models.is_empty():
		_art()
		_life()
		_clearance()
		if "--bench" in OS.get_cmdline_user_args():
			_measure()
	else:
		check(stage.proposal.get_child_count() == 0, "empty catalogue keeps original art")
	stage.free()
	check(HubState.flags == flags and HubState.profile == profile, "no progression or profile changes")
	for path in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		check(not FileAccess.file_exists(path), "no write to " + path)
	print("Hub district review failures: ", failures)
	get_tree().quit(1 if failures else 0)


func _paths() -> void:
	var library := Models.new()
	for bad in [".", "assets", "res://assets", "user://assets", "https://example.org", "//share/dir", "/tmp/../etc"]:
		check(library.open(bad) != OK, "reject nonlocal or unbounded " + bad)
	check(not library._valid("not a glTF".to_utf8_buffer()), "short data")
	check(not library._local_image("../file.png") and not library._local_image("Textures/x.jpg"), "only packed images allowed")
	check(Stage.asset_stems().size() == 17, "expected catalogue")


func _frozen_screens() -> void:
	var cabinets: Array = stage.hub.modules.arcade.all_cabinets
	for cabinet in cabinets:
		check(cabinet.viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED, "distant cabinet dormant")
	stage.set_view("arcade", 0)
	check(not stage._screens_pending, "arcade initialized for its first view")
	for cabinet in cabinets:
		check(cabinet.viewport.render_target_update_mode == SubViewport.UPDATE_ONCE, "one draw per arcade canvas")
		check(cabinet.screen.game and not cabinet.screen.can_process(), "real frozen arcade game")
		check(cabinet.viewport.get_texture() and cabinet.viewport.size.x >= 320, "complete CRT source")
		# Stand in for the renderer consuming UPDATE_ONCE in headless mode.
		cabinet.viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	stage.set_view("arcade", 1)
	stage.seek(1.85)
	for cabinet in cabinets:
		check(cabinet.viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED, "scrubbing reuses screen")


func _light_state() -> Array:
	var env := (stage.hub.find_children("*", "WorldEnvironment", true, false)[0] as WorldEnvironment).environment
	var values := [env.ambient_light_color, env.ambient_light_energy, env.glow_bloom,
		env.glow_intensity, env.glow_hdr_threshold, env.tonemap_exposure, env.fog_density]
	for light: Light3D in stage.hub.find_children("*", "Light3D", true, false):
		values.append([light.is_visible_in_tree(), light.light_color, light.light_energy])
	return values


func _cameras() -> void:
	var seen := {}
	var obstacles := []
	for node: CollisionShape3D in stage.hub.find_children("*", "CollisionShape3D", true, false):
		if node.shape is BoxShape3D and node.get_parent() is StaticBody3D:
			var box: BoxShape3D = node.shape
			obstacles.append([node.global_transform.affine_inverse(), AABB(-0.5 * box.size, box.size), node])
	for area in stage.areas:
		check(HEROES.has(area.id) and not seen.has(area.id), "valid unique zone " + area.id)
		seen[area.id] = true
		check(area.views.size() >= 2 and area.name == Hub.ZONE_NAMES[area.id], "paired views " + area.id)
		var a: Vector3 = area.views[0].transform.origin
		var b: Vector3 = area.views[1].transform.origin
		for item in obstacles:
			var inv: Transform3D = item[0]
			var box: AABB = item[1]
			if box.grow(0.035).intersects_segment(inv * a, inv * b) != null:
				check(false, "camera blocked in %s by %s" % [area.id, item[2].get_path()])
		for i in area.views.size():
			check(stage.set_view(area.id, i), "select shot")
			check(stage.camera.fov > 20.0 and stage.camera.fov < 75.0, "field of view")
			check(stage.camera.is_position_in_frustum(area.views[i].focus), "per-shot focus")
			if i == 0:
				check(stage.camera.is_position_in_frustum(area.focus), "focus framed in " + area.id)
			var lens := stage.camera.global_transform
			var outside := String(area.id) not in ["base", "pilot_bay", "arcade"]
			check(stage.hub._moon.moon.is_visible_in_tree() == outside, "sun at " + area.id)
			var lights := _light_state()
			stage.set_proposed(false)
			check(_light_state() == lights, "matched lighting " + area.id)
			stage.set_proposed(true)
			check(stage.camera.global_transform == lens, "comparison camera stays fixed")
	check(not stage.set_view("missing", 0) and not stage.set_view("plaza", -1), "unknown shot rejected")
	stage.set_night(false)
	var env := (stage.hub.find_children("*", "WorldEnvironment", true, false)[0] as WorldEnvironment).environment
	check(env.glow_normalized and env.glow_bloom <= 0.011 and env.tonemap_exposure < 1.05, "daylight sign contrast")
	stage.camera.global_transform = stage.areas[0].views[0].transform
	stage.seek(3.4)
	check(stage.hub._moon.moon.is_visible_in_tree(), "day sun after direct camera move from arcade")
	var lights := _light_state()
	stage.set_proposed(false)
	check(_light_state() == lights, "matched daylight")
	stage.set_proposed(true)
	stage.set_night(true)
	check(env.glow_normalized and env.glow_bloom <= 0.026 and env.tonemap_exposure > 1.10, "night glow")


func _interaction_state() -> Dictionary:
	var state := {}
	for group in ["hub_clickable", "hub_interactable"]:
		for node: Node3D in get_tree().get_nodes_in_group(group):
			state[node.get_instance_id()] = [node.global_transform, node.is_visible_in_tree()]
	for node: CollisionObject3D in stage.hub.find_children("*", "CollisionObject3D", true, false):
		state[node.get_instance_id()] = [node.global_transform, node.collision_layer, node.collision_mask]
	return state


func _world() -> void:
	stage.set_proposed(false)
	var old := _interaction_state()
	check(old.size() > 120, "real collision and interaction set")
	stage.set_proposed(true)
	check(old == _interaction_state(), "same targets, physics layers and transforms")
	check(stage.proposal.find_children("*", "CollisionObject3D", true, false).is_empty(), "no imported physics")
	check(stage.proposal.find_children("*", "Camera3D", true, false).is_empty(), "no imported cameras")
	check(stage.proposal.find_children("*", "Light3D", true, false).is_empty(), "no imported lights")


func _art() -> void:
	var assets := {}
	var count := 0
	var fixtures := 0
	var city_materials := {}
	var source_meshes := {}
	for model in stage.proposal.find_children("*", "Node3D", true, false):
		if not model.has_meta("review_asset"):
			continue
		var stem: String = model.get_meta("review_asset")
		var zone: String = model.get_meta("district_id")
		# The player follows the pilot through all zones. Its model is
		# installed by the same catalogue as the fixed district assets.
		var valid_zone := zone in Hub.ZONES or (zone == "player" and stem == "pilot")
		check(stem in Stage.asset_stems() and valid_zone, "asset metadata " + zone + "/" + stem)
		count += 1
		if not assets.has(zone):
			assets[zone] = []
		assets[zone].append(stem)
		var levels := model.find_children("*", "MeshInstance3D", true, false)
		check(levels.size() == 3, "three tiers in " + stem)
		var prev := 0.0
		for i in levels.size():
			var part := levels[i] as MeshInstance3D
			check(part.get_meta("no_auto_surface") and part.get_meta("review_lod") == i, "tier identity " + stem)
			check(part.visibility_range_begin == prev and part.visibility_range_end > prev and part.visibility_range_end_margin == 0.0, "continuous LOD " + stem)
			check(part.custom_aabb == levels[0].custom_aabb, "same culling centre " + stem)
			if stem != "pilot":
				check(source_meshes.get_or_add([stem, i], part.mesh) == part.mesh, "shared source mesh " + stem)
			if stem == HEROES.get(zone):
				_check_lane_mesh(zone, part)
			if stem == "parts_case":
				_workshop_clearance(part.global_transform * part.mesh.get_aabb())
			if stem == "casino_portal":
				_door_clearance(part.global_transform * part.mesh.get_aabb())
			if zone != "pilot_bay" and stem != "pilot":
				for slot in part.mesh.get_surface_count():
					var mat := part.get_active_material(slot) as BaseMaterial3D
					check(mat and mat.albedo_texture != null, "textured city atlas on " + stem)
					if mat:
						check(city_materials.get_or_add(mat.resource_name, mat) == mat, "same atlas resource " + stem)
			prev = part.visibility_range_end
	check(stage.shares_textures() and city_materials.size() == 2, "two shared city materials")
	check(assets.get("player", []) == ["pilot"], "one pilot follows the player")
	for zone in HEROES:
		check(HEROES[zone] in assets.get(zone, []), "hero asset in " + zone)
	for stem in Stage.asset_stems():
		if stem in assets.get("pilot_bay", []):
			fixtures += 1
	check(fixtures == 7, "seven Pilot Bay assets")
	print("  ", count, " placements, ", stage.proposal._motion.size(), " animated")
	var rack := stage.hub.modules.vendors.shop_roots.quartermaster as Node3D
	var hidden_goods := 0
	var split_panes := 0
	var stock_tags := 0
	for child in rack.get_children():
		if child.has_node("Card") and child in stage.proposal._covered:
			stock_tags += 1
			check(child.name in [&"StockTagL", &"StockTagR"], "only the old window stock has a replacement")
			check(not child.get_node("Card").is_visible_in_tree(), "old merchandise tag clear of case")
		if child is MeshInstance3D and child in stage.proposal._covered:
			if child.mesh.get_aabb().size.is_equal_approx(Vector3(0.06, 1.65, 0.04)):
				split_panes += 1
			else:
				hidden_goods += 1
	check(stock_tags == 2, "one stock tag per replacement")
	var signs := 0
	for label: Label3D in rack.find_children("*", "Label3D", true, false):
		if label.text in ["RED YARD\nREADY", "NO\nHAGGLING"]:
			signs += 1
			check(label.is_visible_in_tree(), "keep original window lettering")
	check(signs == 2, "both display signs present")
	check(hidden_goods == 4, "exactly two displays per quartermaster window")
	check(split_panes == 2, "both shelf signs clear of centre strips")
	var streets := stage.hub.module("districts")
	check(not streets.get_node("FoodTruck").visible, "one market truck")
	check(not streets.get_node("Stall_SPARKSKEWERS/Cook").visible, "one cook at neon stall")
	for cab in stage.hub.modules.arcade.all_cabinets:
		check(cab.visible == (cab.playable or cab.position.z > 0), "preserve playable machines and opposing row")
	stage.set_proposed(false)
	for path in ["StockTagL/Card", "StockTagR/Card"]:
		var tag := rack.get_node_or_null(path) as Node3D
		check(tag != null and tag.is_visible_in_tree(), "stock tag restored with original window")
	for node in stage.proposal._covered:
		check(node.visible, "original restored")
	stage.set_proposed(true)
	for node in stage.proposal._covered:
		check(not node.visible, "alternate art restored")


func _workshop_clearance(bounds: AABB) -> void:
	# Include the real grudge board even though the camera study skips
	# that module. Reserve both station footprints before they are built.
	var wanted := preload("res://scripts/nemesis/wanted_board.gd").new()
	stage.hub.add_child(wanted)
	wanted.setup(stage.hub)
	var obstacles: Array[AABB] = []
	for part: MeshInstance3D in wanted.find_children("*", "MeshInstance3D", true, false):
		obstacles.append(part.global_transform * part.mesh.get_aabb())
	wanted.free()
	var room := stage.hub.get_node("BaseRoom") as HubBaseRoom
	for slot: HomeStationSlot in room.quarters.slots.values():
		var size := slot.footprint
		obstacles.append(slot.global_transform * AABB(Vector3(-size.x / 2, 0, -size.z / 2), size))
	# The entire sweep of viewing rays lies inside this box.
	var sweep := bounds
	for area in stage.areas:
		if area.id == "base":
			for shot in area.views:
				sweep = sweep.expand(shot.transform.origin)
	for obstacle in obstacles:
		check(not sweep.grow(0.08).intersects(obstacle), "clear case and workshop camera path")


func _door_clearance(bounds: AABB) -> void:
	var casino := stage.hub.module("casino")
	var neon := 0
	for part in casino.get_children():
		if not part is MeshInstance3D or part.position.y >= 4.0:
			continue
		if is_equal_approx(part.position.x, casino.X1 + 0.25) and absf(part.position.z - casino.DOOR_Z) < 2.2:
			neon += 1
			check(part.visible and not bounds.intersects(part.global_transform * part.mesh.get_aabb()), "clear door neon")
	check(neon == 3, "original casino door frame")
	check(casino._bulbs.size() == 54, "two complete marquee rows")
	for bulb: MeshInstance3D in casino._bulbs:
		check(bulb.visible and not bounds.intersects(bulb.global_transform * bulb.mesh.get_aabb()),
				"marquee clear of the crest, including the centre bulb")


# Check the new visual geometry as well as the existing collision layer.
# A per-triangle check lets a pilot pass through the open casino arch.
func _check_lane_mesh(zone: String, part: MeshInstance3D) -> void:
	var cap := stage.hub.pilot.find_children("*", "CollisionShape3D", true, false)[0].shape as CapsuleShape3D
	var lane: Array = LANES[zone]
	var span := Vector3(cap.radius, 0, cap.radius)
	var box := AABB(lane[0] - span, 2.0 * span + Vector3.UP * cap.height)
	box = box.merge(AABB(lane[1] - span, box.size))
	if not box.intersects(part.global_transform * part.mesh.get_aabb()):
		return
	var faces := part.global_transform * part.mesh.get_faces()
	for i in range(0, faces.size(), 3):
		var triangle := AABB(faces[i], Vector3.ZERO).expand(faces[i + 1]).expand(faces[i + 2])
		if box.intersects(triangle):
			check(false, "mesh intrudes on player lane %s at %s" % [zone, triangle.get_center()])
			return


func _plaza_visitors() -> void:
	var neon := stage.hub.module("districts").get_node("Crowd_neon_strip") as PlazaCrowd
	var plaza: PlazaCrowd = stage.hub.module("plaza_life").crowd
	var visitor: PlazaCrowd.Walker = neon.walkers[0]
	var home := visitor.node.global_transform
	var target := visitor.target
	var followers := 0
	var moss: Array[Node] = []
	var alternate: Array[Node] = []
	stage.proposal.seek(1.8)
	for actor in stage.proposal._motion:
		if actor.follow == visitor.node:
			followers += 1
			moss = actor.root.find_children("*", "MeshInstance3D", true, false)
			check(actor.root.get_meta("district_id") == "neon_strip", "Neon pedestrian crosses plaza")
			check(actor.root.get_meta("review_asset") == "pilot", "unladen pilot")
			check(is_equal_approx(actor.root.global_position.x, home.origin.x), "follow original walker")
		elif actor.follow == plaza.walkers[2].node:
			alternate = actor.root.find_children("*", "MeshInstance3D", true, false)
	check(moss.size() == 3 and alternate.size() == 3, "two moss pilots")
	for i in mini(moss.size(), alternate.size()):
		check(moss[i].mesh == alternate[i].mesh and moss[i].skin == alternate[i].skin, "shared moss resources")
	check(followers == 1 and visitor.carry.is_empty() and not visitor.quiet, "one ordinary walker")
	check(visitor.node.global_transform == home and visitor.target == target, "retain original route")
	for crowd: PlazaCrowd in [neon, plaza]:
		var customer: PlazaCrowd.Walker = crowd.walkers[1]
		var holder := customer.node.find_child("Carry", true, false) as Node3D
		check(customer.carry == "ramen" and holder != null, "retain purchase")
		for part: MeshInstance3D in customer.node.find_children("*", "MeshInstance3D", true, false):
			check(part.visible, "retain bowl carrier")


func _life() -> void:
	_plaza_visitors()
	var art := stage.proposal
	var bay := stage.hub.module("pilot_bay")
	var pod := bay.pod(5) as BayPod
	check(pod.occupied and art._pod_art.visible and pod.interact.is_visible_in_tree(), "occupied chair with working prompt")
	check(pod.status_label.is_visible_in_tree(), "occupancy sign visible")
	var who := pod.npc_name
	pod.set_occupied(false)
	art.seek(1.0)
	check(not art._pod_art.visible and pod.interact.is_visible_in_tree() and pod.is_free(), "free chair returned to gameplay")
	pod.set_occupied(true, 900, who)
	art.seek(3.25)
	check(art._pod_art.visible and pod.interact.is_visible_in_tree(), "NPC reoccupation")
	var cooks := 0
	var regulars := 0
	for actor in art._motion:
		var stem: String = actor.root.get_meta("review_asset")
		for player in actor._players:
			check(player.current_animation_position == actor._players[0].current_animation_position, "tiers synchronized " + stem)
			if stem in ["seated_pilot", "link_chair"]:
				check(player.current_animation == "Pod_Link" and is_equal_approx(player.current_animation_position, 3.25), "pod clock")
			if stem == "shift_tech":
				check(player.current_animation == "Radio_Check", "radio technician")
		if stem == "grid_mechanic":
			actor.sample(0, 0, Vector3.ZERO)
			var rig := actor._rigs[0]
			var hips := rig.find_bone("Hips")
			check(actor._players[0].current_animation == "Grid_Rounds", "inspection begins at the test loop")
			var last := rig.get_bone_global_pose(hips)
			var largest := 0.0
			for tick in range(1, 121):
				actor.sample(0.1 * tick, 0, Vector3.ZERO)
				var pose := rig.get_bone_global_pose(hips)
				largest = maxf(largest, last.origin.distance_to(pose.origin))
				last = pose
			check(largest < 0.08, "no return jump in the meter cycle")
			actor.sample(3.25, 0, Vector3.ZERO)
		if stem in ["skewer_stand", "arcade_cabinet"]:
			var hands := art._motion[art._motion.find(actor) + 1]
			if stem == "arcade_cabinet":
				_stick_contact(actor, hands)
			check(hands.task == ("grill" if stem == "skewer_stand" else "play") and hands.offset == actor.offset, "matching crew and machine clocks")
			check(is_equal_approx(actor._players[0].current_animation_position, fposmod(3.25 + hands.offset, actor._players[0].current_animation_length)), "machine phase " + stem)
		if actor.task != "":
			_hand_motion(actor)
			if actor.task == "grill":
				cooks += 1
			else:
				regulars += 1
			for rig in actor._rigs:
				var hand := rig.find_bone("Hand.R")
				var position := rig.get_bone_global_pose(hand).origin
				check(position.z > 0.27 and position.y > 1.15, "right hand at work")
				actor.sample(1.0, 0, Vector3.ZERO)
				actor.sample(3.25, 0, Vector3.ZERO)
				check(position.is_equal_approx(rig.get_bone_global_pose(hand).origin), "repeatable hand target")
		if actor.follow == bay.walkers[0].root:
			var walker: Node3D = actor.follow
			var home := walker.global_transform
			walker.position.x += 0.13
			actor.sample(3.35, 0.1, walker.global_position)
			check(actor._players[0].current_animation == "Pilot_Walk", "bay pedestrian starts walk")
			check(is_equal_approx(actor.root.global_position.x, walker.global_position.x), "follow original controller")
			walker.global_transform = home
			art.seek(3.25)
			check(actor._players[0].current_animation == "At_Rest", "back to rest")
			_distant_walker(actor)
	check(cooks == 2 and regulars == 2, "two grill and two arcade poses")


# The far controller can deposit all four frames of motion on any one
# tick. This also covers earlier full-rate controllers and camera cuts.
func _distant_walker(actor: Stage.Art.Motion) -> void:
	var source := actor.follow
	var home := source.global_transform
	var far := actor._players[2]
	const DT := 1.0 / 60.0
	const TICKS := 80  # Cross at least one walk cycle seam.
	for distance in [32.0, 43.0]:
		for phase in [-1, 0, 1, 2, 3]:
			var start := actor._step
			var steady := true
			for tick in TICKS:
				if phase < 0:
					source.position.x += 0.02
				elif tick % 4 == phase:
					source.position.x += 0.08
				actor.sample(tick * DT, DT, source.global_position + Vector3.RIGHT * distance)
				check(is_equal_approx(source.global_position.x, actor.root.global_position.x), "controller transform never lags")
				if tick >= 3 and far.current_animation != "Pilot_Walk":
					steady = false
			check(steady, "steady walk through banked frames and cycle boundaries")
			check(absf((actor._step - start) * actor.STRIDE - 0.02 * TICKS) < 0.001, "distant stride matches travel")
			for tick in 4:
				actor.sample(tick * DT, DT, source.global_position + Vector3.RIGHT * distance)
			check(far.current_animation == "At_Rest", "stop within one distant update")
	var stopped := actor._step
	source.global_transform = home
	actor.sample(2.0, DT, source.global_position + Vector3.RIGHT * 43)
	check(actor._step == stopped and far.current_animation == "At_Rest", "teleport adds no stride")
	var clock := far.current_animation_position
	for tick in 8:
		source.position.x += 0.02
		actor.sample(tick * DT, DT, source.global_position + Vector3.RIGHT * 60)
	check(actor._step == stopped and far.current_animation_position == clock, "out-of-range walker sleeps")
	source.global_transform = home
	actor.sample(3.25, 0, Vector3.ZERO)


# Measure against the animated ball in the exported rig, independently of
# the wrist helper. Allow for the distance from wrist joint to palm centre.
func _stick_contact(machine: Stage.Art.Motion, hands: Stage.Art.Motion) -> void:
	for t in [0.0, 0.375, 1.5, 2.0, 2.55]:
		machine.sample(t - machine.offset, 0, Vector3.ZERO)
		hands.sample(t - machine.offset, 0, Vector3.ZERO)
		for i in machine._rigs.size():
			var controls := machine._rigs[i]
			var rig := hands._rigs[i]
			var id := controls.find_bone("Stick")
			var rest := controls.global_transform * controls.get_bone_global_rest(id)
			var lever := rest.basis.inverse() * (Vector3.UP * 0.087)
			var ball := controls.global_transform * controls.get_bone_global_pose(id) * lever
			var wrist := rig.global_transform * rig.get_bone_global_pose(rig.find_bone("Hand.L"))
			var offset := machine.root.global_basis * Vector3(-0.029, -0.003, 0.099)
			check(wrist.origin.distance_to(ball + offset) < 0.001, "wrist follows both stick axes")
	machine.sample(3.25, 0, Vector3.ZERO)
	hands.sample(3.25, 0, Vector3.ZERO)


# Compare the wrist displacements at the physical stops of each mechanism.
func _hand_motion(actor: Stage.Art.Motion) -> void:
	var grill := actor.task == "grill"
	var a := 0.0 if grill else 0.375
	var b := 2.25 if grill else 0.625
	var expected := 0.095 if grill else -0.011
	actor.sample(a - actor.offset, 0, Vector3.ZERO)
	var positions := []
	for r in actor._rigs:
		positions.append(r.get_bone_global_pose(r.find_bone("Hand.R")).origin)
	actor.sample(b - actor.offset, 0, Vector3.ZERO)
	for i in actor._rigs.size():
		var r := actor._rigs[i]
		var height := r.get_bone_global_pose(r.find_bone("Hand.R")).origin.y
		check(absf(height - positions[i].y - expected) < 0.0001, "wrist follows " + actor.task)
	actor.sample(3.25, 0, Vector3.ZERO)


func _clearance() -> void:
	var art := stage.proposal
	var pilot := stage.hub.pilot
	var home := pilot.position
	check(art._clearance.size() == 4, "floor clearance covers both service stations")
	for entry in art._clearance:
		var center: Vector3 = entry.box.get_center()
		pilot.position = Vector3(center.x, 0, center.z)
		art._clear_view(center + Vector3.BACK * 2.0, 0.02)
		check(not entry.root.visible, "free passage through visual-only equipment")
		pilot.position = Vector3(center.x, 0, center.z + 2.0)
		art._clear_view(center + Vector3.FORWARD * 3.0, 0.5)
		check(entry.meshes[0].transparency >= 0.7, "camera line to pilot clear")
		pilot.position = Vector3(entry.box.end.x + 0.35, 0, center.z)
		art._clear_view(center + Vector3(3.0, 0, 3.0), 0.5)
		check(entry.root.visible and entry.meshes[0].transparency == 0, "stays when the pilot stands next to it")
	pilot.position = home
	art._clear_view(home + Vector3.UP, 0.25)
	for entry in art._clearance:
		check(entry.root.visible and entry.meshes[0].transparency == 0, "equipment returns")


# A local CPU diagnostic, deliberately separate from GPU or frame-rate tests.
func _measure() -> void:
	var art := stage.proposal
	var started := Time.get_ticks_usec()
	for i in 60:
		stage.seek(i / 60.0)
	print("  Manual all-tier playback us/update: ", (Time.get_ticks_usec() - started) / 60)
	for area in stage.areas:
		stage.set_view(area.id, 0)
		started = Time.get_ticks_usec()
		for i in 120:
			art._process(1.0 / 60.0)
		print("  Live visual layer in ", area.id, " us/update: ", (Time.get_ticks_usec() - started) / 120)


# Real approach paths in front of each installation. The first two vectors
# are the pilot's feet, the last is a positive control inside a known blocker.
const LANES := {
	"base": [Vector3(9.25, 0, 34.4), Vector3(11.45, 0, 34.4), Vector3(10.35, 0, 36.0)],
	"hangar": [Vector3(-22, 0, 28.5), Vector3(-22, 0, 31.9), Vector3(-22, 0, 36.0)],
	"plaza": [Vector3(-14.6, 0, -9), Vector3(-14.6, 0, -7), Vector3(0, 0, -7)],
	"arena": [Vector3(0, 0, -80), Vector3(0, 0, -87), Vector3(7.1, 0, -84)],
	"casino": [Vector3(-72, 0, -12), Vector3(-76, 0, -12), Vector3(-74.2, 0, -15)],
	"vendors": [Vector3(91.9, 0, -17.3), Vector3(97.6, 0, -17.3), Vector3(92.425, 0, -14.55)],
	"arcade": [Vector3(89.9, 0, -1.3), Vector3(95.4, 0, -1.3), Vector3(91, 0, -3.1)],
	"ring_road": [Vector3(10.6, 0, -56.5), Vector3(10.6, 0, -49.5), Vector3(12.6, 0, -57.3)],
	"neon_strip": [Vector3(-45.3, 0, -15.4), Vector3(-42.7, 0, -15.4), Vector3(-44, 0, -17.5)],
	"market": [Vector3(35, 0, -5.3), Vector3(41.35, 0, -5.3), Vector3(38, 0, -2.9)],
	"pilot_bay": [Vector3(35.9, 0, 30.9), Vector3(35.9, 0, 33.7), Vector3(43.2, 0, 22.0)],
}


func _lanes() -> void:
	var pilot := stage.hub.pilot
	var capsule := pilot.find_children("*", "CollisionShape3D", true, false)[0] as CollisionShape3D
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule.shape
	query.collision_mask = pilot.collision_mask
	query.collide_with_areas = false
	# Processing is disabled on ReviewHub. Register only the static world
	# and test with the exact pilot capsule. Every lane needs a positive hit.
	for body: StaticBody3D in stage.hub.find_children("*", "StaticBody3D", true, false):
		if body.collision_layer & query.collision_mask:
			body.process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := stage.get_world_3d().direct_space_state
	var center := capsule.position + Vector3.UP * 0.01
	for enabled in [false, true]:
		stage.set_proposed(enabled)
		for zone in LANES:
			var lane: Array = LANES[zone]
			query.motion = Vector3.ZERO
			query.transform = Transform3D(Basis.IDENTITY, lane[2] + center)
			check(not space.intersect_shape(query, 1).is_empty(), zone + " known blocker")
			query.transform = Transform3D(Basis.IDENTITY, lane[0] + center)
			query.motion = lane[1] - lane[0]
			check(space.intersect_shape(query, 1).is_empty() and space.cast_motion(query)[0] >= 1.0, zone + " clear capsule sweep")
	check(not pilot.can_process(), "no player movement enabled")
