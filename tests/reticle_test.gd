extends Node
## Per-weapon crosshair test: every weapon model in the game maps to one of
## the 8 crosshair families, the HUD feeds each arm its own family (split
## halves), melee reach lights up only with a target in reach, and every
## family draws without errors.
##
## Run headless:  godot --headless --path . res://tests/reticle_test.tscn

const YardScript := preload("res://scripts/yard/yard.gd")
const Styles := preload("res://scripts/fx/reticle_styles.gd")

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
	print("== Scrapline reticle test ==")
	GameState.save_path = "user://reticle_test_save.json"
	GameState.new_game()
	GameState.deploying_junk = false

	# 1. Every weapon model is mapped explicitly to a known family.
	var fams: Dictionary = Styles.data()["families"]
	var unmapped: Array = []
	var bad: Array = []
	var seen := {}
	for id in PartDB.parts:
		var w: Dictionary = PartDB.get_part(String(id))
		if String(w.get("slot", "")) != "weapon":
			continue
		var model := String(w.get("model", ""))
		seen[model] = true
		if not fams.has(model):
			unmapped.append(model)
		if not Styles.FAMILIES.has(Styles.family_for(w)):
			bad.append(model)
	check(seen.size() >= 20, "found the weapon catalogue (%d models)" % seen.size())
	check(unmapped.is_empty(), "every weapon model has a crosshair family %s" % [unmapped])
	check(bad.is_empty(), "every family is one of the 8 known families %s" % [bad])
	check(Styles.family_for({"model": "shotgun"}) == "spread" and Styles.family_for({"model": "railgun"}) == "precision" \
		and Styles.family_for({"model": "missile_pod"}) == "launcher" and Styles.family_for({"model": "tesla"}) == "energy",
		"sample models map to the right families")
	check(Styles.family_for({"model": "mystery", "kind": "melee"}) == "melee" and Styles.family_for({"model": "mystery", "kind": "ranged"}) == "ballistic",
		"unknown models fall back by kind")

	# 2. HUD gives each arm its own family (starter: rifle left, saw right).
	var yard: Node3D = YardScript.new()
	add_child(yard)
	await _frames(10)
	var player: PlayerRobot = yard.player
	var hud: Hud = yard.hud
	player.controls_enabled = false
	for e in get_tree().get_nodes_in_group("enemies"):
		(e as Node).set_physics_process(false)
		(e as Node3D).global_position += Vector3(0, -80, 0)
	await get_tree().process_frame
	await get_tree().process_frame
	var ls: Dictionary = hud.reticle.arm_state.get("weapon_l", {})
	var rs: Dictionary = hud.reticle.arm_state.get("weapon_r", {})
	var lw := player.weapon_data("weapon_l")
	var rw := player.weapon_data("weapon_r")
	check(String(ls.get("family", "")) == Styles.family_for(lw) and String(rs.get("family", "")) == Styles.family_for(rw),
		"left and right halves follow their own arm (%s / %s)" % [ls.get("family"), rs.get("family")])

	# 3. Melee reach: nothing in front -> not in reach; enemy right ahead -> in reach.
	var melee_slot := "weapon_r" if Styles.family_for(rw) == "melee" else ("weapon_l" if Styles.family_for(lw) == "melee" else "")
	check(melee_slot != "", "starter build has a melee arm to test reach")
	if melee_slot != "":
		check(not bool(hud.reticle.arm_state[melee_slot].get("in_reach", true)), "melee reach is dim with no target")
		var foe: Robot = get_tree().get_nodes_in_group("enemies")[0]
		var cam := player.camera
		var fwd := -cam.global_transform.basis.z
		fwd.y = 0.0
		foe.global_position = player.global_position + fwd.normalized() * 2.6
		foe.global_position.y = player.global_position.y
		var aim_y := (foe.pivots["chassis"] as Node3D).global_position.y
		player.pitch = atan2(aim_y - cam.global_position.y, 2.6)
		await _frames(4)
		await get_tree().process_frame
		check(hud.reticle.over_enemy, "crosshair is on the enemy placed in front")
		check(bool(hud.reticle.arm_state[melee_slot].get("in_reach", false)), "melee reach lights up with an enemy in reach")

	# 4. Every family draws without errors (forced through the reticle).
	var errs_before := failures
	for fam in Styles.FAMILIES:
		hud.reticle.arm_state["weapon_l"] = {"family": fam, "ok": true, "ready": 1.0, "spread_px": 30.0, "splash_px": 40.0, "cone_px": 90.0, "in_reach": true, "target_heat": 0.5}
		hud.reticle.arm_state["weapon_r"] = {"family": fam, "ok": true, "ready": 1.0, "charge": 0.5}
		hud.reticle.queue_redraw()
		await get_tree().process_frame
	var canvas := Control.new()
	canvas.size = Vector2(1600, 900)
	add_child(canvas)
	var extents := {}
	canvas.draw.connect(func() -> void:
		for fam in Styles.FAMILIES:
			extents[fam] = Styles.draw_half(canvas, Vector2(800, 450), -1.0, {"family": fam, "spread_px": 30.0, "splash_px": 40.0, "cone_px": 90.0}, 6.0, Color.WHITE, 1.0))
	canvas.queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame
	var ok_all := extents.size() == Styles.FAMILIES.size()
	for fam in extents:
		ok_all = ok_all and float(extents[fam]) > 0.0
	check(ok_all and failures == errs_before, "all 8 families report a drawn extent")

	yard.queue_free()
	await _frames(3)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameState.save_path))
	print("== %d checks, %d failed ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)
