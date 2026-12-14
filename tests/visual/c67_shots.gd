extends "res://tests/abilities_screenshot.gd"
## C67 screenshots: the Junkyard Bot's Junk Cell now fires a (60%) Shock
## Pulse, and the Overdrive widget charging from combat ("CHARGE +N.Ns").
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1920x1080x24" \
##     godot --path . res://tests/visual/c67_shots.tscn -- --dir=/tmp/c67

var dir := "/tmp/c67"


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c67_shots_save.json"
	HubState.save_path = "user://c67_shots_hub.json"
	LootVault.save_path = "user://c67_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	GameState.deploying_junk = true  # pilot the Junkyard Bot (Junk Cell core)
	await _setup_world()
	await _junk_pulse()
	await _cleanup()
	await _charge()
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(p)
	get_tree().quit(0)


func _save(name: String, crop: Rect2i = Rect2i()) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [dir, name])
	if crop.size != Vector2i.ZERO:
		var c := img.get_region(crop)
		c.resize(c.get_width() * 2, c.get_height() * 2, Image.INTERPOLATE_NEAREST)
		c.save_png("%s/%s-zoom.png" % [dir, name])
	print("saved ", name)


func _widget_crop() -> Rect2i:
	var w := get_tree().root.find_child("AbilityWidget", true, false) as Control
	if w == null:
		return Rect2i()
	var g := w.get_global_rect()
	return Rect2i(int(g.position.x) - 190, int(g.position.y) - 30, 300, 130)


func _junk_pulse() -> void:
	var o := _origin() + Vector3(-8, 0, -4)
	var p := world.player
	_stage(o, 0.0, 4.5, 3.4, 4, ["scav", "patrol", "scav", "brute"])
	(enemies[0] as Node3D).global_position = o + Vector3(-4.5, 0.3, -1.0)
	(enemies[3] as Node3D).global_position = o + Vector3(4.5, 0.3, -1.5)
	p.pitch = -0.32
	await _settle()
	var a := CoreAbility.of(p)
	print("junk core ", p.loadout.get("core"), " -> ", a.ability_id if a else "none", " power ", a.power if a else 0.0)
	for e in enemies:
		(e as Node).set_physics_process(true)
	a.try_use()
	await _secs(0.12)
	await _save("c67-junk-cell-shock-pulse")
	await _secs(0.6)
	for e in enemies:
		(e as Node).set_physics_process(false)


func _charge() -> void:
	var o := _origin() + Vector3(6, 0, -6)
	_stage(o, 0.0, 10.0, 3.5)
	await _settle()
	var p := world.player
	var a := CoreAbility.of(p)
	var cd := a.full_cooldown(a.ability_id)
	a.cooldowns[a.ability_id] = cd * 0.85
	a.cooldown_total[a.ability_id] = cd
	for k in 2:
		for e in enemies:
			(e as Robot).take_hit("chassis", 14.0, "kinetic", p)
		p.fire_weapon("weapon_l", (enemies[1] as Robot).chest_point())
		await _secs(0.1)
	p.take_hit("chassis", 12.0, "kinetic", enemies[0])
	await _frames(2)
	print("charge total %.2fs last %.2fs left %.1fs" % [a.charge_total, a.last_charge, a.cooldown_left()])
	await _save("c67-overdrive-combat-charge", _widget_crop())
	p.release_all_weapons()
