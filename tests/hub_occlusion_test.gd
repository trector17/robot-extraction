extends Node
## Occlusion culling in the hub (lag work 12/23): big opaque solid boxes get an
## OccluderInstance3D, nothing else does, the project setting is on, and the
## Pilot Bay's small pieces cast no shadow.

const HubScript := preload("res://scripts/hub/hub.gd")
const PilotBayScript := preload("res://scripts/hub/modules/pilot_bay.gd")

var checks := 0
var failed := 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failed += 1
		print("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _occluders(body: Node) -> int:
	return body.find_children("*", "OccluderInstance3D", false, false).size()


func _run() -> void:
	GameState.save_path = "user://hub_occ_save.json"
	HubState.save_path = "user://hub_occ_hub.json"
	LootVault.save_path = "user://hub_occ_loot.json"
	GameState.new_game(); HubState.new_game(); LootVault.new_game()
	check(bool(ProjectSettings.get_setting("rendering/occlusion_culling/use_occlusion_culling", false)), "occlusion culling is on in the project settings")

	var root := Node3D.new()
	add_child(root)
	var wall := Hub.solid_box(root, Vector3(12, 5, 0.4), Vector3(0, 2.5, 0), Color(0.3, 0.3, 0.35))
	var small := Hub.solid_box(root, Vector3(1, 1, 1), Vector3(5, 0.5, 0), Color(0.3, 0.3, 0.35))
	var optout := Hub.solid_box(root, Vector3(12, 5, 0.4), Vector3(0, 2.5, 5), Color(0.3, 0.3, 0.35))
	optout.set_meta("no_occluder", true)
	var glass := Hub.solid_box(root, Vector3(12, 5, 0.4), Vector3(0, 2.5, 9), Color(0.3, 0.3, 0.35))
	(glass.get_child(1) as MeshInstance3D).material_override = BayKit.glass()
	var blocker := BayKit.blocker(root, Vector3(12, 5, 0.4), Vector3(0, 2.5, 13))   # invisible collision
	var hidden := Hub.solid_box(root, Vector3(12, 5, 0.4), Vector3(0, 2.5, 17), Color(0.3, 0.3, 0.35))
	(hidden.get_child(1) as MeshInstance3D).visible = false
	await get_tree().process_frame
	var n := HubOcclusion.build(root)
	check(n == 1, "exactly one occluder added in the test scene (%d)" % n)
	check(_occluders(wall) == 1, "a big opaque wall gets an occluder")
	var box := (wall.find_child("Occluder", false, false) as OccluderInstance3D).occluder as BoxOccluder3D
	check(box != null and box.size.x < 12.0 and box.size.x > 11.5, "the occluder sits just inside the wall (%.2f m)" % (box.size.x if box else 0.0))
	check(_occluders(small) == 0, "a small box gets none")
	check(_occluders(optout) == 0, "no_occluder opts a wall out")
	check(_occluders(glass) == 0, "a glass wall gets none")
	check(_occluders(blocker) == 0, "an invisible collision box gets none")
	check(_occluders(hidden) == 0, "a hidden wall gets none")
	# always-on-top markers must show through walls: they opt out of occlusion culling
	var tag := Label3D.new()
	tag.no_depth_test = true
	root.add_child(tag)
	var plain := Label3D.new()
	root.add_child(plain)
	var late_tag := Label3D.new()   # added after build, set up a frame later
	root.add_child(late_tag)
	late_tag.no_depth_test = true
	await get_tree().process_frame
	await get_tree().process_frame
	check(tag.ignore_occlusion_culling and not plain.ignore_occlusion_culling, "a no_depth_test label opts out of occlusion, a normal one does not")
	check(late_tag.ignore_occlusion_culling, "a no_depth_test label added after the build opts out too")
	root.queue_free()

	# --- the real hub ---------------------------------------------------------
	var hub := HubScript.new()
	add_child(hub)
	for i in 4:
		await get_tree().process_frame
	var guide_tag := hub.module("first_run").get("marker_tag") as Label3D   # the guide marker tag is seen through walls
	check(guide_tag != null and guide_tag.no_depth_test and guide_tag.ignore_occlusion_culling, "the first-run guide tag still shows through walls")
	var all := hub.find_children("*", "OccluderInstance3D", true, false)
	check(all.size() >= 20 and all.size() <= HubOcclusion.MAX_OCCLUDERS, "the hub has a sane number of occluders (%d)" % all.size())
	var bay: Node3D = hub.module("pilot_bay")
	var in_bay := bay.find_children("*", "OccluderInstance3D", true, false).size()
	check(in_bay >= 4, "the bay walls hide what is behind them (%d occluders in the bay)" % in_bay)
	check(bay.frame.robot_root != null and bay.frame.robot_root.get_child_count() > 0, "the assembly frame still shows the robot")
	# --- every occluder lies strictly inside the solid it stands for -----------
	var inside_bad := 0
	var centred_bad := 0
	var moved: Array = []   # [body, transform at build]
	for o in all:
		var occ := o as OccluderInstance3D
		var body := occ.get_parent() as StaticBody3D
		var bx := ((occ.occluder as BoxOccluder3D).size) if occ.occluder is BoxOccluder3D else Vector3.INF
		var shape := body.find_children("*", "CollisionShape3D", false, false)[0] as CollisionShape3D
		var bs := (shape.shape as BoxShape3D).size
		if occ.transform != Transform3D.IDENTITY or shape.transform != Transform3D.IDENTITY:
			centred_bad += 1
		if bx.x > bs.x - 0.01 or bx.y > bs.y - 0.01 or bx.z > bs.z - 0.01:
			inside_bad += 1
		var ms := body.find_children("*", "MeshInstance3D", false, false)
		var has_solid := false
		for m in ms:
			var mi := m as MeshInstance3D
			if mi.visible and mi.mesh != null and mi.mesh.get_aabb().get_center().length() <= 0.08 and mi.mesh.get_aabb().size.x >= bs.x - 0.13:
				has_solid = true
		if not has_solid:
			inside_bad += 1
		moved.append([body, body.global_transform])
	check(centred_bad == 0, "every occluder sits at its body's origin, on the collision box (%d off)" % centred_bad)
	check(inside_bad == 0, "every occluder is smaller than its collision box and backed by a centred visible mesh (%d not)" % inside_bad)

	# --- no occluder covers a doorway ------------------------------------------
	var door_box := AABB(Vector3(PilotBayScript.X0 - 0.45, 0.05, PilotBayScript.DOOR_Z.x + 0.05),
		Vector3(1.3, PilotBayScript.DOOR_H - 0.1, PilotBayScript.DOOR_Z.y - PilotBayScript.DOOR_Z.x - 0.1))
	var covering := 0
	for o in all:
		var occ := o as OccluderInstance3D
		var body := occ.get_parent() as StaticBody3D
		var sz := (occ.occluder as BoxOccluder3D).size
		var aabb := occ.global_transform * AABB(-sz / 2.0, sz)
		if aabb.intersects(door_box):
			covering += 1
			print("    covers the roller door: ", body.get_path())
	check(covering == 0, "no occluder covers the bay's roller door opening (%d do)" % covering)
	# the door opening is open space: a ray along the door axis is not blocked by any solid
	var space := hub.get_world_3d().direct_space_state
	var rq := PhysicsRayQueryParameters3D.create(Vector3(15.0, 1.5, 20.5), Vector3(PilotBayScript.X0 + 6.0, 1.5, 20.5))
	rq.collision_mask = 1
	check(space.intersect_ray(rq).is_empty(), "a ray from the lane through the roller door into the bay hits nothing")

	# --- occluders never move or hide later (doors, lifts, gates) --------------
	await get_tree().create_timer(1.5).timeout
	var drift := 0
	for e in moved:
		var b: StaticBody3D = e[0]
		if not is_instance_valid(b) or not b.global_transform.is_equal_approx(e[1]) or not b.is_visible_in_tree():
			drift += 1
	check(drift == 0, "no occluder body moves or hides during the first seconds (%d did)" % drift)

	var big_casters := 0
	var small_casters := 0
	for m in bay.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF or mi.is_in_group("robot_parts"):
			continue
		var sz := mi.mesh.get_aabb().size * mi.global_transform.basis.get_scale()
		if maxf(sz.x, maxf(sz.y, sz.z)) < 0.45:
			small_casters += 1
	check(small_casters <= 8, "almost no piece under 0.45 m casts a shadow in the bay (%d do)" % small_casters)
	hub.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)
