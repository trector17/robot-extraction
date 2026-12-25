extends Node
## The Vault Works vault (scripts/deploy/vault_room.gd, vault_keypad.gd) in a
## real Rustfield raid: shut and solid until this raid's code is punched in,
## the code turns up as loot, and a robot can then drive in and take the chest.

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
	for map_seed: int in SEEDS:
		await _raid(map_seed)
	for path in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		SafeSave.remove_all(path)
	print("vault_room_test: %s" % ("OK" if failures == 0 else "%d FAILED" % failures))
	get_tree().quit(1 if failures else 0)


## What the chest pays: worth the search, but never two pieces at the room tier.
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


func _raid(map_seed: int) -> void:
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
	var robot := raid.player
	check(vault.zone == "red" and vault.tier == 4, "it is an Elite room in the Red Yard (%s, tier %d)" % [vault.zone, vault.tier])
	check(raid.find_children("*", "Node3D", true, false).filter(func(n: Node) -> bool: return String(n.get_meta("review_asset", "")) == "vault_lock").is_empty(), "the old one-piece model is not drawn on top of it")
	check(vault.containers.all(func(c: LootContainer) -> bool: return c.sealed and not c.is_visible_in_tree()), "nothing can be looted or seen while it is shut")
	check(vault.usable_key() == "" and not vault.unlock(robot), "no key opens it")
	await _slip(vault, raid)
	_full_bag(raid)
	await _drive(vault, robot, false)
	await _keypad(vault, robot, raid)
	for i in 330:
		await get_tree().physics_frame
	check(absf((vault.get_node("Door") as Node3D).rotation.y - VaultRoom.SWING) < 0.01, "the door has swung wide open")
	check(vault.containers.all(func(c: LootContainer) -> bool: return not c.sealed and c.is_visible_in_tree()), "the containers can be looted")
	await _drive(vault, robot, true)
	await _tallest(vault, raid)
	robot.yaw = vault.global_rotation.y
	check(robot.loot_interact.call("_nearest_target") == vault.chest, "Interact picks the vault chest in there")
	check(VaultRoom.slip_for(raid.find_children("*", "LootContainer", true, false)[0]).is_empty(), "no more slips turn up once it is open")
	LootVault.run_items[VaultRoom.ITEM] = 1
	LootVault.bank_run(true)
	check(LootVault.item_count(VaultRoom.ITEM) == 0, "a slip is not worth anything after the raid")
	raid.free()
	await get_tree().process_frame


## The code turns up while searching ordinary containers, never too late.
func _slip(vault: VaultRoom, raid: DeployWorld) -> void:
	check(vault.code.length() == 4 and vault.code.is_valid_int(), "the raid has a four-digit code")
	check(vault.code in Loot.item_name(VaultRoom.ITEM) and vault.code in String(Loot.item_info(VaultRoom.ITEM).desc), "the slip shows it")
	var all := raid.find_children("*", "LootContainer", true, false).filter(func(c: LootContainer) -> bool: return c.room_tier == 0)
	var most := 0
	var total := 0
	var runs := 0
	var since := 0
	for c: LootContainer in all:
		since += 1
		if not VaultRoom.slip_for(c).is_empty():
			most = maxi(most, since)
			total += since
			runs += 1
			since = 0
	check(runs > 0 and most <= int(Loot.section("vault_works").sure_after), "it takes %d containers at most, %.1f on average" % [most, float(total) / maxi(1, runs)])
	LootVault.run_items[VaultRoom.ITEM] = 1
	check(all.all(func(c: LootContainer) -> bool: return VaultRoom.slip_for(c).is_empty()), "nobody finds a second slip while carrying one")
	LootVault.run_items.erase(VaultRoom.ITEM)
	check("on a slip" in vault.lock.interact_prompt(raid.player), "without the slip the keypad says what to look for")
	LootVault.run_items[VaultRoom.ITEM] = 1
	check("Punch in" in vault.lock.interact_prompt(raid.player), "with the slip it asks for the code")


func _keypad(vault: VaultRoom, robot: PlayerRobot, raid: DeployWorld) -> void:
	var pad := vault.keypad
	robot.global_position = vault.to_global(VaultRoom.LOCK_AT + Vector3(0, -1.3, 2.0))
	check(vault.lock.interact_available(robot), "the robot can use the keypad")
	vault.lock.interact_complete(robot)
	check(pad.in_use() and not robot.controls_enabled and get_viewport().get_camera_3d() == pad._camera, "the view moves in on the keypad")
	for i in 40:
		await get_tree().process_frame
	pad._camera.transform = Transform3D(Basis(), VaultKeypad.EYE).looking_at(Vector3(0, 0, 0.06))
	var clicks := 0
	for i in VaultKeypad.KEYS.size():
		var at := pad._camera.unproject_position(pad.to_global(pad._key_at(i) + Vector3(0, 0, 0.015)))
		clicks += int(pad.key_under(at) == VaultKeypad.KEYS[i])
	check(clicks == 12 and pad.key_under(Vector2(3, 3)) == "", "a click finds every key (%d of 12)" % clicks)
	_type(pad, KEY_7)
	_type(pad, KEY_KP_3)
	check(pad.entered == "73", "number keys and the number pad type digits")
	_type(pad, KEY_BACKSPACE)
	check(pad.entered == "7", "backspace takes one back")
	robot.damaged.emit("chassis", null)
	check(not pad.in_use() and robot.controls_enabled and robot.camera.current, "a hit hands the robot back at once")
	var alert: float = raid.director.alert
	var wrong := "%04d" % ((int(vault.code) + 1) % 10000)
	for i in 3:
		vault.use_keypad(robot)
		pad.busy = false
		pad.entered = ""
		for digit in wrong:
			pad.press(digit)
	check(vault.locked_left > 0.0 and not pad.in_use() and not vault.is_open and raid.director.alert > alert, "three wrong codes lock the keypad and raise the alert")
	check(vault.lock.interact_time(robot) < 0.0, "and it stays locked for a while")
	vault.locked_left = 0.0
	vault.use_keypad(robot)
	pad.busy = false
	for digit in vault.code:
		pad.press(digit)
	check(vault.is_open and not VaultRoom.slip_held(), "the right code opens the vault and uses up the slip")


func _type(pad: VaultKeypad, key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	pad._input(event)


## Push the robot's body from the street towards the chest and see how far it gets.
func _drive(vault: VaultRoom, robot: PlayerRobot, open: bool) -> void:
	robot.controls_enabled = false
	robot.global_position = vault.to_global(Vector3(0, 0.05, 5.0))
	robot.rotation.y = vault.global_rotation.y
	robot.yaw = robot.rotation.y
	var way := -vault.global_basis.z.normalized()
	for i in 200:
		robot.velocity = way * 5.0 + Vector3(0, -3.0, 0)
		robot.move_and_slide()
		await get_tree().physics_frame
	var at := vault.to_local(robot.global_position)
	robot.controls_enabled = true
	if open:
		check(at.z < -2.4 and at.y > 0.3, "the robot drives up the ramp and into the vault (%.1f m in, floor %.2f m)" % [-at.z, at.y])
	else:
		check(at.z > 0.8, "the shut door stops the robot (%.1f m in front)" % at.z)


## The tallest build there is, with the real controls: in through the doorway and out again.
func _tallest(vault: VaultRoom, raid: DeployWorld) -> void:
	var home := raid.player.global_position
	raid.player.global_position = vault.to_global(Vector3(0, 0.3, 40.0))
	raid.player.controls_enabled = false
	var loadout := GameState.active_loadout()
	loadout["legs"] = "walker_legs"
	loadout["chassis"] = "iron_choir"
	var giant := PlayerRobot.new()
	giant.setup(loadout, "player", false)
	raid.add_child(giant)
	giant.global_position = vault.to_global(Vector3(0, 0.2, 6.0))
	giant.yaw = vault.global_rotation.y
	giant.rotation.y = giant.yaw
	var spots: Array[Vector3] = []
	for action: String in ["move_forward", "move_back"]:
		Input.action_press(action)
		for i in 420:
			await get_tree().physics_frame
		Input.action_release(action)
		spots.append(vault.to_local(giant.global_position))
	check(spots[0].z < -2.4 and spots[0].y > 0.3, "the tallest build drives in too (%.1f m in)" % -spots[0].z)
	check(spots[1].z > 3.0, "and backs out again")
	giant.free()
	raid.player.global_position = home
	raid.player.controls_enabled = true


## A robot with a full bag cannot lose the slip: it stays in the container, and
## goes into the bag once there is room.
func _full_bag(raid: DeployWorld) -> void:
	var p := raid.player
	var c: LootContainer = raid.find_children("*", "LootContainer", true, false).filter(func(x: LootContainer) -> bool: return x.room_tier == 0)[0]
	LootVault.run_items.clear()
	var ids: Array = Loot.section("items").keys().filter(func(id: String) -> bool: return id != VaultRoom.ITEM)
	var guard := 0
	while p.stowable_items(VaultRoom.ITEM, 1) > 0 and guard < 600:
		var id: String = ids[guard % ids.size()]
		if p.stowable_items(id, 1) > 0:
			LootVault.run_add_item(id, 1)
		guard += 1
	check(p.stowable_items(VaultRoom.ITEM, 1) == 0, "the bag is full (%d items)" % LootVault.run_items.size())
	var drop := [{"kind": "item", "id": VaultRoom.ITEM, "amount": 1}]
	var left: Array = p.loot_interact.call("give_drops", p, drop, c)
	check(left.size() == 1 and String(left[0].id) == VaultRoom.ITEM and not VaultRoom.slip_held(), "a full bag leaves the slip in the container")
	LootVault.run_items.clear()
	left = p.loot_interact.call("give_drops", p, drop, c)
	check(left.is_empty() and VaultRoom.slip_held(), "with room again the slip goes into the bag")
	LootVault.run_items.clear()
