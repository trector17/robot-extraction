extends Node
## Screenshots of the trader screen (Tyler 12/16, Tarkov-style vendors).
##   godot --path . --resolution 1600x900 --position -10000,-10000 \
##     res://tests/visual/trader_shots.tscn -- --shot=buy --out=C:/abs/x.png
## Shots: buy (Gearhead's stock, two parts in the deal), sell (stash offers,
## three items in the sell window), buyback, qm (Quartermaster).

const HubScript := preload("res://scripts/hub/hub.gd")


func _ready() -> void:
	get_window().unfocusable = true
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(out: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out, " ", img.get_size())
	get_tree().quit(0)


func _run() -> void:
	var shot := "buy"
	var out := "user://trader_shot.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
	GameState.save_path = "user://trader_shots_save.json"
	LootVault.save_path = "user://trader_shots_loot.json"
	HubState.set("save_path", "user://trader_shots_hub.json")
	GameState.new_game()
	LootVault.new_game()
	HubState.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	_stock()
	HubState.credits = 4200
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(10)
	var m: Node3D = hub.module("vendors")
	hub.pilot.global_position = (m.interactables["broker"] as Node3D).global_position
	await _frames(4)
	var s: Control = m.open_trader("quartermaster" if shot == "qm" else "broker", "2030-01-02")
	await _frames(2)
	match shot:
		"buy":
			var n := 0
			for k in s.goods:
				if String(s.goods[k]["why"]) == "" and n < 2:
					s.add_to_cart(String(k))
					n += 1
			s.refresh()
			var first := String(s.cart.keys()[0]) if not s.cart.is_empty() else ""
			if first != "":
				s.details.text = s.describe(first, true)
		"sell", "buyback":
			s.set_tab("sell")
			var picked := 0
			for k in s.stash.keys():
				if s.sell_block(String(k)) == "" and picked < 3:
					s.offer(String(k))
					picked += 1
			if shot == "buyback":
				s.deal()
				s.set_tab("buyback")
				s.add_to_cart("bb:0")
				s.refresh()
			elif not s.sell_keys.is_empty():
				s.details.text = s.describe(String(s.sell_keys[0]), false)
		"qm":
			s.add_to_cart("qm:recall_tag")
			s.add_to_cart("qm:arc_cutter")
			s.refresh()
			s.details.text = s.describe("qm:recall_tag", true)
	# Let the item icons render.
	for i in 300:
		await _frames(1)
		if ItemIcons.pending() == 0 and i > 30:
			break
	s.goods_grid.queue_redraw()
	s.stash_grid.queue_redraw()
	await _frames(6)
	await _save(out)


func _stock() -> void:
	LootVault.add_item("copper_coil", 3)
	LootVault.add_item("data_shard", 1)
	GameState.add_part("brawler_hull", 1.0)
	var star := GameState.add_part("brawler_hull", 1.0)
	GameState.get_instance(star)["stars"] = 1
	GameState.add_part("brawler_hull", 0.4)
	var ref := GameState.add_part("siege_body", 0.9)
	GameState.get_instance(ref)["refine"] = 1
	GameState.add_part("junk_frame", 1.0)
	GameState.add_part("scrap_rifle", 0.8)
	GameState.add_attachment("flash_baffle")
	GameState.save_game()
