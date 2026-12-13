extends Node
## C26 screenshots: currency icons + tooltips (scripts/ui/currency.gd).
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a godot --path . --rendering-driver opengl3 \
##     --resolution 1600x900 res://tests/c26_currency_shots.tscn -- --shot=garage --out=/abs/dir
## --shot= garage | salvage | gearhead | cashier

const GarageScript := preload("res://scripts/garage/garage.gd")
const HubScript := preload("res://scripts/hub/hub.gd")

var out := "/tmp/c26"
var shot := "garage"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): out = a.trim_prefix("--out=")
		elif a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/c26-%s.png" % [out, name])
	print("saved ", name)


## Hovers a Control so Godot shows its real tooltip.
func _hover(c: Control) -> void:
	var p := c.get_global_rect().get_center()
	for i in 3:
		var ev := InputEventMouseMotion.new()
		ev.position = p + Vector2(i, 0)
		ev.global_position = ev.position
		get_viewport().push_input(ev)
		await _frames(2)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 2500:
		await get_tree().process_frame


func _run() -> void:
	GameState.save_path = "user://c26_save.json"
	HubState.save_path = "user://c26_hub.json"
	LootVault.save_path = "user://c26_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Sparks"
	GameState.scrap = 340
	HubState.change("credits", 1450, "shots")
	HubState.buy_chips(300)
	HubState.change("fame", 40, "shots")
	match shot:
		"garage":
			var g = GarageScript.new()
			add_child(g)
			await _frames(30)
			await _hover(g.credits_tag)
			await _save("mech-bay-header")
		"salvage":
			var g = GarageScript.new()
			add_child(g)
			await _frames(20)
			g._open_salvage_bay()
			await _frames(30)
			var bay := get_tree().root.find_children("*", "SalvageBay", true, false)
			var tag: Control = null
			if bay.size() > 0:
				tag = (bay[0] as SalvageBay).scrap_label.get_parent()
			if tag:
				await _hover(tag)
			await _save("salvage-bay")
		"gearhead", "cashier":
			var hub: Hub = HubScript.new()
			add_child(hub)
			await _frames(20)
			if shot == "gearhead":
				var m: Node3D = hub.module("vendors")
				(m.interactables["broker"] as HubInteractable).trigger()
			else:
				hub.module("casino").call("open_cashier")
			await _frames(120)
			await _save(shot)
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		if FileAccess.file_exists(p):
			SafeSave.remove_all(p)
	get_tree().quit()
