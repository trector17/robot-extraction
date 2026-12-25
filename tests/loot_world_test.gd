extends Node
## World loot test: containers, locked crates and wreck pockets in the real
## yard scene. Checks searching (real [E] input), seeded loot, cargo
## overflow, crate carry/drop/extract/death, and pocket loot on wrecks.
##
## Run headless:  godot --headless --path . res://tests/loot_world_test.tscn
## Uses separate save files, so your real saves are untouched.

const YardScript := preload("res://scripts/yard/yard.gd")

var failures: int = 0
var checks: int = 0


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
		await get_tree().physics_frame


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


## Drops without per-instance uids, for comparing two rolls.
func _canon(drops: Array) -> String:
	var out: Array = []
	for d in drops:
		var c: Dictionary = (d as Dictionary).duplicate(true)
		if c.has("instance"):
			(c["instance"] as Dictionary).erase("uid")
		out.append(c)
	return JSON.stringify(out)


func _new_yard() -> Node3D:
	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
		(e as Node3D).global_position += Vector3(0, -60, 0)  # out of the way
	return yard


func _clear_group(group: String) -> void:
	for n in get_tree().get_nodes_in_group(group):
		(n as Node).queue_free()


func _run() -> void:
	print("== Loot world test ==")
	GameState.save_path = "user://loot_world_test_save.json"
	LootVault.save_path = "user://loot_world_test_loot.json"
	GameState.new_game()
	LootVault.new_game()
	GameState.deploying_junk = false

	# 1. Demo spawn
	var yard: Node3D = await _new_yard()
	var player: PlayerRobot = yard.player
	check(player != null and player.loot_interact != null, "player has a loot interact helper")
	var containers := get_tree().get_nodes_in_group("loot_containers")
	check(containers.size() >= 14, "demo containers spawned and joined the group (%d)" % containers.size())
	var kinds: Dictionary = {}
	for c in containers:
		kinds[(c as LootContainer).kind] = true
	check(kinds.size() >= 6, "containers come in mixed kinds (%d kinds)" % kinds.size())
	check(get_tree().get_nodes_in_group("locked_crates").size() >= 1, "guarded locked crate spawned")
	check(Loot.current_map == "rustfield" and Loot.current_zone == "outer", "yard set the loot map and zone")
	var all_typed := true
	for e in get_tree().get_nodes_in_group("enemies"):
		if (e as EnemyRobot).enemy_type == "":
			all_typed = false
	check(all_typed, "every rogue bot has an enemy_type")
	_clear_group("locked_crates")
	await _frames(2)

	# 2. Search with the real [E] input path
	var base := player.global_position
	var safe := LootContainer.create("safe", "rustfield", "outer", 4242)
	yard.add_child(safe)
	safe.global_position = Vector3(base.x, 0, base.z - 2.5)
	var got_signal := [false]
	safe.searched.connect(func(_c: LootContainer) -> void: got_signal[0] = true)
	check(not safe.is_searched and safe.has_loot(), "fresh container is unsearched")
	var items_before := LootVault.run_items.size()
	var cargo_before := player.cargo_parts.size()
	var scrap_before := player.cargo_scrap
	await _frames(2)
	check(player.prompt_text.begins_with("Press [E] to search"), "the prompt offers a tap to search (%s)" % player.prompt_text)
	Input.action_press("interact")
	await get_tree().physics_frame
	await get_tree().physics_frame
	Input.action_release("interact")
	await _frames(2)
	check(safe.is_searched, "one tap of [E] searches it at once (no hold, no search bar)")
	check(got_signal[0], "searched signal emitted")
	var gained := (LootVault.run_items.size() - items_before) + (player.cargo_parts.size() - cargo_before) + (player.cargo_scrap - scrap_before)
	check(LootVault.run_items.size() > items_before, "safe valuables went to the run haul (%s)" % [LootVault.run_items])
	check(gained > 0, "search filled cargo / run haul")
	check(player.cargo_instances.size() == player.cargo_parts.size(), "cargo instances kept alongside cargo ids")
	# A desynced instance list must never bank the wrong part.
	if player.cargo_parts.size() > 0:
		player.cargo_instances[0] = Loot.make_instance("slug_cannon", RandomNumberGenerator.new())
		player.cargo_parts[0] = "scrap_rifle"
	var haul := LootInteract.haul_for_finish(player)
	var haul_ok := haul.size() == player.cargo_parts.size()
	for i in haul.size():
		var hid := String(haul[i]["id"]) if haul[i] is Dictionary else String(haul[i])
		haul_ok = haul_ok and hid == String(player.cargo_parts[i])
	check(haul_ok, "haul_for_finish matches cargo ids even when instances are out of sync")
	safe.queue_free()
	_clear_group("locked_crates")  # a safe may hold a crate
	_clear_group("pickups")
	await _frames(2)

	# 3. Seeded containers give identical loot
	var a := LootContainer.create("locker", "rustfield", "outer", 777)
	var b := LootContainer.create("locker", "rustfield", "outer", 777)
	var c2 := LootContainer.create("server_rack", "rustfield", "outer", 777)
	check(_canon(a.roll_contents()) == _canon(b.roll_contents()), "same seed -> identical loot")
	var differs := false
	for s in range(1, 30):
		var x := LootContainer.create("crate", "rustfield", "outer", s)
		var y := LootContainer.create("crate", "rustfield", "outer", s + 1000)
		differs = _canon(x.roll_contents()) != _canon(y.roll_contents())
		x.free()
		y.free()
		if differs:
			break
	check(differs, "different seeds can give different loot")
	a.free()
	b.free()
	c2.free()

	# 4. Overflow drops pickups when cargo is full
	player.cargo_parts.clear()
	player.cargo_instances.clear()
	while not player.cargo_full():
		player.add_cargo("scrap_rifle")
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var bag := LootContainer.create("bag")
	bag.prefill([
		{"kind": "part", "instance": Loot.make_instance("ion_laser", rng)},
		{"kind": "part", "instance": Loot.make_instance("buzz_saw", rng)},
		{"kind": "scrap", "amount": 5},
	])
	yard.add_child(bag)
	bag.global_position = Vector3(base.x + 2.0, 0, base.z)
	var pick_before := get_tree().get_nodes_in_group("pickups").size()
	var full_n := player.cargo_parts.size()
	var scrap0 := player.cargo_scrap
	player.loot_interact.take_from(bag)
	var pickups := get_tree().get_nodes_in_group("pickups")
	check(pickups.size() == pick_before, "a full bag never spills loot on the ground (%d new pickups)" % (pickups.size() - pick_before))
	check(player.cargo_parts.size() == full_n, "cargo stayed at capacity")
	check(player.cargo_scrap == scrap0 + 5, "scrap still taken while cargo full")
	var inst_ok := false
	for d in bag.contents:
		if String(d.get("kind", "")) == "part" and String((d["instance"] as Dictionary).get("id", "")) == "ion_laser":
			inst_ok = true
	check(bag.contents.size() == 2 and inst_ok, "parts that don't fit stay inside the container with their full instance (%d left)" % bag.contents.size())
	# Room made: take them later from the same container.
	player.cargo_parts.clear()
	player.cargo_instances.clear()
	player.loot_interact.take_from(bag)
	check(bag.is_searched and not bag.has_loot() and player.cargo_parts.size() == 2, "with room, the leftovers come out later and the bag is empty")
	var searched0 := VendorLogic.counter("containers_searched")
	bag.keep_leftovers([{"kind": "scrap", "amount": 1}])
	player.loot_interact.take_from(bag)
	var searched1 := VendorLogic.counter("containers_searched")
	check(searched1 == searched0, "re-taking leftovers doesn't count as another container search")
	bag.queue_free()
	_clear_group("pickups")
	player.cargo_parts.clear()
	player.cargo_instances.clear()
	await _frames(2)

	# 5. Crate: lift with [E], carry penalties, drop with [G]
	var base_speed := player.move_speed()
	var crate := LockedCrate.create(1)
	yard.add_child(crate)
	crate.global_position = Vector3(base.x - 2.0, 0, base.z)
	await _frames(2)
	check(InputMap.has_action("drop_crate"), "drop_crate input action exists")
	player.heat = 0.0
	player.cooldowns["weapon_r"] = 0.0
	check(player.weapon_ready("weapon_r"), "right arm ready before lifting")
	# C36: with the vault full, the lift prompt warns the crate will wait in overflow.
	var slots0 := LootVault.vault_slots
	LootVault.vault_slots = LootVault.vault.size()
	await _frames(2)
	check(player.prompt_text.contains("Vault full: %d/%d, this crate will wait in overflow" % [LootVault.vault_slots, LootVault.vault_slots]), "full vault: lift prompt warns (%s)" % player.prompt_text.replace("\n", " | "))
	LootVault.vault_slots = LootVault.vault.size() + 1
	await _frames(2)
	check(not player.prompt_text.contains("Vault full"), "room in the vault: no warning")
	LootVault.vault_slots = slots0
	Input.action_press("interact")
	await _wait(LockedCrate.PICKUP_TIME + 0.4)
	Input.action_release("interact")
	await _frames(2)
	check(player.carried_crate == crate and crate.carried, "crate lifted after holding [E]")
	check(crate.get_parent() == player, "crate is attached to the robot")
	var want_mult := LootInteract.crate_speed_mult(1, float(player.stats.get("capacity", 0.0)))
	check(want_mult < 1.0 and is_equal_approx(player.move_speed(), base_speed * want_mult), "C75: carrying a Rust crate slows the bot by its weight (x%.2f: %.2f -> %.2f)" % [want_mult, base_speed, player.move_speed()])
	check(player.prompt_text.contains(LootInteract.slow_text(player, 1)) and player.prompt_text.contains("%d wt" % crate.carry_weight()), "C75: carry prompt shows weight and slow (%s)" % player.prompt_text.replace("\n", " | "))
	# C75: heavier tiers slow more; a stronger chassis (more capacity) slows less.
	var cap := 58.0
	var prev := 2.0
	for t in range(1, 6):
		var m := LootInteract.crate_speed_mult(t, cap)
		check(m <= prev and m >= 0.45 and m <= 0.9, "C75: tier %d on cap %d -> x%.2f (monotonic, clamped)" % [t, int(cap), m])
		prev = m
	check(LootInteract.crate_speed_mult(3, 120.0) > LootInteract.crate_speed_mult(3, 58.0), "C75: Siege Body (cap 120) hauls a Cipher crate faster than Light Frame (cap 58)")
	check(LootInteract.crate_speed_mult(1, 58.0) > LootInteract.crate_speed_mult(4, 58.0), "C75: Rust crate is lighter than Encrypted")
	check(is_equal_approx(LootInteract.crate_speed_mult(2, 0.0), LootInteract.crate_speed_mult(2, 58.0)), "C75: missing capacity falls back to 58")
	player.cooldowns["weapon_r"] = 0.0
	check(player.weapon_ready("weapon_r"), "right arm still ready while carrying (Tyler 12/16)")
	# And it really fires: weapon_fired comes from the right arm.
	player.heat = 0.0
	var fired_r := [0]
	var on_fire := func(slot: String, _a: Vector3, _b: Vector3) -> void:
		if slot == "weapon_r":
			fired_r[0] += 1
	player.weapon_fired.connect(on_fire)
	var aim := player.global_position + (-player.global_transform.basis.z) * 20.0 + Vector3(0, 1, 0)
	for i in 30:
		player.fire_weapon("weapon_r", aim)
		await _frames(1)
	player.release_weapon("weapon_r", aim)
	await _frames(2)
	player.weapon_fired.disconnect(on_fire)
	check(fired_r[0] > 0, "fire_weapon('weapon_r') fires while carrying (%d shots/swings, %s)" % [fired_r[0], String(player.loadout.get("weapon_r", "?"))])
	check(player.carried_crate == crate, "firing doesn't drop the crate")
	var crate2 := LockedCrate.create(2)
	yard.add_child(crate2)
	crate2.global_position = Vector3(base.x - 1.0, 0, base.z + 1.0)
	check(not player.loot_interact.pick_up_crate(crate2), "only one crate at a time")
	crate2.queue_free()
	Input.action_press("drop_crate")
	await _frames(2)
	Input.action_release("drop_crate")
	await _frames(2)
	check(player.carried_crate == null and not crate.carried, "[G] drops the crate")
	check(crate.get_parent() == yard, "dropped crate is back in the world")
	check(is_equal_approx(player.move_speed(), base_speed), "speed restored after dropping")

	# 6. Extract while carrying -> crate in the Vault
	var vault_before := LootVault.vault.size()
	check(player.loot_interact.pick_up_crate(crate), "lifted the crate again")
	var ex: Vector3 = YardScript.EXTRACT_POINTS[0]
	player.global_position = ex + Vector3(0, 0.3, 0)
	await _wait(YardScript.EXTRACT_TIME + 0.5)
	check(yard.run_over, "extraction completed while hauling")
	check(LootVault.vault.size() == vault_before + 1, "extracted crate stored in LootVault.vault (%d -> %d)" % [vault_before, LootVault.vault.size()])
	check(not LootVault.vault.is_empty() and int(LootVault.vault[-1]["tier"]) == 1, "vault crate keeps its tier")
	check(LootVault.run_crates.is_empty(), "run haul banked and cleared")
	yard.queue_free()
	await _frames(3)

	# 7. Death while carrying -> crate drops where the bot fell
	yard = await _new_yard()
	player = yard.player
	_clear_group("locked_crates")
	await _frames(1)
	var crate3 := LockedCrate.create(1)
	yard.add_child(crate3)
	crate3.global_position = player.global_position + Vector3(1, 0, 0)
	check(player.loot_interact.pick_up_crate(crate3), "lifted a crate for the death run")
	var vault_n := LootVault.vault.size()
	var fall_pos := player.global_position
	player.take_hit("core", 9999.0, "kinetic", null)
	await _frames(2)
	check(player.dead and yard.run_over, "core destroyed -> link severed")
	check(is_instance_valid(crate3) and not crate3.carried and crate3.get_parent() == yard, "crate dropped on the ground on death")
	check(Vector2(crate3.global_position.x - fall_pos.x, crate3.global_position.z - fall_pos.z).length() < 1.5, "crate lies where the bot fell")
	check(LootVault.vault.size() == vault_n, "crate from a lost run was not banked")
	yard.queue_free()
	await _frames(3)

	# 8. Wreck pockets
	yard = await _new_yard()
	player = yard.player
	var foe: EnemyRobot = null
	for e in get_tree().get_nodes_in_group("enemies"):
		if (e as EnemyRobot).enemy_type == "scav":
			foe = e
			break
	check(foe != null, "found a scav")
	foe.global_position += Vector3(0, 60, 0)
	foe.take_hit("core", 9999.0, "energy", player)
	check(foe.dead, "scav destroyed")
	var base_scrap := 8 + foe._scrap_from_destroyed
	check(foe.salvage_scrap > base_scrap, "wreck pocket roll added scrap (%d > %d)" % [foe.salvage_scrap, base_scrap])
	# A seeded pocket roll that contains a part becomes strippable salvage.
	var seed_with_part := -1
	for sd in range(1, 400):
		var r := RandomNumberGenerator.new()
		r.seed = sd
		for d in Loot.roll(Loot.enemy_table("sentinel"), r):
			if d["kind"] == "part":
				seed_with_part = sd
		if seed_with_part > 0:
			break
	check(seed_with_part > 0, "found a sentinel pocket roll with a part")
	var r2 := RandomNumberGenerator.new()
	r2.seed = seed_with_part
	var n_before := foe.salvage.size()
	WreckPockets.fill(foe, "sentinel", r2)
	check(foe.salvage.size() > n_before and String(foe.salvage[-1]["slot"]) == "pocket", "pocket part appended to wreck salvage")
	var entry: Dictionary = {}
	while not foe.salvage.is_empty():
		entry = foe.strip_next_entry()
	check(entry.get("slot") == "pocket" and (entry.get("instance", {}) as Dictionary).has("affixes"), "strip_next handles the pocket slot with its instance")
	yard.queue_free()
	await _frames(3)

	SafeSave.remove_all(GameState.save_path)
	SafeSave.remove_all(LootVault.save_path)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
