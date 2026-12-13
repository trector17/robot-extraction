extends Node
## C31 scan card test: the EFFECTIVE / WEAK and "cuts off intact" rules match
## Robot.DAMAGE_MULT and Robot._destroy_part, the card appears with the
## crosshair on an enemy (aimed part marked, one row per part, per-arm
## verdicts), follows part damage, drops HP numbers with weak optics, and
## hides after the linger time.
##
## Run headless:  godot --headless --path . res://tests/scan_card_test.tscn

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


func _run() -> void:
	print("== Scrapline scan card test ==")
	GameState.save_path = "user://scan_card_test_save.json"
	GameState.new_game()
	GameState.deploying_junk = false

	# 1. Rules (pure).
	check(ScanCard.verdict("cutting", "legs") == "EFFECTIVE" and ScanCard.verdict("cutting", "weapon_l") == "EFFECTIVE",
		"cutting is EFFECTIVE on legs and arms")
	check(ScanCard.verdict("kinetic", "chassis") == "EFFECTIVE" and ScanCard.verdict("energy", "core") == "EFFECTIVE",
		"kinetic on chassis, energy on core are EFFECTIVE")
	check(ScanCard.verdict("kinetic", "legs") == "WEAK" and ScanCard.verdict("cutting", "core") == "WEAK",
		"a type without the slot's bonus is WEAK there")
	check(ScanCard.verdict("energy", "head") == "" and ScanCard.verdict("kinetic", "chip") == "",
		"slots no type favours get no verdict")
	var saw := {"dmg_type": "cutting", "model": "saw", "kind": "melee"}
	var gun := {"dmg_type": "kinetic", "model": "gun", "kind": "ranged"}
	var claw := {"dmg_type": "kinetic", "model": "claw", "kind": "melee"}
	var prod := {"dmg_type": "kinetic", "model": "prod", "kind": "melee"}
	check(ScanCard.cuts_intact(saw, "legs", {}) == "yes" and ScanCard.cuts_intact(saw, "core", {}) == "yes",
		"a cutting weapon detaches limbs and core intact")
	check(ScanCard.cuts_intact(saw, "chassis", {}) == "" and ScanCard.cuts_intact(saw, "legs", {"junk": true}) == "",
		"chassis and junk parts never detach intact")
	check(ScanCard.cuts_intact(gun, "legs", {}) == "", "a kinetic gun shatters parts")
	check(ScanCard.cuts_intact(claw, "weapon_r", {}) == "finisher" and ScanCard.cuts_intact(prod, "weapon_r", {}) == "",
		"claw finisher cuts intact, prod finisher (energy) doesn't")

	# 2. The rule matches what really happens when a part breaks.
	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	var player: PlayerRobot = yard.player
	var hud: Hud = yard.hud
	player.controls_enabled = false
	var foes: Array = get_tree().get_nodes_in_group("enemies")
	for e in foes:
		(e as Node).set_physics_process(false)
		(e as Node3D).global_position += Vector3(0, -80, 0)
	check(foes.size() >= 2, "yard has enemies to scan")
	var foe: Robot = foes[0]
	var other: Robot = foes[1]
	var got := {}
	other.part_destroyed.connect(func(slot: String, intact: bool) -> void: got[slot] = intact)
	if other.parts.has("legs") and not bool(other.parts["legs"]["data"].get("junk", false)):
		other.take_hit("legs", 99999.0, "cutting", null)
		check(got.get("legs", false) == true, "cutting really detaches legs intact (card says yes)")
	var arm := "weapon_l" if other.parts.has("weapon_l") else "weapon_r"
	if other.parts.has(arm):
		other.take_hit(arm, 99999.0, "kinetic", null)
		check(got.get(arm, true) == false, "kinetic really shatters an arm (card says no scissors)")

	# 3. Card shows with the crosshair on an enemy.
	await get_tree().process_frame
	check(not hud.scan_card.visible, "no card with nothing under the crosshair")
	var cam := player.camera
	var fwd := -cam.global_transform.basis.z
	fwd.y = 0.0
	foe.global_position = player.global_position + fwd.normalized() * 6.0
	foe.global_position.y = player.global_position.y
	var aim_y := (foe.pivots["chassis"] as Node3D).global_position.y
	player.pitch = atan2(aim_y - cam.global_position.y, 6.0)
	await _frames(4)
	await get_tree().process_frame
	var card: ScanCard = hud.scan_card
	check(card.visible and card.target == foe, "card appears with the crosshair on the enemy")
	check(card.aimed_slot != "" and foe.parts.has(card.aimed_slot), "aimed part is known (%s)" % card.aimed_slot)
	var rows := ScanCard.rows_for(player, foe, card.aimed_slot)
	check(rows.size() == foe.parts.size() and card._rows.size() == foe.parts.size(), "one row per enemy part (%d)" % rows.size())
	var aimed_rows := rows.filter(func(r: Dictionary) -> bool: return r["aimed"])
	check(aimed_rows.size() == 1, "exactly one row is marked aimed")
	var tag: Label = card._rows[card.aimed_slot]["tag"]
	check(tag.text.begins_with(">"), "aimed row is highlighted on the card")
	# Starter: rifle (kinetic) left, saw (cutting) right.
	var cutter := ""
	for a in ScanCard.ARMS:
		if player.has_weapon(a) and ScanCard.weapon_type(player.weapon_data(a)) == "cutting":
			cutter = a
	check(cutter != "", "starter carries a cutting arm")
	for r in rows:
		if r["slot"] == "legs" and cutter != "":
			check(r["arms"][cutter]["cut"] == "yes" and r["arms"][cutter]["verdict"] == "EFFECTIVE",
				"saw arm: legs EFFECTIVE with the scissors mark")
			var icon: ScanCard.ScissorsIcon = card._rows["legs"]["cells"][cutter]["icon"]
			check(icon.mode == "yes", "scissors drawn on the legs row")
		if r["slot"] == "chassis" and cutter != "":
			check(r["arms"][cutter]["cut"] == "", "no scissors on the chassis")

	# 4. Follows damage; weak optics hide numbers.
	var slot := "legs" if foe.parts.has("legs") else "chassis"
	var bar: ProgressBar = card._rows[slot]["bar"]
	var before := bar.value
	foe.take_hit(slot, float(foe.parts[slot]["max_hp"]) * 0.4, "kinetic", null)
	await get_tree().process_frame
	await get_tree().process_frame
	check(bar.value < before - 10.0, "health bar drops when the part is hit (%.0f -> %.0f)" % [before, bar.value])
	check((card._rows[slot]["hp"] as Label).text != "", "full optics show HP numbers")
	print("    starter sensor_mult ", player.sensor_mult())
	player.stats["scanner_mult"] = 0.6
	await get_tree().process_frame
	await get_tree().process_frame
	check(not card.full_detail and (card._rows[slot]["hp"] as Label).text == "", "weak optics: bars only")
	player.stats["scanner_mult"] = 1.0

	# 5. Lingers, then hides.
	foe.global_position += Vector3(0, -80, 0)
	await _frames(3)
	await get_tree().process_frame
	check(card.visible, "card lingers right after the aim leaves")
	card.track(player, null, "", ScanCard.LINGER + 0.1)
	check(not card.visible, "card hides after the linger time")

	yard.queue_free()
	await _frames(3)
	SafeSave.remove_all(GameState.save_path)
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
