extends Node
## Tyler's 12/24 "too many signs and text" rules, checked in a real raid map
## and in the hub:
##  - no visible text floats over anything lootable (containers, crates, sealed
##    rooms, dig sites, pickups, wrecks); the [E] prompt names it instead,
##  - district names are painted on the water towers, not hung on boards,
##  - the market street is empty down the middle,
##  - the Pilot Bay has one floor name, centred on its door, nothing over it,
##  - no names float over hub people, games or machines.
##
## Run headless:  godot --headless --path . res://tests/less_text_test.tscn

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const HubScript := preload("res://scripts/hub/hub.gd")
const LOOT_GROUPS := ["loot_containers", "locked_crates", "locked_rooms", "dig_sites", "pickups", "wrecks"]

var failures: int = 0
var checks: int = 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _run() -> void:
	print("== Less text test ==")
	GameState.save_path = "user://less_text_test_save.json"
	HubState.save_path = "user://less_text_test_hub.json"
	LootVault.save_path = "user://less_text_test_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	await _raid()
	await _hub()
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(p)
	print("\n== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


## Visible, non-empty labels under a node. floating: only text that turns to
## the camera (small lettering printed on a crate or a door is fine).
func _text_on(n: Node, floating: bool = false) -> Array[String]:
	var out: Array[String] = []
	for l: Label3D in n.find_children("*", "Label3D", true, false):
		if floating and l.billboard == BaseMaterial3D.BILLBOARD_DISABLED:
			continue
		if l.is_visible_in_tree() and l.text.strip_edges() != "":
			out.append("%s '%s'" % [l.name, l.text.replace("\n", " | ")])
	return out


# ------------------------------------------------------------------- raid
func _raid() -> void:
	GameState.deploy_map = "rustfield"
	var w: Node = DeployWorldScript.new()
	w.set_meta("seed", 3)
	add_child(w)
	await _frames(12)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	var player: PlayerRobot = w.player
	var bot: EnemyRobot = null
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
		if bot == null and e is EnemyRobot and not e.always_tagged:
			bot = e
	check(bot != null, "the raid has a bot to wreck")
	if bot:
		bot.global_position = player.global_position + Vector3(0, 0, -2.0)
		bot.take_hit("core", 99999.0, "kinetic", player)
		await _frames(4)
		check(bot.dead and bot.is_in_group("wrecks"), "it is a wreck now")
	for g in LOOT_GROUPS:
		var nodes := get_tree().get_nodes_in_group(g)
		var bad: Array[String] = []
		for n in nodes:
			for t in _text_on(n, true):
				bad.append("%s: %s" % [n.name, t])
		check(bad.is_empty(), "no text floats over the %d %s %s" % [nodes.size(), g.replace("_", " "), str(bad.slice(0, 3)) if bad else ""])
	check(get_tree().get_nodes_in_group("loot_containers").size() > 100, "the map is full of containers (so the check means something)")
	if bot:
		check(PlayerRobot._wreck_name(bot) == "%s wreck" % bot.display_name, "the prompt calls it '%s'" % PlayerRobot._wreck_name(bot))
	# District names on the water towers.
	var towers := w.find_children("TowerName_*", "MeshInstance3D", true, false)
	check(towers.size() >= 2, "water towers carry painted names (%d faces)" % towers.size())
	check(w.find_children("TowerSign_*", "Label3D", true, false).is_empty(), "no sign boards hang on the water towers")
	for t: MeshInstance3D in towers:
		var tris := t.mesh.get_faces()
		var ok := tris.size() > 60
		for v in tris:
			var r := Vector2(v.x, v.z).length()
			if r < 4.36 or r > 4.5 or v.z < 0.0 or absf(v.y) > 1.5:
				ok = false
				break
		check(ok, "%s follows the tank's curve (%d vertices)" % [t.name, tris.size()])
	w.queue_free()
	await _frames(3)


# -------------------------------------------------------------------- hub
func _hub() -> void:
	HubState.profile["created"] = true
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(12)
	# Market street: walk the middle at body height from the gateway to the end.
	var vend := hub.module("vendors") as Node3D
	var space := hub.get_world_3d().direct_space_state
	await get_tree().physics_frame
	var q := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(24.0, 1.6, 3.2)
	q.shape = box
	q.transform = Transform3D(Basis(), vend.to_global(Vector3(32.6, 1.0, float(vend.STREET_Z))))
	q.exclude = [hub.pilot.get_rid()]
	var hits: Array[String] = []
	for h in space.intersect_shape(q, 8):
		hits.append(str((h["collider"] as Node).get_path()))
	check(hits.is_empty(), "nothing stands in the middle of the market street %s" % str(hits))
	# Pilot Bay floor lettering.
	var bay := hub.module("pilot_bay") as Node3D
	var floor_text: Array[Label3D] = []
	for l: Label3D in bay.find_children("*", "Label3D", true, false):
		if l.is_visible_in_tree() and absf(l.global_transform.basis.z.normalized().y) > 0.95 and l.global_position.y < 0.2 and l.text.length() > 2:   # pod numbers are fine
			floor_text.append(l)
	check(floor_text.size() == 1 and floor_text[0].text == "PILOT BAY", "one name on the Pilot Bay floor %s" % str(floor_text.map(func(l: Label3D) -> String: return l.text)))
	if floor_text.size() == 1:
		var l := floor_text[0]
		var door: Vector2 = bay.DOOR_Z
		check(absf(l.position.z - (door.x + door.y) / 2) < 0.01, "it is centred on the door")
		var sz := SignKit.text_size(l)
		check(sz.x < door.y - door.x, "and no wider than the door (%.1f m)" % sz.x)
		var area := AABB(l.global_position - Vector3(sz.y / 2, 0.05, sz.x / 2), Vector3(sz.y, 0.12, sz.x))
		var over: Array[String] = []
		for mi: MeshInstance3D in bay.find_children("*", "MeshInstance3D", true, false):
			var b := mi.global_transform * mi.get_aabb()
			if b.size.x < 20.0 and mi.is_visible_in_tree() and b.intersects(area):
				over.append(str(mi.name))
		check(over.is_empty(), "no other floor art runs over it %s" % str(over.slice(0, 4)))
	check(_text_on(bay.get("frame") as Node).size() <= 2, "the assembly frame has no banner, only its console")
	# People, games and props go unlabelled.
	var life := hub.module("plaza_life")
	var tagged := 0
	for tk in life.get("talkers"):
		tagged += _text_on(tk["node"]).size()
	for r in (life.find_children("Rival_*", "Node3D", true, false)):
		tagged += _text_on(r).size()
	check(tagged == 0, "no names float over the plaza crowd")
	var gone := ["NOODLES", "JUKEBOX", "ROULETTE", "BLACKJACK 1", "PRIZES", "PLAY FAIR", "TRY YOUR LUCK", "SHARED FRAME", "GOOD LUCK"]
	var found: Array[String] = []
	for t in _text_on(hub):
		for word in gone:
			if t.contains("'" + word):
				found.append(t)
	check(found.is_empty(), "the lettering Tyler pointed at is gone %s" % str(found))
	check(hub.find_child("FoodCart", true, false) == null, "the noodle stand is gone from the Plaza")
	# Machine titles stay on their light boxes.
	for l: Label3D in hub.module("arcade").find_children("*", "Label3D", true, false):
		if l.name.begins_with("MarqueeTitle") or l.name == "HeaderTitle":
			var b: Vector2 = l.get_meta("sign_board")
			var ts := SignKit.text_size(l)
			if ts.x > b.x or ts.y > b.y:
				check(false, "'%s' fits its marquee (%.2f x %.2f)" % [l.text, ts.x, ts.y])
	hub.queue_free()
	await _frames(3)
