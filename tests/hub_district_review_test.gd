extends Node
## Headless city review. Without models this checks the unmodified location
## and all 11 camera moves. With --models= it enforces the full 51-GLB pack.

const Stage := preload("res://tests/visual/hub_district_review.gd")
const Models := preload("res://scripts/hub/visual/district_models.gd")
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
	var mouse := Input.mouse_mode
	var flags := HubState.flags.duplicate(true)
	var profile := HubState.profile.duplicate(true)
	stage = Stage.new()
	add_child(stage)
	if stage.setup(models) != OK:
		printerr("Hub district setup failed.")
		get_tree().quit(1)
		return
	await get_tree().process_frame
	await get_tree().process_frame
	check(not stage.hub.can_process() and not stage.hub.pilot.controls_enabled, "no active player or game logic")
	check(not get_tree().paused and Input.mouse_mode == mouse, "viewer retains input")
	check(stage.hub.modules.size() == 8 and stage.areas.size() == Hub.ZONES.size(), "all 11 real districts")
	check(stage.proposal.name == "DistrictAssets", "viewer root")
	_cameras()
	_world()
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
			if i == 0:
				check(stage.camera.is_position_in_frustum(area.focus), "focus framed in " + area.id)
			var lens := stage.camera.global_transform
			stage.set_proposed(false)
			stage.set_proposed(true)
			check(stage.camera.global_transform == lens, "comparison camera stays fixed")
	check(not stage.set_view("missing", 0) and not stage.set_view("plaza", -1), "unknown shot rejected")
	stage.set_night(false)
	stage.set_night(true)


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
	for model in stage.proposal.find_children("*", "Node3D", true, false):
		if not model.has_meta("review_asset"):
			continue
		var stem: String = model.get_meta("review_asset")
		var zone: String = model.get_meta("district_id")
		check(stem in Stage.asset_stems() and zone in Hub.ZONES, "asset metadata")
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
			prev = part.visibility_range_end
	for zone in HEROES:
		check(HEROES[zone] in assets.get(zone, []), "hero asset in " + zone)
	for stem in Stage.asset_stems():
		if stem in assets.get("pilot_bay", []):
			fixtures += 1
	check(fixtures == 7, "seven Pilot Bay assets")
	print("  ", count, " placements, ", stage.proposal._motion.size(), " animated")
	var rack := stage.hub.modules.vendors.shop_roots.quartermaster as Node3D
	var hidden_goods := 0
	for child in rack.get_children():
		if child is MeshInstance3D and child in stage.proposal._covered:
			hidden_goods += 1
	check(hidden_goods == 4, "exactly two displays per quartermaster window")
	var streets := stage.hub.module("districts")
	check(not streets.get_node("FoodTruck").visible, "one market truck")
	check(not streets.get_node("Stall_SPARKSKEWERS/Cook").visible, "one cook at neon stall")
	for cab in stage.hub.modules.arcade.all_cabinets:
		check(cab.visible == (cab.playable or cab.position.z > 0), "preserve playable machines and opposing row")
	stage.set_proposed(false)
	for node in stage.proposal._covered:
		check(node.visible, "original restored")
	stage.set_proposed(true)


func _life() -> void:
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
		if actor.task != "":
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
	check(cooks == 2 and regulars == 2, "two grill and two arcade poses")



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
		art._clear_view(center + Vector3.FORWARD, 0.02)
		check(not entry.root.visible, "camera line to pilot clear")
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
