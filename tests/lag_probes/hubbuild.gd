extends Node
## Hub build time by stage. Headless: godot --headless --path . res://tests/lag_probes/hubbuild.tscn
const HubScript := preload("res://scripts/hub/hub.gd")
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	GameState.save_path = "user://probe_save.json"; HubState.save_path = "user://probe_hub.json"; LootVault.save_path = "user://probe_loot.json"
	GameState.new_game(); HubState.new_game(); LootVault.new_game(); HubState.profile["created"] = true
	var t0 := Time.get_ticks_usec()
	var hub = HubScript.new()
	add_child(hub)
	var total := (Time.get_ticks_usec() - t0) / 1000.0
	var ts := Time.get_ticks_usec()
	SurfaceMats.sweep(hub)
	print("auto-surface sweep ms: %.0f" % ((Time.get_ticks_usec() - ts) / 1000.0))
	ts = Time.get_ticks_usec()
	ShadowTrim.trim(hub)
	print("shadow trim ms: %.0f" % ((Time.get_ticks_usec() - ts) / 1000.0))
	var tf := Time.get_ticks_usec()
	await get_tree().process_frame
	await get_tree().process_frame
	print("frames after build (2 frames) ms: %.0f" % ((Time.get_ticks_usec() - tf) / 1000.0))
	var rows: Array = []
	for k in hub.build_ms:
		rows.append([k, hub.build_ms[k]])
	rows.sort_custom(func(a, b): return a[1] > b[1])
	print("hub build total ms: %.0f" % total)
	for i in mini(60, rows.size()):
		print("  %-32s %7.0f ms" % [rows[i][0], rows[i][1]])
	var n := hub.find_children("*", "", true, false).size()
	var meshes := hub.find_children("*", "MeshInstance3D", true, false).size()
	print("nodes=%d meshes=%d" % [n, meshes])
	var mats := {}
	var meshres := {}
	for mi in hub.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.material_override != null:
			mats[m.material_override.get_instance_id()] = true
		if m.mesh != null:
			meshres[m.mesh.get_instance_id()] = true
			for si in m.mesh.get_surface_count():
				var sm := m.get_active_material(si)
				if sm != null:
					mats[sm.get_instance_id()] = true
	print("unique materials=%d unique meshes=%d" % [mats.size(), meshres.size()])
	if OS.get_cmdline_user_args().has("--matsig"):
		_matsig(hub)
	for k in hub.modules:
		var mod: Node = hub.modules[k]
		var nn := mod.find_children("*", "", true, false).size()
		var mm := mod.find_children("*", "MeshInstance3D", true, false).size()
		var ll := mod.find_children("*", "Label3D", true, false).size()
		var lg := mod.find_children("*", "Light3D", true, false).size()
		var cs := mod.find_children("*", "CollisionShape3D", true, false).size()
		print("  mod %-18s nodes=%5d meshes=%5d labels=%4d lights=%3d colshapes=%4d" % [k, nn, mm, ll, lg, cs])
	if OS.get_cmdline_user_args().has("--twice"):
		hub.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
		var t1 := Time.get_ticks_usec()
		var hub2 = HubScript.new()
		add_child(hub2)
		print("SECOND hub build total ms: %.0f" % ((Time.get_ticks_usec() - t1) / 1000.0))
		var rows2: Array = []
		for k in hub2.build_ms:
			rows2.append([k, hub2.build_ms[k]])
		rows2.sort_custom(func(a, b): return a[1] > b[1])
		for i in mini(8, rows2.size()):
			print("  2nd %-28s %7.0f ms" % [rows2[i][0], rows2[i][1]])
	get_tree().quit(0)


static func _sig(m: Material) -> String:
	var parts := PackedStringArray([m.get_class()])
	for pr in m.get_property_list():
		if not (int(pr["usage"]) & PROPERTY_USAGE_STORAGE) or pr["name"] in ["resource_path", "resource_name", "resource_local_to_scene", "script"]:
			continue
		var v = m.get(pr["name"])
		if v is Resource:
			v = "R%d" % (v as Resource).get_instance_id()
		parts.append("%s=%s" % [pr["name"], str(v)])
	if m is ShaderMaterial:
		for sp in (m as ShaderMaterial).shader.get_shader_uniform_list():
			var v = (m as ShaderMaterial).get_shader_parameter(sp["name"])
			if v is Resource:
				v = "R%d" % (v as Resource).get_instance_id()
			parts.append("u_%s=%s" % [sp["name"], str(v)])
	return "|".join(parts)


func _matsig(hub: Node) -> void:
	var tot_u := 0
	var tot_s := {}
	for k in hub.modules:
		var mod: Node = hub.modules[k]
		var seen := {}
		var sigs := {}
		for mi in mod.find_children("*", "MeshInstance3D", true, false):
			var ms: Array = []
			if mi.material_override != null:
				ms.append(mi.material_override)
			if mi.mesh != null:
				for si in mi.mesh.get_surface_count():
					ms.append(mi.get_active_material(si))
			for m in ms:
				if m == null or seen.has(m.get_instance_id()):
					continue
				seen[m.get_instance_id()] = true
				var sg := _sig(m)
				sigs[sg] = int(sigs.get(sg, 0)) + 1
				tot_s[sg] = true
		tot_u += seen.size()
		if seen.size() > 50:
			print("  matsig %-16s unique=%5d distinct-by-value=%5d" % [k, seen.size(), sigs.size()])
	print("matsig total unique=%d distinct-by-value(global)=%d" % [tot_u, tot_s.size()])
