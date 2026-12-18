extends Node
## Mid-run Tab inventory: equipped-part rows show the live damage the HUD
## shows (hp / max_hp), not the stored 100% condition.
##
## Run headless:  godot --headless --path . res://tests/inventory_live_hp_test.tscn

const YardScript := preload("res://scripts/yard/yard.gd")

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
		await get_tree().physics_frame


func _pct_text(row: Node) -> String:
	for c in row.find_children("*", "Label", true, false):
		var t := (c as Label).text
		if t.ends_with("%") and t.trim_suffix("%").is_valid_int():
			return t
	return ""


func _run() -> void:
	print("== Inventory live HP test ==")
	GameState.save_path = "user://inv_live_hp_test_save.json"
	LootVault.save_path = "user://inv_live_hp_test_loot.json"
	GameState.deploying_junk = false
	GameState.new_game()
	LootVault.new_game()
	LootVault.run_reset()
	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
		(e as Node3D).global_position += Vector3(0, -60, 0)
	var player: PlayerRobot = yard.player
	var hud: Hud = yard.hud
	var legs: Dictionary = player.parts["legs"]
	legs["hp"] = float(legs["max_hp"]) * 0.4
	player.parts["weapon_l"]["destroyed"] = true
	player.parts["weapon_l"]["hp"] = 0.0
	check(hud.open_inventory(), "Tab opens the inventory")
	await _frames(2)
	var scr := hud.inventory_screen
	var lt := _pct_text(scr._slot_rows["legs"])
	check(lt == "40%", "damaged legs show 40%% in the inventory (got '%s')" % lt)
	var wt := _pct_text(scr._slot_rows["weapon_l"])
	check(wt == "0%", "destroyed left arm shows 0%% (got '%s')" % wt)
	var ct := _pct_text(scr._slot_rows["core"])
	var c: Dictionary = player.parts["core"]
	var want := "%d%%" % int(round(100.0 * float(c["hp"]) / maxf(1.0, float(c["max_hp"]))))
	check(ct == want, "undamaged core matches the HUD (%s vs %s)" % [ct, want])
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
