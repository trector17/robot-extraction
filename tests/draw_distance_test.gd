extends Node
## C52: DrawDistance (world chunk / prop visibility ranges that follow the
## draw distance setting), RobotLOD (small robot details drop past ~50 m)
## and the low-poly shared pilot meshes.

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


func _mesh(parent: Node3D, size: Vector3, pos: Vector3, emissive: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	if emissive:
		var m := StandardMaterial3D.new()
		m.emission_enabled = true
		mi.material_override = m
	parent.add_child(mi)
	return mi


func _run() -> void:
	GameState.save_path = "user://draw_distance_test_save.json"
	GameState.new_game()

	# --- tiers
	check(DrawDistance.end_for(80.0, 300.0) == 300.0, "a map chunk is ranged at the full draw distance")
	check(is_equal_approx(DrawDistance.end_for(4.0, 300.0), 300.0 * DrawDistance.MEDIUM_SHARE), "a 4 m prop gets the medium share")
	check(is_equal_approx(DrawDistance.end_for(0.8, 400.0), 400.0 * DrawDistance.SMALL_SHARE), "small clutter gets the small share")
	check(DrawDistance.end_for(500.0, 300.0) == 0.0, "the ground / map-wide meshes are never ranged")
	check(DrawDistance.end_for(0.5, 220.0, 0.2) == DrawDistance.MIN_END, "never culled closer than MIN_END")

	# --- a synthetic world
	var world := Node3D.new()
	add_child(world)
	var chunk := _mesh(world, Vector3(80, 6, 80), Vector3(100, 3, 0))
	var ground := _mesh(world, Vector3(480, 0.2, 480), Vector3.ZERO)
	var walker := Node3D.new()
	walker.position = Vector3(20, 0, 0)
	world.add_child(walker)
	var limbs: Array = []
	for i in 4:
		limbs.append(_mesh(walker, Vector3(0.15, 0.6, 0.15), Vector3(0.1 * i, 0.5 + 0.3 * i, 0)))
	var cup := _mesh(world, Vector3(0.1, 0.1, 0.1), Vector3(-30, 1, 0))
	var bulb := _mesh(world, Vector3(0.2, 0.2, 0.2), Vector3(-34, 3, 0), true)
	var tag := Label3D.new()
	tag.text = "LOOT"
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	world.add_child(tag)
	var own := _mesh(world, Vector3(1, 1, 1), Vector3(5, 0, 5))
	own.visibility_range_end = 12.0
	var bot := CharacterBody3D.new()
	world.add_child(bot)
	var bot_mesh := _mesh(bot, Vector3(0.1, 0.1, 0.1), Vector3.ZERO)

	var dd := DrawDistance.attach(world)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var m := DrawDistance.meters()
	check(m > 0.0, "draw distance resolves (%.0f m)" % m)
	check(is_equal_approx(chunk.visibility_range_end, m), "chunk fades out at the draw distance")
	check(chunk.visibility_range_fade_mode == GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF and chunk.visibility_range_end_margin > 0.0, "chunk fades (self fade with a margin)")
	check(ground.visibility_range_end == 0.0, "ground stays unranged")
	var same := true
	for l in limbs:
		same = same and is_equal_approx((l as MeshInstance3D).visibility_range_end, (limbs[0] as MeshInstance3D).visibility_range_end)
	check(same and is_equal_approx((limbs[0] as MeshInstance3D).visibility_range_end, maxf(DrawDistance.MIN_END, m * DrawDistance.MEDIUM_SHARE)),
		"a walker's limbs fade together, sized as one 1.6 m assembly")
	check(is_equal_approx(cup.visibility_range_end, maxf(DrawDistance.MIN_END, m * DrawDistance.SMALL_SHARE)), "a cup is small clutter")
	check(is_equal_approx(bulb.visibility_range_end, maxf(DrawDistance.MIN_END, m * DrawDistance.MEDIUM_SHARE)), "a glowing bulb counts as medium, not clutter")
	check(tag.visibility_range_end == 0.0, "billboard loot tags are left alone")
	check(own.visibility_range_end == 12.0, "a mesh's own visibility range is kept")
	check(bot_mesh.visibility_range_end == 0.0, "robots / characters are skipped")

	# --- follows the setting
	dd._on_draw_distance_changed(220.0)
	check(is_equal_approx(chunk.visibility_range_end, 220.0), "draw_distance_changed re-ranges the chunks")
	if Settings.has_method("draw_distance_m") and Settings.has_signal("draw_distance_changed"):
		Settings.set_value("draw_distance", 0, false)
		check(is_equal_approx(chunk.visibility_range_end, Settings.draw_distance_m()), "Settings' draw distance reaches the chunks live")
		Settings.set_value("draw_distance", 2, false)
	else:
		print("  (Settings has no draw_distance yet: fallback %.0f m)" % DrawDistance.FALLBACK_M)
	DrawDistance.enabled = false
	dd.apply()
	check(chunk.visibility_range_end == 0.0 and cup.visibility_range_end == 0.0, "disabled: every range we set is cleared")
	DrawDistance.enabled = true
	dd.apply()
	check(chunk.visibility_range_end > 0.0, "re-enabled: ranges come back")
	world.queue_free()

	# --- robot LOD
	var holder := Node3D.new()
	add_child(holder)
	RobotBuilder.build(holder, GameState.loadout, "enemy")
	var details := 0
	var bad_glow := 0
	var big_ranged := 0
	var total := 0
	for mi in holder.find_children("*", "MeshInstance3D", true, false):
		total += 1
		var g := mi as MeshInstance3D
		if g.visibility_range_end == RobotLOD.DETAIL_END:
			details += 1
			var mat := g.material_override as BaseMaterial3D
			if mat and mat.emission_enabled:
				bad_glow += 1
			if (g.global_transform * g.mesh.get_aabb()).get_longest_axis_size() > 0.5:
				big_ranged += 1
	check(holder.has_meta(RobotLOD.META), "a built robot is marked for RobotLOD")
	check(details > 0 and details < total, "small details are ranged (%d of %d meshes)" % [details, total])
	check(bad_glow == 0, "eyes / glow strips are never dropped")
	check(big_ranged == 0, "armour and weapons stay at any range")
	RobotLOD.clear(holder)
	var left := 0
	for mi in holder.find_children("*", "MeshInstance3D", true, false):
		if (mi as MeshInstance3D).visibility_range_end == RobotLOD.DETAIL_END:
			left += 1
	check(left == 0, "RobotLOD.clear draws every detail again")
	check(RobotLOD.apply(holder) == details, "RobotLOD.apply restores the same details")
	holder.queue_free()

	# --- low-poly shared pilot meshes
	var pm := Node3D.new()
	add_child(pm)
	PilotModel._sphere(pm, 0.1, Vector3.ZERO, Color.WHITE)
	PilotModel._sphere(pm, 0.1, Vector3.ONE, Color.WHITE)
	PilotModel._capsule(pm, 0.07, 0.6, Vector3.ZERO, Color.WHITE)
	var s1 := (pm.get_child(0) as MeshInstance3D).mesh as SphereMesh
	var s2 := (pm.get_child(1) as MeshInstance3D).mesh as SphereMesh
	var cap := (pm.get_child(2) as MeshInstance3D).mesh as CapsuleMesh
	check(s1 == s2, "pilot spheres of one size share a mesh")
	check(s1.radial_segments <= 16 and s1.rings <= 8 and cap.radial_segments <= 16, "pilot / crowd meshes are low-poly")
	# Figure materials are shared per exact colour (the hub builds hundreds of figures; outfits
	# are separate colours, nothing edits a figure's material after it is built).
	PilotModel._sphere(pm, 0.1, Vector3.ZERO, Color(0.2, 0.4, 0.6))
	check((pm.get_child(0) as MeshInstance3D).material_override == (pm.get_child(1) as MeshInstance3D).material_override, "figure parts of one colour share a material")
	check((pm.get_child(0) as MeshInstance3D).material_override != (pm.get_child(pm.get_child_count() - 1) as MeshInstance3D).material_override, "figure parts of different colours get different materials")
	pm.queue_free()

	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)
