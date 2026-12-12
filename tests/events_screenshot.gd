extends Node
## Renders raid event screenshots: supply drop falling, supply drop landed,
## the hauler convoy and the hacking overlay, composited 2x2 into one image.
## Needs a real renderer (not --headless), e.g.:
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver vulkan res://tests/events_screenshot.tscn -- --out=/tmp/events_1.png
## User args after `--`:  --out=path.png (composite)  --hack_out=path.png (full-size hacking shot)
##   --tiles=/tmp/dir (also save each tile)

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var w: DeployWorld
var cam: Camera3D


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _grab() -> Image:
	await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()


func _look(from: Vector3, at: Vector3, fov: float = 62.0) -> void:
	cam.global_position = from
	cam.look_at(at, Vector3.UP)
	cam.fov = fov
	cam.current = true


func _show_hud(on: bool) -> void:
	w.hud.visible = on
	for c in w.hud.get_children():
		if c is CanvasItem:
			(c as CanvasItem).visible = on


func _freeze_ai() -> void:
	for i in w.director.wave_armed.size():
		w.director.wave_armed[i] = false
	w.director.rivals_enabled = false
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED


func _tough() -> void:
	for slot in w.player.parts:
		w.player.parts[slot]["hp"] = 1e6
		w.player.parts[slot]["max_hp"] = 1e6


func _run() -> void:
	var out := "/tmp/events_1.png"
	var hack_out := ""
	var tiles := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--hack_out="):
			hack_out = a.trim_prefix("--hack_out=")
		elif a.begins_with("--tiles="):
			tiles = a.trim_prefix("--tiles=")
	GameState.save_path = "user://events_shot_save.json"
	GameState.new_game()
	GameState.deploying_junk = false
	RaidEvents.force_seed = 777
	w = DeployWorldScript.new()
	add_child(w)
	await _frames(10)
	w.events.auto_schedule = false
	w.weather.force("clear")
	w.weather.hour = 15.5
	w.weather.day_length_seconds = 1e9
	_freeze_ai()
	_tough()
	cam = Camera3D.new()
	cam.far = 900.0
	w.add_child(cam)
	await _frames(5)

	var shots: Array = []

	# 1. Supply drop falling on its smoke trail.
	var drop := w.events.start_event("supply_drop", "outer") as SupplyDropEvent
	var site := drop.site
	var away := _open_dir(site)
	w.player.global_position = site + away * 26.0 + Vector3(0, 0.4, 0)
	w.player.yaw = atan2(away.x, away.z)
	_show_hud(false)
	await _secs(4.6)
	var podp := drop.pod.global_position
	_look(_clear_cam(site + away * 55.0 + Vector3(0, 2.5, 0), podp + Vector3(0, 8.0, 0), away), podp.lerp(site, 0.55), 60.0)
	await _frames(3)
	shots.append(await _grab())
	print("drop falling: pod at %.0f m" % drop.pod.position.y)

	# 2. Landed pod with its flare (player robot beside it for scale).
	drop.fall_t = drop.fall_seconds
	await _secs(4.0)
	var side := away.cross(Vector3.UP)
	w.player.global_position = site + away * 4.0 + side * 3.0 + Vector3(0, 0.4, 0)
	w.player.rotation.y = atan2(-(site - w.player.global_position).x, -(site - w.player.global_position).z)
	await _secs(1.0)
	_look(site + away * 11.0 + side * -4.0 + Vector3(0, 3.6, 0), site + Vector3(0, 2.0, 0), 60.0)
	_show_hud(false)
	await _frames(3)
	shots.append(await _grab())

	# 3. Hauler convoy on the road.
	var hv := w.events.start_event("hauler_convoy", "outer") as HaulerConvoyEvent
	_hv = hv
	await _frames(2)
	for e in hv.escorts:
		(e as Node).process_mode = Node.PROCESS_MODE_INHERIT
		(e as Node).set_physics_process(false)  # parked: ride along in formation
	await _secs(4.0)
	var hp := hv.hauler.global_position
	var fwd := -hv.hauler.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var hs := fwd.cross(Vector3.UP)
	w.player.global_position = hp + fwd * 18.0 + hs * 8.0 + Vector3(0, 0.4, 0)
	hv.tick(1.0)
	await _frames(2)
	_look(_clear_view(hp, fwd, hs), hp + fwd * -3.0 + Vector3(0, 1.8, 0), 62.0)
	_show_hud(false)
	await _frames(3)
	shots.append(await _grab())

	# 4. Hacking overlay in the headset view, HUD on.
	var t: HackTerminal = null
	var bd := INF
	for term in w.events.terminals:
		var d := (term as Node3D).global_position.distance_to(hp)
		if (term as HackTerminal).state == "ready" and d < bd:
			bd = d
			t = term
	var front := t.global_transform.basis.z
	w.player.global_position = t.global_position + front * 3.4 + Vector3(0, 0.4, 0)
	w.player.yaw = atan2(front.x, front.z)
	w.player.pitch = -0.12
	w.player.rotation.y = w.player.yaw
	cam.current = false
	w.player.camera.current = true
	_show_hud(true)
	await _secs(0.6)
	w.events.start_hack(t)
	var ov := w.events.overlay
	await _secs(0.5)
	# Burn one cell so the shot shows every state.
	ov.angle = (float(ov.lit[0]) + 0.5) * TAU / ov.segments
	ov.press()
	ov.angle = (float(ov.lit[0]) + 0.5) * TAU / ov.segments - 0.9
	ov.misses = 1
	w.log_msg("Jacked into %s. Lock the lit cells." % t.display_name)
	await _frames(3)
	var hack_img := await _grab()
	shots.append(hack_img)
	if hack_out != "":
		hack_img.save_png(hack_out)
		print("saved ", hack_out)

	var tw := 800
	var th := 450
	var comp := Image.create(tw * 2, th * 2, false, Image.FORMAT_RGBA8)
	for i in shots.size():
		var img: Image = shots[i]
		img.convert(Image.FORMAT_RGBA8)
		if tiles != "":
			img.save_png("%s/events_tile_%d.png" % [tiles, i])
		var small := img.duplicate() as Image
		small.resize(tw, th, Image.INTERPOLATE_LANCZOS)
		comp.blit_rect(small, Rect2i(0, 0, tw, th), Vector2i((i % 2) * tw, (i / 2) * th))
	comp.save_png(out)
	print("saved ", out, " ", comp.get_size())
	RaidEvents.force_seed = 0
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameState.save_path))
	get_tree().quit(0)


## A camera spot ahead of and beside the hauler with nothing between it and
## the hauler (tries both sides and a few distances).
func _clear_view(hp: Vector3, fwd: Vector3, hs: Vector3) -> Vector3:
	var space := w.get_world_3d().direct_space_state
	var at := hp + Vector3(0, 2.0, 0)
	for d in [[13.0, 9.0], [13.0, -9.0], [16.0, 5.0], [16.0, -5.0], [10.0, 6.0], [10.0, -6.0], [20.0, 2.0]]:
		var from: Vector3 = hp + fwd * float(d[0]) + hs * float(d[1]) + Vector3(0, 4.5, 0)
		var q := PhysicsRayQueryParameters3D.create(from, at)
		q.exclude = [hv_rid(), w.player.get_rid()]
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			return from
	return hp + fwd * 13.0 + hs * 9.0 + Vector3(0, 4.5, 0)


var _hv: HaulerConvoyEvent


## Slides the camera sideways around the site until nothing blocks the view
## of the target (lamp posts and buildings near the lens).
func _clear_cam(from: Vector3, at: Vector3, away: Vector3) -> Vector3:
	var space := w.get_world_3d().direct_space_state
	var side := away.cross(Vector3.UP)
	for k in [0.0, 4.0, -4.0, 8.0, -8.0, 12.0, -12.0]:
		var p: Vector3 = from + side * float(k)
		var q := PhysicsRayQueryParameters3D.create(p, at)
		q.exclude = [w.player.get_rid()]
		if space.intersect_ray(q).is_empty():
			# also keep a lamp post from filling the frame: probe a small cone
			var q2 := PhysicsRayQueryParameters3D.create(p, p.lerp(at, 0.25) + side * 2.0)
			q2.exclude = q.exclude
			if space.intersect_ray(q2).is_empty():
				return p
	return from


func hv_rid() -> RID:
	return _hv.hauler.get_rid() if _hv and is_instance_valid(_hv.hauler) else RID()


## A direction from the site with open ground (no building within 30 m).
func _open_dir(site: Vector3) -> Vector3:
	for i in 16:
		var a := i * TAU / 16.0
		var d := Vector3(cos(a), 0, sin(a))
		var ok := true
		for k in [8.0, 16.0, 26.0, 34.0]:
			if not RaidEventDB.is_open(w.world_info, site + d * k, 1.5):
				ok = false
				break
		if ok:
			return d
	return Vector3.BACK
