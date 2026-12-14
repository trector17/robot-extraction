extends Node
## C86 screenshots: the Neural Link tree with its keystone row (Bulwark Core
## linked, Overdrive Link selected to show its drawback), and the hangar's
## Robot Storage pods with their perk chips (each bay remembers a perk set).
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --rendering-driver opengl3 --path . \
##     --resolution 1600x900 res://tests/visual/c86_shots.tscn -- --shot=tree --out=/abs/x.png
## Shots: tree, storage.

const HubScript := preload("res://scripts/hub/hub.gd")


func _ready() -> void:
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


func _buy_branch(branch: String, keystone: String) -> void:
	var progress := true
	while progress:
		progress = false
		for d in Progression.perk_defs():
			var id := String(d["id"])
			if String(d["branch"]) == branch and not Progression.is_keystone(id) and Progression.can_buy(id) == "":
				Progression.buy_perk(id)
				progress = true
	if keystone != "":
		Progression.buy_perk(keystone)


func _run() -> void:
	var shot := "tree"
	var out := "/tmp/shot.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
	GameState.save_path = "user://c86_shots_save.json"
	LootVault.save_path = "user://c86_shots_loot.json"
	HubState.set("save_path", "user://c86_shots_hub.json")
	Customize.save_path = "user://c86_shots_custom.json"
	GameState.new_game()
	LootVault.new_game()
	HubState.new_game()
	HubState.profile["created"] = true
	HubState.set_profile({"callsign": "Sparks", "created": true})
	HubState.credits = 50000
	Progression.toasts_enabled = false
	Progression.reset()
	Progression.xp = Progression.xp_for_level(24) + 900
	for i in Customize.LOADOUT_SLOTS:
		Customize.loadouts[i] = {}
	if shot == "tree":
		_buy_branch("frame", "bulwark_core")
		for id in ["heat_sinks", "heat_sinks", "overclocked_trigger", "overclocked_trigger", "thermal_baffles", "quick_hands"]:
			Progression.buy_perk(id)
		var layer := CanvasLayer.new()
		add_child(layer)
		var bg := ColorRect.new()
		bg.color = Color(0.055, 0.06, 0.075)
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		layer.add_child(bg)
		var s := PilotScreen.new()
		layer.add_child(s)
		await _frames(2)
		s.select_perk("overdrive_link")
		await _frames(40)
		await _save(out)
		return
	# storage: three bays, three perk sets.
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(10)
	HomeBase.debug_unlock_all()
	await _frames(4)
	_buy_branch("frame", "bulwark_core")
	HomeStorage.store(0)
	Customize.rename_loadout(0, "Bulwark Tank")
	Progression.respec()
	_buy_branch("weapons", "overdrive_link")
	print("c86 equip: ", GameState.equip("weapon_r", GameState.add_part("ion_laser", 1.0)))
	HomeStorage.store(1)
	Customize.rename_loadout(1, "Overdrive Gunner")
	Progression.respec()
	_buy_branch("scav", "pack_rat")
	print("c86 equip: ", GameState.equip("weapon_l", GameState.add_part("buzz_saw", 1.0)))
	HomeStorage.store(2)
	Customize.rename_loadout(2, "Pack Rat Hauler")
	var room := hub.get_node_or_null("BaseRoom") as HubBaseRoom
	var s2 := room.hangar.slot("storage")
	var sto: HomeStorage = null
	for c in s2.content.get_children():
		if c is HomeStorage and not c.is_queued_for_deletion():
			sto = c
	get_viewport().warp_mouse(Vector2(8, 890))
	hub.pilot.global_position = sto.to_global(Vector3(sto.pod_x(1), 0, 3.0))
	await _frames(4)
	sto.start(1)
	await _frames(2)
	# Pull the camera back a little so three pods fit.
	hub.move_focus(Hub.view(sto.to_global(Vector3(sto.pod_x(1), 2.0, 7.4)), sto.to_global(Vector3(sto.pod_x(1), 1.5, 0.0))), 0.0)
	print("c86: storage framed")
	await _frames(20)
	await _save(out)
