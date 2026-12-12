extends Node
## Screenshots of the gadget belt: effects mid-burst in a real Rustfield run
## (smoke, arc, frag, sentry, mine, lure, aim preview), the HUD belt widget
## and the garage panel. Needs a real renderer (not --headless), e.g.:
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver vulkan res://tests/gadgets_screenshot.tscn -- --out=/tmp/gadgets_1.png
## User args after `--`:
##   --out=/abs/path.png   composite (2x2: smoke, arc, frag, garage panel)
##   --shots=smoke,arc     which single shots to also save as <out>_<shot>.png
##                         (smoke arc frag sentry mine lure aim garage; default all)

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const GarageScript := preload("res://scripts/garage/garage.gd")

var out := "res://docs/screenshots/gadgets.png"
var world: DeployWorld
var enemies: Array = []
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
	var shots := ["smoke", "arc", "frag", "sentry", "mine", "lure", "aim", "garage"]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--shots="):
			shots = Array(a.trim_prefix("--shots=").split(","))
	GameState.save_path = "user://gadgets_screenshot_save.json"
	HubState.save_path = "user://gadgets_screenshot_hub.json"
	LootVault.save_path = "user://gadgets_screenshot_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	GameState.deploying_junk = false
	GameState.gadget_belt = GadgetStock.empty_belt()
	for id in GadgetDB.ids():
		GameState.add_gadget(String(id), 3)
	GadgetStock.load_slot(0, "shrapnel_puck", 3)
	GadgetStock.load_slot(1, "murk_canister", 2)
	GadgetStock.load_slot(2, "arc_snare", 2)
	GadgetStock.load_slot(3, "patch_nanites", 2)

	var need_world := false
	for s in shots:
		if s != "garage":
			need_world = true
	if need_world:
		await _setup_world()
		for s in shots:
			if s != "garage":
				await call("_shot_" + s)
		world.queue_free()
		await _frames(4)
	if "garage" in shots or images.size() >= 3:
		await _shot_garage()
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
	world.weather.hour = 15.0
	world.weather.day_length_seconds = 1.0e9
	world.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != world.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	world.player.health_mult = 100.0
	for r in get_tree().get_nodes_in_group("robots"):
		if r != world.player and (r as Robot).team == "player":
			(r as Node3D).visible = false  # companion bot: keep its rule label out of the shots
	for n in world.find_children("*", "", true, false):
		if n.get_script() != null and String(n.get_script().resource_path).find("companion_robot") >= 0:
			(n as Node3D).visible = false
			n.process_mode = Node.PROCESS_MODE_DISABLED
	world.player.pilot_cam.set_drone_view(true)
	await _secs(2.0)  # HUD boot sequence


## Places the player and 3 posed rogue bots `dist` m ahead (facing the player).
func _stage(origin: Vector3, yaw: float, dist: float, spread: float = 3.0) -> Vector3:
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
	var fwd := Basis(Vector3.UP, yaw) * Vector3.FORWARD
	var side := fwd.cross(Vector3.UP)
	var center := origin + fwd * dist
	var types := ["scav", "scav", "scav"]
	var keys: Array = PartDB.enemy_types.keys()
	for k in keys:
		if String(k) != "scav" and types.size() < 4:
			types[1] = String(k)
			break
	for i in 3:
		var t: Dictionary = PartDB.enemy_types[types[i]]
		var e := EnemyRobot.new()
		e.display_name = String(t.get("name", types[i]))
		e.health_mult = 30.0
		e.setup(t["loadout"], "enemy", false)
		world.add_child(e)
		e.global_position = center + side * (i - 1) * spread + fwd * (0.0 if i != 1 else 1.5) + Vector3(0, 0.3, 0)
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


func _shot_smoke() -> void:
	var o := _origin() + Vector3(6, 0, -6)
	var c := _stage(o, 0.0, 14.0)
	await _settle()
	GadgetEffects.detonate("murk_canister", world, c + Vector3(0, 0, 5), world.player)
	await _secs(2.6)
	await _grab("smoke")
	for s in get_tree().get_nodes_in_group("gadget_smoke"):
		s.queue_free()


func _shot_arc() -> void:
	var o := _origin() + Vector3(-8, 0, -4)
	var c := _stage(o, 0.0, 13.0, 2.6)
	await _settle()
	GadgetEffects.detonate("arc_snare", world, c + Vector3(0, 0, 0.5), world.player)
	await _secs(0.12)
	await _grab("arc")
	await _secs(1.5)


func _shot_frag() -> void:
	var o := _origin() + Vector3(10, 0, 2)
	var c := _stage(o, 0.0, 12.0)
	await _settle()
	GadgetEffects.detonate("shrapnel_puck", world, c + Vector3(0.5, 0, 0.5), world.player)
	await _secs(0.09)
	await _grab("frag")
	await _secs(1.5)


## Loot-only gadget signature flourish (tinted ring/sparks, Legendary second
## shockwave, Mystic light pillar). --gadget=<id>, default starfall_core.
func _shot_signature() -> void:
	var gid := "starfall_core"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--gadget="):
			gid = a.trim_prefix("--gadget=")
	var o := _origin() + Vector3(10, 0, 2)
	var c := _stage(o, 0.0, 12.0)
	await _settle()
	GadgetEffects.detonate(gid, world, c + Vector3(0.5, 0, 0.5), world.player)
	await _secs(0.25)
	await _grab("signature")
	await _secs(1.5)


func _shot_sentry() -> void:
	var o := _origin() + Vector3(-4, 0, 4)
	var c := _stage(o, 0.0, 16.0, 4.0)
	await _settle()
	for e in enemies:
		e.set_physics_process(true)
		e.process_mode = Node.PROCESS_MODE_INHERIT
		e.damage_mult = 0.0
	var b := GadgetBelt.of(world.player)
	GadgetEffects.place("sentry_pod", world.player, world.player.global_position + Vector3(1.6, 0, -2.5))
	await _secs(2.0)
	await _grab("sentry")
	for s in get_tree().get_nodes_in_group("gadget_sentries"):
		s.queue_free()
	for e in enemies:
		e.set_physics_process(false)


func _shot_mine() -> void:
	var o := _origin() + Vector3(4, 0, 8)
	_stage(o, 0.0, 30.0)
	await _settle()
	GadgetEffects.place("clamp_mine", world.player, world.player.global_position + Vector3(0, 0, -3.5))
	GadgetEffects.place("clamp_mine", world.player, world.player.global_position + Vector3(1.8, 0, -4.5))
	await _secs(1.6)
	await _grab("mine")


func _shot_lure() -> void:
	var o := _origin() + Vector3(-6, 0, 10)
	_stage(o, 0.0, 30.0)
	await _settle()
	GadgetEffects.detonate("lure_beacon", world, world.player.global_position + Vector3(0, 0, -7), world.player)
	await _secs(0.65)
	await _grab("lure")
	for s in get_tree().get_nodes_in_group("gadget_lures"):
		s.queue_free()


## Holding a throw: trajectory preview + landing ring, belt widget showing aim.
func _shot_aim() -> void:
	var o := _origin() + Vector3(2, 0, 0)
	_stage(o, 0.0, 16.0)
	world.player.pitch = -0.1
	await _settle()
	var b := GadgetBelt.of(world.player)
	b.cooldowns["murk_canister"] = 3.2
	b.select(0)
	Input.action_press("gadget_1")
	await _secs(0.4)
	await _grab("aim")
	Input.action_release("gadget_1")
	await _secs(0.2)


# ----------------------------------------------------------------- garage
func _shot_garage() -> void:
	HubState.credits = 1840
	GameState.scrap = 420
	var g: Node = GarageScript.new()
	add_child(g)
	await _frames(3)
	var p := GadgetBeltPanel.open(g)
	await _frames(2)
	p.select_slot(3)
	p.buy_gadget("sentry_pod")
	await _frames(20)
	await _grab("garage")
	g.queue_free()
	await _frames(3)


# --------------------------------------------------------------- composite
func _composite() -> void:
	var order := ["smoke", "arc", "frag", "garage"]
	var have := 0
	for k in order:
		if images.has(k):
			have += 1
	if have < 4:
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
