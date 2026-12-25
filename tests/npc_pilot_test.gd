extends Node
## Hub characters wear the new pilot body: the joints callers pose drive the
## skeleton, feet stay on the floor, held props sit in the hand, the old
## figure still steps in when art is missing, and every NPC in the real hub
## uses the new body with one skinned mesh per distance level.

const HubScript := preload("res://scripts/hub/hub.gd")
const Blackjack := preload("res://scripts/hub/casino/blackjack_table.gd")
var failures := 0


func check(ok: bool, message: String) -> void:
	print("  ", "ok   " if ok else "FAIL ", message)
	if not ok:
		failures += 1


func _ready() -> void:
	GameState.save_path = "user://npc_pilot_test_unused.json"
	HubState.profile["created"] = true
	_joints()
	_walk()
	_seat()
	_looks()
	_fallback()
	await _hub()
	print("Hub pilot bodies: %d failure(s)" % failures)
	get_tree().quit(1 if failures else 0)


func _figure(look: Dictionary = {}) -> Dictionary:
	var root := Node3D.new()
	add_child(root)
	return PilotModel.build(root, look if look else PilotModel.random_look(7))


func _bone(parts: Dictionary, bone: String) -> Vector3:
	var rig := NpcPilot.of(parts).rig
	return rig.global_transform * rig.get_bone_global_pose(rig.find_bone(bone)).origin


func _joints() -> void:
	var p := _figure({"body": 1, "height": 1.0})
	var fig := NpcPilot.of(p)
	check(fig != null, "a hub look builds the new body")
	for key in ["torso", "head", "arm_l", "arm_r", "elbow_l", "elbow_r", "leg_l", "leg_r", "knee_l", "knee_r"]:
		check(p.get(key) is Node3D, "joint %s" % key)
	fig.pose()
	var low := _bone(p, "Hand.R").y
	for pose: Array in [[0.0, 0.3], [0.5, 1.0], [1.2, 0.4], [2.6, 0.2]]:
		(p["arm_r"] as Node3D).rotation.x = pose[0]
		(p["elbow_r"] as Node3D).rotation.x = pose[1]
		fig.pose()
		# Props hang from the elbow at HAND_REACH; the sculpted hand must be there.
		var held := (p["elbow_r"] as Node3D).global_transform * Vector3(0, -PilotModel.HAND_REACH, 0)
		var miss := held.distance_to(_bone(p, "Hand.R"))
		check(miss < 0.14, "arm %.1f elbow %.1f: the hand is where props are held (%.3f m)" % [pose[0], pose[1], miss])
	check(_bone(p, "Hand.R").y > low + 0.8, "a raised arm raises the hand")
	(p["arm_r"] as Node3D).rotation.x = 1.4
	fig.pose()
	check(_bone(p, "Hand.R").z < -0.3 and _bone(p, "Hand.R").x > 0.0, "positive is forward, and right is right")
	(p["torso"] as Node3D).rotation.x = -0.4
	fig.pose()
	check(_bone(p, "Head").z < -0.08, "leaning the torso carries the head forward")


func _walk() -> void:
	var p := _figure({"body": 1, "height": 1.0})
	var fig := NpcPilot.of(p)
	var worst := 0.0
	var stride := 0.0
	for i in 24:
		PilotModel.animate(p, i / 24.0 * TAU / PilotModel.WALK_RATE, 1.0)
		fig.pose()
		var l := _bone(p, "Boot.L")
		var r := _bone(p, "Boot.R")
		worst = maxf(worst, absf(minf(l.y, r.y) - NpcPilot.ANKLE_Y))
		stride = maxf(stride, absf(l.z - r.z))
	check(worst < 0.03, "one boot is on the ground through the walk (worst %.3f m)" % worst)
	check(stride > 0.35, "the legs stride (%.2f m)" % stride)


func _seat() -> void:
	for height in [0.95, 1.045]:
		var p := _figure({"body": 1, "height": height})
		PilotModel.sit(p, 0.66)
		NpcPilot.of(p).pose()
		var hip := _bone(p, "Thigh.L")
		var knee := _bone(p, "Shin.L")
		var boot := _bone(p, "Boot.L")
		check(absf(hip.y - 0.746) < 0.05, "seated hips rest on the cushion (%.2f)" % hip.y)
		check(knee.z < hip.z - 0.3 and boot.y < knee.y - 0.3 and absf(boot.z - knee.z) < 0.15, "knees over the edge, shins down")
		check(boot.y > 0.08, "boots above the floor (%.2f)" % boot.y)


func _looks() -> void:
	var tops := {}
	var widths := {}
	var hair := {}
	var headsets := {}
	var coats := {}
	for i in 60:
		var look := PilotModel.random_look(i * 131)
		tops[int(look["outfit"]) in NpcPilot.HOODIES] = 1
		widths[look["body"]] = 1
		hair[int(look["hair"]) in NpcPilot.HAIR_BALD] = 1
		headsets[int(look["headset"]) >= 0] = 1
		coats[(look["jacket"] as Color).to_html()] = 1
		check(float(look["height"]) >= 0.95 and float(look["height"]) <= 1.05, "height stays near 1.8 m") if i == 0 else null
	check(tops.size() == 2 and widths.size() == 3 and hair.size() == 2 and headsets.size() == 2, "jackets and hoodies, three widths, hair and headsets on and off")
	check(coats.size() > 50, "jacket colours vary (%d of 60)" % coats.size())


func _fallback() -> void:
	var stock := _figure(PilotModel.look_from_profile(HubState.profile))
	check(NpcPilot.of(stock) == null and stock.has("elbow_r"), "the player's stand-in keeps the old figure")
	var was := NpcPilot._ok
	NpcPilot._ok = 0
	var old := _figure()
	NpcPilot._ok = was
	check(NpcPilot.of(old) == null and old["torso"].get_parent().find_children("*", "MeshInstance3D", true, false).size() > 10, "missing art falls back to the old figure")
	PilotModel.sit(old, 0.66)
	PilotModel.animate(old, 0.3, 1.0)
	NpcPilot.set_grip(old, "r", 1.0)


func _hub() -> void:
	var hub := HubScript.new()
	add_child(hub)
	for i in 4:
		await get_tree().process_frame
	var groups := {}
	var life := hub.module("plaza_life")
	var casino := hub.module("casino")
	var arena := hub.module("arena")
	var arcade := hub.module("arcade")
	groups["plaza"] = (life.crowd.walkers + life.crowd.chatters).map(func(w: RefCounted) -> Dictionary: return w.parts)
	groups["talkers"] = life.talkers.map(func(t: Dictionary) -> Dictionary: return t["parts"])
	groups["casino staff"] = casino._npcs.map(func(n: Dictionary) -> Dictionary: return n["parts"])
	groups["casino strollers"] = casino._walkers.map(func(n: Dictionary) -> Dictionary: return n["parts"])
	groups["arena"] = arena.crowd.map(func(n: Dictionary) -> Dictionary: return n["parts"]) + [arena.announcer_parts, arena.booth.bookie_parts]
	groups["bettors"] = arena.booth.queue.map(func(n: Dictionary) -> Dictionary: return n["parts"])
	groups["arcade"] = arcade._npcs.map(func(n: Dictionary) -> Dictionary: return n["parts"]) + [arcade._wanderer_parts, arcade.prizes.clerk_parts]
	groups["street cooks"] = hub.module("districts").stall_cooks.map(func(n: Dictionary) -> Dictionary: return n["parts"])
	groups["street crowds"] = []
	for c: PlazaCrowd in hub.module("districts").crowds:
		for w in c.walkers + c.chatters:
			groups["street crowds"].append(w.parts)
	groups["casino tables"] = []
	for n in casino.find_children("*", "", true, false):
		if n is RouletteTable:
			groups["casino tables"].append_array(n._npc_parts + [n._croupier_parts])
		elif n.get_script() == Blackjack:
			groups["casino tables"].append(n.dealer_parts)
			for s: Dictionary in n.seats:
				if s.get("parts"):
					groups["casino tables"].append(s["parts"])
	groups["bouncer"] = [hub.module("fame_hub").lounge.bouncer_parts]
	groups["mech bay"] = []
	for n in hub.find_children("*", "", true, false):
		if n is BayCounter:
			groups["mech bay"].append(n.clerk_parts)
		elif n is BayPod and not (n.figure_parts as Dictionary).is_empty():
			groups["mech bay"].append(n.figure_parts)
	for g: String in groups:
		var all: Array = groups[g]
		var fresh := all.filter(func(p: Dictionary) -> bool: return NpcPilot.of(p) != null)
		check(not all.is_empty() and fresh.size() == all.size(), "%s: %d of %d use the new body" % [g, fresh.size(), all.size()])
	# Whatever builds a figure without telling this test: old ones have a Face.
	var strays: Array[String] = []
	for n in hub.find_children("Face", "", true, false):
		# The player's own stand-in, and the tailor's try-on busts of the player.
		if not hub.pilot.is_ancestor_of(n) and not "TryOnRack" in str(hub.get_path_to(n)):
			strays.append(str(hub.get_path_to(n)).left(80))
	check(strays.is_empty(), "no old figure anywhere in the hub %s" % str(strays.slice(0, 4)))
	var bodies := hub.find_children("*", "NpcPilot", true, false)
	if bodies.is_empty():
		bodies = hub.find_children("NpcPilot*", "Node3D", true, false)
	var bad := 0
	for b: NpcPilot in bodies:
		if b.levels.size() != 3 or b.levels[2].cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			bad += 1
		for l in b.levels:
			var mesh: Mesh = b._detail if l == b.levels[0] else l.mesh
			# Shopkeepers (`figure`) have one material of their own for all levels.
			var want: Material = NpcPilot.material() if b.figure == "" else b.levels[2].material_override
			if mesh.get_surface_count() != 1 or l.material_override != want or want == null or l.visibility_range_end <= 0.0:
				bad += 1
	check(bodies.size() > 60 and bad == 0, "%d figures: one surface and one shared material per level" % bodies.size())
	for c in life.crowd.walkers:
		if c.carry == "ramen":
			var holder := (c.parts["elbow_r"] as Node3D).get_node("Carry") as Node3D
			NpcPilot.of(c.parts).pose()
			check(holder.global_position.distance_to(_bone(c.parts, "Hand.R")) < 0.17 and holder.global_basis.y.normalized().y > 0.95, "the ramen bowl is level in the hand")
			break
	# Close-up meshes are only on the figures the camera is near.
	var cam := Camera3D.new()
	hub.add_child(cam)
	var chatter: Node3D = life.crowd.chatters[0].node
	cam.global_position = chatter.global_position + Vector3(0, 1.6, 2.5)
	cam.make_current()
	for i in 2:
		await get_tree().process_frame
	var close := bodies.filter(func(b: NpcPilot) -> bool: return b.levels[0].mesh != null)
	check(NpcPilot.of(life.crowd.chatters[0].parts).levels[0].mesh != null and close.size() < bodies.size() / 4, "%d of %d figures carry the close-up mesh" % [close.size(), bodies.size()])
	cam.global_position = Vector3(0, 60, 0)
	for i in 2:
		await get_tree().process_frame
	check(NpcPilot.of(life.crowd.chatters[0].parts).levels[0].mesh == null, "and drop it again when it moves off")
	hub.queue_free()
	await get_tree().process_frame
