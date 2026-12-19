extends Node
## Crate tools fit only their own crate tier (Tyler 12/19, same rule as room
## keys): a Null Key never opens, or is spent on, a Rust crate.
##
## Run headless:  godot --headless --path . res://tests/crate_tool_tier_test.tscn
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
	print("== Crate tool tier test ==")
	GameState.save_path = "user://crate_tool_tier_test_save.json"
	LootVault.save_path = "user://crate_tool_tier_test_loot.json"
	HubState.set("save_path", "user://crate_tool_tier_test_hub.json")
	HubState.new_game()
	GameState.new_game()
	LootVault.new_game()
	Loot.reload()

	var all := Loot.section("tools")
	for id in all:
		var t := int(all[id].get("opens", 0))
		check(LootVault.tool_needed_for(t) == String(id), "tier %d crate needs exactly the %s" % [t, Loot.item_name(String(id))])

	LootVault.tools.clear()
	LootVault.add_tool("null_key")
	check(LootVault.best_tool_for(1) == "", "a Null Key alone doesn't fit a Rust crate")
	check(LootVault.best_tool_for(5) == "null_key", "a Null Key fits a Null crate")
	check(HomeWorkbench.tool_block_reason("null_key", 1) != "", "Workbench refuses the Null Key on a Rust crate (%s)" % HomeWorkbench.tool_block_reason("null_key", 1))
	check(HomeWorkbench.tool_block_reason("null_key", 5) == "", "Workbench accepts the Null Key on a Null crate")

	LootVault.vault.clear()
	LootVault.add_crate(1)
	var before := LootVault.tool_charges("null_key")
	var r := LootVault.open_crate(0)
	check(not bool(r.get("ok", false)), "opening a Rust crate with only a Null Key fails (%s)" % String(r.get("msg", "")))
	check(LootVault.tool_charges("null_key") == before, "the Null Key keeps its charge")
	check(LootVault.vault.size() == 1, "the Rust crate stays in the vault")
	var w := HomeWorkbench.open_with(0, "null_key")
	check(not bool(w.get("ok", false)), "HomeWorkbench.open_with refuses the Null Key on the Rust crate")

	var forced := LootVault.open_crate(0, null, "null_key")
	check(not bool(forced.get("ok", false)) and LootVault.tool_charges("null_key") == before, "open_crate with a Null Key override still refuses the Rust crate and keeps the charge")

	LootVault.add_tool("pry_bar")
	var pry := LootVault.tool_charges("pry_bar")
	var ok := LootVault.open_crate(0, RandomNumberGenerator.new())
	check(bool(ok.get("ok", false)), "the Pry Bar opens the Rust crate")
	check(LootVault.tool_charges("pry_bar") == pry - 1 and LootVault.tool_charges("null_key") == before, "only the Pry Bar spent a charge")

	LootVault.tools.clear()
	LootVault.vault.clear()
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
