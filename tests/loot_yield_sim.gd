extends Node
## Container loot yield sim (a tool). For each map and zone it builds the real
## world, then rolls every container that was actually placed (variants and
## all) many times and prints the part tier mix and the expected value in
## Credits (Loot.instance_sell_value for parts, Loot.item_sell_value for
## valuables) per container and per raid. Use it to check that a deeper map
## pays better than a shallower one without breaking the wider economy.
##
##   godot --headless --path . res://tests/loot_yield_sim.tscn -- --maps=the_crucible,the_underworks --rolls=30
const DW := preload("res://scripts/deploy/deploy_world.gd")

var args := {}


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_run.call_deferred()


func _run() -> void:
	GameState.save_path = "user://ly_save.json"
	HubState.save_path = "user://ly_hub.json"
	LootVault.save_path = "user://ly_loot.json"
	HubState.new_game()
	LootVault.new_game()
	GameState.new_game()
	Missions.reset_state()
	GameState.extracts = 99
	for m in ["the_underworks", "moon_breakers"]:
		(Missions.state()["codes"] as Array).append(m)
	var maps: Array = String(args.get("maps", "smelter_row,the_crucible,the_underworks,moon_breakers")).split(",")
	var rolls := int(args.get("rolls", 30))
	print("map            zone  boxes  T1  T2  T3  T4  T5  T6 (% of parts)   Cr/box  Cr/raid  parts/box  top(T5+)/raid  fee  net")
	var worlds := int(args.get("worlds", 3))
	for map in maps:
		var fee := int(MapDB.get_map(map).get("entry_fee", 0))
		var acc := {"outer": {"boxes": 0, "parts": 0, "cr": 0.0, "top": 0.0, "tiers": {}, "kinds": {}}, "red": {"boxes": 0, "parts": 0, "cr": 0.0, "top": 0.0, "tiers": {}, "kinds": {}}}
		for wi in worlds:  # container mixes differ per build: average a few worlds
			GameState.deploy_map = String(map)
			var w = DW.new()
			add_child(w)
			for i in 3:
				await get_tree().process_frame
			for zone in ["outer", "red"]:
				var a: Dictionary = acc[zone]
				var rng := RandomNumberGenerator.new()
				rng.seed = 424242 + wi
				for c in get_tree().get_nodes_in_group(LootContainer.GROUP):
					var lc := c as LootContainer
					if lc == null or lc.zone != zone or lc.room_tier > 0:
						continue
					a["boxes"] += 1
					a["kinds"][lc.kind] = int(a["kinds"].get(lc.kind, 0)) + 1
					for i in rolls:
						for d in Loot.roll(lc.table_id, rng, String(map), zone):
							match String(d.get("kind", "")):
								"part":
									var inst: Dictionary = d["instance"]
									var t := Loot.part_tier(String(inst.get("id", "")))
									a["tiers"][t] = int(a["tiers"].get(t, 0)) + 1
									a["parts"] += 1
									a["cr"] += float(Loot.instance_sell_value(inst)) / rolls
									if t >= 5:
										a["top"] += 1.0 / rolls
								"item":
									a["cr"] += float(Loot.item_sell_value(String(d["id"]))) * int(d.get("amount", 1)) / rolls
			w.queue_free()
			await get_tree().process_frame
		for zone in ["outer", "red"]:
			var a: Dictionary = acc[zone]
			var boxes := float(a["boxes"]) / worlds
			if args.has("kinds"):
				print("   kinds ", zone, ": ", a["kinds"])
			var mix := ""
			for t in range(1, 7):
				mix += " %3.0f" % (100.0 * int(a["tiers"].get(t, 0)) / maxf(1.0, a["parts"]))
			var cr: float = float(a["cr"]) / worlds
			print("%-14s %-5s %5.0f %s            %6.1f %8.0f %9.2f %13.2f  %4d %5.0f" % [map, zone, boxes, mix, cr / maxf(1, boxes), cr, float(a["parts"]) / rolls / maxf(1, a["boxes"]), float(a["top"]) / worlds, fee if zone == "outer" else 0, cr - (fee if zone == "outer" else 0)])
	get_tree().quit()
