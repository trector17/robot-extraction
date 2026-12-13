class_name PlaytestMode
extends RefCounted
## Playtest bankroll (data/playtest.json). While "enabled" is true, apply()
## tops Credits, Scrap, Chips and Fame back up to their floors, gives every
## crate tool tool_charges charges and maxes the vault, so a tester can buy
## and craft everything. Called by main.gd whenever the hub or mech bay
## opens. Never lowers a balance, and does nothing when the game runs with
## non-default save files (tests), so test numbers stay real.

const PATH := "res://data/playtest.json"

static var _cfg: Dictionary = {}
static var force_in_tests: bool = false  # tests flip this to exercise apply()


static func config() -> Dictionary:
	if _cfg.is_empty():
		var f := FileAccess.open(PATH, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(f.get_as_text()) if f else null
		_cfg = parsed if parsed is Dictionary else {"enabled": false}
	return _cfg


## Off in the "Real economy" profile (SaveProfile), whatever the JSON says.
static func enabled() -> bool:
	return bool(config().get("enabled", false)) and not SaveProfile.is_real()


## True when this run uses the real save files (not a test harness).
static func real_game() -> bool:
	return force_in_tests or String(GameState.save_path) == SaveProfile.path_for(GameState.DEFAULT_SAVE_PATH)


## Tops balances and tools up. Returns true if anything changed.
static func apply() -> bool:
	if not enabled() or not real_game():
		return false
	var cfg := config()
	var changed := false
	HomeBase.ignore_level = bool(cfg.get("home_any_level", false))
	for cur in ["credits", "scrap", "chips", "fame"]:
		var floor_amt := int(cfg.get(cur, 0))
		var have := int(HubState.balance(cur))
		if have < floor_amt:
			HubState.change(cur, floor_amt - have, "playtest_bankroll")
			changed = true
	var lv: Node = Engine.get_main_loop().root.get_node_or_null("/root/LootVault") if Engine.get_main_loop() is SceneTree else null
	if lv:
		var want := int(cfg.get("tool_charges", 0))
		for tool_id in Loot.section("tools"):
			var have_c := int(lv.call("tool_charges", String(tool_id)))
			if have_c < want:
				var per := maxi(1, int(Loot.tool_info(String(tool_id)).get("charges", 1)))
				for i in ceili(float(want - have_c) / per):
					lv.call("add_tool", String(tool_id))
				changed = true
		var slots := int(cfg.get("vault_slots", 0))
		if slots > int(lv.get("vault_slots")):
			lv.set("vault_slots", slots)
			lv.call("save_game")
			changed = true
	return changed
