extends RefCounted
## Small display models of robot parts for the Vendor Row counters.
## Uses RobotBuilder to build the real part (chassis, locomotion, weapon,
## core) on its own, then recentres and scales it so it sits on a shelf.
## Use the actual fitted heads and the internal boards on the counter too.


## Returns a Node3D whose origin is the bottom centre of the model, with the
## model's largest dimension scaled to `size` metres.
static func build(parent: Node3D, id: String, size: float = 0.36) -> Node3D:
	var root := Node3D.new()
	root.name = "Part_" + id
	parent.add_child(root)
	var inner := Node3D.new()
	root.add_child(inner)
	var p := PartDB.get_part(id)
	var slot := String(p.get("slot", ""))
	match slot:
		"chassis":
			RobotBuilder.build(inner, {"chassis": id}, "player")
		"legs":
			RobotBuilder.build(inner, {"legs": id}, "player")
		"weapon":
			RobotBuilder.build(inner, {"weapon_r": id}, "player")
		"core":
			RobotBuilder.build(inner, {"core": id}, "player")
		"head", "chip":
			var model := RobotModels.attach(inner, id, "player")
			if model:
				if slot == "chip":
					model.rotation.x = PI / 4.0
				else:
					model.rotation.y = PI
			else:
				RobotBuilder.build_part_preview(inner, id)
		_:
			_chip(inner, RobotBuilder.part_color(p, "player"))
	var box := _aabb(inner, Transform3D.IDENTITY)
	var longest := maxf(box.size.x, maxf(box.size.y, box.size.z))
	var s := size / maxf(longest, 0.01)
	var c := box.get_center()
	inner.position = Vector3(-c.x, -box.position.y, -c.z) * s
	inner.scale = Vector3.ONE * s
	# A 3/4 turn reads better than straight-on from the counter camera.
	inner.rotation.y = 0.0
	root.set_meta("part_id", id)
	return root


static func _chip(parent: Node3D, col: Color) -> void:
	RobotBuilder.add_box(parent, Vector3(0.5, 0.05, 0.36), Vector3(0, 0.025, 0), Color(0.1, 0.35, 0.18))
	RobotBuilder.add_box(parent, Vector3(0.22, 0.06, 0.22), Vector3(0, 0.08, 0), Color(0.1, 0.1, 0.12))
	RobotBuilder.add_box(parent, Vector3(0.12, 0.02, 0.12), Vector3(0, 0.12, 0), col, true)
	for i in 6:
		RobotBuilder.add_box(parent, Vector3(0.03, 0.02, 0.06), Vector3(-0.18 + i * 0.072, 0.06, 0.17), Color(0.9, 0.75, 0.3))


## Combined AABB of every mesh under `node`, in the space of `node`'s parent
## transform `xf` (identity = node's own space).
static func _aabb(node: Node3D, xf: Transform3D) -> AABB:
	var out := AABB()
	var first := true
	for c in node.get_children():
		if not (c is Node3D):
			continue
		var cx: Transform3D = xf * (c as Node3D).transform
		var sub := AABB()
		var has := false
		if c is MeshInstance3D and (c as MeshInstance3D).mesh:
			sub = cx * (c as MeshInstance3D).mesh.get_aabb()
			has = true
		if (c as Node3D).get_child_count() > 0:
			var deeper := _aabb(c as Node3D, cx)
			if deeper.size != Vector3.ZERO:
				sub = sub.merge(deeper) if has else deeper
				has = true
		if has:
			out = sub if first else out.merge(sub)
			first = false
	return out


## Short "why not" text for a red tag.
static func block_tag(reason: String) -> String:
	if reason.begins_with("Junk"):
		return "JUNK\nWON'T BUY"
	if reason == "Equipped":
		return "EQUIPPED\nON YOUR BOT"
	if reason == "Locked":
		return "LOCKED\nKEEPING IT"
	return reason.to_upper()
