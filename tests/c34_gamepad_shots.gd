extends Node
## C34 screenshots: the pad cursor in the loot window and the Tab inventory,
## pad focus in the mech bay, and the Gamepad section of Settings > Controls.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c34_gamepad_shots.tscn -- --dir=/tmp/c34

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const GarageScript := preload("res://scripts/garage/garage.gd")
const PadInputScript := preload("res://scripts/input/pad_input.gd")

var w: DeployWorld
var dir := "/tmp/c34"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("c34-%s.png" % name))
	print("saved ", dir.path_join("c34-%s.png" % name), " ", img.get_size())


static func _btn(b: JoyButton) -> InputEventJoypadButton:
	var ev := InputEventJoypadButton.new()
	ev.button_index = b
	ev.pressed = true
	return ev


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	process_mode = Node.PROCESS_MODE_ALWAYS
	GameState.save_path = "user://c34_shots_save.json"
	GameState.new_game()
	LootVault.new_game()
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	w = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	add_child(w)
	await _frames(20)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	w.events.auto_schedule = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.weather.force("clear")
	w.hud.boot_t = 0.0
	PadInputScript.using_gamepad = true

	# Loot window: cursor holding a loot item over the bag.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var box := LootContainer.create("crate")
	box.prefill([
		{"kind": "part", "instance": Loot.make_instance("longsight_rifle", rng)},
		{"kind": "item", "id": "copper_coil", "amount": 3},
		{"kind": "attachment", "instance": Attachments.make("drum_feeder")},
		{"kind": "item", "id": "golden_gear", "amount": 1},
	])
	w.add_child(box)
	box.global_position = w.player.global_position + Vector3(1.4, 0, 0)
	await _frames(2)
	w.hud.open_loot(box)
	await _frames(8)
	var ls: LootScreen = w.hud.loot_screen
	if ls:
		var nav: PadGridNav = ls.pad_nav
		var rifle := ""
		for e in ls.source_entries():
			if String(e["id"]) == "longsight_rifle":
				rifle = String(e["key"])
		nav._set_grid(ls.loot_grid, ls.loot_grid.bag.rect_of(rifle).position)
		nav.handle(_btn(JOY_BUTTON_A))
		nav.handle(_btn(JOY_BUTTON_RIGHT_SHOULDER))
		nav._set_grid(ls.bag_grid, Vector2i(3, 1))
		await _frames(30)
		await _save("loot-pad-cursor")
		nav.handle(_btn(JOY_BUTTON_A))
		w.hud.close_loot()
		await _frames(6)

	# Tab inventory: cursor on an item, details showing.
	w.hud.open_inventory()
	await _frames(8)
	var inv: InventoryScreen = w.hud.inventory_screen
	if inv:
		var k := ""
		for key in inv.bag().items:
			if String(inv.entry(String(key)).get("kind", "")) == "part":
				k = String(key)
		if k == "" and not inv.bag().items.is_empty():
			k = String(inv.bag().items.keys()[0])
		if k != "":
			inv.pad_nav._set_grid(inv.grid, inv.bag().rect_of(k).position)
		else:
			inv.pad_nav.handle(_btn(JOY_BUTTON_DPAD_RIGHT))
		await _frames(30)
		await _save("inventory-pad-cursor")
		w.hud.close_inventory()
		await _frames(4)
	w.queue_free()
	await _frames(4)

	# Mech bay: pad focus on a stash card.
	GameState.new_game()
	var g = GarageScript.new()
	add_child(g)
	await _frames(20)
	var pf := g.ui.get_node("PadFocus") as PadFocus
	pf._input(_btn(JOY_BUTTON_DPAD_DOWN))
	await _frames(2)
	var cards: Dictionary = g.stash_panel.cards
	if not cards.is_empty():
		(cards.values()[mini(1, cards.size() - 1)] as Control).grab_focus()
	await _frames(20)
	await _save("mechbay-pad-focus")

	# Settings > Controls, Gamepad section, focus on a pad binding.
	var pm := get_node("/root/PauseMenu")
	pm.open_settings(3)
	await _frames(4)
	pm.pad_focus.set_active(true)
	var b: Button = pm._pad_bind_buttons.get("toggle_map")
	if b:
		b.grab_focus()
	await _frames(10)
	await _save("settings-gamepad")
	pm.close()
	get_tree().quit(0)
