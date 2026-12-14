extends Node
## C31 scan card screenshots: the card beside the crosshair on an Outer Yard
## bot with the starter rifle + saw (scissors on limbs), after a leg hit,
## with an ion laser + spade claw (energy core EFFECTIVE, claw finisher
## scissors dimmed), and with weak optics (bars only).
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 --resolution 1280x720 res://tests/c31_scan_shots.tscn -- --dir=/tmp/c31

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var w: DeployWorld
var dir := "/tmp/c31"
var tag := ""


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("c31-%s%s.png" % [name, tag]))
	print("saved ", dir.path_join("c31-%s%s.png" % [name, tag]), " ", img.get_size())


func _aim_at(foe: Robot, slot: String, dist: float) -> void:
	var p := w.player
	var cam := p.camera
	var fwd := -cam.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	foe.global_position = p.global_position + fwd * dist
	foe.global_position.y = p.global_position.y
	foe.look_at(p.global_position, Vector3.UP)
	foe.rotate_y(PI)
	await _frames(3)
	var y := (foe.pivots[slot] as Node3D).global_position.y if foe.pivots.has(slot) else foe.chest_point().y
	p.pitch = atan2(y - cam.global_position.y, dist)
	await _frames(6)


## Something in the live yard (burning, hazards) keeps chipping the target
## while the slow software renderer works; top it back up between shots.
func _patch(foe: Robot) -> void:
	for slot in foe.parts:
		var p: Dictionary = foe.parts[slot]
		if not p["destroyed"]:
			p["hp"] = maxf(float(p["hp"]), float(p["max_hp"]) * 0.7)


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
		elif a.begins_with("--size="):
			var p := a.trim_prefix("--size=").split("x")
			DisplayServer.window_set_size(Vector2i(int(p[0]), int(p[1])))
			tag = "-" + a.trim_prefix("--size=")
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://c31_shots_save.json"
	GameState.new_game()
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
	w = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	add_child(w)
	await _frames(20)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	w.events.auto_schedule = false
	var foe: Robot = null
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
			if foe == null and r is Robot and (r as Robot).team != "player" and (r as Robot).parts.has("legs"):
				foe = r
	w.weather.force("clear")
	w.hud.boot_t = 0.0
	w.player.controls_enabled = false
	if foe == null:
		printerr("no enemy found")
		get_tree().quit(1)
		return
	# A DISABLED body leaves the physics space (hitboxes too), so the target
	# stays enabled with its own processing stopped.
	foe.process_mode = Node.PROCESS_MODE_INHERIT
	for n in [foe] + foe.get_children():
		(n as Node).set_process(false)
		(n as Node).set_physics_process(false)

	# 1. Starter rifle + saw, aiming at the chassis.
	await _aim_at(foe, "chassis", 7.0)
	await _frames(6)
	print("card visible ", w.hud.scan_card.visible, " aimed ", w.hud.scan_card.aimed_slot)
	await _save("scan-starter")

	# 2. Legs and left arm chewed up.
	foe.take_hit("legs", float(foe.parts["legs"]["max_hp"]) * 0.55, "kinetic", null)
	if foe.parts.has("weapon_l"):
		foe.take_hit("weapon_l", 99999.0, "kinetic", null)
	await _frames(8)
	await _save("scan-damaged")

	# 3. Energy laser + kinetic claw (finisher cuts): aim at the head (or chassis).
	var lo := w.player.loadout.duplicate()
	lo["weapon_l"] = "ion_laser"
	lo["weapon_r"] = "spade_claw"
	w.player.refit(lo, {})
	await _frames(6)
	await _aim_at(foe, "head" if foe.parts.has("head") else "chassis", 7.0)
	_patch(foe)
	await _frames(6)
	await _save("scan-laser-claw")

	# 4. Weak optics: bars only.
	w.player.stats["scanner_mult"] = 0.6
	_patch(foe)
	await _frames(4)
	await _save("scan-weak-optics")
	get_tree().quit(0)
