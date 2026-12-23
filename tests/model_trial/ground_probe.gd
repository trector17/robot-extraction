extends Node
## Lowest point of every legs part, code-built vs GLB, in robot space (0 = ground).
## godot --headless --path . res://tests/model_trial/ground_probe.tscn
func _ready() -> void:
	await get_tree().process_frame
	var rows := []
	for id in PartDB.ids_of_type("legs"):
		if bool(PartDB.get_part(id).get("companion_only", false)):
			pass
		var res := {}
		for mode in [false, true]:
			PartModels.enabled = mode
			var r := Node3D.new()
			add_child(r)
			var lo := {"chassis": "brawler_hull", "legs": id}
			RobotBuilder.build(r, lo, "player")
			var pv := r.get_node_or_null("legs") as Node3D
			var low := 1e9
			if pv:
				for mi in pv.find_children("*", "MeshInstance3D", true, false):
					var m := mi as MeshInstance3D
					if m.mesh == null:
						continue
					var bb := m.mesh.get_aabb()
					var xf := r.global_transform.affine_inverse() * m.global_transform
					for i in 8:
						low = minf(low, (xf * bb.get_endpoint(i)).y)
			res[mode] = low
			r.free()
		rows.append([id, String(PartDB.get_part(id).get("type", "")), res[false], res[true]])
	for r in rows:
		print("GROUND %-22s %-8s code %.3f glb %.3f  diff %.3f" % [r[0], r[1], r[2], r[3], r[3] - r[2]])
	get_tree().quit()
