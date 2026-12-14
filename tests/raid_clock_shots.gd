extends Node
## Renders raid clock screenshots (D3) into a folder: a beacon closing
## (amber, flickering, HUD countdown), the same beacon dark, the full map
## with dark beacons and "Red Yard lifts only", and the raid-expired sever.
## Needs a real renderer (not --headless), e.g.:
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver vulkan res://tests/raid_clock_shots.tscn -- --dir=/tmp/raid --map=rustfield

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var w: DeployWorld
var cam: Camera3D
var dir := "/tmp/raid"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join(name))
	print("saved ", dir.path_join(name))


func _freeze_ai() -> void:
	for i in w.director.wave_armed.size():
		w.director.wave_armed[i] = false
	w.director.rivals_enabled = false
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	if w.events:
		w.events.auto_schedule = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED


## Chase view: camera behind the player, looking past it at `target`.
func _frame_on(target: Vector3, dist: float) -> void:
	var to := target - w.player.global_position
	to.y = 0.0
	var dir3 := to.normalized()
	var stand := target - dir3 * dist
	stand.y = 0.0
	w.player.global_position = stand + Vector3(0, 0.4, 0)
	w.player.velocity = Vector3.ZERO
	w.player.rotation.y = atan2(-dir3.x, -dir3.z)
	await _frames(4)
	cam.global_position = w.player.global_position - dir3 * 7.0 + Vector3(0, 3.6, 0)
	cam.look_at(target + Vector3(0, 2.2, 0), Vector3.UP)
	cam.fov = 64.0
	cam.current = true


func _run() -> void:
	var map_id := "rustfield"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
		elif a.begins_with("--map="):
			map_id = a.trim_prefix("--map=")
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://raid_clock_shots_save.json"
	GameState.new_game()
	GameState.extracts = 99
	GameState.deploy_map = map_id
	GameState.deploying_junk = false
	w = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	add_child(w)
	await _frames(10)
	w.weather.force("clear")
	w.weather.hour = 16.5
	w.weather.day_length_seconds = 1e9
	_freeze_ai()
	w.safe_timer = 0.0
	for slot in w.player.parts:
		w.player.parts[slot]["hp"] = 1e6
		w.player.parts[slot]["max_hp"] = 1e6
	cam = Camera3D.new()
	cam.far = 900.0
	w.add_child(cam)
	var rc := w.raid_clock
	var first: ExtractPoint = rc.schedule[0]["point"]
	var p := "%s-" % map_id
	if "--c121" in OS.get_cmdline_user_args():
		await _c121_shots(rc)
		get_tree().quit(0)
		return
	if "--c111" in OS.get_cmdline_user_args():
		await _c111_shots(rc, p)
		get_tree().quit(0)
		return

	# 1. Start of raid: HUD timer, all exits open.
	rc.advance(14.0)
	await _frame_on(first.global_position, 22.0)
	await _secs(0.5)
	await _save(p + "raid-01-start.png")

	# 2. First beacon closing: amber beam, countdown, warning banner.
	rc.advance(rc.remaining - float(rc.schedule[0]["at"]) - 42.0)
	await _frame_on(first.global_position, 16.0)
	await _secs(0.4)
	first._beam.visible = true  # catch the flicker "on"
	await _save(p + "raid-02-beacon-closing.png")

	# 3. Beacon dark: CLOSED, banner with exits left.
	rc.advance(43.0)
	await _frame_on(first.global_position, 16.0)
	await _secs(0.4)
	await _save(p + "raid-03-beacon-closed.png")

	# 4. Second beacon closing, seen on the full map.
	rc.advance(rc.remaining - float(rc.schedule[1]["at"]) - 25.0)
	await _frames(2)
	w.minimap.set_full_open(true)
	await _secs(0.4)
	await _save(p + "raid-04-map-closing.png")
	w.minimap.set_full_open(false)

	# 5. Outer Yard offline: HUD + full map.
	rc.advance(rc.remaining - rc.outer_offline_at() + 1.0)
	await _frame_on(first.global_position, 18.0)
	await _secs(0.4)
	await _save(p + "raid-05-outer-offline.png")
	w.minimap.set_full_open(true)
	await _secs(0.4)
	await _save(p + "raid-06-map-red-only.png")
	w.minimap.set_full_open(false)

	# 6. Last lift call, then too late (playtest 2, RAID-1), at a Red Yard lift.
	var lift: ExtractPoint = null
	for e in w.extract_points:
		if e.mode == "call_in" and (lift == null or e.call_seconds < lift.call_seconds):
			lift = e
	rc.advance(rc.remaining - rc.lift_need() - 22.0)
	await _frame_on(lift.global_position, 16.0)
	await _secs(0.5)
	await _save(p + "raid-07-last-lift-call.png")
	rc.advance(24.0)
	await _frame_on(lift.global_position, 16.0)
	await _secs(0.5)
	await _save(p + "raid-08-too-late-banner.png")
	w.banner_timer = 0.01
	await _frame_on(lift.global_position, 0.5)
	cam.global_position = lift.global_position + Vector3(0, 4.0, 9.0)
	cam.look_at(lift.global_position + Vector3(0, 3.0, 0), Vector3.UP)
	await _secs(0.5)
	await _save(p + "raid-09-too-late-on-pad.png")
	rc.advance(rc.remaining + 1.0)
	await _secs(0.6)
	await _save(p + "raid-10-expired.png")
	get_tree().quit(0)


## C111 (playtest 2 RAID-1/2): raid-clock news is never lost mid-extract,
## the last beacon to go dark is named, and a lift call shows the deadline.
func _c111_shots(rc: RaidClock, p: String) -> void:
	var first: ExtractPoint = rc.schedule[0]["point"]
	var second: ExtractPoint = rc.schedule[1]["point"]
	# 1. Extracting on the second beacon while the first goes dark.
	rc.advance(rc.remaining - float(rc.schedule[0]["at"]) - 2.0)
	await _frame_on(second.global_position, 0.3)
	cam.global_position = second.global_position + Vector3(0, 5.0, 10.0)
	cam.look_at(second.global_position + Vector3(0, 2.0, 0), Vector3.UP)
	await _secs(1.0)
	rc.advance(2.5)
	await _secs(0.6)
	await _save(p + "c111-closed-during-extract.png")
	# 2. Step off: the full CLOSED banner.
	await _frame_on(second.global_position, 12.0)
	await _secs(0.5)
	await _save(p + "c111-closed-after-hold.png")
	# 3. Last beacon dark: the offline banner names it.
	rc.advance(rc.remaining - rc.outer_offline_at() + 0.5)
	var last: ExtractPoint = rc.schedule[rc.schedule.size() - 1]["point"]
	await _frame_on(last.global_position, 16.0)
	await _secs(0.5)
	await _save(p + "c111-offline-names-last.png")
	# 4. A lift call late in the raid: ETA next to the link deadline.
	var lift: ExtractPoint = null
	for e in w.extract_points:
		if e.mode == "call_in" and (lift == null or e.call_seconds < lift.call_seconds):
			lift = e
	rc.advance(rc.remaining - 150.0)
	w.banner_timer = 0.01
	await _frames(2)
	await _frame_on(lift.global_position, 0.3)
	cam.global_position = lift.global_position + Vector3(0, 5.0, 11.0)
	cam.look_at(lift.global_position + Vector3(0, 3.0, 0), Vector3.UP)
	await _secs(0.6)
	await _save(p + "c111-lift-call-deadline.png")


## C121 (playtest 2 RAID-4/8/13): labelled pips + time of day in the HUD,
## beacon close times on the full map, the timeout reason on the debrief.
func _c121_shots(rc: RaidClock) -> void:
	var first: ExtractPoint = rc.schedule[0]["point"]
	# 1. HUD: labelled pips, the first beacon in its 60 s warning, "local" time of day.
	rc.advance(rc.remaining - float(rc.schedule[0]["at"]) - 44.0)
	await _frame_on(first.global_position, 16.0)
	await _secs(0.5)
	await _save("c121-hud-pips-warning.png")
	# 2. Full map after the first beacon went dark: close time per beacon.
	rc.advance(48.0)
	w.banner_timer = 0.01
	await _frames(2)
	w.minimap.set_full_open(true)
	await _secs(0.4)
	await _save("c121-map-close-times.png")
	w.minimap.set_full_open(false)
	# 3. Timeout: the debrief says why the link was severed.
	rc.advance(rc.remaining + 1.0)
	await _secs(RunEndScreen.OPEN_DELAY + 1.2)
	await _save("c121-debrief-timer-expired.png")
	print("LAST RUN: ", GameState.last_report)
