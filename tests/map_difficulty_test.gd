extends Node
## C42 "Map difficulty is real": maps.json recommended_rating, entry_fee and
## unlock_rank are read and enforced, and Smelter Row's Heat hazard heats
## bots near the slag canals.
##
## Run headless:  godot --headless --path . res://tests/map_difficulty_test.tscn

const GarageScript := preload("res://scripts/garage/garage.gd")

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


func _run() -> void:
	print("== Map difficulty test (C42) ==")
	GameState.save_path = "user://c42_test_save.json"
	HubState.save_path = "user://c42_test_hub.json"
	GameState.new_game()
	HubState.fame = 0
	HubState.credits = 1000

	# 1. Data is read.
	check(MapAccess.recommended_rating("smelter_row") == int(MapDB.get_map("smelter_row")["recommended_rating"]), "recommended_rating read from maps.json")
	check(MapAccess.entry_fee("smelter_row") > 0 and MapAccess.entry_fee("rustfield") == 0, "Smelter Row has an entry fee, Rustfield is free")
	check(MapAccess.rating_band(10, 10) == "ok" and MapAccess.rating_band(8, 10) == "close" and MapAccess.rating_band(4, 10) == "low", "rating bands: ok / close / low")
	var r := MapAccess.build_rating()
	check(r > 0 and r == int(GameState.compute_stats(GameState.loadout, GameState.equipped_instances())["rating"]), "build rating is BuildStats' rating (%d)" % r)
	check(MapAccess.rating_text("smelter_row", 4).contains("your build 4 vs recommended 10"), "rating line names both numbers")
	var info := MapCard.info_text("rustfield")
	check(info.contains("Rating: your build %d vs recommended" % r), "map card shows the rating line")

	# 2. Rank gate.
	GameState.extracts = int(MapDB.get_map("smelter_row").get("unlock_extracts", 2))
	var m := MapDB.get_map("smelter_row")
	var old_rank := int(m.get("unlock_rank", 0))
	m["unlock_rank"] = 1
	check(not GameState.map_unlocked("smelter_row"), "unlock_rank 1 locks Smelter Row for a Newcomer")
	var lt := MapAccess.lock_text("smelter_row")
	check(lt.contains("Fame rank %s" % FameRank.rank_name(1)) and not lt.contains("extractions"), "lock text names the missing rank only: %s" % lt)
	GameState.extracts = 0
	check(MapAccess.lock_text("smelter_row").contains("0/") and MapAccess.lock_text("smelter_row").contains("Fame rank"), "lock text names both missing conditions")
	check(FirstRun.next_unlock().contains("extraction"), "Next-unlock line still counts extractions first")
	GameState.extracts = 5
	check(FirstRun.next_unlock().contains("Fame rank"), "Next-unlock line names the rank once extractions are done")
	HubState.fame = FameRank.threshold(1)
	check(GameState.map_unlocked("smelter_row") and MapAccess.lock_text("smelter_row") == "", "reaching the rank unlocks it")
	m["unlock_rank"] = old_rank
	HubState.fame = 0

	# 3. Entry fee.
	var fee := MapAccess.entry_fee("smelter_row")
	HubState.credits = fee - 1
	check(MapAccess.fee_block("smelter_row") != "", "short of the fee: blocked")
	check(MapAccess.charge_entry_fee("smelter_row") != "" and HubState.credits == fee - 1, "a blocked fee charges nothing")
	check(MapAccess.fee_block("rustfield") == "" and MapAccess.charge_entry_fee("rustfield") == "", "free map never blocks")
	HubState.credits = fee + 50
	check(MapAccess.charge_entry_fee("smelter_row") == "" and HubState.credits == 50, "fee paid at link-in (%d Cr)" % fee)

	# 4. Mech bay: the fee blocks LINK IN and says why.
	GameState.set_deploy_map("smelter_row")
	HubState.credits = 10
	var garage: Node = GarageScript.new()
	add_child(garage)
	await _frames(4)
	garage.refresh_all()
	check(garage.deploy_button.disabled, "LINK IN disabled when the fee can't be paid")
	check(String(garage.deploy_reason.text).contains("entry fee"), "deploy line names the entry fee: %s" % garage.deploy_reason.text)
	var fee_card: MapCard = garage.map_button.make_card()
	check(String(fee_card.info.text).contains("Entry fee"), "map card shows the entry fee")
	fee_card.free()
	HubState.credits = 1000
	garage.refresh_all()
	check(not garage.deploy_button.disabled and String(garage.deploy_button.text).contains("%d Cr" % fee), "with Credits LINK IN works and shows the fee")
	garage.queue_free()

	# 5. Heat hazard near slag.
	var h := HeatHazard.new()
	h.cfg = MapDB.get_map("smelter_row")["heat_hazard"]
	h.read_canals({"water": [
		{"style": "slag", "width": 10.0, "points": [Vector3(0, 0, 100), Vector3(0, 0, 0), Vector3(-100, 0, 0)]},
		{"style": "river", "width": 10.0, "points": [Vector3(50, 0, 0), Vector3(50, 0, 100)]}]})
	check(h.segments.size() == 2, "only slag canals count as hot")
	check(h.heat_rate_at(Vector3(0, 0, 50)) >= float(h.cfg["heat_per_second"]) - 0.01, "on a slag bridge: full heat")
	check(h.heat_rate_at(Vector3(9, 0, 50)) > 0.0, "on the bank: some heat")
	check(h.heat_rate_at(Vector3(30, 0, 50)) == 0.0, "away from the canal: no heat")
	check(h.heat_floor_at(Vector3(0, 0, 50)) >= 30.0 and h.heat_floor_at(Vector3(30, 0, 50)) == 0.0, "heat can't cool below the floor near slag, and can away from it")
	check(h.heat_rate_at(Vector3(50, 0, 50)) == 0.0, "plain water is not hot")
	check(h.heat_rate_at(Vector3(0, 0, 100)) >= float(h.cfg["falls_heat_per_second"]) - 0.01, "under the Slag Falls ladle: hottest")
	h.free()
	check(MapDB.get_map("rustfield").get("heat_hazard", null) == null, "Rustfield has no heat hazard")

	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
