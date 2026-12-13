extends Node
## C30 screenshots: the Flock Rocket Pod firing a real rocket with splash
## (and its crosshair without the shell-drop ladder), and the tesla Arc
## Caster arcing. Needs a real renderer, e.g.:
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c30_weapon_shots.tscn -- --out=/tmp/c30
## Game time runs at 5% speed while firing so the slow software renderer
## still catches the rocket in flight and its blast.

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const ProjectileScript := preload("res://scripts/combat/projectile.gd")

var out_dir := "/tmp/c30"
var world: DeployWorld
var enemies: Array = []


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _secs(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _grab(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/c30-%s.png" % [out_dir, name])
	print("SHOT c30-%s" % name)


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(out_dir)
	GameState.save_path = "user://c30_shots_save.json"
	HubState.save_path = "user://c30_shots_hub.json"
	LootVault.save_path = "user://c30_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	GameState.deploying_junk = false
	GameState._loading = true  # skip the assembly tier gate for this staging
	for pair in [["weapon_r", "flock_pod"], ["weapon_l", "arc_caster"]]:
		GameState.add_part(pair[1])
		print("equip ", pair, " -> '", GameState.equip_id(pair[0], pair[1]), "'")
	GameState._loading = false
	world = DeployWorldScript.new()
	add_child(world)
	await _frames(10)
	world.weather.force("clear")
	world.weather.hour = 15.0
	world.weather.day_length_seconds = 1.0e9
	world.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != world.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
			(r as Node3D).visible = false
	world.player.health_mult = 100.0
	world.player.pilot_cam.set_drone_view(true)
	await _secs(2.0)
	var center := _stage(15.0)
	await _settle()
	var p := world.player

	# Rocket pod: fire at the left bot, catch it mid-flight, then the blast.
	var aim := (enemies[0] as Node3D).global_position + Vector3(0, 1.0, 0)
	Engine.time_scale = 0.05
	p.fire_weapon("weapon_r", aim)
	var rocket: Node = null
	for c in world.get_children():
		if c.get_script() == ProjectileScript:
			rocket = c
	var hit := [false]
	if rocket:
		rocket.impacted.connect(func(_pt: Vector3, robots: Array) -> void:
			hit[0] = true
			print("rocket impact, robots hit: ", robots.size()))
	for i in 6:
		await get_tree().physics_frame
	await _grab("rocket-in-flight")
	while not hit[0] and is_instance_valid(rocket):
		await get_tree().physics_frame
	await _grab("rocket-splash")
	Engine.time_scale = 1.0
	await _secs(0.6)

	# Arc Caster: hold fire on the right bot.
	var aim2 := (enemies[1] as Node3D).global_position + Vector3(0, 1.0, 0)
	Engine.time_scale = 0.05
	var holding := [true]
	var hold := func() -> void:
		while holding[0]:
			p.fire_weapon("weapon_l", aim2)
			await get_tree().physics_frame
	hold.call()
	for i in 8:
		await get_tree().physics_frame
	await _grab("arc-caster")
	holding[0] = false
	Engine.time_scale = 1.0
	print("center ", center)
	for path in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	get_tree().quit(0)


func _settle() -> void:
	for i in 12:
		await get_tree().physics_frame
	await _frames(2)


## Player at the map spawn, two posed scav bots `dist` m ahead, side by side.
func _stage(dist: float) -> Vector3:
	var origin := MapDB.v3(MapDB.get_map(world.map_id).get("spawn", [0, 72]))
	var p := world.player
	p.global_position = origin + Vector3(0, 0.3, 0)
	p.velocity = Vector3.ZERO
	p.yaw = 0.0
	p.rotation.y = 0.0
	p.pitch = -0.1
	p.heat = 0.0
	var fwd := Vector3.FORWARD
	var side := fwd.cross(Vector3.UP)
	var center := origin + fwd * dist
	for i in 2:
		var t: Dictionary = PartDB.enemy_types["scav"]
		var e := EnemyRobot.new()
		e.display_name = "Scav"
		e.health_mult = 30.0
		e.damage_mult = 0.0
		e.setup(t["loadout"], "enemy", false)
		world.add_child(e)
		e.global_position = center + side * ((i - 0.5) * 2.2) + Vector3(0, 0.3, 0)
		e.look_at(Vector3(origin.x, e.global_position.y, origin.z), Vector3.UP)
		e.set_physics_process(false)
		enemies.append(e)
	return center
