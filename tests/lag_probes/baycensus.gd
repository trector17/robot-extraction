extends Node
## Census of the Pilot Bay's meshes: by child group, shadow casters, materials, and the casters inside the bay spot's cone.
const HubScript := preload("res://scripts/hub/hub.gd")
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	GameState.save_path = "user://probe_save.json"; HubState.save_path = "user://probe_hub.json"; LootVault.save_path = "user://probe_loot.json"
	GameState.new_game(); HubState.new_game(); LootVault.new_game()
	HubState.profile["created"] = true
	var hub = HubScript.new(); add_child(hub)
	for i in 8: await get_tree().process_frame
	var modname := "PilotBay"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mod="): modname = a.trim_prefix("--mod=")
	var bay: Node = hub.find_child(modname, false, false)
	print("bay node: ", bay.name if bay else "null", )
	var groups := {}
	var mats := {}
	var total := 0; var casters := 0; var anim_count := 0
	var spot: SpotLight3D = null
	for l in bay.find_children("*", "SpotLight3D", true, false): spot = l
	var in_cone := 0; var in_cone_big := 0
	for m in bay.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		total += 1
		var top := mi
		var n: Node = mi
		while n.get_parent() != bay: n = n.get_parent()
		var key := "%s(%s)" % [n.name if not (n is MeshInstance3D) else "<direct mesh>", n.get_class() if not n.get_script() else n.get_script().resource_path.get_file()]
		if n.get_child_count() > 8 and not (n is MeshInstance3D):
			var n2: Node = mi
			while n2.get_parent() != n and n2.get_parent().get_parent() != n: n2 = n2.get_parent()
			key = key + "/" + String(n2.get_parent().name if n2.get_parent() != n else n2.name).left(14)
		var g = groups.get(key, [0, 0]); g[0] += 1
		if mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF: g[1] += 1; casters += 1
		groups[key] = g
		var mat: Material = mi.material_override if mi.material_override else mi.get_active_material(0)
		mats[mat.get_instance_id() if mat else 0] = true
		if spot and mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and mi.is_visible_in_tree():
			var wa := mi.global_transform * mi.get_aabb()
			var to := wa.get_center() - spot.global_position
			if to.length() < spot.spot_range + wa.size.length() * 0.5:
				var ang := rad_to_deg((-spot.global_transform.basis.z).angle_to(to))
				if ang < spot.spot_angle + 20.0:
					in_cone += 1
					if wa.size.length() > 1.0: in_cone_big += 1
	print("bay meshes=%d casters=%d distinct materials=%d  in-spot-cone casters=%d (bigger than 1m diag: %d)" % [total, casters, mats.size(), in_cone, in_cone_big])
	var keys := groups.keys(); keys.sort_custom(func(a, b): return groups[a][0] > groups[b][0])
	for k in keys: print("  %-40s meshes=%d casters=%d" % [k, groups[k][0], groups[k][1]])
	var lights := bay.find_children("*", "Light3D", true, false)
	print("bay lights: ", lights.size())
	get_tree().quit(0)
