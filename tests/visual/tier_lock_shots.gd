extends Node
## Screenshots for tier locks and jury-rigged fitting (D4).
##   godot --path . --resolution 1600x900 res://tests/visual/tier_lock_shots.tscn -- --out=/tmp/tl --shot=garage
## --shot= garage | filter | jury | loot | field | invtab | loadout | gearhead | debrief
## A fresh pilot in the Pilot Bay (no home: tier 3+ is locked).

const GarageScript := preload("res://scripts/garage/garage.gd")
const YardScript := preload("res://scripts/yard/yard.gd")
const HubScript := preload("res://scripts/hub/hub.gd")
const GStyle := preload("res://scripts/garage/garage_style.gd")
const Tooltip := preload("res://scripts/garage/part_tooltip.gd")

var out := "/tmp/tl"
var shot := "garage"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--shot="):
			shot = a.trim_prefix("--shot=")
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _icons() -> void:
	for i in 400:
		await get_tree().process_frame
		if ItemIcons.pending() == 0 and i > 6:
			break
	await _frames(4)


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [out, name])
	print("saved ", name, " ", img.get_size())


func _stash() -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var picks := {"crucible_hammer": 3, "bunkerbuster": 4, "drift_lifter": 4}
	var uids := {}
	for id in picks:
		if PartDB.parts.has(id):
			uids[id] = GameState.add_part(Loot.make_instance(id, rng, "crate"))
			GameState.get_instance(uids[id])["condition"] = 0.92  # C123: shows "92→60%" when jury-rigged
	for id in ["scrap_rifle", "buzz_saw", "walker_legs", "brawler_hull"]:
		if PartDB.parts.has(id):
			GameState.add_part(id, 0.8)
	# One Mystic for the "too far over" case.
	for id in PartDB.parts:
		var p := PartDB.get_part(String(id))
		if int(p.get("tier", 0)) == 5 and String(p.get("slot", "")) == "weapon":
			uids["mystic"] = GameState.add_part(Loot.make_instance(String(id), rng, "crate"))
			break
	return uids


func _tip(uid: String, slot: String, pos: Vector2) -> void:
	var tip: Control = Tooltip.make_control(uid, slot)
	var pc := PanelContainer.new()
	pc.theme = GStyle.theme()
	pc.add_theme_stylebox_override("panel", pc.theme.get_stylebox("panel", "TooltipPanel"))
	pc.add_child(tip)
	pc.position = pos
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	layer.add_child(pc)


func _run() -> void:
	GameState.save_path = "user://tl_shots_save.json"
	HubState.save_path = "user://tl_shots_hub.json"
	LootVault.save_path = "user://tl_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	GameState.scrap = 260  # C123: jury-rigging costs Scrap
	var st := HomeBase.state()
	st["unlocked"] = false
	match shot:
		"garage", "filter", "jury", "loadout":
			await _garage()
		"invtab":
			await _invtab()
		"loot":
			await _loot()
		"field":
			await _field()
		"gearhead":
			await _gearhead()
		"debrief":
			await _debrief()
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	get_tree().quit(0)


func _garage() -> void:
	var uids := _stash()
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(3)
	var vw := get_viewport().get_visible_rect().size
	if shot == "garage":
		g.select_slot("weapon_l")
		g.equip_part(String(uids["bunkerbuster"]), "weapon_l")
		_tip(String(uids["crucible_hammer"]), "weapon_l", Vector2(vw.x - 780, 150))
	elif shot == "loadout":
		# C115 / TIERS-4: a saved loadout whose gun is now over-tier offers a jury-rig.
		var lp: Node = g.loadout_panel
		var before := String(GameState.equipped["weapon_l"])
		GameState.equip("weapon_l", String(uids["crucible_hammer"]), true)
		Customize.save_loadout(0, "Hammer build")
		(Customize.get_loadout(0)["jury"] as Array).clear()
		GameState.equip("weapon_l", before)
		g.refresh_all()
		lp.load_slot(0)
		await _frames(3)
	elif shot == "filter":
		g.stash_panel.set_type_filter("locked")
		_tip(String(uids["mystic"]), "", Vector2(vw.x - 1180, 150))
	else:
		g.select_slot("weapon_l")
		g.equip_part(String(uids["crucible_hammer"]), "weapon_l")
		g.equip_part(String(uids["crucible_hammer"]), "weapon_l")
		g.stash_panel.set_type_filter("weapon")
		_tip(String(uids["crucible_hammer"]), "", Vector2(vw.x - 780, 150))
	await _frames(40)
	await _save("garage-" + shot)


func _loot() -> void:
	LootVault.run_reset()
	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
	var player: PlayerRobot = yard.player
	player.cargo_capacity = 12
	player.add_cargo("scrap_rifle")
	var hud: Hud = yard.hud
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var box := LootContainer.create("crate")
	box.display_name = "Smelter Strongbox"
	box.prefill([
		{"kind": "part", "instance": Loot.make_instance("crucible_hammer", rng)},
		{"kind": "part", "instance": Loot.make_instance("bunkerbuster", rng)},
		{"kind": "part", "instance": Loot.make_instance("drift_lifter", rng)},
		{"kind": "part", "instance": Loot.make_instance("scrap_rifle", rng)},
		{"kind": "item", "id": "copper_coil", "amount": 3},
	])
	yard.add_child(box)
	box.global_position = player.global_position + Vector3(1.5, 0, 0)
	player.loot_interact.open_container(box)
	hud.open_loot(box)
	await _icons()
	var ls: LootScreen = hud.loot_screen
	for e in ls.source_entries():
		if String(e["id"]) == "bunkerbuster":
			ls.hover_side = "loot"
			ls.hover_key = String(e["key"])
			ls._refresh_details()
	await _frames(3)
	await _save("loot-locks")


## C115 / TIERS-2: the mech bay INVENTORY tab, Equip pressed once on a
## one-tier-over gun: the lock is explained and the button reads Jury-rig.
func _invtab() -> void:
	var uids := _stash()
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(3)
	var scr: InventoryScreen = g.open_inventory()
	await _icons()
	var key := String(uids["crucible_hammer"])
	scr.equip_key(key, "weapon_l")
	scr.hover_key = ""
	scr.refresh()
	await _icons()
	await _save("invtab-jury-offer")


## Mid-run Tab inventory: Wear once on a found Refined gun (the jury-rig
## offer, C115), then again (worn jury-rigged).
func _field() -> void:
	LootVault.run_reset()
	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
	var player: PlayerRobot = yard.player
	player.cargo_capacity = 12
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	player.add_cargo("bunkerbuster")
	player.add_cargo("crucible_hammer")
	var hud: Hud = yard.hud
	hud.open_inventory()
	await _icons()
	var scr := hud.inventory_screen
	var key := ""
	for e in player.cargo_entries():
		if String(e["kind"]) == "part" and String(e["id"]) == "crucible_hammer":
			key = String(e["key"])
	var err := scr.wear_key(key, "weapon_r")
	print("wear 1: ", err)
	scr.hover_key = ""
	scr.refresh()
	await _icons()
	await _save("field-jury-offer")
	err = scr.wear_key(key, "weapon_r")
	print("wear 2: ", err, " / ", FieldSwap.last_message)
	scr.refresh()
	await _icons()
	await _save("field-jury-rig")


func _gearhead() -> void:
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(10)
	var m: Node3D = hub.module("vendors")
	var br: Node3D = m.broker
	# A day whose shelf has a part the Pilot Bay can't fit.
	var day := 1
	var k := -1
	while day < 200 and k < 0:
		br.date = "2030-02-%02d" % (day % 28 + 1) if day <= 28 else "2030-%02d-%02d" % [3 + day / 28, day % 28 + 1]
		br.restock()
		for i in br.stock.size():
			if HomeBase.is_tier_locked(int(PartDB.get_part(String(br.stock[i]["id"])).get("tier", 0))):
				k = i
		day += 1
	HubState.credits = 50000
	(m.interactables["broker"] as HubInteractable).trigger()
	await _frames(90)
	br.pick_stock(k)
	await _frames(40)
	await _save("gearhead-warning")


func _debrief() -> void:
	_stash()
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(3)
	var d := {"extracted": true, "lines": [
		{"label": "Extracted", "xp": 120, "count": 0},
		{"label": "Robots destroyed", "xp": 90, "count": 3},
		{"label": "Parts salvaged", "xp": 60, "count": 4}],
		"red_mult": 1.0, "death_fraction": 1.0, "challenges": [], "total": 270,
		"xp_before": Progression.xp, "level_before": Progression.level(), "xp_after": Progression.xp + 270, "level_after": Progression.level(), "seen": false}
	var rd := RunDebrief.open_over(g, d)
	await _frames(5)
	rd.finish_now()
	await _frames(30)
	await _save("debrief-waiting")
