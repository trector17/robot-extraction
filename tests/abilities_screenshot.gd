extends Node
## Screenshots of the core abilities mid-effect in a real Rustfield run, with
## the HUD ability widget. Needs a real renderer (not --headless), e.g.:
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver vulkan res://tests/abilities_screenshot.tscn -- --out=/tmp/abilities_1.png
## User args after `--`:
##   --out=/abs/path.png   composite (2x2: bulwark, pulse, purge, ping)
##   --shots=bulwark,ping  which single shots to also save as <out>_<shot>.png
##                         (bulwark pulse purge ping blink mend magnet overclock; default all)

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const PickupScript := preload("res://scripts/yard/pickup.gd")

var out := "res://docs/screenshots/abilities.png"
var world: DeployWorld
var enemies: Array = []
var props: Array = []
var images: Dictionary = {}


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _grab(shot: String) -> Image:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	images[shot] = img
	var base := ProjectSettings.globalize_path(out).get_basename()
	img.save_png("%s_%s.png" % [base, shot])
	print("saved shot ", shot)
	return img


func _run() -> void:
	var shots := ["bulwark", "pulse", "purge", "ping", "blink", "mend", "magnet", "overclock"]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--shots="):
			shots = Array(a.trim_prefix("--shots=").split(","))
	GameState.save_path = "user://abilities_screenshot_save.json"
	HubState.save_path = "user://abilities_screenshot_hub.json"
	LootVault.save_path = "user://abilities_screenshot_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	GameState.deploying_junk = false
	await _setup_world()
	for s in shots:
		await call("_shot_" + s)
		_clear_props()
		await _cleanup()
	_composite()
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	get_tree().quit(0)


# ------------------------------------------------------------------ world
func _setup_world() -> void:
	world = DeployWorldScript.new()
	add_child(world)
	await _frames(10)
	world.weather.force("clear")
	world.weather.hour = 16.0
	world.weather.day_length_seconds = 1.0e9
	world.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != world.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	world.player.health_mult = 100.0
	for n in world.find_children("*", "", true, false):
		if n.get_script() != null and String(n.get_script().resource_path).find("companion_robot") >= 0:
			(n as Node3D).visible = false
			n.process_mode = Node.PROCESS_MODE_DISABLED
	world.player.pilot_cam.set_drone_view(true)
	await _secs(2.0)  # HUD boot sequence


func _ability(id: String) -> CoreAbility:
	var p := world.player
	var old := CoreAbility.of(p)
	if old:
		for k in old.active.keys():
			old.end_effect(String(k))
		p.remove_child(old)
		old.free()
	var a := CoreAbility.attach(p, id, 1.1)
	return a


## Places the player and posed rogue bots `dist` m ahead (facing the player).
func _stage(origin: Vector3, yaw: float, dist: float, spread: float = 3.0, count: int = 3, types: Array = ["scav", "patrol", "scav"]) -> Vector3:
	for e in enemies:
		if is_instance_valid(e):
			e.queue_free()
	enemies.clear()
	var p := world.player
	p.global_position = origin + Vector3(0, 0.3, 0)
	p.velocity = Vector3.ZERO
	p.yaw = yaw
	p.rotation.y = yaw
	p.pitch = -0.12
	p.heat = 0.0
	var fwd := Basis(Vector3.UP, yaw) * Vector3.FORWARD
	var side := fwd.cross(Vector3.UP)
	var center := origin + fwd * dist
	for i in count:
		var tid := String(types[i % types.size()])
		var t: Dictionary = PartDB.enemy_types[tid]
		var e := EnemyRobot.new()
		e.display_name = String(t.get("name", tid))
		e.health_mult = 30.0
		e.damage_mult = 0.0
		e.setup(t["loadout"], "enemy", false)
		world.add_child(e)
		var off := (i - (count - 1) * 0.5) * spread
		e.global_position = center + side * off + fwd * (0.0 if i % 2 == 0 else 1.2) + Vector3(0, 0.3, 0)
		e.look_at(Vector3(origin.x, e.global_position.y, origin.z), Vector3.UP)
		e.set_physics_process(false)
		enemies.append(e)
	return center


func _origin() -> Vector3:
	return MapDB.v3(MapDB.get_map(world.map_id).get("spawn", [0, 72]))


func _settle() -> void:
	for i in 12:
		await get_tree().physics_frame
	await _frames(2)


func _clear_props() -> void:
	for n in props:
		if is_instance_valid(n):
			n.queue_free()
	props.clear()


## Ends lasting effects so they don't bleed into the next shot.
func _cleanup() -> void:
	var a := CoreAbility.of(world.player)
	if a:
		for k in a.active.keys():
			a.end_effect(String(k))
	for n in get_tree().get_nodes_in_group("ability_fields"):
		n.queue_free()
	for n in world.player.find_children("PingMarker", "", true, false):
		n.queue_free()
	for e in enemies:
		if is_instance_valid(e):
			for m in (e as Node).find_children("PingMarker", "", true, false):
				m.queue_free()
	await _secs(1.8)


func _wall(pos: Vector3, size: Vector3, yaw: float = 0.0) -> void:
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	sb.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.42, 0.38, 0.33)
	m.roughness = 0.9
	mi.material_override = m
	sb.add_child(mi)
	world.add_child(sb)
	sb.global_position = pos
	sb.rotation.y = yaw
	props.append(sb)


# ------------------------------------------------------------------ shots
func _shot_bulwark() -> void:
	var o := _origin() + Vector3(6, 0, -6)
	_stage(o, 0.0, 12.0, 3.5)
	await _settle()
	var a := _ability("bulwark")
	a.try_use()
	await _secs(0.5)
	var p := world.player
	for k in 3:
		for e in enemies:
			p.take_hit("chassis", 9.0, "kinetic", e)
			(e as Robot).fire_weapon("weapon_l", p.chest_point() + Vector3(randf_range(-0.6, 0.6), randf_range(-0.2, 0.4), 0))
		await _secs(0.12)
	await _secs(0.04)
	await _grab("bulwark")
	for e in enemies:
		(e as Robot).release_all_weapons()


func _shot_pulse() -> void:
	var o := _origin() + Vector3(-8, 0, -4)
	var p := world.player
	_stage(o, 0.0, 4.5, 3.4, 4, ["scav", "patrol", "scav", "brute"])
	# Put two of them around the sides so the ring reads as radial.
	(enemies[0] as Node3D).global_position = o + Vector3(-4.5, 0.3, -1.0)
	(enemies[3] as Node3D).global_position = o + Vector3(4.5, 0.3, -1.5)
	p.pitch = -0.32
	await _settle()
	var a := _ability("shock_pulse")
	for e in enemies:
		(e as Node).set_physics_process(true)
	a.try_use()
	await _secs(0.12)
	await _grab("pulse")
	await _secs(0.6)
	for e in enemies:
		(e as Node).set_physics_process(false)


func _shot_purge() -> void:
	var o := _origin() + Vector3(10, 0, 2)
	_stage(o, 0.0, 6.5, 2.6)
	await _settle()
	var p := world.player
	p.heat = 92.0
	p.pitch = -0.3
	await _frames(4)
	var a := _ability("heat_purge")
	a.try_use()
	await _secs(0.14)
	await _grab("purge")
	await _secs(1.0)


func _shot_ping() -> void:
	var o := _origin() + Vector3(-4, 0, 6)
	_stage(o, 0.0, 26.0, 7.0, 4, ["scav", "patrol", "sentinel", "brute"])
	# A wall between you and them: the markers draw through it.
	_wall(o + Vector3(0, 2.5, -14), Vector3(30, 5, 1.2))
	var p := world.player
	p.pitch = -0.05
	await _settle()
	var a := _ability("echo_ping")
	a.try_use()
	await _secs(0.45)
	await _grab("ping")


func _shot_blink() -> void:
	var o := _origin() + Vector3(2, 0, 10)
	_stage(o, 0.0, 22.0, 4.0)
	var p := world.player
	p.global_position = o + Vector3(-5, 0.3, 4)
	await _settle()
	var a := _ability("phase_step")
	a.try_use("", Vector3(1, 0, -0.35).normalized())
	await _secs(0.07)
	await _grab("blink")
	await _secs(0.5)


func _shot_mend() -> void:
	var o := _origin() + Vector3(-10, 0, 12)
	_stage(o, 0.0, 30.0)
	var p := world.player
	p.pitch = -0.38
	for s in p.parts:
		p.parts[s]["hp"] = float(p.parts[s]["max_hp"]) * 0.5
	await _settle()
	var a := _ability("mend_field")
	a.try_use()
	await _secs(1.2)
	await _grab("mend")


func _shot_magnet() -> void:
	var o := _origin() + Vector3(8, 0, 14)
	_stage(o, 0.0, 40.0)
	var p := world.player
	p.pitch = -0.3
	var ids := ["scrap_rifle", "buzz_saw", "ion_laser", "walker_legs", "reactor_core"]
	for i in ids.size():
		var pk := PickupScript.new()
		pk.setup(String(ids[i]))
		world.add_child(pk)
		var ang := -PI * 0.5 + (i - 2) * 0.45
		pk.global_position = o + Vector3(cos(ang), 0, sin(ang)) * (9.0 + i * 1.5) + Vector3(0, 0.6, 0)
		props.append(pk)
	await _settle()
	var a := _ability("magnet_lure")
	a.try_use()
	await _secs(0.35)
	await _grab("magnet")
	await _secs(2.5)


func _shot_overclock() -> void:
	var o := _origin() + Vector3(0, 0, 18)
	_stage(o, 0.0, 16.0, 4.0)
	await _settle()
	var a := _ability("overclock")
	a.try_use()
	var p := world.player
	var aim := (enemies[1] as Node3D).global_position + Vector3(0, 1.2, 0)
	for i in 30:
		p.fire_weapon("weapon_l", aim)
		await get_tree().physics_frame
	await _grab("overclock")
	p.release_all_weapons()


# --------------------------------------------------------------- composite
func _composite() -> void:
	var order := ["bulwark", "pulse", "purge", "ping"]
	for k in order:
		if not images.has(k):
			return
	var w := 1600
	var h := 900
	var comp := Image.create(w, h, false, Image.FORMAT_RGBA8)
	comp.fill(Color(0.05, 0.05, 0.06))
	for i in 4:
		var img: Image = (images[order[i]] as Image).duplicate()
		img.convert(Image.FORMAT_RGBA8)
		img.resize(w / 2 - 4, h / 2 - 4, Image.INTERPOLATE_LANCZOS)
		comp.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i((i % 2) * (w / 2) + 2, (i / 2) * (h / 2) + 2))
	comp.save_png(ProjectSettings.globalize_path(out))
	print("saved composite ", out)
