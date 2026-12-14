extends Node
## Playtest 2 economy LOW polish: the home lot kiosk says how short you are
## (ECON-10), banked crates name where to crack them (SELL-10), the Salvage
## Bay fence asks twice before it breaks a complete set (SELL-7) or takes a
## part from a stored build (SELL-12), the Workshop warns about stored-build
## parts too, job texts say either venue counts (SELL-8), and the Economy
## profile row leads Settings > Gameplay (ECON-6).
##
## Run headless:  godot --headless --path . res://tests/pt2_econ_polish_test.tscn
## Uses its own save files, so your real saves are untouched.

const PauseMenuScript := preload("res://scripts/ui/pause_menu.gd")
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


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	print("== Playtest 2 economy polish test ==")
	GameState.save_path = "user://pt2econ_test_game.json"
	LootVault.save_path = "user://pt2econ_test_loot.json"
	HubState.save_path = "user://pt2econ_test_hub.json"
	Customize.save_path = "user://pt2econ_test_custom.json"
	GameState.new_game()
	LootVault.new_game()
	HubState.new_game()
	HubState.profile["created"] = true
	GameState.inventory = []
	for slot in GameState.equipped:
		GameState.equipped[slot] = ""
	for i in Customize.LOADOUT_SLOTS:
		Customize.loadouts[i] = {}

	# ------------------------------------------------ ECON-10: lot kiosk
	HomeBase.ignore_level = true
	HubState.credits = 1110
	GameState.scrap = 389
	var cost := HomeBase.lot_cost()
	var why := HomeBase.unlock_block_reason()
	var have := HomeBase.have_text(cost)
	check(have.begins_with("You have 1,110 / ") and have.contains(" Cr"), "have/need text: %s" % have)
	if int(cost.get("scrap", 0)) > 0:
		check(have.contains("389 / %d Scrap" % int(cost["scrap"])) or have.contains("389 / %s Scrap" % HomeBase.cost_text({"scrap": int(cost["scrap"])}).trim_suffix(" Scrap")), "have/need lists Scrap too")
	check(why.contains("You have 1,110"), "the block reason says how short you are: %s" % why)
	HomeBase.ignore_level = false

	# ------------------------------------------ SELL-10: banked crate hint
	LootVault.run_reset()
	LootVault.run_add_crate(1)
	var rep := LootVault.bank_run(true)
	check(rep.contains("Crack crates at") and rep.contains("Pilot Bay crate counter"), "banked crates say where to crack them: %s" % rep)
	LootVault.run_reset()
	LootVault.run_items["gold_contacts"] = 1
	rep = LootVault.bank_run(true)
	check(not rep.contains("Crack crates"), "no crack hint when no crate came home")

	# ------------------------------------------------ SELL-8: job texts
	var f := FileAccess.open("res://data/jobs.json", FileAccess.READ)
	var jobs_txt := f.get_as_text()
	check(jobs_txt.contains("Sell 3 parts (Gearhead's or the fence)"), "sell-parts job names both venues")
	check(jobs_txt.contains("Sell 10 valuables (Gearhead's or the fence)") and not jobs_txt.contains("\"Fence 10 valuables\""), "valuables job names both venues")

	# --------------------------------- SELL-12 / SELL-7: fence asks twice
	var stored := GameState.add_part("brawler_hull", 1.0)
	Customize.loadouts[1] = {"name": "spare bot", "equipped": {"chassis": stored}}
	check(VendorLogic.sale_warning({"kind": "part", "id": "brawler_hull", "uid": stored, "n": 1}).contains("bay 2"), "VendorLogic.sale_warning flags the stored-build part")
	var bay := SalvageBay.new()
	add_child(bay)
	await frames(2)
	bay.refresh()
	var b := _find_button(bay.stash_box, "Fence  +")
	check(b != null and b.tooltip_text.contains("bay 2"), "the stored-build part's Fence button warns in its tooltip")
	if b:
		b.pressed.emit()
	await frames(2)
	check(not GameState.get_instance(stored).is_empty(), "first click on a stored-build part doesn't fence it")
	check(bay.status_label.text.begins_with("Careful:") and bay.status_label.text.contains("bay 2"), "status says why: %s" % bay.status_label.text)
	b = _find_button(bay.stash_box, "Sure? Fence")
	check(b != null, "the armed button reads 'Sure? Fence'")
	if b:
		b.pressed.emit()
	await frames(2)
	check(GameState.get_instance(stored).is_empty(), "second click fences it")

	var plain := GameState.add_part("brawler_hull", 1.0)
	bay.refresh()
	await frames(1)
	b = _find_button(bay.stash_box, "Fence  +")
	if b:
		b.pressed.emit()
	await frames(2)
	check(GameState.get_instance(plain).is_empty(), "a plain spare still fences in one click")

	var cinema: Array = Loot.section("collection_sets")["cinema"]["items"]
	for id in cinema:
		LootVault.add_item(String(id))
	check(bool(LootVault.set_progress("cinema")["complete"]), "cinema set complete")
	bay.refresh()
	await frames(1)
	b = _find_button(bay.collection_box, "Fence 1")
	check(b != null and b.tooltip_text.contains("collector's bonus"), "a set piece's Fence button warns about the bonus")
	if b:
		b.pressed.emit()
	await frames(2)
	check(bool(LootVault.set_progress("cinema")["complete"]), "first click doesn't break the set")
	b = _find_button(bay.collection_box, "Sure? Fence 1")
	if b:
		b.pressed.emit()
	await frames(2)
	check(not bool(LootVault.set_progress("cinema")["complete"]), "second click fences the piece")
	bay.queue_free()

	# --------------------------------------- SELL-12: Workshop break-down
	var kept := GameState.add_part("brawler_hull", 1.0)
	Customize.loadouts[0] = {"name": "main", "equipped": {"chassis": kept}}
	var wp: Control = WorkshopPanel.new()
	add_child(wp)
	await frames(2)
	var msgs: Array = []
	wp.action_done.connect(func(m: String, _ok: bool) -> void: msgs.append(m))
	check(wp.breakdown_part(kept) == "confirm", "break-down asks for a second click")
	check(not msgs.is_empty() and String(msgs[-1]).contains("bay 1"), "the Workshop confirm names the stored build: %s" % (msgs[-1] if not msgs.is_empty() else ""))
	wp.queue_free()

	# --------------------------------- ECON-6: profile row leads Gameplay
	var pm: CanvasLayer = PauseMenuScript.new()
	var first := ""
	var sc: Control = pm._tab_gameplay()
	for c in sc.get_child(0).get_children():
		if c is Label:
			first = (c as Label).text
			break
	sc.free()
	check(first.to_lower().contains("economy profile"), "Settings > Gameplay starts with the Economy profile section (%s)" % first)
	pm.free()

	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _find_button(n: Node, prefix: String) -> Button:
	for c in n.get_children():
		if c is Button and (c as Button).text.begins_with(prefix):
			return c
		var b := _find_button(c, prefix)
		if b:
			return b
	return null
