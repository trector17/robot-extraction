extends Node
## C76 (H20): recurring Credit sinks. Repair, refine and fuse cost Credits
## on top of Scrap, scaled by tier from data/workshop.json; the workshop
## buttons show the price; a pilot short on either gets a clear refusal and
## pays nothing. Scrap-tier repairs and the free field patch stay Credit-free.
##
## Run headless:  godot --headless --path . res://tests/c76_credit_sinks_test.tscn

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


## First upgradable (not chip, not junk) part id of `tier`.
func _part_of_tier(tier: int) -> String:
	var ids: Array = PartDB.parts.keys()
	ids.sort()
	for id in ids:
		var p: Dictionary = PartDB.parts[id]
		if int(p.get("tier", 0)) == tier and String(p.get("slot", "")) != "chip" and not bool(p.get("junk", false)):
			return String(id)
	return ""


func _run() -> void:
	print("== C76 Credit sinks: repair / refine / fuse ==")
	GameState.save_path = "user://c76_test_save.json"
	HubState.save_path = "user://c76_test_hub.json"
	LootVault.save_path = "user://c76_test_loot.json"
	HubState.new_game()
	LootVault.new_game()
	GameState.new_game()
	_test_costs()
	_test_actions()
	_test_field_patch()
	await _test_panel()
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _test_costs() -> void:
	print("-- costs scale with tier and come from data")
	var cr_tab: Dictionary = Workshop.data().get("credits", {})
	check(cr_tab.has("repair_full") and cr_tab.has("refine_to") and cr_tab.has("fuse"), "data/workshop.json has repair/refine/fuse Credit tables")
	var s_id := _part_of_tier(1)
	var r_id := _part_of_tier(3)
	check(s_id != "" and r_id != "", "found a Scrap-tier (%s) and a Refined-tier (%s) part" % [s_id, r_id])
	var s_uid := GameState.add_part(s_id)
	var r_uid := GameState.add_part(r_id)
	GameState.get_instance(s_uid)["condition"] = 0.5
	GameState.get_instance(r_uid)["condition"] = 0.5
	check(Workshop.repair_credits(s_uid) == 0 and Workshop.repair_cost(s_uid) > 0, "Scrap-tier repairs cost Scrap only")
	var want := int(ceil(0.5 * int((cr_tab["repair_full"] as Dictionary)["Refined"])))
	check(Workshop.repair_credits(r_uid) == want, "half-worn Refined repair costs half its full price (%d Cr, want %d)" % [Workshop.repair_credits(r_uid), want])
	check(Workshop.refine_credits(r_uid) == int((cr_tab["refine_to"] as Dictionary)["Legendary"]), "refining Refined -> Legendary is priced by Legendary")
	check(Workshop.refine_credits(r_uid) > Workshop.refine_credits(s_uid), "refine Credits rise with tier")
	check(Workshop.fuse_credits(r_uid) > Workshop.fuse_credits(s_uid) and Workshop.fuse_credits(s_uid) > 0, "fuse Credits rise with tier")
	GameState.get_instance(r_uid)["stars"] = 1
	check(Workshop.fuse_credits(r_uid) == 2 * int((cr_tab["fuse"] as Dictionary)["Refined"]), "fuse Credits scale with stars like Scrap")
	GameState.get_instance(r_uid)["stars"] = 0
	check(Workshop.cost_text(40, 0) == "40 Scrap" and Workshop.cost_text(40, 25) == "40 Scrap + 25 Cr", "cost text: %s / %s" % [Workshop.cost_text(40, 0), Workshop.cost_text(40, 25)])
	GameState.remove_part(s_uid)
	GameState.remove_part(r_uid)


func _test_actions() -> void:
	print("-- actions pay Credits, or refuse clearly when short")
	var r_id := _part_of_tier(3)
	var uid := GameState.add_part(r_id)
	var inst := GameState.get_instance(uid)
	inst["condition"] = 0.2
	GameState.scrap = 5000
	HubState.credits = 0
	var sc := Workshop.repair_cost(uid)
	var cr := Workshop.repair_credits(uid)
	var err := Workshop.repair(uid)
	check(err != "" and err.contains("short %d Cr" % cr) and err.contains("Scrap + %d Cr" % cr), "broke pilot is refused with what's short: %s" % err)
	check(GameState.scrap == 5000 and float(inst["condition"]) < 0.3, "a refused repair takes nothing")
	HubState.credits = 1000
	err = Workshop.repair(uid)
	check(err == "" and GameState.scrap == 5000 - sc and HubState.credits == 1000 - cr and float(inst["condition"]) == 1.0, "repair pays %d Scrap + %d Cr" % [sc, cr])
	check(HubState.ledger_total("credits", "workshop_repair") == -cr, "repair Credits are in the hub ledger")
	# Refine: short on Scrap only.
	var rc := Workshop.refine_cost(uid)
	var rcr := Workshop.refine_credits(uid)
	GameState.scrap = rc - 1
	HubState.credits = 5000
	err = Workshop.refine(uid)
	check(err.contains("short 1 Scrap") and not err.contains("Cr."), "short on Scrap only names Scrap: %s" % err)
	GameState.scrap = 5000
	HubState.credits = rcr - 10
	err = Workshop.refine(uid)
	check(err.contains("short 10 Cr") and int(inst["refine"]) == 0, "short on Credits: refused, still +0: %s" % err)
	HubState.credits = 5000
	err = Workshop.refine(uid)
	check(err == "" and int(inst["refine"]) == 1 and HubState.credits == 5000 - rcr and GameState.scrap == 5000 - rc, "refine pays %d Scrap + %d Cr" % [rc, rcr])
	# Fuse three copies.
	var a := GameState.add_part(r_id)
	GameState.add_part(r_id)
	GameState.add_part(r_id)
	var fc := Workshop.fuse_cost(a)
	var fcr := Workshop.fuse_credits(a)
	HubState.credits = fcr - 1
	err = Workshop.fuse(a)
	check(err.contains("fuse") and err.contains("short 1 Cr") and int(GameState.get_instance(a)["stars"]) == 0, "fuse refused when 1 Cr short: %s" % err)
	HubState.credits = 5000
	GameState.scrap = 5000
	err = Workshop.fuse(a)
	check(err == "" and int(GameState.get_instance(a)["stars"]) == 1 and HubState.credits == 5000 - fcr and GameState.scrap == 5000 - fc, "fuse pays %d Scrap + %d Cr" % [fc, fcr])


func _test_field_patch() -> void:
	print("-- the free field patch still saves a pilot short on Credits")
	GameState.new_game()
	var r_id := _part_of_tier(2)  # Standard: fits the starter frame
	var uid := GameState.add_part(r_id)
	var slot := ""
	for s in PartDB.SLOT_TYPES:
		if String(PartDB.SLOT_TYPES[s]) == String(PartDB.get_part(r_id)["slot"]):
			slot = String(s)
			break
	check(GameState.equip(slot, uid) == "", "fitted a Standard %s" % r_id)
	for inst in GameState.equipped_instances().values():
		inst["condition"] = 0.1
	GameState.scrap = 99999
	HubState.credits = 0
	check(Workshop.equipped_repair_credits() > 0, "fitted Standard part needs Credits to repair")
	check(Workshop.field_patch_block() == "", "plenty of Scrap but no Credits: field patch is offered")
	check(Workshop.field_patch() == "" and HubState.credits == 0, "field patch is free")
	HubState.credits = 99999
	for inst in GameState.equipped_instances().values():
		inst["condition"] = 0.1
	check(Workshop.field_patch_block() != "", "a pilot who can pay both repairs normally")
	var cr0 := HubState.credits
	var spent := Workshop.repair_all_equipped()
	check(spent > 0 and Workshop.last_repair_all_credits > 0 and HubState.credits == cr0 - Workshop.last_repair_all_credits, "repair all reports its Credits (%d Scrap + %d Cr)" % [spent, Workshop.last_repair_all_credits])


func _test_panel() -> void:
	print("-- workshop buttons show the price; a short press explains")
	GameState.new_game()
	var uid := GameState.add_part(_part_of_tier(3))
	GameState.get_instance(uid)["condition"] = 0.6
	GameState.scrap = 5000
	HubState.credits = 3
	var ws: TabContainer = WorkshopPanel.new()
	ws.size = Vector2(900, 600)
	add_child(ws)
	var msgs: Array = []
	ws.connect("action_done", func(m: String, ok: bool) -> void: msgs.append([m, ok]))
	ws.call("show_tab", "repair")
	await _frames(2)
	var btn := _find_button(ws, "Repair  ·")
	var want := Workshop.cost_text(Workshop.repair_cost(uid), Workshop.repair_credits(uid))
	check(btn != null and btn.text.ends_with(want), "repair button shows its price: %s" % (btn.text if btn else "none"))
	check(btn != null and not btn.disabled and btn.tooltip_text.contains("short"), "short pilot: button still pressable, tooltip says what's short")
	check(btn != null and btn.icon != null, "button carries the Credits icon")
	if btn:
		btn.emit_signal("pressed")
	check(msgs.size() == 1 and not bool(msgs[0][1]) and String(msgs[0][0]).contains("short"), "pressing it refuses with a clear message: %s" % (msgs[0][0] if msgs.size() > 0 else "none"))
	ws.call("show_tab", "refine")
	await _frames(2)
	var rb := _find_button(ws, "Refine  ·")
	check(rb != null and rb.text.contains("Cr"), "refine button shows Scrap + Cr: %s" % (rb.text if rb else "none"))
	ws.queue_free()


func _find_button(root: Node, prefix: String) -> Button:
	for n in root.find_children("*", "Button", true, false):
		if (n as Button).text.begins_with(prefix):
			return n
	return null
