extends Node
## GLB part model trial: checks muzzle points and leg rigs of every part.
## godot --headless --path . res://tests/model_trial/fit_audit.tscn  (writes /tmp/fit.json)
func _ready() -> void:
	await get_tree().process_frame
	_run()
func _mpos(info: Dictionary, slot: String, pv: Node3D) -> Variant:
	var m: Node3D = info.muzzles.get(slot)
	if m == null: return null
	var xf := Transform3D.IDENTITY
	var cur: Node = m
	while cur and cur != pv:
		xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf.origin
func _run() -> void:
	var pdb = PartDB
	var out := {"weapons": [], "legs": [], "heads": [], "cores": []}
	for id in pdb.ids_of_type("weapon"):
		var res := {}
		for mode in [false, true]:
			PartModels.enabled = mode
			var r := Node3D.new(); add_child(r)
			var info := RobotBuilder.build(r, {"chassis": "light_frame", "legs": "junk_wheels", "weapon_r": id}, "player")
			var pv: Node3D = info.slots["weapon_r"]["pivot"]
			var mp = _mpos(info, "weapon_r", pv)
			res["glb" if mode else "code"] = [mp.x, mp.y, mp.z] if mp != null else null
			r.free()
		out.weapons.append({"id": id, "model": pdb.parts[id].get("model"), "tier": pdb.parts[id].get("tier")}.merged(res))
	PartModels.enabled = true
	for id in pdb.ids_of_type("legs"):
		var p: Dictionary = pdb.parts[id]
		var m := PartModels.instance(id)
		add_child(m)
		var top := -1e9; var bot := 1e9
		for mi in m.find_children("*", "MeshInstance3D", true, false):
			var xf := Transform3D.IDENTITY; var cur: Node = mi
			while cur and cur != m:
				xf = (cur as Node3D).transform * xf; cur = cur.get_parent()
			var b: AABB = xf * (mi as MeshInstance3D).get_aabb()
			top = maxf(top, b.end.y); bot = minf(bot, b.position.y)
		var a := RobotAnim.new()
		var n := PartModels.bind_legs(m, a)
		out.legs.append({"id": id, "type": p.get("type"), "leg_h": RobotBuilder.LEG_HEIGHTS.get(String(p.get("type", "")), 0.6), "top": top, "bot": bot, "bound": n,
			"hips": a.hips.size(), "wheels": a.wheels.size(), "bob": a.bobbers.size(), "flames": a.flames.size(), "spin": a.spinners.size(), "kinds": a.hips.map(func(h): return h.kind).slice(0, 1)})
		a.free(); m.free()
	var f := FileAccess.open("/tmp/fit.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	get_tree().quit()
