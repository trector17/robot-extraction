extends Node
## Playtest bankroll (data/playtest.json, scripts/dev/playtest_mode.gd):
## tops balances and tools up, never lowers them, and stays out of tests.
##
## Run headless:  godot --headless --path . res://tests/playtest_test.tscn
## Uses separate save files, so your real save is untouched.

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
	print("== Playtest bankroll test ==")
	GameState.save_path = "user://playtest_test_save.json"
	LootVault.save_path = "user://playtest_test_loot.json"
	HubState.set("save_path", "user://playtest_test_hub.json")
	HubState.new_game()
	GameState.new_game()
	LootVault.new_game()
	var cfg := PlaytestMode.config()
	check(cfg.has("enabled"), "data/playtest.json loads")
	check(not PlaytestMode.real_game(), "test save files are not the real game")
	var cr0 := HubState.balance("credits")
	check(not PlaytestMode.apply() and HubState.balance("credits") == cr0, "does nothing under test save files")

	if not PlaytestMode.enabled():
		print("  (playtest mode disabled in data/playtest.json; skipping grant checks)")
	else:
		PlaytestMode.force_in_tests = true
		check(PlaytestMode.apply(), "apply() grants the bankroll")
		for cur in ["credits", "scrap", "chips", "fame"]:
			check(HubState.balance(cur) >= int(cfg.get(cur, 0)), "%s topped up to %d" % [cur, HubState.balance(cur)])
		for tool_id in Loot.section("tools"):
			check(LootVault.tool_charges(String(tool_id)) >= int(cfg.get("tool_charges", 0)), "%s has %d charges" % [tool_id, LootVault.tool_charges(String(tool_id))])
		check(LootVault.vault_slots >= int(cfg.get("vault_slots", 0)), "vault expanded to %d slots" % LootVault.vault_slots)
		HubState.change("credits", 5000, "test")
		var high := HubState.balance("credits")
		check(not PlaytestMode.apply() and HubState.balance("credits") == high, "never lowers a balance above the floor")
		HubState.change("credits", -high + 10, "test")
		PlaytestMode.apply()
		check(HubState.balance("credits") >= int(cfg["credits"]), "spending is topped back up on the next apply")
		PlaytestMode.force_in_tests = false

	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
