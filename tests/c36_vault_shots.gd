extends Node
## C36 screenshots (a tool, not a CI suite): a full vault never destroys a crate.
## Shots: lift (yard lift prompt warns), bay (Salvage Bay overflow list),
## counter (Pilot Bay crate counter overflow pallet).
##   xvfb-run -a -s "-screen 0 1600x900x24" godot --rendering-driver opengl3 --path . \
##     res://tests/c36_vault_shots.tscn -- --shot=lift --out=/abs/lift.png

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _save(out: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("saved ", out, " ", img.get_size())
	for p in ["user://c36_shots_save.json", "user://c36_shots_loot.json", "user://c36_shots_hub.json"]:
		SafeSave.remove_all(p)
	get_tree().quit(0)


func _run() -> void:
	get_window().size = Vector2i(1600, 900)
	var shot := "lift"
	var out := "/tmp/c36.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot = a.trim_prefix("--shot=")
		elif a.begins_with("--out="): out = a.trim_prefix("--out=")
	GameState.save_path = "user://c36_shots_save.json"
	LootVault.save_path = "user://c36_shots_loot.json"
	HubState.set("save_path", "user://c36_shots_hub.json")
	GameState.new_game()
	LootVault.new_game()
	HubState.new_game()
	HubState.change("credits", 2000, "shots")
	LootVault.vault_slots = 4
	for t in [1, 2, 1, 3]:
		LootVault.add_crate(t)
	match shot:
		"lift":
			await _lift_shot(out)
		"bay":
			LootVault.park_crate(2)
			LootVault.park_crate(4)
			var bay: Node = load("res://scripts/loot/salvage_bay.gd").new()
			add_child(bay)
			await _frames(4)
			bay.tabs.current_tab = 3
			bay.refresh()
			await _frames(20)
			await _save(out)
		"counter", "counter_free":
			LootVault.park_crate(2)
			LootVault.park_crate(4)
			LootVault.park_crate(1)
			if shot == "counter_free":
				LootVault.vault.pop_back()
			await _counter_shot(out)


func _lift_shot(out: String) -> void:
	GameState.set_deploy_map("rustfield")
	GameState.deploying_junk = false
	var w: DeployWorld = DeployWorldScript.new()
	add_child(w)
	await _frames(8)
	print("vault after deploy: ", LootVault.vault.size(), "/", LootVault.vault_slots)
	LootVault.vault_slots = 4   # playtest bankroll may have widened it
	LootVault.vault.clear()
	for t in [1, 2, 1, 3]:
		LootVault.add_crate(t)
	w.director.process_mode = Node.PROCESS_MODE_DISABLED
	for r in get_tree().get_nodes_in_group("robots"):
		if r != w.player:
			(r as Node).process_mode = Node.PROCESS_MODE_DISABLED
	w.weather.force("clear")
	w.weather.hour = 15.5
	var crate := LockedCrate.create(3)
	w.add_child(crate)
	var fwd := -w.player.global_transform.basis.z
	fwd.y = 0.0
	crate.global_position = w.player.global_position + fwd.normalized() * 2.2
	crate.global_position.y = w.player.global_position.y
	await _frames(40)
	print("prompt: ", w.player.prompt_text, " vault ", LootVault.vault.size(), "/", LootVault.vault_slots, " run ", LootVault.run_crates)
	await _save(out)


## Standalone counter (the full hub is too slow for the software renderer),
## seen from the same camera the hub uses when you walk up and press E.
func _counter_shot(out: String) -> void:
	var root := Node3D.new()
	add_child(root)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.1, 0.11, 0.13)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.6, 0.62, 0.68)
	env.environment.ambient_light_energy = 0.8
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.9, 0.5, 0)
	sun.light_energy = 1.1
	root.add_child(sun)
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(20, 20)
	floor_mi.mesh = pm
	floor_mi.material_override = BayKit.floor_mat()
	root.add_child(floor_mi)
	var wall := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(14, 5, 0.2)
	wall.mesh = bm
	wall.material_override = BayKit.wall_mat()
	wall.position = Vector3(0, 2.5, BayCounter.WALL_Z + 0.1)
	root.add_child(wall)
	var counter := BayCounter.new()
	counter.name = "CrateCounter"
	root.add_child(counter)
	counter._build()
	counter.refresh_shelf()
	var cam := Camera3D.new()
	cam.fov = 60.0
	root.add_child(cam)
	cam.global_transform = counter.focus_xform()
	cam.current = true
	await _frames(30)
	await _save(out)
