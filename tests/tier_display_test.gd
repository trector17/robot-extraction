extends Node
## Playtest 12-18 "matching tiers": the same refined / fused part copy must
## show the same rarity tier, pips and colour on every screen. The Mech Bay
## BUILD slots, the INVENTORY equipped list, the stash grid tiles, the hover
## tooltip and the Salvage/loot colour all read Loot.effective_tier (catalog
## tier + refines). Before the fix the inventory equipped list painted the
## catalog tier, so a Standard Brawler Jaw +2 read green there and orange
## (Legendary) in BUILD.
##
## Run headless:  godot --headless --path . res://tests/tier_display_test.tscn

const GarageScript := preload("res://scripts/garage/garage.gd")
const Style := preload("res://scripts/garage/garage_style.gd")
const PartTooltip := preload("res://scripts/garage/part_tooltip.gd")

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


## Lowest-tier non-junk part of a slot type that the starting frame can fit.
func _part_of(ptype: String, tier: int) -> String:
	for id in PartDB.parts:
		var p: Dictionary = PartDB.parts[id]
		if String(p.get("slot", "")) == ptype and int(p.get("tier", 0)) == tier and not PartDB.is_junk(String(id)):
			return String(id)
	return ""


func _label_with(root: Node, needle: String) -> Label:
	for c in root.find_children("*", "Label", true, false):
		if (c as Label).text.contains(needle):
			return c
	return null


func _run() -> void:
	print("== Tier display test ==")
	GameState.save_path = "user://tier_display_test_save.json"
	HubState.save_path = "user://tier_display_test_hub.json"
	LootVault.save_path = "user://tier_display_test_loot.json"
	HubState.new_game()
	GameState.new_game()
	LootVault.new_game()

	# A Standard head refined +2 and fused one star: it counts as Legendary.
	var head_id := _part_of("head", 2)
	check(head_id != "", "found a Standard head (%s)" % head_id)
	var head_uid := GameState.add_part(head_id, 0.94)
	var head_inst := GameState.get_instance(head_uid)
	head_inst["refine"] = 2
	head_inst["stars"] = 1
	var err := GameState.equip("head", head_uid, false, false)
	check(err == "", "refined head equips (%s)" % err)
	var want := Loot.effective_tier(head_inst)
	check(want == mini(2 + 2, PartDB.TIER_NAMES.size() - 1), "effective tier is catalog + refine (%d)" % want)
	check(want != Loot.part_tier(head_id), "refined copy's tier differs from its catalog tier")

	# A stash copy refined +1.
	var arm_id := _part_of("weapon", 1)
	if arm_id == "":
		arm_id = _part_of("weapon", 2)
	var arm_uid := GameState.add_part(arm_id, 1.0)
	var arm_inst := GameState.get_instance(arm_uid)
	arm_inst["refine"] = 1
	arm_inst["stars"] = 2
	var arm_want := Loot.effective_tier(arm_inst)

	# Shared helpers agree with each other.
	check(Style.part_tier(head_id, head_inst) == want, "Style.part_tier == Loot.effective_tier")
	check(InvItems.tier_of({"kind": "part", "id": head_id, "ref": head_inst}) == want, "InvItems.tier_of == Loot.effective_tier")
	check(Loot.instance_color(head_inst) == Loot.tier_color(want), "Loot.instance_color uses the effective tier")
	check(Loot.drop_color({"kind": "part", "instance": head_inst}) == Loot.tier_color(want), "loot drop colour uses the effective tier")
	check(Loot.describe_instance(head_inst).contains("[%s]" % Loot.tier_name(want)), "describe_instance names the effective tier")

	var garage: Node = GarageScript.new()
	add_child(garage)
	await _frames(4)
	var want_col := Style.tier_color(want)
	var want_pips := A11y.pips(want)

	# BUILD tab slot row.
	var row: Control = garage.slot_rows["head"]
	var build_l: Label = row.get("_name_l")
	check(build_l.text == "%s %s" % [want_pips, PartDB.part_name(head_id)], "BUILD row shows %d pips (got '%s')" % [A11y.pip_count(want), build_l.text])
	var build_col: Color = build_l.get_theme_color("font_color")
	check(build_col == want_col, "BUILD row colour is the effective tier")

	# Tooltip.
	var tip := PartTooltip.build_text(head_uid, "")
	check(tip.contains(Style.hex(want_col)) and tip.contains(PartDB.TIER_NAMES[want]), "tooltip names and colours the effective tier")

	# INVENTORY equipped list.
	var scr: InventoryScreen = garage.open_inventory()
	await _frames(3)
	check(scr != null, "INVENTORY opens")
	var inv_l := _label_with(scr._slot_rows["head"], PartDB.part_name(head_id))
	check(inv_l != null, "INVENTORY equipped row names the head")
	if inv_l:
		var inv_col: Color = inv_l.get_theme_color("font_color")
		check(inv_col == build_col, "INVENTORY equipped colour matches BUILD (%s vs %s)" % [Style.hex(inv_col), Style.hex(build_col)])
		check(inv_l.text.begins_with(want_pips + " "), "INVENTORY equipped row shows the same pips as BUILD (got '%s')" % inv_l.text)

	# Stash grid tile for the refined arm.
	var tile: Dictionary = {}
	for e in scr._entries:
		if String(e.get("kind", "")) == "part" and e.get("ref") is Dictionary and String((e["ref"] as Dictionary).get("uid", "")) == arm_uid:
			tile = e
	check(not tile.is_empty(), "refined stash copy has a grid tile")
	if not tile.is_empty():
		check(InvItems.tier_of(tile) == arm_want, "stash tile tier is the effective tier (%d)" % arm_want)
		check(Style.tier_color(InvItems.tier_of(tile)) == Style.tier_color(Style.part_tier(arm_id, arm_inst)), "stash tile colour matches the BUILD helper")

	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
