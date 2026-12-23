extends Node
## GLB part model trial (scripts/robot/part_models.gd): the switch is off by
## default, every part has a model, and with it on a robot gets the models, its
## animation rig, its muzzles and the same hitboxes.

var checks := 0
var failed := 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failed += 1
		print("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _models(root: Node) -> Array:
	return root.find_children("*", "Node3D", true, false).filter(func(n: Node) -> bool: return n.has_meta("part_model"))


func _run() -> void:
	GameState.new_game()
	var was := PartModels.enabled
	check(not was, "off by default (no --glb-parts argument, no SCRAPLINE_GLB_PARTS)")
	var missing := []
	PartModels.enabled = true
	for id in PartDB.parts.keys():
		if not ResourceLoader.exists(PartModels.path_of(id)):
			missing.append(id)
	check(missing.is_empty(), "every part id has a GLB model (missing: %s)" % [missing])

	var lo := {"chassis": "brawler_hull", "head": "bucket_helm", "legs": "walker_legs", "weapon_l": "scrap_rifle", "weapon_r": "buzz_saw", "core": "overclock_core"}
	PartModels.enabled = false
	var plain := Node3D.new()
	add_child(plain)
	var info_plain := RobotBuilder.build(plain, lo, "player")
	check(_models(plain).is_empty(), "switch off: the robot is built from code only")

	PartModels.enabled = true
	var r := Node3D.new()
	add_child(r)
	var info := RobotBuilder.build(r, lo, "player")
	check(_models(r).size() == 6, "switch on: all six parts are GLB models (%d)" % _models(r).size())
	var anim := r.get_node("Anim") as RobotAnim
	check(anim.hips.size() == 2 and anim.hips[0]["kind"] == "biped", "biped legs bound to the gait (%d hips)" % anim.hips.size())
	check(not anim.spinners.is_empty(), "core rotor bound as a spinner")
	for slot in ["weapon_l", "weapon_r"]:
		var m: Node3D = info.muzzles.get(slot)
		var m0: Node3D = info_plain.muzzles.get(slot)
		check(m != null and m0 != null and m.name == "Muzzle", "%s has a Muzzle node" % slot)
		if m and m0:
			var pv: Node3D = info.slots[slot]["pivot"]
			var pv0: Node3D = info_plain.slots[slot]["pivot"]
			var a := pv.to_local(m.global_position)
			var b := pv0.to_local(m0.global_position)
			check(a.distance_to(b) < 0.05, "%s muzzle sits where the code-built one does (%.3f m apart)" % [slot, a.distance_to(b)])
	check(info.slots.keys().size() == info_plain.slots.keys().size(), "same hitbox slots as the code-built robot")
	for s in info.slots:
		check((info.slots[s]["shape"] as Shape3D).get_class() == (info_plain.slots[s]["shape"] as Shape3D).get_class(), "%s hitbox shape unchanged" % s)

	# Materials carry what damage tint and the paint shop read.
	var meshes := r.find_children("*", "MeshInstance3D", true, false)
	var ok := true
	for mi in meshes:
		if not (mi.has_meta("base_color") and mi.has_meta("paint_role") and (mi as MeshInstance3D).material_override is StandardMaterial3D):
			ok = false
	check(ok, "every mesh has material_override, base_color and paint_role")
	var roles := {}
	for mi in meshes:
		roles[String(mi.get_meta("paint_role"))] = true
	check(roles.has("primary") and roles.has("secondary") and roles.has("glow"), "paint roles primary / secondary / glow present")
	var first: MeshInstance3D = null
	for mi in meshes:
		if String(mi.get_meta("paint_role")) == "primary":
			first = mi
			break
	var before: Color = (first.material_override as StandardMaterial3D).albedo_color
	RobotBuilder.tint_pivot(r.get_node("chassis"), 0.5)
	check(not (first.material_override as StandardMaterial3D).albedo_color.is_equal_approx(before), "damage tint darkens a GLB mesh")

	# A wheeled starter robot binds every wheel; a head-less robot gets a puck.
	var sr := Node3D.new()
	add_child(sr)
	var slo: Dictionary = PartDB.starter_loadout.duplicate()
	slo.erase("head")
	RobotBuilder.build(sr, slo, "player")
	var sa := sr.get_node("Anim") as RobotAnim
	check(sa.wheels.size() == 4, "scout_wheels: four wheels bound (%d)" % sa.wheels.size())
	check(sr.find_child("head", true, false) != null, "no head part: a sensor puck stands in")

	PartModels.enabled = was
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)
