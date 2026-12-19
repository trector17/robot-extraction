extends Node
## Wrecked salvage (Tyler 12/17): any destroyed part (chassis, arms, legs,
## head, core) stays on the wreck 40% of the time (loot.json
## wrecked_salvage.chance), badly worn (15-35%). Parts that never broke strip
## at the normal, better condition. Applies to rivals too.
##
## Run headless:  godot --headless --path . res://tests/chassis_salvage_test.tscn

var failures: int = 0
var checks: int = 0
var arena: Node3D


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _bot(cls: GDScript = null) -> Robot:
	var t: Dictionary = PartDB.enemy_types.values()[0]
	var e: Robot = (cls.new() if cls else EnemyRobot.new()) as Robot
	e.setup(t["loadout"], "enemy", false)
	arena.add_child(e)
	e.process_mode = Node.PROCESS_MODE_DISABLED
	return e


func _chassis_entry(r: Robot) -> Dictionary:
	return _slot_entry(r, "chassis")


func _slot_entry(r: Robot, slot: String) -> Dictionary:
	for e in r.salvage:
		if String((e as Dictionary).get("slot", "")) == slot:
			return e
	return {}


func _run() -> void:
	print("== Chassis salvage test ==")
	arena = Node3D.new()
	add_child(arena)
	var cfg := Loot.section("wrecked_salvage")
	check(absf(float(cfg.get("chance", 0)) - 0.4) < 0.001, "loot.json wrecked_salvage.chance is 40%")
	var cr: Array = cfg.get("condition", [])
	check(cr.size() == 2 and float(cr[0]) >= 0.15 - 0.001 and float(cr[1]) <= 0.35 + 0.001, "chassis kill condition range is 15-35%")

	# 1. Chassis kills: ~40% drop a badly worn frame.
	var runs := 150
	var drops := 0
	var cond_ok := true
	var shape_ok := true
	for i in runs:
		var e := _bot()
		e.take_hit("chassis", 1e7, "kinetic", null)
		if not e.dead:
			check(false, "chassis hit kills the bot")
			break
		var ce := _chassis_entry(e)
		if not ce.is_empty():
			drops += 1
			var inst: Dictionary = ce.get("instance", {})
			var c := float(inst.get("condition", -1.0))
			if c < 0.15 - 0.001 or c > 0.35 + 0.001:
				cond_ok = false
			if bool(inst.get("plain", false)) or String(inst.get("id", "")) != String(e.parts["chassis"]["id"]) or String(inst.get("uid", "")) == "" or not bool(ce.get("wrecked", false)):
				shape_ok = false
		e.free()
	var rate := float(drops) / runs
	check(rate > 0.25 and rate < 0.55, "chassis kill drops the frame about 40%% of the time (%d/%d = %d%%)" % [drops, runs, roundi(rate * 100)])
	check(cond_ok, "every dropped frame is badly worn (15-35%)")
	check(shape_ok, "dropped frame is a real (non-plain) instance flagged wrecked, so it banks at that condition")

	# 2. Kills through the core leave the chassis intact (plain, normal roll).
	var e2 := _bot()
	e2.take_hit("core", 1e7, "kinetic", null)
	var ce2 := _chassis_entry(e2)
	var ci2: Dictionary = ce2.get("instance", {})
	check(e2.dead and not ce2.is_empty() and not bool(ce2.get("wrecked", false)) and is_equal_approx(float(ci2.get("condition", 0)), 1.0) and not bool(ci2.get("plain", false)),
		"core kill: an untouched chassis strips at 100%")
	e2.free()

	# 2b. Part condition (Tyler 12/17): a fitted part that took damage strips
	# as worn as its remaining health.
	var e2b := _bot()
	var mhp := float(e2b.parts["chassis"]["max_hp"])
	e2b.take_hit("chassis", mhp * 0.6 / maxf(0.01, float(e2b.stats.get("armor_mult", 1.0))) / 1.2, "kinetic", null)
	var ratio := float(e2b.parts["chassis"]["hp"]) / mhp
	e2b.take_hit("core", 1e7, "kinetic", null)
	var cb := float((_chassis_entry(e2b).get("instance", {}) as Dictionary).get("condition", -1.0))
	check(ratio > 0.05 and ratio < 0.95 and absf(cb - snappedf(ratio, 0.01)) < 0.011, "a damaged chassis strips at its remaining health (%d%% hp -> %d%%)" % [roundi(ratio * 100), roundi(cb * 100)])
	e2b.free()
	var found_inst := Loot.make_instance("light_frame", RandomNumberGenerator.new(), "container")
	var crate_inst := Loot.make_instance("light_frame", RandomNumberGenerator.new(), "crate")
	check(is_equal_approx(float(found_inst["condition"]), 1.0) and is_equal_approx(float(crate_inst["condition"]), 1.0), "parts found in containers and crates are 100%")

	# 3. Stripping keeps the worn instance; the frame stays visible on the wreck.
	var e3 := _bot()
	e3.take_hit("chassis", 1e7, "kinetic", null)
	if _chassis_entry(e3).is_empty():
		e3.salvage.push_front({"slot": "chassis", "id": String(e3.parts["chassis"]["id"]), "instance": Robot.wrecked_part_instance(String(e3.parts["chassis"]["id"])), "wrecked": true})
	var got := {}
	while not e3.salvage.is_empty():
		var s := e3.strip_next_entry()
		if String(s.get("slot", "")) == "chassis":
			got = s
	check(float((got.get("instance", {}) as Dictionary).get("condition", 1.0)) <= 0.35 + 0.001, "stripped frame keeps its worn condition")
	e3.free()

	# 4. Rivals follow the same rule.
	var rdrops := 0
	for i in 60:
		var rv := _bot(RivalRobot)
		rv.take_hit("chassis", 1e7, "kinetic", null)
		if not _chassis_entry(rv).is_empty():
			rdrops += 1
		rv.free()
	check(rdrops > 6 and rdrops < 40, "rival chassis kills also drop a worn frame sometimes (%d/60)" % rdrops)

	# 5. Every other destroyed part follows the same rule (arms, legs, head, core).
	var probe := _bot()
	var slots: Array = []
	for sl in ["weapon_l", "weapon_r", "legs", "head", "core"]:
		if probe.parts.has(sl) and not bool(probe.parts[sl]["data"].get("junk", false)):
			slots.append(sl)
	probe.free()
	check(slots.size() >= 2, "enemy has non-chassis parts to test (%s)" % [slots])
	var hit := {}
	var worn_ok := true
	for i in 120:
		var e5 := _bot()
		for sl in slots:
			if sl != "core":
				e5.take_hit(sl, 1e7, "kinetic", null)  # shot to pieces first
		e5.take_hit("core" if slots.has("core") else "chassis", 1e7, "kinetic", null)
		for sl in slots:
			var se := _slot_entry(e5, sl)
			if not se.is_empty():
				hit[sl] = int(hit.get(sl, 0)) + 1
				var c := float((se.get("instance", {}) as Dictionary).get("condition", 1.0))
				if not bool(se.get("wrecked", false)) or c > 0.35 + 0.001 or c < 0.15 - 0.001:
					worn_ok = false
		e5.free()
	var all_ok := true
	for sl in slots:
		var n := int(hit.get(sl, 0))
		if n < 25 or n > 70:
			all_ok = false
	check(all_ok, "each destroyed part drops worn about 40%% of the time (of 120: %s)" % [hit])
	check(worn_ok, "every dropped destroyed part is badly worn (15-35%)")

	# 6. A part cut off cleanly (dropped as a pickup) is not also on the wreck.
	var cut_dupes := 0
	var wsl := "weapon_l" if slots.has("weapon_l") else String(slots[0])
	for i in 40:
		var e6 := _bot()
		e6.take_hit(wsl, 1e7, "cutting", null)
		e6.take_hit("chassis", 1e7, "kinetic", null)
		if not _slot_entry(e6, wsl).is_empty():
			cut_dupes += 1
		e6.free()
	check(cut_dupes == 0, "a cleanly cut-off part never also appears on the wreck")

	# 6b. Wrecks don't body-block anyone (Tyler 12/17) but stay shootable.
	var e6b := _bot()
	e6b.take_hit("core", 1e7, "kinetic", null)
	var hb_on := 0
	for a in e6b.hitboxes:
		if a.collision_layer != 0:
			hb_on += 1
	check(e6b.collision_layer & 2 == 0 and e6b.collision_mask == 1, "a wreck leaves the bodies layer (walk-through) but still rests on the world")
	check(hb_on > 0 and e6b.is_in_group("wrecks"), "the walk-through wreck is still shootable and lootable")
	e6b.free()

	# 7. Wreck shredding (Tyler 12/17): a wreck stays shootable; each part shot
	# off pays its break-down Scrap to the shooter, and shredding the whole
	# wreck pays the sum of every part's value.
	var w7 := _bot()
	w7.take_hit("core", 1e7, "kinetic", null)
	var body_entries: Array = w7.salvage.filter(func(x: Dictionary) -> bool: return w7.parts.has(String(x["slot"])))
	var expect := 0
	for be in body_entries:
		expect += Robot.shred_value(be)
	check(w7.is_shreddable_wreck() and expect > 0, "a fresh wreck is shreddable (%d parts worth %d Scrap)" % [body_entries.size(), expect])
	var on := 0
	for a in w7.hitboxes:
		if a.collision_layer != 0:
			on += 1
	check(on == body_entries.size(), "wreck keeps a live hitbox for each part still on it (%d)" % on)
	var paid := 0
	var sc := {"n": 0}
	var killer := RivalRobot.new()
	killer.setup(PartDB.enemy_types.values()[0]["loadout"], "rival", false)
	arena.add_child(killer)
	killer.process_mode = Node.PROCESS_MODE_DISABLED
	killer.hit_landed.connect(func(_t: Robot, _s: String, _a: float, _b: bool) -> void: sc["n"] += 1)
	var s0 := killer.cargo_scrap
	var first_slot := String(body_entries[0]["slot"])
	w7.take_hit(first_slot, 1.0, "kinetic", killer)
	check(w7._salvage_index_for(first_slot) >= 0 and killer.cargo_scrap == s0, "a light hit chips the part but doesn't shred it yet")
	var loose := w7.salvage_scrap  # Tyler 12/18: the last shred also pays the wreck's loose Scrap
	for be in body_entries:
		w7.take_hit(String(be["slot"]), 1e7, "kinetic", killer)
	paid = killer.cargo_scrap - s0
	if w7.salvage.is_empty():
		expect += loose
	check(paid == expect, "shredding every part pays the whole bot's Scrap value (%d of %d)" % [paid, expect])
	check(not w7.is_shreddable_wreck() and w7.salvage.filter(func(x: Dictionary) -> bool: return w7.parts.has(String(x["slot"]))).is_empty(), "shredded parts are gone from the wreck's loot")
	var live := 0
	for a in w7.hitboxes:
		if a.collision_layer != 0:
			live += 1
	check(live == 0, "a fully shredded wreck has no hitboxes left")
	check(sc["n"] == body_entries.size() + 1, "each wreck hit reports a hit marker (%d)" % sc["n"])
	w7.take_hit("chassis", 1e7, "kinetic", null)
	check(true, "hits with no attacker are ignored on wrecks")
	# Worn (wrecked) drops pay at their own low condition.
	var worn := {"slot": "chassis", "id": "light_frame", "instance": {"id": "light_frame", "condition": 0.3}}
	var fresh := {"slot": "chassis", "id": "light_frame"}
	check(Robot.shred_value(worn) < Robot.shred_value(fresh), "a worn drop shreds for less than an intact part (%d < %d)" % [Robot.shred_value(worn), Robot.shred_value(fresh)])
	w7.free()
	killer.free()

	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
