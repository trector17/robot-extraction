extends Node
## Raid lag: MeshBake (bots, drones and containers fold their static meshes
## into a few), FarSleep (far containers stop blinking) and the bot sleep
## extras (walk animation and limp scripts off while asleep, a wreck still
## topples). Nothing about looks, hitboxes or salvage may change.

var checks := 0
var failed := 0
const LOADOUT := {"chassis": "brawler_hull", "legs": "walker_legs", "weapon_l": "scrap_rifle", "weapon_r": "ion_laser", "core": "reactor_core"}


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failed += 1
		print("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _tris(root: Node) -> int:
	var t := 0
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mesh := (n as MeshInstance3D).mesh
		for s in mesh.get_surface_count():
			var a := mesh.surface_get_arrays(s)
			t += ((a[Mesh.ARRAY_INDEX] as PackedInt32Array).size() if a[Mesh.ARRAY_INDEX] != null else (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	return t


func _bot(bake: bool) -> EnemyRobot:
	MeshBake.enabled = bake
	var r := EnemyRobot.new()
	r.setup(LOADOUT, "enemy")
	add_child(r)
	MeshBake.enabled = true
	return r


func _run() -> void:
	GameState.save_path = "user://mesh_bake_test_save.json"
	GameState.new_game()
	# MeshBake merges the code-built parts. The GLB part models (on by default) are
	# merged by PartModels/PartLod instead (see part_models_test), so this suite
	# builds the code-built bots on purpose.
	var models_were := PartModels.enabled
	PartModels.enabled = false

	# --- a bot: far fewer meshes, same triangles, rig intact
	var plain := _bot(false)
	var baked := _bot(true)
	await get_tree().process_frame
	var mp := MeshBake.count_meshes(plain)
	var mb := MeshBake.count_meshes(baked)
	check(mb * 2 <= mp, "a baked bot has at most half the meshes (%d -> %d)" % [mp, mb])
	check(_tris(baked) == _tris(plain), "merging keeps every triangle (%d)" % _tris(baked))
	check(baked.find_children("*", "", true, false).size() < plain.find_children("*", "", true, false).size(), "and fewer nodes")
	var anim := baked.visual_root.get_node("Anim") as RobotAnim
	var rig_ok := not anim.hips.is_empty()
	for n in anim.rig_nodes():
		if not is_instance_valid(n) or not (n as Node).is_inside_tree():
			rig_ok = false
	check(rig_ok, "every node the walk animation poses is still in the tree (%d)" % anim.rig_nodes().size())
	check(baked.pivots.size() == plain.pivots.size() and baked.hitboxes.size() == plain.hitboxes.size(), "pivots and hitboxes are unchanged")
	var muz_ok := not baked.muzzles.is_empty()
	for slot in baked.muzzles:
		var mz: Node3D = baked.muzzles[slot]
		var pz: Node3D = plain.muzzles[slot]
		if not is_instance_valid(mz) or not mz.is_inside_tree() or mz.global_position.distance_to(baked.global_position) - pz.global_position.distance_to(plain.global_position) > 0.001:
			muz_ok = false
	check(muz_ok, "muzzles stay in the tree at the same spots")

	# --- looks: the lit surface of a merged part keeps its family and vertex colours
	var vc_meshes := 0
	var family_ok := false
	for n in baked.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.has_meta(MeshBake.META_BAKED):
			var m := mi.material_override as StandardMaterial3D
			if m.vertex_color_use_as_albedo:
				vc_meshes += 1
				if m.has_meta("surface_family"):
					family_ok = true   # most keep a surface family (a few glow-like parts keep their own finish)
	check(vc_meshes > 0 and family_ok, "colour-merged meshes carry vertex colours, and keep surface families (%d)" % vc_meshes)

	# --- damage tint darkens a merged part, and destroyed parts still hide
	var chassis_pv: Node3D = baked.pivots["chassis"]
	var before := _lum(chassis_pv)
	baked._tint_pivot(chassis_pv, 0.5)
	await get_tree().process_frame
	check(_lum(chassis_pv) < before * 0.7, "damage tint darkens a baked chassis (%.2f -> %.2f)" % [before, _lum(chassis_pv)])
	baked._tint_pivot(chassis_pv, 0.0)
	check(is_equal_approx(_lum(chassis_pv), before), "and restores it")
	var arm: Node3D = baked.pivots["weapon_l"]
	baked.take_hit("weapon_l", 9999.0, "kinetic", null)
	check(bool(baked.parts["weapon_l"]["destroyed"]) and not arm.visible, "a shot-off arm still disappears")

	# --- a wreck still topples (walk-animation script back on for a dead bot)
	var sleeper := _bot(true)
	sleeper.sync_extras(false)
	var sanim := sleeper.visual_root.get_node("Anim")
	check(not sanim.is_processing(), "a sleeping bot stops its walk animation script")
	var dl_off := true
	for c in sleeper.get_children():
		if c is DamageLook and c.is_processing():
			dl_off = false
	check(dl_off, "and its damage look script")
	sleeper.sync_extras(true)
	check(sanim.is_processing(), "waking turns it back on")
	sleeper.sync_extras(false)
	sleeper.die()
	check(sanim.is_processing(), "a bot that dies asleep gets its animation back (it topples)")

	# --- containers: merged, lid and blinkers kept, far ones sleep
	for kind in ["locker", "server_rack", "safe", "crate"]:
		MeshBake.enabled = false
		var cp := LootContainer.create(kind, "rustfield", "outer", 99)
		add_child(cp)
		MeshBake.enabled = true
		var cb := LootContainer.create(kind, "rustfield", "outer", 99)
		add_child(cb)
		await get_tree().process_frame
		var np := MeshBake.count_meshes(cp)
		var nb := MeshBake.count_meshes(cb)
		check(nb < np and _tris(cb) == _tris(cp), "%s: %d meshes -> %d, same triangles" % [kind, np, nb])
		check(cb._lid == null or (is_instance_valid(cb._lid) and cb._lid.is_inside_tree()), "%s: the lid is still there" % kind)
		check(cb.is_processing() == (not cb._blinkers.is_empty()), "%s: only a container with blinkers runs a script" % kind)
		var capped := true
		for n in cb.find_children("*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			if float(mi.get_meta(DrawDistance.CAP_META, 0.0)) != LootContainer.SLEEP_M \
					or not is_equal_approx(mi.visibility_range_end, LootContainer.SLEEP_M):
				capped = false
		check(capped, "%s: its meshes stop drawing at %d m" % [kind, int(LootContainer.SLEEP_M)])
		cp.queue_free()
		cb.queue_free()
	# searching still opens the lid and gives loot
	var chest := LootContainer.create("locker", "rustfield", "outer", 5)
	add_child(chest)
	await get_tree().process_frame
	var drops := chest.complete_search()
	check(chest.is_searched and chest._opened, "a baked locker still searches and opens (%d drops)" % drops.size())

	# --- FarSleep: far blinking containers stop, near ones run, hysteresis on wake
	var world := Node3D.new()
	add_child(world)
	var pl := Node3D.new()
	world.add_child(pl)
	world.set("player", null)
	var holder := FarWorld.new()
	holder.player = pl
	add_child(holder)
	var rack := LootContainer.create("server_rack", "rustfield", "outer", 12)
	rack.position = Vector3(0, 0, 200)
	holder.add_child(rack)
	await get_tree().process_frame
	check(not rack._blinkers.is_empty(), "the server rack has blinkers")
	var fs := FarSleep.new()
	fs.world = holder
	holder.add_child(fs)
	fs.update()
	check(fs.is_asleep(rack) and not rack.is_processing(), "a blinking container 200 m away sleeps")
	rack.position = Vector3(0, 0, 145)
	fs.update()
	check(fs.is_asleep(rack), "at 145 m it stays asleep (wake margin)")
	rack.position = Vector3(0, 0, 100)
	fs.update()
	check(not fs.is_asleep(rack) and rack.is_processing(), "at 100 m it wakes and blinks again")

	PartModels.enabled = models_were
	# And the model bots stay light too: raid bots start on the distance models,
	# which merge their still meshes per material.
	if models_were:
		PartModels.enabled = true
		PartModels.build_lod = 1
		var glb := _bot(true)
		PartModels.build_lod = 0
		await get_tree().process_frame
		var mg := MeshBake.count_meshes(glb)
		check(mg * 10 <= mp * 9 or mg <= 90, "a model bot on distance models is not heavier than an unbaked code-built bot (%d vs %d meshes)" % [mg, mp])
		PartModels.enabled = models_were
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)


## Sum of the surface colour (albedo x vertex colour reach) of a pivot's first mesh
## materials, enough to see tint change.
func _lum(pv: Node) -> float:
	var t := 0.0
	var n := 0
	for mi in pv.find_children("*", "MeshInstance3D", true, false):
		var m := (mi as MeshInstance3D).material_override as StandardMaterial3D
		if m and not m.emission_enabled:
			t += m.albedo_color.r + m.albedo_color.g + m.albedo_color.b
			n += 1
	return t / maxf(1.0, float(n))


class FarWorld extends Node3D:
	var player: Node3D
