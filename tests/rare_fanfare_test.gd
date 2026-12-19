extends Node
## C104 rare-drop fanfare: Legendary / Mystic finds get a light pillar in
## the tier colour, a burst, a sound sting and a banner; lesser finds get
## nothing; Mystic looks different from Legendary; Reduce flashing holds it
## steady; searching a container fires it; wreck bags don't fire twice.
## Run headless:  godot --headless --path . res://tests/rare_fanfare_test.tscn

var checks := 0
var failed := 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failed += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _part_of_tier(t: int) -> String:
	for id in PartDB.parts:
		if Loot.part_tier(String(id)) == t and not PartDB.is_boss_only(String(id)):
			return String(id)
	return ""


func _item_of_tier(t: int) -> String:
	for iid in Loot.section("items"):
		if int(Loot.item_info(String(iid)).get("tier", 1)) == t:
			return String(iid)
	return ""


func _part_drop(t: int) -> Dictionary:
	var id := _part_of_tier(t)
	return {"kind": "part", "instance": {"uid": "t%d" % t, "id": id, "condition": 1.0, "affixes": []}}


func _reset_cooldown() -> void:
	RareFanfare._last_ms = -100000
	RareFanfare._last_tier = -1


func _banner() -> Node:
	return get_tree().current_scene.get_node_or_null("RareFanfareBanner")


func _run() -> void:
	A11y.reduce_flashing = false
	_test_tiers()
	await _test_legendary()
	await _test_mystic()
	await _test_cooldown()
	await _test_reduce_flashing()
	await _test_container()
	_test_sting()
	_test_hooks_compile()
	A11y.reduce_flashing = false
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)


func _test_tiers() -> void:
	print("-- drop tiers")
	check(RareFanfare.min_tier() == 5, "default threshold is Legendary (data/loot.json fanfare.min_tier)")
	check(_part_of_tier(5) != "" and _part_of_tier(6) != "", "found Legendary and Mystic parts")
	check(RareFanfare.drop_tier(_part_drop(5)) == 5, "part drop uses its part tier")
	var iid := _item_of_tier(6)
	if iid != "":
		check(RareFanfare.drop_tier({"kind": "item", "id": iid}) == 6, "valuable uses its item tier")
	check(RareFanfare.drop_tier({"kind": "crate", "tier": 5}) == 6, "Null crate (crate tier 5) counts as Mystic 6")
	check(RareFanfare.drop_tier({"kind": "scrap", "amount": 30}) == -1, "scrap never counts")
	var b := RareFanfare.best_drop([{"kind": "scrap", "amount": 5}, _part_drop(2), _part_drop(5), _part_drop(3)])
	check(int(b["tier"]) == 5, "best_drop picks the Legendary out of a mixed haul")


func _test_legendary() -> void:
	print("-- legendary fanfare")
	_reset_cooldown()
	var spot := Node3D.new()
	add_child(spot)
	spot.position = Vector3(3, 0, 2)
	var before := RareFanfare.shown
	var none := RareFanfare.celebrate([_part_drop(2), _part_drop(3), {"kind": "scrap", "amount": 9}], spot)
	check(none == null and RareFanfare.shown == before, "Standard / Refined finds play no fanfare")
	var f := RareFanfare.celebrate([_part_drop(3), _part_drop(5)], spot)
	check(f != null and RareFanfare.shown == before + 1, "a Legendary find plays the fanfare")
	check(f.global_position.is_equal_approx(Vector3(3, 0, 2)), "pillar stands where the loot was revealed")
	check(int(RareFanfare.last["tier"]) == 5, "last fanfare records the tier")
	check(String(RareFanfare.last["title"]) == PartDB.part_name(_part_of_tier(5)), "title names the find (%s)" % RareFanfare.last["title"])
	await _frames(3)
	check(f._beam_mat.albedo_color.is_equal_approx(Color(Loot.tier_color(5), f._beam_mat.albedo_color.a)), "beam is in the Legendary tier colour")
	check(f._rings.size() == 1 and f._motes.is_empty(), "Legendary: one shock ring, no motes")
	var bn := _banner()
	check(bn != null, "banner shown on screen")
	if bn:
		var head := bn.find_child("Head", true, false) as Label
		var sub := bn.find_child("Sub", true, false) as Label
		check(head != null and head.text == "LEGENDARY FIND", "banner reads LEGENDARY FIND (%s)" % (head.text if head else "-"))
		check(sub != null and sub.text.begins_with(A11y.pips(5)), "banner carries the tier pips")
	f.life = 0.05
	await _frames(6)
	check(not is_instance_valid(f), "pillar frees itself when its time is up")
	spot.queue_free()
	# Regression: the burst spawned in _ready() must sit at the loot, not at
	# the parent's origin (position used to be set after add_child).
	_reset_cooldown()
	var room := Node3D.new()
	add_child(room)
	room.position = Vector3(10, 0, 0)
	var spot2 := Node3D.new()
	room.add_child(spot2)
	spot2.position = Vector3(3, 0, 2)
	var g := RareFanfare.celebrate([_part_drop(5)], spot2)
	check(g != null and g.global_position.is_equal_approx(Vector3(13, 0, 2)), "pillar stands at the loot under an offset parent")
	var burst_ok := true
	var bursts := 0
	for c in room.get_children():
		if c == g or c == spot2 or not (c is Node3D):
			continue
		bursts += 1
		if absf((c as Node3D).global_position.x - 13.0) > 0.01 or absf((c as Node3D).global_position.z - 2.0) > 0.01:
			burst_ok = false
	check(bursts > 0 and burst_ok, "flash and puffs spawn at the loot, not the parent origin (%d bursts)" % bursts)
	room.queue_free()


func _test_mystic() -> void:
	print("-- mystic fanfare")
	_reset_cooldown()
	var f := RareFanfare.play(self, Vector3.ZERO, 6, "Null Shard")
	await _frames(2)
	check(f != null and f.is_mystic(), "tier 6 plays the Mystic version")
	check(f._rings.size() == 2 and f._motes.size() == 2, "Mystic: two shock rings and spiralling motes")
	var bn := _banner()
	var head := bn.find_child("Head", true, false) as Label if bn else null
	check(head != null and head.text.contains("MYSTIC FIND") and head.text.contains("◆"), "banner reads ◆ MYSTIC FIND ◆")
	check(_banner() != null and get_tree().current_scene.get_children().filter(func(n: Node) -> bool: return n.name.begins_with("RareFanfareBanner")).size() == 1, "only one banner at a time")
	f.queue_free()


func _test_cooldown() -> void:
	print("-- cooldown")
	_reset_cooldown()
	var a := RareFanfare.play(self, Vector3.ZERO, 5, "A")
	var b := RareFanfare.play(self, Vector3.ZERO, 5, "B")
	check(a != null and b == null, "a second Legendary right away is folded into the first")
	var c := RareFanfare.play(self, Vector3.ZERO, 6, "C")
	check(c != null, "a Mystic right after a Legendary still gets its fanfare")
	for n in [a, c]:
		if n:
			n.queue_free()
	await _frames(1)


func _test_reduce_flashing() -> void:
	print("-- reduce flashing")
	_reset_cooldown()
	A11y.reduce_flashing = true
	var f := RareFanfare.play(self, Vector3.ZERO, 5, "Steady")
	check(f.steady and bool(RareFanfare.last["steady"]), "Reduce flashing marks the fanfare steady")
	await _frames(3)
	check(f._light.light_energy <= 3.0 * A11y.REDUCED_FLASH + 0.001, "base light dimmed to the reduced flash scale")
	var a1 := f._beam_mat.albedo_color.a
	f._t = 1.0
	await _frames(1)
	var a2 := f._beam_mat.albedo_color.a
	f._t = 1.2
	await _frames(1)
	var a3 := f._beam_mat.albedo_color.a
	check(is_equal_approx(snappedf(a2, 0.01), snappedf(a3, 0.01)), "beam holds steady (no pulse) with Reduce flashing (%.3f vs %.3f)" % [a2, a3])
	check(a1 >= 0.0, "beam alpha valid")
	f.queue_free()
	A11y.reduce_flashing = false


func _test_container() -> void:
	print("-- container search")
	_reset_cooldown()
	var c := LootContainer.create("box", "", "", 99)
	c.prefill([_part_drop(6)])
	add_child(c)
	var before := RareFanfare.shown
	c.complete_search()
	check(RareFanfare.shown == before + 1 and int(RareFanfare.last["tier"]) == 6, "searching a container with a Mystic part plays the fanfare")
	c.complete_search()
	check(RareFanfare.shown == before + 1, "taking leftovers later does not replay it")
	_reset_cooldown()
	var bag := LootContainer.create("bag", "", "", 7)
	bag.prefill([_part_drop(5)])
	bag.set_meta(RareFanfare.DONE_META, true)
	add_child(bag)
	bag.complete_search()
	check(RareFanfare.shown == before + 1, "a wreck bag that already had its fanfare stays quiet")
	for n in get_children():
		if n is RareFanfare:
			n.queue_free()
	await _frames(1)


func _test_sting() -> void:
	print("-- sound sting")
	Sfx.ensure_buffers()
	var s: AudioStreamWAV = Sfx.buffers.get("rare_sting")
	check(s != null and s.data.size() > Sfx.MIX_RATE * 2, "rare_sting buffer exists and rings out (~1.3 s)")


func _test_hooks_compile() -> void:
	print("-- reveal hooks")
	for path in ["res://scripts/home/bay/bay_counter.gd", "res://scripts/home/stations/workbench.gd",
			"res://scripts/loot/dig_site.gd", "res://scripts/loot/wreck_pockets.gd"]:
		var sc: GDScript = load(path)
		check(sc != null and sc.can_instantiate() and sc.source_code.contains("RareFanfare."), "%s compiles and calls the fanfare" % path.get_file())
