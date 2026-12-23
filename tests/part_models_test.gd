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
	var no_lod := []
	for id in PartDB.parts.keys():
		for l in [1, 2]:
			if not ResourceLoader.exists(PartModels.path_of(id, l)):
				no_lod.append("%s_lod%d" % [id, l])
	check(no_lod.is_empty(), "every part id has a distance and a far model (missing: %s)" % [no_lod.slice(0, 5)])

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
	var smodel := _models(sr).filter(func(n): return n.get_parent().name == "legs")
	check(smodel.size() == 1 and absf((smodel[0] as Node3D).position.y + PartModels.ground_sink("scout_wheels")) < 0.001 and PartModels.ground_sink("scout_wheels") > 0.0, "wheel models sink like the code-built wheels (%.3f m)" % PartModels.ground_sink("scout_wheels"))
	check(sr.find_child("head", true, false) != null, "no head part: a sensor puck stands in")

	# Wheel direction comes from the model's spin axis.
	check(sa.wheels.all(func(w): return absf(float(w["dir"])) == 1.0), "wheels carry a spin direction")

	# Tread belts: one animated belt mesh per side, driven by RobotAnim.
	var tr := Node3D.new()
	add_child(tr)
	var tlo: Dictionary = lo.duplicate()
	tlo["legs"] = "heavy_treads"
	RobotBuilder.build(tr, tlo, "player")
	var ta := tr.get_node("Anim") as RobotAnim
	check(ta.belts.size() == 2, "heavy_treads: two belts bound (%d)" % ta.belts.size())
	if ta.belts.size() == 2:
		var bm := ta.belts[0]["mi"] as MeshInstance3D
		check(bm.material_override is ShaderMaterial, "belt mesh uses the belt shader")
		check(float(ta.belts[0]["per_m"]) > 1.0, "belt speed is shoes per metre (%.1f)" % float(ta.belts[0]["per_m"]))

	# Distance models: lighter, same rig, swapped back and forth by PartLod.
	var full := PartModels.stats(r)
	var lr := Node3D.new()
	add_child(lr)
	PartModels.build_lod = 1
	RobotBuilder.build(lr, lo, "player")
	PartModels.build_lod = 0
	var near := PartModels.stats(lr)
	check(int(near["tris"]) * 2 < int(full["tris"]), "distance models are far lighter (%d vs %d triangles)" % [near["tris"], full["tris"]])
	var la := lr.get_node("Anim") as RobotAnim
	check(la.hips.size() == 2, "distance legs still bound to the gait (%d)" % la.hips.size())
	check(_models(lr).size() == 6 and _models(lr).all(func(n): return int(n.get_meta("part_lod")) == 1), "build_lod 1: all six parts, chassis included, start on distance models")
	var pl := PartLod.attach(lr, 1)
	pl.set_level(0)
	await get_tree().process_frame
	check(_models(lr).all(func(n): return int(n.get_meta("part_lod")) == 0), "PartLod: every part back to close models")
	check(la.hips.size() == 2 and is_instance_valid(la.hips[0]["hip"]) and la.hips[0]["hip"].is_inside_tree(), "PartLod: gait rebound to the new legs (%d)" % la.hips.size())
	pl.set_level(2)
	await get_tree().process_frame
	check(_models(lr).all(func(n): return int(n.get_meta("part_lod")) == 2), "PartLod: every part on far models")
	check(lr.get_node("weapon_r").find_child("Muzzle", false, false) != null, "weapon Muzzle stays on the weapon pivot through swaps")

	PartModels.enabled = was
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)
