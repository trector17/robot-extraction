extends Node
## C100 screenshots: your companion trailing the pilot across the Plaza,
## watching the Ring's big screen beside you, and the [E] pet reaction.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1920x1080x24" \
##     godot --path . --resolution 1600x900 res://tests/visual/c100_shots.tscn -- --shot=follow --out=/abs/x.png
## Shots: follow, ring, pet.

const HubScript := preload("res://scripts/hub/hub.gd")


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
	await get_tree().process_frame


func _save(out: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out, " ", img.get_size())
	get_tree().quit(0)


## Drives the pilot along pts (its own physics paused), facing the way it walks.
func _walk(hub: Hub, pts: Array, speed: float = 4.2) -> void:
	var p := hub.pilot
	p.set_physics_process(false)
	var dt := 1.0 / float(Engine.physics_ticks_per_second)
	for target: Vector3 in pts:
		var budget := 2000
		while Vector2(target.x - p.global_position.x, target.z - p.global_position.z).length() > 0.05 and budget > 0:
			budget -= 1
			var to := Vector3(target.x - p.global_position.x, 0, target.z - p.global_position.z)
			p.global_position += to.normalized() * minf(to.length(), speed * dt)
			p.velocity = to.normalized() * speed
			p.model_root.rotation.y = atan2(-to.x, -to.z)
			p.anim_t += dt
			PilotModel.animate(p.model_parts, p.anim_t, 1.0)
			await get_tree().physics_frame
	p.velocity = Vector3.ZERO
	p.set_physics_process(true)


func _cam(hub: Hub, eye: Vector3, at: Vector3, fov: float = 55.0) -> void:
	var cam := Camera3D.new()
	hub.add_child(cam)
	cam.global_transform = Hub.view(eye, at)
	cam.fov = fov
	cam.current = true


func _run() -> void:
	var shot := "follow"
	var out := "/tmp/shot.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
	GameState.save_path = "user://c100_shots_save.json"
	HubState.set("save_path", "user://c100_shots_hub.json")
	GameState.new_game()
	HubState.new_game()
	HubState.profile["created"] = true
	var c := CompanionData.ensure_default()
	c["frame"] = "spark_hound"
	c["enabled"] = true
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(10)
	hub.pilot.controls_enabled = false
	var bot: HubCompanion = hub.module("companion").get("bot")
	match shot:
		"ring":
			hub.pilot.global_position = Vector3(1.2, 0, -22)
			bot.blink()
			await _frames(4)
			await _walk(hub, [Vector3(1.2, 0, -26.0), Vector3(3.0, 0, -29.0)], 3.0)
			hub.pilot.model_root.rotation.y = 0.0
			await _frames(140)
			bot.ping()
			await _frames(12)
			var bp := bot.global_position
			_cam(hub, bp + Vector3(1.0, 1.3, 2.4), bp + Vector3(-1.5, 3.2, -14), 62)
		"pet":
			hub.pilot.global_position = Vector3(-6, 0, -3)
			bot.blink()
			await _frames(90)
			var bp := bot.global_position
			hub.pilot.global_position = bp + Vector3(0, 0, -1.1)
			hub.pilot.model_root.rotation.y = PI   # facing +Z, at the bot
			await _frames(4)
			bot.pet()
			await _frames(9)
			_cam(hub, bp + Vector3(3.4, 1.7, 2.2), bp + Vector3(0, 0.8, -0.5), 50)
		_:
			hub.pilot.global_position = Vector3(15, 0, 12)
			bot.blink()
			await _frames(4)
			await _walk(hub, [Vector3(15, 0, 2), Vector3(8, 0, -10), Vector3(3, 0, -13)], 4.2)
			await _frames(10)
			# Side-on view of the pair, a little ahead of them.
			var pp := hub.pilot.global_position
			var bp := bot.global_position
			var mid := (pp + bp) * 0.5
			var along := Vector3(pp.x - bp.x, 0, pp.z - bp.z).normalized()
			var side := along.cross(Vector3.UP).normalized()
			_cam(hub, mid + side * 4.2 + along * 1.6 + Vector3(0, 1.5, 0), mid + Vector3(0, 0.7, 0), 55)
	await _frames(2)
	await _save(out)
