extends Node
## Lists the rig_role extras of every model that are not animated yet (stroke, jaw, steering, chain...).
func _ready() -> void:
	await get_tree().process_frame
	PartModels.enabled = true
	var seen := {}
	for id in PartDB.parts.keys():
		var m := PartModels.instance(id, "player", 0)
		for n in m.find_children("*", "Node3D", true, false):
			if n is MeshInstance3D or not n.has_meta("extras"):
				continue
			var ex: Dictionary = n.get_meta("extras")
			var r := String(ex.get("rig_role", ""))
			if r in ["stroke", "jaw", "steering", "chain_link", "chain"]:
				var key := r
				seen[key] = int(seen.get(key, 0)) + 1
				if int(seen[key]) <= 3:
					print("ROLE ", r, " ", id, " node ", n.name, " pos ", (n as Node3D).position, " ", JSON.stringify(ex).substr(0, 420))
		m.free()
	print("COUNTS ", seen)
	get_tree().quit()
