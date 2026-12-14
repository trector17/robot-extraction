extends Node
## C77 (H21): refining to Refined or higher rolls an affix (or upgrades the
## weakest), the Workshop Affixes tab rerolls one affix for Scrap + Credits
## (rising per reroll), and heads / AI chips have their own "mod" affixes.
##
## Run headless:  godot --headless --path . res://tests/c77_affix_test.tscn

const WorkshopPanel := preload("res://scripts/garage/workshop_panel.gd")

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


## First non-junk part id of `tier` in `slot` ("" = any upgradable slot).
func _part(tier: int, slot: String = "") -> String:
	var ids: Array = PartDB.parts.keys()
	ids.sort()
	for id in ids:
		var p: Dictionary = PartDB.parts[id]
		if int(p.get("tier", 0)) != tier or bool(p.get("junk", false)) or bool(p.get("companion_only", false)):
			continue
		var s := String(p.get("slot", ""))
		if (slot == "" and s != "chip") or s == slot:
			return String(id)
	return ""


func _run() -> void:
	print("== C77 affixes: refine rolls, reroll, head/chip affixes ==")
	GameState.save_path = "user://c77_test_save.json"
	HubState.save_path = "user://c77_test_hub.json"
	LootVault.save_path = "user://c77_test_loot.json"
	HubState.new_game()
	LootVault.new_game()
	GameState.new_game()
	Workshop.rng().seed = 77
	_test_pool()
	_test_refine()
	_test_reroll()
	await _test_panel()
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_pool() -> void:
	print("-- head and chip affixes")
	var head := _part(3, "head")
	var chip := _part(3, "chip")
	check(head != "" and chip != "", "found a Refined head (%s) and chip (%s)" % [head, chip])
	var hp := Loot.affix_pool(head)
	check("keen_eyed" in hp and "steady" in hp and "plated" in hp, "heads can roll Keen-eyed, Steady and Plated: %s" % [hp])
	var cp := Loot.affix_pool(chip)
	check("tuned" in cp and "insulated" in cp and "bulwark" in cp, "chips can roll Tuned, Insulated and Bulwark: %s" % [cp])
	check(not ("keen_eyed" in Loot.affix_pool(_part(3, "weapon"))), "weapons don't roll head affixes")
	var p := Loot.apply_affixes(PartDB.get_part(head), [{"id": "keen_eyed", "value": 20.0}])
	var base_scan := float((PartDB.get_part(head).get("mods", {}) as Dictionary).get("scanner_pct", 0))
	check(is_equal_approx(float(p["mods"]["scanner_pct"]), base_scan + 20.0), "Keen-eyed +20 adds to the head's scanner mod")
	check(is_equal_approx(float((PartDB.get_part(head).get("mods", {}) as Dictionary).get("scanner_pct", 0)), base_scan), "base part data is not mutated")
	check(Loot.describe_affix({"id": "keen_eyed", "value": 20.0}) == "Keen-eyed +20% scanner range", "mod affix reads well: %s" % Loot.describe_affix({"id": "keen_eyed", "value": 20.0}))
	var st0 := BuildStats.compute({"head": head}, {"head": {"id": head, "condition": 1.0, "affixes": []}})
	var st1 := BuildStats.compute({"head": head}, {"head": {"id": head, "condition": 1.0, "affixes": [{"id": "keen_eyed", "value": 20.0}]}})
	check(float(st1["scanner_mult"]) > float(st0["scanner_mult"]), "the affix raises the build's scanner range (%.2f -> %.2f)" % [st0["scanner_mult"], st1["scanner_mult"]])
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var three := Loot.roll_affixes(head, rng, 3)
	var ids := {}
	for af in three:
		ids[af["id"]] = true
	check(three.size() == 3 and ids.size() == 3, "rolling 3 on a head gives 3 different affixes")
	check(is_equal_approx(Loot.affix_quality({"id": "lightened", "value": -0.20}), 1.0) and is_equal_approx(Loot.affix_quality({"id": "lightened", "value": -0.08}), 0.0), "quality: -20% weight is best, -8% worst")


func _test_refine() -> void:
	print("-- refining rolls affixes")
	GameState.new_game()
	GameState.scrap = 99999
	HubState.credits = 99999
	var std := GameState.add_part(_part(2))
	check((GameState.get_instance(std)["affixes"] as Array).is_empty(), "a fresh Standard part has no affix")
	check(Workshop.refine(std) == "", "refine Standard -> Refined")
	var a1: Array = GameState.get_instance(std)["affixes"]
	check(a1.size() == 1, "now Refined it has 1 affix: %s" % [a1])
	check(Workshop.last_affix_note.begins_with("New affix:"), "the refine reports the new affix: %s" % Workshop.last_affix_note)
	check(Workshop.refine(std) == "", "refine Refined -> Legendary")
	check((GameState.get_instance(std)["affixes"] as Array).size() == 2, "Legendary-effective part has 2 affixes")
	var scrap_part := GameState.add_part(_part(1))
	Workshop.refine(scrap_part)
	check((GameState.get_instance(scrap_part)["affixes"] as Array).is_empty(), "Scrap -> Standard adds no affix")
	# Already has its count: the weakest affix is upgraded instead.
	var ref := GameState.add_part(_part(3, "weapon"))
	var inst := GameState.get_instance(ref)
	inst["affixes"] = [{"id": "cooled", "value": -0.25}, {"id": "rapid", "value": 0.08}, {"id": "hard_hitting", "value": 0.15}]
	check(Workshop.refine(ref) == "", "refine a Refined weapon that already has 3 affixes")
	var after: Array = GameState.get_instance(ref)["affixes"]
	check(after.size() == 3, "count stays 3")
	check(String(after[1]["id"]) == "rapid" and float(after[1]["value"]) >= 0.08 + 0.05 - 0.001, "the weakest (Rapid +8%%) was upgraded to the top half: %s" % [after[1]])
	check(Workshop.last_affix_note.begins_with("Affix upgraded"), "note says upgraded: %s" % Workshop.last_affix_note)


func _test_reroll() -> void:
	print("-- affix reroll")
	GameState.new_game()
	var w := GameState.add_part(_part(3, "weapon"))
	var inst := GameState.get_instance(w)
	inst["affixes"] = [{"id": "cooled", "value": -0.12}, {"id": "rapid", "value": 0.10}]
	var c := Workshop.reroll_cost(w)
	var cr := Workshop.reroll_credits(w)
	check(c > 0 and cr > 0, "reroll costs Scrap and Credits (%s)" % Workshop.cost_text(c, cr))
	GameState.scrap = c
	HubState.credits = cr - 1
	var err := Workshop.reroll_affix(w, 0)
	check(err.contains("short") and GameState.scrap == c and HubState.credits == cr - 1, "short pilot is refused and pays nothing: %s" % err)
	GameState.scrap = 5000
	HubState.credits = 5000
	err = Workshop.reroll_affix(w, 0)
	check(err == "", "reroll succeeds")
	check(GameState.scrap == 5000 - c and HubState.credits == 5000 - cr, "paid %s" % Workshop.cost_text(c, cr))
	var afx: Array = GameState.get_instance(w)["affixes"]
	check(afx.size() == 2 and String(afx[1]["id"]) == "rapid" and is_equal_approx(float(afx[1]["value"]), 0.10), "the other affix stays locked in")
	check(String(afx[0]["id"]) != "rapid" and Loot.affix_fits(String(afx[0]["id"]), PartDB.get_part(_part(3, "weapon"))), "the new affix fits and doesn't duplicate: %s" % [afx[0]])
	check(int(GameState.get_instance(w)["rerolls"]) == 1, "reroll count stored on the copy")
	check(Workshop.reroll_cost(w) > c and Workshop.reroll_credits(w) == int(round(cr * 1.5)), "next reroll costs more (%s)" % Workshop.cost_text(Workshop.reroll_cost(w), Workshop.reroll_credits(w)))
	var chip := GameState.add_part(_part(3, "chip"))
	GameState.get_instance(chip)["affixes"] = [{"id": "tuned", "value": 3.0}]
	check(Workshop.can_reroll(chip) and Workshop.reroll_affix(chip, 0) == "", "AI chips can be rerolled")
	var plain := GameState.add_part(_part(2))
	check(not Workshop.can_reroll(plain) and Workshop.reroll_affix(plain, 0) != "", "a part with no affixes can't be rerolled")


func _test_panel() -> void:
	print("-- Affixes tab")
	GameState.new_game()
	var w := GameState.add_part(_part(3, "weapon"))
	GameState.get_instance(w)["affixes"] = [{"id": "cooled", "value": -0.12}]
	GameState.scrap = 5000
	HubState.credits = 5000
	var ws: TabContainer = WorkshopPanel.new()
	ws.size = Vector2(900, 600)
	add_child(ws)
	var msgs: Array = []
	ws.connect("action_done", func(m: String, ok: bool) -> void: msgs.append([m, ok]))
	ws.call("show_tab", "affixes")
	await _frames(2)
	var btn: Button = null
	for n in ws.find_children("Reroll0", "Button", true, false):
		btn = n
	check(btn != null and btn.text.contains("Cr"), "Reroll button shows Scrap + Cr: %s" % (btn.text if btn else "none"))
	if btn:
		btn.emit_signal("pressed")
	check(msgs.size() == 1 and bool(msgs[0][1]) and String(msgs[0][0]).begins_with("Rerolled"), "pressing it rerolls: %s" % (msgs[0][0] if msgs.size() > 0 else "none"))
	check(int(GameState.get_instance(w).get("rerolls", 0)) == 1, "the copy was rerolled")
	ws.call("show_tab", "refine")
	await _frames(2)
	var std := GameState.add_part(_part(2))
	ws.call("refresh")
	await _frames(1)
	var found := false
	for l in ws.find_children("*", "Label", true, false):
		if (l as Label).text.contains("rolls a new affix"):
			found = true
	check(found, "refine row says it will roll a new affix (%s)" % std)
	ws.queue_free()
