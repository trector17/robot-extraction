extends Node
## C123 (playtest 2 TIERS-5/7/8): jury-rigging has a cost and is visible.
## - Each fresh jury-rig fit costs Scrap (data/home/home_base.json jury_rig);
##   short on Scrap = refused, nothing changes. Re-fits already paid for
##   (field settle) are free.
## - Jury-rigged parts take wear_mult x the normal end-of-run wear.
## - The stash tooltip shows "IF FITTED JURY-RIGGED" with penalised numbers
##   and the cost; condition reads "95→60%" on cards, slots and tooltips.
##
## Run headless:  godot --headless --path . res://tests/jury_cost_test.tscn

const Tooltip := preload("res://scripts/garage/part_tooltip.gd")
const Style := preload("res://scripts/garage/garage_style.gd")
const PartCard := preload("res://scripts/garage/part_card.gd")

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


func _weapon_of_tier(t: int) -> String:
	var ids: Array = PartDB.parts.keys()
	ids.sort()
	for id in ids:
		var p := PartDB.get_part(String(id))
		if String(p.get("slot", "")) == "weapon" and int(p.get("tier", 0)) == t and not bool(p.get("companion_only", false)):
			return String(id)
	return ""


func _run() -> void:
	print("== Jury-rig cost test (C123) ==")
	GameState.save_path = "user://jury_cost_test_save.json"
	HubState.save_path = "user://jury_cost_test_hub.json"
	LootVault.save_path = "user://jury_cost_test_loot.json"
	Customize.save_path = "user://jury_cost_test_custom.json"
	GameState.new_game()
	var ignore0 := HomeBase.ignore_level
	HomeBase.ignore_level = true
	var st := HomeBase.state()
	st["unlocked"] = false
	(st["stations"] as Dictionary)["assembly"] = 0

	var cost := HomeBase.jury_cost(3)
	var n := int(cost.get("scrap", 0))
	check(n > 0, "tier 3 jury-rig has a Scrap cost from data (%d)" % n)
	check(HomeBase.jury_wear_mult() > 1.0, "jury-rigged parts wear faster (x%.1f)" % HomeBase.jury_wear_mult())
	check(HomeBase.jury_cost_text(3).contains("Scrap") and HomeBase.jury_cost_text(3).contains("faster"), "cost text: %s" % HomeBase.jury_cost_text(3))

	var t3 := _weapon_of_tier(3)
	var inst := GameState.make_instance(t3, 0.95)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	inst["affixes"] = Loot.roll_affixes(t3, rng, 1)
	var u3 := GameState.add_part(inst)
	var before := String(GameState.equipped["weapon_l"])

	# Tooltip before fitting: jury-rigged preview with penalised numbers.
	GameState.scrap = n - 1
	var tip := Tooltip.build_text(u3, "weapon_l")
	check(tip.contains("IF FITTED JURY-RIGGED TO LEFT ARM"), "stash tooltip header says IF FITTED JURY-RIGGED")
	check(tip.contains("works as 60% if jury-rigged"), "stash tooltip shows the condition the part would run at")
	check(tip.contains("(off: jury-rigged)"), "stash tooltip strikes the affixes it would lose")
	check(tip.contains("Jury-rig: %d Scrap per fit" % n), "stash tooltip shows the jury-rig cost")
	check(tip.contains("you have %d Scrap" % (n - 1)), "stash tooltip warns when you are short on Scrap")

	# Short on Scrap: refused, nothing changes.
	var err := GameState.equip("weapon_l", u3, true)
	check(err.contains("Scrap") and not GameState.is_equipped(u3) and GameState.scrap == n - 1, "short on Scrap: refused, nothing paid (%s)" % err)
	check(not bool(GameState.get_instance(u3).get("jury", false)), "short on Scrap: no jury flag left behind")

	# Paid fit.
	GameState.scrap = n + 10
	check(GameState.equip("weapon_l", u3, true) == "" and GameState.is_jury_rigged(u3), "with Scrap it fits jury-rigged")
	check(GameState.scrap == 10, "the jury-rig cost was paid (%d left)" % GameState.scrap)
	# Re-fit while already jury-rigged (moved to the other arm / settle): free.
	check(GameState.equip("weapon_r", u3, true, false) == "" and GameState.scrap == 10, "re-fitting a paid jury-rig with pay=false is free")

	# Effective condition shown everywhere.
	var ji := GameState.get_instance(u3)
	var cd := Style.cond_display(t3, ji)
	check(String(cd["text"]) == "95→60%" and is_equal_approx(float(cd["value"]), HomeBase.JURY_CONDITION_CAP), "condition reads 95→60%% (%s)" % cd["text"])
	var card: PanelContainer = PartCard.new(u3, "", false)
	add_child(card)
	check(_has_label(card, "95→60%"), "stash card shows 95→60%")
	card.queue_free()
	var tip2 := Tooltip.build_text(u3, "")
	check(tip2.contains("works as 60% (jury-rigged)") and tip2.contains("wears 2x faster"), "fitted tooltip shows effective condition and the wear penalty")

	# Extra wear at the end of a run.
	var other := String(GameState.equipped["legs"])
	var c_other := float(GameState.get_instance(other)["condition"])
	var c_jury := float(ji["condition"])
	GameState.apply_wear(GameState.WEAR_EXTRACTED)
	var lost_other := c_other - float(GameState.get_instance(other)["condition"])
	var lost_jury := c_jury - float(ji["condition"])
	check(lost_other > 0.0 and is_equal_approx(lost_jury, lost_other * HomeBase.jury_wear_mult()), "jury-rigged part wore %.3f vs %.3f normal" % [lost_jury, lost_other])

	# Fresh jury-rig after taking it off costs again.
	GameState.equip("weapon_r", "")
	GameState.scrap = n
	check(GameState.equip("weapon_l", u3, true) == "" and GameState.scrap == 0, "a fresh jury-rig after removal costs again")
	GameState.equip("weapon_l", before)

	# Stale flag: a part jury-rigged in the field, bagged and extracted
	# unequipped must not skip the charge (or the funds check) on its next fit.
	var found := GameState.make_instance(t3, 0.9)
	found["jury"] = true
	var uf := GameState.add_part(found)
	check(not bool(GameState.get_instance(uf).get("jury", false)), "a part entering the stash drops its field jury flag")
	GameState.get_instance(uf)["jury"] = true  # stale flag as an older save could hold it
	GameState.scrap = n - 1
	err = GameState.equip("weapon_l", uf, true)
	check(err.contains("Scrap") and not GameState.is_equipped(uf) and GameState.scrap == n - 1, "stale jury flag: short on Scrap is still refused (%s)" % err)
	GameState.scrap = n
	check(GameState.equip("weapon_l", uf, true) == "" and GameState.is_jury_rigged(uf) and GameState.scrap == 0, "stale jury flag: a fresh fit still costs Scrap")
	GameState.equip("weapon_l", before)

	HomeBase.ignore_level = ignore0
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path, Customize.save_path]:
		if FileAccess.file_exists(p):
			SafeSave.remove_all(p)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _has_label(n: Node, text: String) -> bool:
	if n is Label and (n as Label).text == text:
		return true
	for c in n.get_children():
		if _has_label(c, text):
			return true
	return false
