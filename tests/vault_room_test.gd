extends Node
## The Vault Works vault (scripts/deploy/vault_room.gd) in a real Rustfield
## raid: the round door is shut and solid, a key of its own tier or a noisy
## cracker opens it, and then a robot standing in front can loot the chest.

const SEEDS := [20417, 7]
var failures := 0


func check(ok: bool, what: String) -> void:
	if ok:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	GameState.save_path = "user://vault_room_test.json"
	HubState.save_path = "user://vault_room_hub_test.json"
	LootVault.save_path = "user://vault_room_loot_test.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	GameState.deploying_junk = false
	check(VaultRoom.available(), "every vault model, texture and the loot data are in the build")
	_loot()
	for i in SEEDS.size():
		await _raid(SEEDS[i], i == 1)
	for path in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(path)
	print("vault_room_test: %s" % ("OK" if failures == 0 else "%d FAILED" % failures))
	get_tree().quit(1 if failures else 0)


## What the chest pays: worth cracking, but never two pieces at the room tier.
func _loot() -> void:
	var cfg := Loot.section("vault_works")
	var top := 0
	var crowded := 0
	var crates := 0
	var over := 0
	const ROLLS := 400
	for i in ROLLS:
		var rng := RandomNumberGenerator.new()
		rng.seed = i + 1
		var gear := 0
		var crate := false
		for d: Dictionary in LockedRoom.roll_room(String(cfg.chest), rng, "rustfield", "red", 4, true):
			crate = crate or String(d.kind) == "crate"
			var t := LockedRoom.gear_tier(d)
			gear += int(t == 4)
			over += int(t > 4)
		top += int(gear >= 1)
		crowded += int(gear > 1)
		crates += int(crate)
	check(top >= ROLLS * 0.6, "most vault chests hold an Elite part or mod (%d of %d)" % [top, ROLLS])
	check(crowded == 0 and over == 0, "never two Elite pieces at once, never anything above the room tier")
	check(crates == ROLLS, "every vault chest holds a locked crate")


func _raid(map_seed: int, with_key: bool) -> void:
	var raid := DeployWorld.new()
	raid.set_meta("seed", map_seed)
	seed(map_seed)
	add_child(raid)
	for i in 3:
		await get_tree().physics_frame
	var found := raid.find_children("VaultRoom", "VaultRoom", true, false)
	check(found.size() == 1, "seed %d: one vault that opens" % map_seed)
	if found.size() != 1:
		raid.free()
		return
	var vault := found[0] as VaultRoom
	check(vault.zone == "red" and vault.tier == 4, "it is an Elite room in the Red Yard (%s, tier %d)" % [vault.zone, vault.tier])
	check(raid.find_children("*", "Node3D", true, false).filter(func(n): return String(n.get_meta("review_asset", "")) == "vault_lock").is_empty(), "the old one-piece model is not drawn on top of it")
	var chest := vault.chest
	var space := raid.get_world_3d().direct_space_state
	var out := vault.global_basis.z.normalized()
	var base := vault.global_position.y - VaultRoom.CHAMBER.y
	var front := vault.lock.global_position + out * 1.8
	front.y = base
	var sight := func(height: float) -> bool:
		var from := Vector3(front.x, base + height, front.z)
		var to := Vector3(chest.global_position.x, base + height, chest.global_position.z) + out * 0.7
		return space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1)).is_empty()
	check(absf(base - chest.global_position.y) < 0.5, "the chest stands on the strongroom floor")
	check(not sight.call(0.7) and not sight.call(1.3) and not sight.call(2.2), "the shut door is solid")
	check(chest.sealed and not chest.is_visible_in_tree(), "nothing can be looted or seen while it is shut")
	check(vault.lock.interact_available(raid.player), "the robot can use the lock")

	raid.player.global_position = Vector3(front.x, base + 0.3, front.z)
	if with_key:
		var good := ""
		var wrong := ""
		for id: String in Loot.section("items"):
			good = id if Keyring.fits(id, 4) else good
			wrong = id if Keyring.fits(id, 5) else wrong
		LootVault.run_items[wrong] = 1
		check(wrong != "" and vault.usable_key() == "", "a key of another tier does not fit")
		LootVault.run_items[good] = 1
		check(good != "" and vault.usable_key() == good, "an Elite key fits")
		check("open the vault" in vault.lock.interact_prompt(raid.player), "and the prompt says so")
		vault.lock.interact_complete(raid.player)
		check(vault.is_open and Keyring.count(good) == 0, "the key opens the vault and is used up")
	else:
		var alert: float = raid.director.alert
		check("crack the vault" in vault.lock.interact_prompt(raid.player), "without a key the prompt offers the cracker")
		vault.lock.interact_complete(raid.player)
		check(vault.cracking and not vault.is_open and vault.hack_chip().begins_with("CRACKING"), "the cracker is running and the HUD chip shows it")
		for i in 4:
			vault._process(0.5)
		var got := vault.hack_progress
		check(got >= 2.0, "it works while the robot is close")
		raid.player.global_position += out * 30.0
		for i in 4:
			vault._process(0.5)
		check(is_equal_approx(vault.hack_progress, got) and "GO BACK" in vault.hack_chip(), "it stops when the robot walks off")
		raid.player.global_position -= out * 30.0
		while vault.cracking and vault.hack_progress < vault.hack_seconds:
			vault._process(0.5)
		check(vault.is_open and vault.hack_chip() == "", "it opens when the time is up")
		check(raid.director.alert > alert, "cracking raises the alert (%.0f to %.0f)" % [alert, raid.director.alert])
	check(not chest.sealed and chest.is_visible_in_tree(), "the chest can be looted")
	var t := 0.0
	while t < 5.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	check(absf(vault.get_node("Door").rotation.y - VaultRoom.SWING) < 0.01, "the door has swung wide open")
	check(sight.call(0.7) and sight.call(1.3), "nothing solid between the robot and the chest")
	raid.player.global_position = Vector3(front.x, raid.player.global_position.y, front.z)
	raid.player.yaw = vault.global_rotation.y
	var reach := raid.player.find_children("*", "LootInteract", true, false)
	check(not reach.is_empty() and reach[0].call("_nearest_target") == chest, "Interact picks the vault chest from the doorway")
	raid.free()
	await get_tree().process_frame
