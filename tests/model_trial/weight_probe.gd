extends Node
## GLB part model trial: triangles, mesh nodes, surfaces and build time per part,
## for the code-built part (RobotBuilder.build_part_preview) and the GLB model,
## plus whole-robot totals for the shipped enemy loadouts.
## godot --headless --path . res://tests/model_trial/weight_probe.tscn  (writes /tmp/weight.json)


func _ready() -> void:
	await get_tree().process_frame
	_run()


func _count(n: Node) -> Dictionary:
	var tris := 0
	var meshes := 0
	var surfs := 0
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m := (mi as MeshInstance3D).mesh
		if m == null:
			continue
		meshes += 1
		for s in m.get_surface_count():
			surfs += 1
			var arr := m.surface_get_arrays(s)
			var idx: Variant = arr[Mesh.ARRAY_INDEX]
			tris += (idx.size() if idx != null else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	return {"tris": tris, "meshes": meshes, "surfs": surfs}


func _run() -> void:
	var out := {"parts": [], "robots": []}
	for id in PartDB.parts.keys():
		var p: Dictionary = PartDB.parts[id]
		PartModels.enabled = false
		var holder := Node3D.new()
		add_child(holder)
		var t0 := Time.get_ticks_usec()
		RobotBuilder.build_part_preview(holder, id, 1.0)
		var t_code := Time.get_ticks_usec() - t0
		var c := _count(holder)
		holder.free()
		PartModels.enabled = true
		t0 = Time.get_ticks_usec()
		var m := PartModels.instance(id)
		var t_glb := Time.get_ticks_usec() - t0
		add_child(m)
		var g := _count(m)
		m.free()
		out.parts.append({"id": id, "slot": p.get("slot"), "tier": p.get("tier"), "code": c, "glb": g, "t_code": t_code, "t_glb": t_glb})
	var loadouts := {"starter": PartDB.starter_loadout, "junkyard": PartDB.junkyard_loadout}
	for k in PartDB.enemy_types.keys():
		loadouts[k] = PartDB.enemy_types[k].get("loadout", {})
	for k in loadouts:
		var lo: Dictionary = loadouts[k]
		var res := {"name": k}
		for mode in [false, true]:
			PartModels.enabled = mode
			var r := Node3D.new()
			add_child(r)
			var t0 := Time.get_ticks_usec()
			RobotBuilder.build(r, lo, "enemy")
			var t := Time.get_ticks_usec() - t0
			var c := _count(r)
			c["build_us"] = t
			res["glb" if mode else "code"] = c
			r.free()
		out.robots.append(res)
	var f := FileAccess.open("/tmp/weight.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	get_tree().quit()
