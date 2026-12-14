extends "res://tests/abilities_screenshot.gd"
## C72 screenshots: the melee guard field parrying a Brute's saw (PARRY tag,
## attacker staggered) and a dash graze, a Sentinel slug passing through
## the dashing bot (GRAZE tag).
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --rendering-driver opengl3 \
##     --path . res://tests/visual/c72_shots.tscn -- --dir=/tmp/c72

const ProjectileScript := preload("res://scripts/combat/projectile.gd")

var dir := "/tmp/c72"


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c72_shots_save.json"
	HubState.save_path = "user://c72_shots_hub.json"
	LootVault.save_path = "user://c72_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	GameState.deploying_junk = false  # starter build: scrap rifle + buzz saw
	await _setup_world()
	await _parry()
	await _cleanup()
	await _graze()
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(p)
	get_tree().quit(0)


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [dir, name])
	print("saved ", name)


func _parry() -> void:
	var o := _origin() + Vector3(6, 0, -6)
	var p := world.player
	_stage(o, 0.0, 3.0, 3.0, 1, ["brute"])
	var brute: Robot = enemies[0]
	brute.damage_mult = 1.0
	p.pitch = -0.2
	await _settle()
	var g := DashGuard.of(p)
	g.force_guard = true
	for i in 4:
		await get_tree().physics_frame
	brute.set_physics_process(true)
	brute.cooldowns["weapon_l"] = 0.0
	brute.fire_weapon("weapon_l", p.chest_point())
	print("parries ", g.parries, " brute stagger ", brute.stagger_timer)
	await _secs(0.1)
	g.force_guard = true
	await _save("c72-guard-parry")
	await _secs(0.4)
	g.guard_time = 5.0
	brute.cooldowns["weapon_l"] = 0.0
	brute.stagger_timer = 0.0
	brute.fire_weapon("weapon_l", p.chest_point())
	print("blocks ", g.blocks)
	await _secs(0.05)
	await _save("c72-guard-block")
	g.force_guard = false
	brute.release_all_weapons()
	brute.set_physics_process(false)


func _graze() -> void:
	var o := _origin() + Vector3(-6, 0, -4)
	var p := world.player
	_stage(o, 0.0, 14.0, 3.0, 1, ["sentinel"])
	var sent: Robot = enemies[0]
	sent.damage_mult = 1.0
	p.pitch = -0.1
	await _settle()
	var g := DashGuard.of(p)
	var a := CoreAbility.of(p)
	if a:
		var cd := a.full_cooldown(a.ability_id)
		a.cooldowns[a.ability_id] = cd * 0.7
		a.cooldown_total[a.ability_id] = cd
	var hp0 := 0.0
	for s in p.parts:
		hp0 += float(p.parts[s]["hp"])
	p.try_dash(Vector2(1, 0))
	g.graze_left = 0.6  # hold the window open for the slug's flight (shot only)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var from := sent.chest_point() + Vector3(0, 0, 1.5)
	var t := from.distance_to(p.chest_point()) / 60.0
	var lead := Vector3(p.dash_velocity.x, 0, p.dash_velocity.z) * minf(t, maxf(0.0, p.dash_timer))
	var vel := (p.chest_point() + lead - from).normalized() * 60.0
	var proj: Node3D = ProjectileScript.new()
	world.add_child(proj)
	proj.call("setup", sent, "weapon_l", from, vel, {"gravity": 0.0, "splash_radius": 2.5}, 40.0, "kinetic", 60.0)
	await _secs(t + 0.015)
	var hp1 := 0.0
	for s in p.parts:
		hp1 += float(p.parts[s]["hp"])
	print("grazes ", g.grazes, " hp lost ", hp0 - hp1)
	await _save("c72-dash-graze")
