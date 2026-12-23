extends Node
## GLB part model trial (scripts/robot/part_models.gd): the switch is off by
## default, every part has a model, and with it on a robot gets the models, its
## animation rig, its muzzles and the same hitboxes.

var checks := 0
var failed := 0


class PartLodArena extends Node3D:
	func log_msg(_t: String) -> void:
		pass

	func spawn_part_pickup(_id: String, _pos: Vector3, _inst: Dictionary = {}) -> void:
		pass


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
	check(was or OS.get_cmdline_user_args().has("--code-parts"), "on by default (the models; --code-parts is the fallback)")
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

	# Weapon rig: bolts / punches slide, jaws snap, chains run, wheel axles steer.
	var wr := Node3D.new()
	add_child(wr)
	var wlo: Dictionary = lo.duplicate()
	wlo["weapon_l"] = "scrap_rifle"
	wlo["weapon_r"] = "ripsaw_bar"
	wlo["legs"] = "junk_wheels"
	RobotBuilder.build(wr, wlo, "player")
	var wa := wr.get_node("Anim") as RobotAnim
	check(wa.strokes.size() >= 1 and String(wa.strokes[0]["slot"]) == "weapon_l", "scrap_rifle: bolt bound to the left weapon (%d)" % wa.strokes.size())
	check(wa.chains.size() == 1 and (wa.chains[0]["shoes"] as Array).size() >= 4 and String(wa.chains[0]["slot"]) == "weapon_r", "ripsaw_bar: chain bound to the right weapon")
	check(wa.steers.size() >= 2, "junk_wheels: steering axles bound (%d)" % wa.steers.size())
	if wa.strokes.size() >= 1 and wa.chains.size() == 1:
		var st: Dictionary = wa.strokes[0]
		var bolt := st["node"] as Node3D
		wa._part_fired("weapon_l")
		wa._part_rig(0.016)
		var kicked := (bolt.position - (st["rest"] as Vector3)).length()
		check(absf(kicked - float(st["travel"])) < float(st["travel"]) * 0.2, "firing slides the bolt back by its travel (%.3f of %.3f m)" % [kicked, st["travel"]])
		for i in 60:
			wa._part_rig(0.05)
		check(bolt.position.is_equal_approx(st["rest"]), "the bolt returns to rest")
		var ch: Dictionary = wa.chains[0]
		var shoe := (ch["shoes"] as Array)[0] as Node3D
		var p0 := shoe.position
		wa._part_fired("weapon_r")
		for i in 5:
			wa._part_rig(0.05)
		check(not shoe.position.is_equal_approx(p0), "the saw chain runs when the saw swings")
		var tr0 := (ch["shoes"] as Array).map(func(x): return (x as Node3D).position)
		check(tr0.size() == (ch["pos"] as PackedVector3Array).size(), "chain shoe count matches its loop")
	var jr := Node3D.new()
	add_child(jr)
	var jlo: Dictionary = lo.duplicate()
	jlo["weapon_l"] = "grapple_claw"
	RobotBuilder.build(jr, jlo, "player")
	var ja := jr.get_node("Anim") as RobotAnim
	check(ja.jaws.size() == 2, "grapple_claw: both jaws bound (%d)" % ja.jaws.size())
	if ja.jaws.size() == 2:
		var jn := ja.jaws[0]["node"] as Node3D
		var jb := jn.basis
		ja._part_fired("weapon_l")
		ja._part_rig(0.2)
		check(not jn.basis.is_equal_approx(jb), "the jaws close when it strikes")
		for i in 40:
			ja._part_rig(0.1)
		check(jn.basis.is_equal_approx(jb), "the jaws open back up")
	# Swapping detail levels rebinds the weapon rig (no stale nodes, no duplicates).
	var n_strokes := wa.strokes.size()
	var n_chains := wa.chains.size()
	var wl := PartLod.attach(wr, 1)
	wl.set_level(2)
	await get_tree().process_frame
	wl.set_level(0)
	await get_tree().process_frame
	check(wa.strokes.size() == n_strokes and wa.chains.size() == n_chains, "weapon rig survives distance swaps (%d/%d bolts, %d/%d chains)" % [wa.strokes.size(), n_strokes, wa.chains.size(), n_chains])
	check(wa.strokes.all(func(e): return is_instance_valid(e["node"])), "no stale weapon rig nodes after swaps")

	# PartLod swaps and the things that live on the models (Codex review of PR 263).
	var arena := PartLodArena.new()
	add_child(arena)
	var elo := {"chassis": "brawler_hull", "head": "marksman_eye", "legs": "skimmer_skirt", "weapon_l": "scrap_rifle", "weapon_r": "ion_laser", "core": "reactor_core"}
	var bot := EnemyRobot.new()
	bot.display_name = "Lod Probe"
	PartModels.auto_lod = true
	bot.setup(elo, "enemy")
	arena.add_child(bot)
	await get_tree().process_frame
	var plod := bot.visual_root.get_node_or_null("PartLod") as PartLod
	if plod == null:   # EnemyRobot only starts distance models when it may bake; attach by hand
		plod = PartLod.attach(bot.visual_root, 0)
	check(plod != null, "the probe robot has a PartLod")
	# 1. Hostile glow colour survives a swap to the other detail level.
	var hostile_col: Color = FactionMarks.color_for(FactionMarks.faction_of(bot), bot)
	plod.set_level(2)
	plod.set_level(0)
	await get_tree().process_frame
	var cyan_left := 0
	for mi in bot.visual_root.get_node("legs").find_children("*", "MeshInstance3D", true, false):
		var gm := (mi as MeshInstance3D).material_override as StandardMaterial3D
		if gm and gm.emission_enabled and FactionMarks.is_friendly_hue(gm.emission):
			cyan_left += 1
	check(cyan_left == 0, "hostile robot keeps no friendly-cyan lights after a detail swap (%d left)" % cyan_left)
	var some_glow := false
	for mi in bot.visual_root.get_node("legs").find_children("*", "MeshInstance3D", true, false):
		var gm := (mi as MeshInstance3D).material_override as StandardMaterial3D
		if gm and gm.emission_enabled and gm.emission.is_equal_approx(hostile_col):
			some_glow = true
	check(some_glow, "the hover skirt glow wears the faction colour after the swap")
	# 2. A model under the arm-droop wrapper still swaps (and stays under it).
	var arm := bot.visual_root.get_node("weapon_l") as Node3D
	var wrap := Node3D.new()
	wrap.name = DamageLook.DROOP_NODE
	var kids := arm.get_children()
	arm.add_child(wrap)
	for k in kids:
		k.reparent(wrap, false)
	wrap.rotation.x = -0.3
	plod.set_level(1)
	await get_tree().process_frame
	var under := wrap.find_children("*", "Node3D", true, false).filter(func(n): return n.has_meta("part_model"))
	check(under.size() == 1 and int(under[0].get_meta("part_lod")) == 1, "a droop-wrapped arm model swaps under its wrapper")
	check(is_equal_approx(wrap.rotation.x, -0.3), "the damage droop is kept")
	check(arm.find_children("*", "Node3D", false, false).filter(func(n): return n.has_meta("part_model")).is_empty(), "no second model beside the wrapper")
	# 3. A dead robot keeps its death pose: no swaps after death.
	var knees := []
	for h in (bot.visual_root.get_node("Anim") as RobotAnim).hips:
		knees.append(h)
	bot.dead = true
	bot.died.emit(bot)
	var before_ids := bot.visual_root.get_node("legs").find_children("*", "Node3D", true, false).filter(func(n): return n.has_meta("part_model")).map(func(n): return n.get_instance_id())
	plod.set_level(2) if plod.is_processing() else null
	check(not plod.is_processing(), "PartLod stops once the robot is dead")
	var after_ids := bot.visual_root.get_node("legs").find_children("*", "Node3D", true, false).filter(func(n): return n.has_meta("part_model")).map(func(n): return n.get_instance_id())
	check(before_ids == after_ids, "a wreck's legs are not swapped after death")
	bot.queue_free()
	arena.queue_free()

	# Loose parts (pickups, inventory icons, shelves, codex): previews use the models too.
	var bad := []
	var holder := Node3D.new()
	add_child(holder)
	for id in PartDB.parts.keys():
		var pv := RobotBuilder.build_part_preview(holder, id, 0.85)
		var shop := preload("res://scripts/hub/vendors/part_models.gd").build(holder, id, 0.4)
		var glb_in_preview := not pv.find_children("*", "Node3D", true, false).filter(func(n): return n.has_meta("part_model")).is_empty()
		var glb_in_shop := not shop.find_children("*", "Node3D", true, false).filter(func(n): return n.has_meta("part_model")).is_empty()
		if not glb_in_preview or not glb_in_shop:
			bad.append("%s(%s/%s)" % [id, glb_in_preview, glb_in_shop])
		if absf(pv.scale.x * 1.0) < 0.0001:
			bad.append(id + " unscaled")
	check(bad.is_empty(), "every part shows its model as a pickup / icon and on a shop shelf (%d wrong: %s)" % [bad.size(), bad.slice(0, 6)])
	check(PartModels.build_lod == 0, "shelf building leaves the detail level reset")

	PartModels.enabled = was
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)
