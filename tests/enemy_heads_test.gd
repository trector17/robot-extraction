extends Node
## Raid enemies wear head models (Tyler 12/24), looks only: no health, no hitbox, no loot,
## cheap to draw. Run: godot --headless --path . res://tests/enemy_heads_test.tscn

var checks := 0
var failed := 0


class Arena extends Node3D:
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
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _bot(arena: Node, head: String) -> EnemyRobot:
	var lo := {"chassis": "brawler_hull", "legs": "walker_legs", "weapon_l": "scrap_rifle", "weapon_r": "ion_laser", "core": "reactor_core"}
	var e := EnemyRobot.new()
	e.display_name = "Head Probe"
	e.cosmetic_head = head
	e.setup(lo, "enemy")
	arena.add_child(e)
	return e


func _models(n: Node) -> Array:
	return n.find_children("*", "Node3D", true, false).filter(func(x: Node) -> bool: return x.has_meta("part_model"))


func _run() -> void:
	GameState.new_game()
	var was := PartModels.enabled
	PartModels.enabled = true
	var arena := Arena.new()
	add_child(arena)

	# --- data: every named head exists as a catalog head part with a model
	var bad := []
	for id in EnemyHeads.all_ids():
		var p := PartDB.get_part(String(id))
		if p.is_empty() or String(p.get("slot", "")) != "head" or not PartModels.has_model(String(id)):
			bad.append(id)
	check(bad.is_empty(), "every enemy head in the data is a head part with a model (%s)" % [bad])
	var types_ok := true
	for t in PartDB.enemy_types.keys():
		if EnemyHeads.pick(String(t), "", "x") == "":
			types_ok = false
	check(types_ok, "every enemy type gets a head")
	check(EnemyHeads.pick("scav", "", "a") == EnemyHeads.pick("scav", "", "a"), "a bot's head is stable")
	check(EnemyHeads.pick("patrol", "b_scrap_king", "King") == "crown_of_wires", "a boss takes its loot table's head")
	PartModels.enabled = false
	check(EnemyHeads.pick("scav", "", "a") == "", "models off: no cosmetic head (the puck stays)")
	PartModels.enabled = true

	# --- a bot with a cosmetic head: a head model, nothing else changes
	var plain := _bot(arena, EnemyHeads.NONE)
	var headed := _bot(arena, "lookout_dome")
	await get_tree().process_frame
	await get_tree().process_frame
	var hp := headed.visual_root.get_node_or_null("head_part")
	check(hp != null and _models(hp).size() == 1 and String(_models(hp)[0].get_meta("part_model")) == "lookout_dome", "the head model sits on a head_part pivot")
	check(plain.visual_root.get_node_or_null("head_part") == null, "a bot without one has no head_part (old behaviour)")
	check(not headed.parts.has("head"), "no head part record: nothing to destroy, no loot")
	check(headed.parts.keys().size() == plain.parts.keys().size(), "same part records as without it")
	var hp_sum := func(r: Robot) -> float:
		var t := 0.0
		for slot in r.parts:
			t += float(r.parts[slot]["max_hp"])
		return t
	check(is_equal_approx(hp_sum.call(headed), hp_sum.call(plain)), "no added health (%.1f)" % hp_sum.call(headed))
	check(headed.hitboxes.size() == plain.hitboxes.size(), "no new hitbox (%d)" % headed.hitboxes.size())
	var hb_same := true
	for i in plain.hitboxes.size():
		var a := plain.hitboxes[i] as Area3D
		var b := headed.hitboxes[i] as Area3D
		var sa := a.get_child(0) as CollisionShape3D
		var sb := b.get_child(0) as CollisionShape3D
		if a.name != b.name or sa.shape.get_class() != sb.shape.get_class() or not sa.shape.get_debug_mesh().get_aabb().size.is_equal_approx(sb.shape.get_debug_mesh().get_aabb().size) or not sa.position.is_equal_approx(sb.position):
			hb_same = false
	check(hb_same, "hitbox sizes and spots are unchanged")
	check(headed.visual_root.find_child("head", true, false) == null or headed.visual_root.find_child("head", true, false).find_children("*", "MeshInstance3D", true, false).is_empty(), "the sensor puck is gone")
	check(plain.visual_root.get_node("chassis").get_node_or_null("head") != null, "the puck is still there without a cosmetic head")

	# --- cheap to draw: never the close model, still the far one at range
	var plod := headed.visual_root.get_node_or_null("PartLod") as PartLod
	check(plod != null, "the enemy has a PartLod")
	if plod:
		plod.set_level(0)
		await get_tree().process_frame
		check(int(_models(hp)[0].get_meta("part_lod")) == 1, "close up the head stays on the distance model")
		plod.set_level(2)
		await get_tree().process_frame
		check(int(_models(hp)[0].get_meta("part_lod")) == 2, "far away it goes to the far model")
		plod.set_level(0)
		await get_tree().process_frame
		var body_lods := _models(headed.visual_root.get_node("chassis")).map(func(n): return int(n.get_meta("part_lod")))
		check(body_lods == [0], "the body still gets the close model (%s)" % [body_lods])

	# --- hostile lights, the faction colour, survive the swap
	var cyan := 0
	for mi in hp.find_children("*", "MeshInstance3D", true, false):
		var m := (mi as MeshInstance3D).material_override as StandardMaterial3D
		if m and m.emission_enabled and FactionMarks.is_friendly_hue(m.emission):
			cyan += 1
	check(cyan == 0, "no friendly-cyan lights on an enemy head (%d)" % cyan)

	# --- no models, no head: the old puck
	PartModels.enabled = false
	var old := _bot(arena, "lookout_dome")   # asked for, but the models are off
	await get_tree().process_frame
	check(old.visual_root.get_node_or_null("head_part") == null, "models off: no cosmetic head")
	PartModels.enabled = true

	# --- a rival keeps its real head part (and its hitbox)
	var rv := RivalRobot.new()
	rv.setup(PartDB.starter_loadout, "rival_1", false)
	rv.cosmetic_head = "lookout_dome"
	arena.add_child(rv)
	await get_tree().process_frame
	check(rv.parts.has("head") and _models(rv.visual_root.get_node("head_part")).size() == 1 and String(_models(rv.visual_root.get_node("head_part"))[0].get_meta("part_model")) == String(PartDB.starter_loadout.get("head", "")), "a rival keeps its own head part")

	PartModels.enabled = was
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)
