extends Node
## End-to-end flow test for the integrated demo, driven through the real
## main scene: boot into the hub -> sit in the link rig -> garage ->
## LINK IN (Rustfield deployment) -> extract -> garage report ->
## Unplug -> hub. Then a severed run and a junkyard run.
## Uses separate save files, so your real saves are untouched.
##
## Run: godot --headless --path . res://tests/flow_test.tscn

const MainScript := preload("res://scripts/main.gd")

var failures: int = 0
var checks: int = 0
var main: Node


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _scene() -> String:
	return String(main.current.name) if main and main.current else ""


func _wait_scene(scene_name: String, timeout: float = 8.0) -> bool:
	var t := 0.0
	while _scene() != scene_name and t < timeout:
		await _frames(1)
		t += get_process_delta_time()
	await _frames(3)
	return _scene() == scene_name


func _run() -> void:
	print("== Demo flow test ==")
	GameState.save_path = "user://flow_test_save.json"
	GameState.new_game()
	var hub_state := get_node_or_null("/root/HubState")
	if hub_state:
		hub_state.set("save_path", "user://flow_test_hub.json")
		hub_state.call("new_game")
	var vault := get_node_or_null("/root/LootVault")
	if vault:
		vault.set("save_path", "user://flow_test_loot.json")
		vault.call("new_game")

	# 1. Boot
	main = MainScript.new()
	add_child(main)
	check(await _wait_scene("Hub"), "game boots into the hub")

	# 2. Link pod -> garage (a new pilot has no home base yet, so they link in
	# from a public pod in the Pilot Bay; home owners use their own link rig).
	var rig: Node = null
	for n in main.current.find_children("*", "", true, false):
		if n.get("prompt") != null and String(n.get("prompt")).begins_with("Link in at pod") and String(n.call("lock_text")) == "":
			rig = n
			break
	check(rig != null, "hub has a free Pilot Bay link pod interactable")
	if rig and rig.has_method("trigger"):
		rig.call("trigger")
	else:
		GameState.request_scene("garage")
	check(await _wait_scene("Garage"), "link pod opens the garage console")
	check(main.current.find_children("*", "Button", true, false).any(func(b: Button) -> bool: return b.text.begins_with("Unplug")), "garage has the Unplug button")
	check(main.current.find_children("*", "Button", true, false).any(func(b: Button) -> bool: return b.text == "SALVAGE BAY"), "garage has the Salvage Bay button")

	# 3. LINK IN -> full deployment
	GameState.deploy(false)
	check(await _wait_scene("Yard"), "LINK IN starts a deployment")
	var world: Node = main.current
	check(world.get_script() == preload("res://scripts/deploy/deploy_world.gd"), "deployment is the full Rustfield map")
	await _secs(1.0)
	var player: PlayerRobot = world.get("player")
	check(player != null and not player.dead, "player robot spawned in the deployment")
	check(get_tree().get_nodes_in_group("enemies").size() >= 20, "deployment has a large enemy population (%d)" % get_tree().get_nodes_in_group("enemies").size())
	check(get_tree().get_nodes_in_group("loot_containers").size() > 0, "deployment has searchable containers (%d)" % get_tree().get_nodes_in_group("loot_containers").size())
	check(world.get("minimap") != null, "deployment has a minimap")
	check(world.get("weather") != null, "deployment has weather")

	# 4. Extract with a haul
	var runs0 := GameState.runs
	var parts0 := GameState.inventory.size()
	player.add_cargo("ion_laser")
	player.cargo_scrap += 30
	# A rolled loot instance (with an affix) and a carried locked crate must
	# survive extraction from the full deployment, not just the classic yard.
	var rolled := {"id": "scrap_rifle", "condition": 0.77, "stars": 0, "refine": 0, "affixes": [{"id": "flow_test_affix"}]}
	player.add_cargo("scrap_rifle", rolled)
	var vault_before := (vault.get("vault") as Array).size() if vault else 0
	if vault:
		var crate := LockedCrate.create(1)
		world.add_child(crate)
		crate.attach_to(player, player.chest_height + 1.0)
		player.carried_crate = crate
	world.call("end_run", true)
	check(await _wait_scene("Garage", 10.0), "after extracting, the pilot wakes up in the garage")
	check(GameState.runs == runs0 + 1 and GameState.inventory.size() == parts0 + 2, "extracted parts are in the stash")
	var kept_affix := GameState.inventory.any(func(inst: Dictionary) -> bool:
		return String(inst["id"]) == "scrap_rifle" and str(inst.get("affixes", [])).find("flow_test_affix") >= 0)
	check(kept_affix, "looted part keeps its affixes after a Rustfield extract")
	if vault:
		check((vault.get("vault") as Array).size() == vault_before + 1, "carried crate reaches the Vault after a Rustfield extract")
	check(GameState.last_report.begins_with("EXTRACTED"), "garage report says EXTRACTED")

	# 5. Unplug -> hub
	GameState.request_scene("hub")
	check(await _wait_scene("Hub"), "Unplug returns to the hub")

	# 6. Severed run, then junkyard run
	GameState.request_scene("garage")
	await _wait_scene("Garage")
	GameState.deploy(false)
	await _wait_scene("Yard")
	await _secs(0.5)
	world = main.current
	player = world.get("player")
	player.cargo_parts.append("slug_cannon")
	var owned_cannons := GameState.owned("slug_cannon")
	player.take_hit("core", 99999.0, "kinetic", null)
	check(await _wait_scene("Garage", 10.0), "link severed returns to the garage")
	check(GameState.owned("slug_cannon") == owned_cannons and GameState.last_report.find("LINK SEVERED") >= 0, "severed haul is lost")

	GameState.deploy(true)
	await _wait_scene("Yard")
	await _secs(0.5)
	player = main.current.get("player")
	check(player != null and player.loadout.get("chassis", "") == "junk_frame", "junkyard bot deploys into the full map")
	main.current.call("end_run", true)
	check(await _wait_scene("Garage", 10.0), "junkyard run returns to the garage")

	for p in ["user://flow_test_save.json", "user://flow_test_hub.json", "user://flow_test_loot.json"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
