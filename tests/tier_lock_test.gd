extends Node
## Tier locks and jury-rigged fitting (improvements D4 / C9 / C11):
## the assembly tier gate holds in GameState.equip even with playtest's
## home_any_level, lock labels read "Needs Assembly Mk II (Lv12)", one tier
## over can be fitted jury-rigged (affixes off, condition capped), the
## "Can't fit" stash filter, the debrief count and Gearhead's warning.
##
## Run headless:  godot --headless --path . res://tests/tier_lock_test.tscn

const GarageScript := preload("res://scripts/garage/garage.gd")
const Logic := preload("res://scripts/garage/garage_logic.gd")
const Tooltip := preload("res://scripts/garage/part_tooltip.gd")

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


func _weapon_of_tier(t: int) -> String:
	var ids: Array = PartDB.parts.keys()
	ids.sort()
	for id in ids:
		var p := PartDB.get_part(String(id))
		if String(p.get("slot", "")) == "weapon" and int(p.get("tier", 0)) == t and not bool(p.get("companion_only", false)):
			return String(id)
	return ""


func _set_home(unlocked: bool, assembly: int) -> void:
	var st := HomeBase.state()
	st["unlocked"] = unlocked
	(st["stations"] as Dictionary)["assembly"] = assembly


func _run() -> void:
	print("== Tier lock test ==")
	GameState.save_path = "user://tier_lock_test_save.json"
	HubState.save_path = "user://tier_lock_test_hub.json"
	LootVault.save_path = "user://tier_lock_test_loot.json"
	GameState.new_game()
	LootVault.new_game()
	GameState.deploying_junk = false
	var ignore0 := HomeBase.ignore_level
	HomeBase.ignore_level = true  # what playtest mode's home_any_level sets
	_set_home(false, 0)

	_test_labels()
	_test_equip_gate()
	_test_filter_and_counts()
	await _test_garage_clicks()
	_test_field_swap_settle()
	_test_assembly_upgrade()

	HomeBase.ignore_level = ignore0
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_labels() -> void:
	check(HomeBase.max_part_tier() == HomeBase.bay_max_tier(), "no home: Pilot Bay frame sets the max tier")
	check(HomeBase.tier_lock_label(2) == "", "tier 2 fits the Pilot Bay: no lock")
	check(HomeBase.tier_lock_label(3) == "Needs Assembly Mk I (Lv5)", "tier 3 label: %s" % HomeBase.tier_lock_label(3))
	check(HomeBase.tier_lock_label(4) == "Needs Assembly Mk II (Lv12)", "tier 4 label: %s" % HomeBase.tier_lock_label(4))
	check(HomeBase.tier_lock_badge(5) == "Mk III", "tier 5 badge says Mk III")
	check(HomeBase.tier_block_reason(3).begins_with("Needs Assembly Mk I (Lv5)") and HomeBase.tier_block_reason(3).contains("home lot"), "no home: reason says to buy a lot")
	check(HomeBase.can_jury_rig(3) and not HomeBase.can_jury_rig(4) and not HomeBase.can_jury_rig(2), "only one tier over can be jury-rigged")


func _test_equip_gate() -> void:
	var t3 := _weapon_of_tier(3)
	var t4 := _weapon_of_tier(4)
	check(t3 != "" and t4 != "", "found tier 3 and tier 4 weapons (%s, %s)" % [t3, t4])
	var inst := GameState.make_instance(t3, 0.95)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	inst["affixes"] = Loot.roll_affixes(t3, rng, 2)
	var u3 := GameState.add_part(inst)
	var u4 := GameState.add_part(t4)
	var before := String(GameState.equipped["weapon_l"])
	var err := GameState.equip("weapon_l", u3)
	check(err.begins_with("Needs Assembly Mk I"), "playtest (home_any_level) still can't fit tier 3 in the bay: %s" % err)
	check(String(GameState.equipped["weapon_l"]) == before, "the old part stays fitted")
	check(GameState.equip("weapon_l", u4, true).begins_with("Too far over"), "tier 4 can't be jury-rigged with the Pilot Bay frame")
	check(GameState.equip("weapon_l", u3, true) == "", "tier 3 fits jury-rigged")
	check(GameState.is_jury_rigged(u3), "it is marked jury-rigged")
	var p := BuildStats.effective_part(t3, GameState.get_instance(u3))
	var clean := GameState.get_instance(u3).duplicate(true)
	clean.erase("jury")
	clean["affixes"] = []
	clean["condition"] = HomeBase.JURY_CONDITION_CAP
	var ref := BuildStats.effective_part(t3, clean)
	check(bool(p.get("jury", false)) and is_equal_approx(float(p["condition"]), HomeBase.JURY_CONDITION_CAP), "jury-rigged condition counts as 60%")
	var jr := _with_jury(ref)
	var same := p.size() == jr.size()
	for k in p:
		if str(p[k]) != str(jr.get(k)):
			same = false
	check(same, "jury-rigged affixes are off (stats match an affix-free copy at 60%)")
	check(not (GameState.get_instance(u3)["affixes"] as Array).is_empty(), "the affixes are kept on the part for later")
	var tip := Tooltip.build_text(u3, "")
	check(tip.contains("JURY-RIGGED"), "tooltip says JURY-RIGGED")
	check(GameState.equip("weapon_l", before) == "", "refit the old gun")
	check(not bool(GameState.get_instance(u3).get("jury", false)), "taking it off clears the jury-rig flag")
	var tip2 := Tooltip.build_text(u3, "weapon_l")
	check(tip2.contains("Needs Assembly Mk I (Lv5)") and not tip2.contains("Click to fit"), "stash tooltip shows the lock instead of 'Click to fit'")
	check(Tooltip.build_text(u4, "weapon_l").contains("Too far over"), "tier 4 tooltip says it is too far over to jury-rig")


func _with_jury(d: Dictionary) -> Dictionary:
	var c := d.duplicate(true)
	c["jury"] = true
	return c


func _test_filter_and_counts() -> void:
	var locked := Logic.stash("locked", "tier")
	var all_locked := true
	for inst in locked:
		if not HomeBase.is_tier_locked(int(PartDB.get_part(String(inst["id"])).get("tier", 0))) or GameState.is_equipped(String(inst["uid"])):
			all_locked = false
	check(locked.size() >= 2 and all_locked, "'Can't fit' filter shows only unfitted over-tier parts (%d)" % locked.size())
	var lines := RunDebrief.waiting_lines()
	check(lines.size() >= 2 and String(lines[0]).contains("waiting on Assembly Mk I (Lv5)"), "debrief count: %s" % ", ".join(lines))


func _test_garage_clicks() -> void:
	var garage: Node = GarageScript.new()
	add_child(garage)
	await _frames(3)
	var u3 := ""
	for inst in Logic.stash("locked", "tier"):
		if int(PartDB.get_part(String(inst["id"])).get("tier", 0)) == 3 and String(PartDB.get_part(String(inst["id"])).get("slot", "")) == "weapon":
			u3 = String(inst["uid"])
	var ew: String = garage.equip_part(u3, "legs")
	check(ew.contains("doesn't fit") and not String(garage.message_label.text).contains("jury-rig"), "wrong-slot drop shows the real error, no jury-rig offer: %s" % ew)
	var e1: String = garage.equip_part(u3, "weapon_r")
	check(e1 != "" and not GameState.is_equipped(u3), "first click on a locked part explains, doesn't fit")
	check(String(garage.message_label.text).contains("Click it again to jury-rig"), "message offers the jury-rig: %s" % garage.message_label.text)
	var e2: String = garage.equip_part(u3, "weapon_r")
	check(e2 == "" and GameState.is_jury_rigged(u3) and String(GameState.equipped["weapon_r"]) == u3, "second click fits it jury-rigged")
	garage.queue_free()
	await _frames(2)


## A jury-rigged left-arm weapon swapped to the right arm mid-run must come
## home fitted (FieldSwap.settle re-equips with the jury authorisation).
func _test_field_swap_settle() -> void:
	GameState.swap_arms()  # jury-rigged gun (from _test_garage_clicks) to the left arm
	var j := String(GameState.equipped["weapon_l"])
	var l := String(GameState.equipped["weapon_r"])
	check(GameState.is_jury_rigged(j) and l != "", "setup: jury-rigged gun on the left, normal gun on the right")
	var p := PlayerRobot.new()
	for slot in GameState.equipped:
		var u := String(GameState.equipped[slot])
		if u != "":
			p.part_instances[slot] = GameState.get_instance(u).duplicate(true)
	# Mid-run the arms were swapped: the jury-rigged gun is now on the right.
	p.part_instances["weapon_r"] = GameState.get_instance(j).duplicate(true)
	p.part_instances["weapon_l"] = GameState.get_instance(l).duplicate(true)
	FieldSwap.settle(p, true)
	check(String(GameState.equipped["weapon_r"]) == j and String(GameState.equipped["weapon_l"]) == l, "extract after an arm swap: both guns come home fitted (L %s, R %s)" % [GameState.equipped["weapon_l"], GameState.equipped["weapon_r"]])
	check(GameState.is_jury_rigged(j), "the swapped part is still jury-rigged")
	p.free()


func _test_assembly_upgrade() -> void:
	_set_home(true, 2)
	check(HomeBase.max_part_tier() == 4, "home Assembly Mk II fits tier 4")
	var u3 := String(GameState.equipped["weapon_r"])
	var inst := GameState.get_instance(u3)
	check(int(PartDB.get_part(String(inst.get("id", ""))).get("tier", 0)) == 3, "the jury-rigged tier 3 gun is on the right arm")
	check(not BuildStats.is_jury(String(inst["id"]), inst), "after the upgrade the part works fully (no jury penalty)")
	check(not GameState.is_jury_rigged(u3) or not HomeBase.is_tier_locked(3), "lock lifted")
	check(Logic.stash("locked", "tier").all(func(i: Dictionary) -> bool: return int(PartDB.get_part(String(i["id"])).get("tier", 0)) == 5), "'Can't fit' now only holds tier 5")
	_set_home(false, 0)
