extends Node
## C25 screenshots: an in-run first-time tip card (raid clock, Red Yard gate),
## the pause menu's Field Manual, and the Pilot Bay PA speaking a hub tip.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --rendering-driver opengl3 res://tests/c25_tips_shots.tscn -- --dir=/tmp/c25

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const HubScript := preload("res://scripts/hub/hub.gd")

var dir := "/tmp/c25"


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(dir.path_join("c25-%s.png" % name))
	print("saved ", dir.path_join("c25-%s.png" % name), " ", img.get_size())


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
	DirAccess.make_dir_recursive_absolute(dir)
	DisplayServer.window_set_size(Vector2i(1600, 900))
	GameState.save_path = "user://c25_shots_save.json"
	HubState.save_path = "user://c25_shots_hub.json"
	LootVault.save_path = "user://c25_shots_vault.json"
	GameState.new_game()
	HubState.new_game()
	HubState.profile["created"] = true
	LootVault.new_game()
	GameState.deploy_map = "rustfield"
	GameState.deploying_junk = false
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
	var t: FieldTips = w.hud.get_node("FieldTips")
	t.show_tip("raid_clock")
	await _frames(30)
	await _save("tip-raid-clock")
	# Red Yard gate mouth
	var gate: Node3D = w.red_gates[0]
	w.player.global_position = gate.global_position + Vector3(0, 0.3, 9.0)
	w.player.rotation.y = 0.0
	w.player.velocity = Vector3.ZERO
	t._hide()
	await _frames(10)
	t.show_tip("red_gate")
	await _frames(30)
	await _save("tip-red-gate")
	# Field Manual
	PauseMenu.open()
	PauseMenu.show_manual("crate tools")
	await _frames(12)
	await _save("field-manual-crate-tools")
	PauseMenu.show_manual("Fame")
	await _frames(6)
	await _save("field-manual-fame")
	PauseMenu.close()
	w.queue_free()
	await _frames(5)
	# Hub: the Pilot Bay PA tells you about the crate counter.
	LootVault.add_crate(2)
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(20)
	hub.pilot.global_position = Vector3(34, 0, 22)
	hub.pilot.rotation.y = PI
	await _frames(5)
	hub.module("hub_tips").call("say", "hub_crates")
	await _frames(30)
	await _save("hub-pa-crates")
	get_tree().quit(0)
