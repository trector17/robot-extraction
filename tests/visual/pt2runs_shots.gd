extends Node
## Playtest 2 LOW polish (raid / newbie / ring runs) screenshots at 1366x768:
##   pt2runs-dark-beacon:   standing on a beacon the raid clock closed (RAID-11)
##   pt2runs-quit-outer:    the Outer Yard quit confirm title (RAID-12)
##   pt2runs-death-banner:  LINK SEVERED banner listing lost valuables (NEWBIE-11)
##   pt2runs-ring-rival:    Ranked Ring terminal, drawn rival's full build (RING-16)
## Run: VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1920x1080x24" \
##   godot --rendering-driver opengl3 --path . res://tests/visual/pt2runs_shots.tscn -- --dir=/tmp/pt2runs

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const HubScript := preload("res://scripts/hub/hub.gd")

var dir := "/tmp/pt2runs"
var only := ""  # --only=raid / --only=ring


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("pt2runs-%s.png" % name))
	print("saved ", dir.path_join("pt2runs-%s.png" % name), " ", img.get_size())


func _world() -> DeployWorld:
	GameState.deploy_map = "rustfield"
	var w: DeployWorld = DeployWorldScript.new()
	w.set_meta("seed", 4242)
	add_child(w)
	await _frames(20)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	w.events.auto_schedule = false
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.weather.force("clear")
	w.hud.boot_t = 0.0
	return w


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=")
	DisplayServer.window_set_size(Vector2i(1366, 768))
	DirAccess.make_dir_recursive_absolute(dir)
	GameState.save_path = "user://pt2runs_shots_save.json"
	HubState.save_path = "user://pt2runs_shots_hub.json"
	LootVault.save_path = "user://pt2runs_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	HubState.profile["created"] = true
	HubState.profile["callsign"] = "Nox-58"

	if only != "ring":
		await _raid_shots()
	if only != "raid":
		await _ring_shot()
	get_tree().quit()


func _raid_shots() -> void:
	# 1. A dark beacon.
	var w := await _world()
	var beacon: ExtractPoint = null
	for p in w.extract_points:
		if p.zone != "red" and p.kind == "" and p.mode != "call_in":
			beacon = p
			break
	w.raid_clock.advance(w.raid_clock.remaining - float(w.raid_clock.schedule[0]["at"]) + 0.5)
	for p in w.extract_points:
		if p.is_closed():
			beacon = p
			break
	beacon.close_for_good()
	w.player.global_position = beacon.global_position + Vector3(0, 0.4, 0)
	w.player.velocity = Vector3.ZERO
	await _frames(30)
	w.hud.center_text = ""
	w.banner_timer = 0.0
	await _frames(5)
	print("prompt: ", w.player.prompt_text)
	await _save("dark-beacon")

	# 2. Esc > Quit to desktop in the Outer Yard.
	PauseMenu.open()
	PauseMenu._quit_button.pressed.emit()
	await _frames(10)
	await _save("quit-outer")
	PauseMenu.close()
	await _frames(5)

	# 3. Death with valuables in the bag.
	LootVault.run_add_item("old_battery")
	LootVault.run_add_item("brass_fittings")
	w.player.cargo_scrap = 6
	w.end_run(false)
	await _frames(2)  # the banner, before the debrief opens over it
	await _save("death-banner")
	w.queue_free()
	await _frames(10)


func _ring_shot() -> void:
	# 4. Ranked Ring terminal with a sealed bout.
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(10)
	var arena: Node3D = hub.module("arena")
	arena.auto_card = false
	if arena.is_live():
		arena.playback.skip()
	HubState.change("credits", 800, "test")
	arena.terminal.focus()
	await _frames(20)
	arena.submit_ranked(11, 0)
	arena.terminal.refresh()
	await _frames(25)
	await _save("ring-rival")
