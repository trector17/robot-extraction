extends Node
## C82 (H26): fabricate attachments in the Workshop (data/attachments.json
## "fabricate") and buy a rotating few at the Quartermaster
## (data/hub/vendors.json "quartermaster_mods"). Rules, costs, research
## gates, the daily rotation, and the Workshop panel's Mods view.
##
## Run headless:  godot --headless --path . res://tests/mod_fab_test.tscn
## Uses separate save files, so your real save is untouched.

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


func _run() -> void:
	print("== Mod fabrication test ==")
	GameState.save_path = "user://mod_fab_test_save.json"
	LootVault.save_path = "user://mod_fab_test_loot.json"
	HubState.set("save_path", "user://mod_fab_test_hub.json")
	HubState.new_game()
	GameState.new_game()
	LootVault.new_game()
	_recipes()
	_fabricate()
	_quartermaster()
	await _panel()
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _recipes() -> void:
	var rec := Workshop.mod_recipes()
	check(rec.size() >= 10, "a good spread of mods can be fabricated (%d)" % rec.size())
	var ok := true
	for id in rec:
		var a := Attachments.info(id)
		if bool(a.get("vault_only", false)) or id == "spade_edge" or Attachments.tier(id) > 2:
			ok = false
		if Workshop.mod_fab_scrap(id) <= 0:
			ok = false
		var req := Workshop.mod_research(id)
		if req != "" and not PartDB.research.has(req):
			ok = false
	check(ok, "recipes are tier 1-2, skip vault and vendor exclusives, cost Scrap and name real research")
	check(rec.has("flash_baffle") and Workshop.mod_research("flash_baffle") == "", "tier 1 mods need no research")
	check(Workshop.mod_research("steady_gyro") == "lens_grinding", "tier 2 optics need Lens Grinding")
	check(Workshop.mod_fab_credits("steady_gyro") > 0 and Workshop.mod_fab_credits("flash_baffle") == 0, "tier 2 mods also cost Credits, tier 1 is Scrap only")
	# A fabricated mod should cost more Scrap than breaking it down pays back.
	var loop := true
	for id in rec:
		if Workshop.mod_fab_scrap(id) <= Attachments.scrap_value(id):
			loop = false
	check(loop, "fabricate then break down never makes Scrap")


func _fabricate() -> void:
	GameState.scrap = 1000
	HubState.credits = 1000
	var n0 := Workshop.mods_owned("ranging_lens")
	var err := Workshop.fabricate_mod("ranging_lens")
	check(err == "" and Workshop.mods_owned("ranging_lens") == n0 + 1, "fabricating a tier 1 mod puts it in the stash (%s)" % err)
	check(GameState.scrap == 1000 - Workshop.mod_fab_scrap("ranging_lens") and HubState.credits == 1000, "tier 1 charges Scrap only")
	GameState.research_done.erase("lens_grinding")
	err = Workshop.fabricate_mod("steady_gyro")
	check(err.contains("Lens Grinding") and Workshop.mods_owned("steady_gyro") == 0, "a tier 2 mod is locked until its research is done")
	GameState.research_done.append("lens_grinding")
	var s0 := GameState.scrap
	err = Workshop.fabricate_mod("steady_gyro")
	check(err == "" and Workshop.mods_owned("steady_gyro") == 1, "after research the tier 2 mod builds (%s)" % err)
	check(GameState.scrap == s0 - Workshop.mod_fab_scrap("steady_gyro") and HubState.credits == 1000 - Workshop.mod_fab_credits("steady_gyro"), "tier 2 charges Scrap and Credits")
	check(Workshop.fabricate_mod("hunter_optic") != "" and Workshop.fabricate_mod("spade_edge") != "" and Workshop.fabricate_mod("titan_plating") != "", "no recipe for high tier, vendor or vault mods")
	GameState.scrap = 3
	var before := Workshop.mods_owned("flash_baffle")
	err = Workshop.fabricate_mod("flash_baffle")
	check(err.contains("short") and Workshop.mods_owned("flash_baffle") == before and GameState.scrap == 3, "short on Scrap: nothing built, nothing charged (%s)" % err)
	# A mounted copy still counts as owned.
	var uid := ""
	for a in GameState.attachments:
		if String(a["id"]) == "ranging_lens":
			uid = String(a["uid"])
	var gun := ""
	for inst in GameState.inventory:
		if Attachments.sockets_for(String(inst["id"])).has("optic"):
			gun = String(inst["uid"])
			break
	if gun != "" and uid != "":
		var owned := Workshop.mods_owned("ranging_lens")
		var e := GameState.attach_mod(gun, "optic", uid)
		check(e == "" and Workshop.mods_owned("ranging_lens") == owned, "a fabricated mod mounts, and mounted copies still count as owned")


func _quartermaster() -> void:
	var d1 := "2031-03-01"
	var a := Quartermaster.mod_lines(d1)
	var cfg: Dictionary = VendorLogic.data().get("quartermaster_mods", {})
	check(a.size() == int(cfg.get("slots", 3)), "the mod shelf holds %d mods" % a.size())
	var ids: Array = a.map(func(e: Dictionary) -> String: return String(e["id"]))
	var uniq := {}
	var clean := true
	for id in ids:
		uniq[id] = true
		if bool(Attachments.info(id).get("vault_only", false)) or id == "spade_edge" or not Attachments.exists(id):
			clean = false
	check(uniq.size() == ids.size() and clean, "shelf mods are distinct, real, and never vault or fixed-line mods %s" % [ids])
	check(Quartermaster.mod_lines(d1).map(func(e: Dictionary) -> String: return String(e["id"])) == ids, "the same date shows the same shelf")
	var changed := false
	for k in 10:
		var other: Array = Quartermaster.mod_lines("2031-03-%02d" % (k + 2)).map(func(e: Dictionary) -> String: return String(e["id"]))
		if other != ids:
			changed = true
	check(changed, "the shelf rotates day to day")
	check(Quartermaster.shelf(d1).size() == Quartermaster.stock().size() + a.size(), "the shelf is the fixed lines plus the mods")
	var id := String(ids[0])
	HubState.credits = 5000
	var n0 := Workshop.mods_owned(id)
	var price := int(Quartermaster.entry(id, d1)["price"])
	var r := Quartermaster.buy(id, d1)
	check(bool(r["ok"]) and Workshop.mods_owned(id) == n0 + 1 and HubState.credits == 5000 - price, "buying a shelf mod charges Credits and stashes it (%s)" % r["msg"])
	check(not bool(Quartermaster.buy(id, d1)["ok"]), "shelf mods respect the daily limit")
	# A mod that isn't on today's shelf can't be bought today.
	var off := ""
	for x in Attachments.all_ids():
		if not ids.has(x) and not bool(Attachments.info(String(x)).get("vault_only", false)) and String(x) != "spade_edge":
			off = String(x)
			break
	check(off != "" and not bool(Quartermaster.buy(off, d1)["ok"]), "mods not on today's shelf aren't for sale")
	check(bool(Quartermaster.buy("spade_edge", d1)["ok"]), "the fixed Spade Edge line still sells")


func _panel() -> void:
	GameState.scrap = 500
	HubState.credits = 500
	var p: TabContainer = WorkshopPanel.new()
	p.size = Vector2(900, 600)
	add_child(p)
	p.call("show_tab", "fabricate")
	p.call("show_fab_mode", "mods")
	await get_tree().process_frame
	await get_tree().process_frame
	var labels: Array[String] = []
	for l in p.find_children("*", "Label", true, false):
		labels.append((l as Label).text)
	check(labels.has("Flash Baffle") and labels.has("Steady Gyro"), "the Fabricate tab's Mods view lists mod recipes")
	var msg := [""]
	p.connect("action_done", func(m: String, _ok: bool) -> void: msg[0] = m)
	var n0 := Workshop.mods_owned("flash_baffle")
	var err := String(p.call("fabricate_mod", "flash_baffle"))
	check(err == "" and Workshop.mods_owned("flash_baffle") == n0 + 1 and String(msg[0]).contains("Flash Baffle"), "the panel's Fabricate button builds the mod (%s)" % msg[0])
	p.queue_free()
