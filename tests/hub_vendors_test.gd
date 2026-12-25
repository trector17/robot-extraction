extends Node
## Every shopkeeper has a body of their own: a model with three distance
## levels on the hub's shared skeleton, moved by their habits and gestures,
## with the dressed pilot stepping in when a model is missing. Also keeps the
## bulb string and price cards out of the way of signs and faces.

const HubScript := preload("res://scripts/hub/hub.gd")
const Vendors := preload("res://scripts/hub/modules/vendors.gd")
const CLERKS := ["hatch", "pip"]
const NEEDED := ["Hips", "Chest", "Head", "UpperArm.L", "Forearm.L", "Hand.L", "UpperArm.R", "Forearm.R", "Hand.R", "Thigh.L", "Boot.R"]
var failures := 0


func check(ok: bool, message: String) -> void:
	print("  ", "ok   " if ok else "FAIL ", message)
	if not ok:
		failures += 1


func _ready() -> void:
	GameState.save_path = "user://hub_vendors_test_unused.json"
	HubState.profile["created"] = true
	var ids: Array = CLERKS.duplicate()
	for key: String in Vendors.KEEPER_LOOKS:
		ids.append(String(Vendors.KEEPER_LOOKS[key]["figure"]))
	_models(ids)
	_hands()
	_stalls()
	_fallback()
	print("Hub vendors: %d failure(s)" % failures)
	get_tree().quit(1 if failures else 0)


func _figure(look: Dictionary) -> Dictionary:
	var root := Node3D.new()
	add_child(root)
	return PilotModel.build(root, look)


func _bone(fig: NpcPilot, bone: String) -> Vector3:
	return fig.rig.global_transform * fig.rig.get_bone_global_pose(fig.rig.find_bone(bone)).origin


## Which way the inside of a hand faces (art space: +X is the left side).
func _palm(fig: NpcPilot, side: String) -> Vector3:
	var id := fig.rig.find_bone("Hand." + side.to_upper())
	var turn := fig.rig.get_bone_global_pose(id).basis.get_rotation_quaternion() * fig.rig.get_bone_global_rest(id).basis.get_rotation_quaternion().inverse()
	return fig.rig.global_basis * (turn * Vector3(-1.0 if side == "l" else 1.0, 0, 0))


func _models(ids: Array) -> void:
	var seen := {}
	for id: String in ids:
		check(not seen.has(id), "%s belongs to one shop only" % id)
		seen[id] = true
		check(NpcPilot.has_figure(id), "%s: three meshes and three pictures are in the build" % id)
		var parts := _figure({"figure": id, "body": 1, "height": 1.0})
		var fig := NpcPilot.of(parts)
		if fig == null or fig.figure != id:
			check(false, "%s wears their own model" % id)
			continue
		fig.show_detail(true)
		var count: Array[int] = []
		for level in fig.levels:
			var mesh := level.mesh
			count.append(mesh.surface_get_array_index_len(0) / 3)
			if mesh.get_surface_count() != 1 or level.skin == null or level.get_node(level.skeleton) != fig.rig:
				check(false, "%s %s: one surface, skinned to the shared skeleton" % [id, level.name])
		check(count[0] > 15000 and count[0] <= 26500 and count[1] < count[0] / 3 and count[2] < count[1] / 3, "%s: levels of %s triangles" % [id, count])
		var bound := {}
		var skin := fig.levels[0].skin
		for b in skin.get_bind_count():
			bound[String(skin.get_bind_name(b))] = true
		var missing := NEEDED.filter(func(n: String) -> bool: return not bound.has(n) or fig.rig.find_bone(n) < 0)
		check(missing.is_empty(), "%s: bound to the pilot's joints %s" % [id, missing])
		var box := fig.levels[0].mesh.get_aabb()
		check(box.position.y > -0.03 and box.end.y > 1.75 and box.end.y < 1.95, "%s stands on the floor, %.2f m tall" % [id, box.end.y])
	for a: String in seen:
		for b: String in seen:
			if a < b:
				var same := FileAccess.get_md5("res://art/hub/vendors/%s.glb" % a) == FileAccess.get_md5("res://art/hub/vendors/%s.glb" % b)
				if same:
					check(false, "%s and %s share a model" % [a, b])


## The gestures move the skeleton, and hands end up where props are held.
func _hands() -> void:
	var parts := _figure({"figure": "gearhead", "body": 1, "height": 1.0})
	var fig := NpcPilot.of(parts)
	var at := {}
	for action: String in ["", "wave", "reach", "inspect", "ladle", "pull"]:
		KeeperMoves.apply(parts, KeeperMoves.targets("wipe", action, 0.4), 1.0)
		fig.pose()
		at[action] = _bone(fig, "Hand.R")
		if action == "":
			var y: float = at[action].y
			check(y > 1.11 and y < 1.24, "a wiping hand is on the counter top (%.2f m)" % y)
			check(_palm(fig, "r").y < -0.6 and _palm(fig, "l").y < -0.6, "resting hands lie palm down")
		else:
			check((at[action] as Vector3).distance_to(at[""]) > 0.10, "%s moves the right hand" % action)
		if action == "reach":
			check(_palm(fig, "r").y > 0.6, "a hand that gives something is palm up")
	check((at["wave"] as Vector3).y > 1.45, "a wave is at shoulder height or above (%.2f m)" % (at["wave"] as Vector3).y)
	var a := KeeperMoves.targets("wipe", "", 0.0)["arm_r"] as Vector3
	check(a != KeeperMoves.targets("wipe", "", 0.6)["arm_r"], "the rag hand keeps moving")
	KeeperMoves.apply(parts, KeeperMoves.targets("count", "", 0.4, true), 1.0)
	fig.pose()
	check(_palm(fig, "l").y > 0.4, "a tablet or clipboard lies on an upturned palm")
	check(_bone(fig, "Hand.L").y > 1.12, "and clears the counter")


func _row() -> Node3D:
	var row: Node3D = Vendors.new()
	row.hub = HubScript.new()   # only its helpers are used
	add_child(row)
	row.set_process(false)
	return row


func _stalls() -> void:
	var row := _row()
	for i in Vendors.SHOPS.size():
		row._build_stall(i)
	check(row.keepers.size() == 5, "five keepers")
	for k: Dictionary in row.keepers:
		var key := String(k["key"])
		var fig := NpcPilot.of(k["parts"])
		check(fig != null and fig.figure == String(Vendors.KEEPER_LOOKS[key]["figure"]), "%s is %s" % [key, Vendors.KEEPER_NAMES[key]])
		# Held things follow the hand, and give way to a gesture.
		row._animate_keeper(k, 1.0)
		var shown := (k["props"] as Array).filter(func(n: Node3D) -> bool: return n.visible).size()
		check(shown == {"wipe": 1, "stir": 2}.get(String(k["idle"]), 0), "%s holds %d thing(s) while they %s" % [key, shown, k["idle"]])
		k["action"] = "wave"
		k["action_t"] = 1.0
		row._animate_keeper(k, 0.1)
		check((k["props"] as Array).all(func(n: Node3D) -> bool: return not n.visible), "%s waves with an empty hand" % key)
		# The body stays on the staff side of the counter.
		var root := k["root"] as Node3D
		check(root.position.x - 0.2 > Vendors.COUNTER_X + 0.5, "%s stands clear of the counter" % key)
	# Bulbs hang above the opening, higher than any sign seen through it.
	for key: String in ["broker", "exchange", "tailor", "quartermaster"]:
		var shop: Node3D = row.shop_roots[key]
		var lowest := INF
		for n in shop.find_children("*", "MultiMeshInstance3D", true, false):
			for p: Vector3 in n.get_meta("bulb_points", []):
				lowest = minf(lowest, p.y)
				if p.x < Vendors.FRONT_X - 0.4:
					check(false, "%s: a bulb hangs out over the street" % key)
		check(lowest < INF, "%s: found its bulbs" % key)
		check(lowest > Vendors.WIN_TOP, "%s: bulbs hang above the window cards (%.2f m)" % [key, lowest])
	row.hub.free()
	row.queue_free()


func _fallback() -> void:
	NpcPilot.figures_on = false
	var plain := _figure({"figure": "gearhead", "body": 1})
	NpcPilot.figures_on = true
	var fig := NpcPilot.of(plain)
	check(fig != null and fig.figure == "" and fig.levels[1].mesh != null, "without the model a dressed pilot takes the shift")
	check(NpcPilot.of(_figure({"figure": "nobody", "body": 1})).figure == "", "an unknown name falls back too")
	NpcPilot._ok = 0
	var old := _figure({"figure": "gearhead", "body": 1})
	NpcPilot._ok = 1
	KeeperMoves.apply(old, KeeperMoves.targets("stir", "wave", 0.5), 1.0)
	check(NpcPilot.of(old) == null and old.has("arm_r"), "the primitive figure still takes the same moves")
