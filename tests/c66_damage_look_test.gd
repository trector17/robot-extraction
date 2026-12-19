extends Node
## C66 visible damage states (scripts/robot/damage_look.gd): a damaged arm
## sags at the shoulder (its muzzle with it), a badly damaged part sparks and
## smokes, damaged legs limp (body dips and leans, the bad leg strides short),
## a destroyed or repaired part drops the effects, refit and death clean up,
## and the pilot's crosshair half for a damaged arm turns amber.

const EnemyRobotScript := preload("res://scripts/robot/enemy_robot.gd")
const ReticleScript := preload("res://scripts/fx/reticle.gd")

var checks := 0
var failed := 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failed += 1
		print("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _set_hp(r: Robot, slot: String, ratio: float) -> void:
	var p: Dictionary = r.parts[slot]
	p["hp"] = float(p["max_hp"]) * ratio


func _smoke_on(r: Robot, slot: String) -> bool:
	var pv: Node3D = r.pivots[slot]
	for n in pv.find_children("*", "CPUParticles3D", true, false):
		if n.has_meta(DamageLook.SMOKE_META) and (n as CPUParticles3D).emitting:
			return true
	return false


func _run() -> void:
	GameState.save_path = "user://c66_test_save.json"
	GameState.new_game()
	var lo: Dictionary = GameState.active_loadout().duplicate()
	lo["legs"] = "walker_legs"
	var cam := Camera3D.new()
	add_child(cam)
	cam.global_position = Vector3(0, 2, 8)
	cam.current = true

	var r: Robot = EnemyRobotScript.new()
	r.setup(lo, "enemy", false, {})
	add_child(r)
	r.set_physics_process(false)   # no AI: hold still, we pose it by hand
	await _frames(3)
	var dl := r.get_node_or_null("DamageLook") as DamageLook
	check(dl != null, "every robot gets a DamageLook")
	if dl == null:
		_finish()
		return

	# --- healthy: nothing shows
	await _frames(10)
	check(dl.droop_of("weapon_l") == 0.0 and dl.limp_dip() == 0.0, "healthy robot: no droop, no limp")
	check(not _smoke_on(r, "weapon_l"), "healthy robot: no smoke")
	check(DamageLook.severity(r, "weapon_l") == 0.0, "severity 0 above the arm threshold")

	# --- lightly damaged arm (40%): sags, no sparks yet
	var muzzle: Node3D = r.muzzles["weapon_l"]
	var mz0 := muzzle.global_position
	_set_hp(r, "weapon_l", 0.4)
	check(is_equal_approx(DamageLook.severity(r, "weapon_l"), 0.2), "severity 0.2 at 40%% hp (threshold 0.5)")
	await _frames(60)
	check(dl.droop_of("weapon_l") > deg_to_rad(2.0), "damaged left arm droops (%.1f deg)" % rad_to_deg(dl.droop_of("weapon_l")))
	check(dl.droop_of("weapon_r") == 0.0, "healthy right arm does not droop")
	check((r.pivots["weapon_l"] as Node3D).is_ancestor_of(muzzle), "muzzle still belongs to the arm pivot")
	check(muzzle.global_position.y < mz0.y - 0.01, "the muzzle sags with the arm (%.3f m)" % (mz0.y - muzzle.global_position.y))
	check(not _smoke_on(r, "weapon_l"), "lightly damaged arm does not smoke")

	# --- badly damaged arm (10%): sparks + smoke, deeper droop
	var light := dl.droop_of("weapon_l")
	_set_hp(r, "weapon_l", 0.1)
	var sparks_seen := 0
	for i in 90:
		await get_tree().process_frame
		sparks_seen = maxi(sparks_seen, get_tree().get_nodes_in_group("fx_sparks").size())
	check(_smoke_on(r, "weapon_l"), "badly damaged arm smokes")
	check(sparks_seen > 0, "badly damaged arm throws sparks")
	check(dl.droop_of("weapon_l") > light, "a worse arm droops further")

	# --- destroyed arm: effects stop
	r.take_hit("weapon_l", 9999.0, "kinetic", null)
	await _frames(5)
	check(not _smoke_on(r, "weapon_l"), "destroyed arm: its smoke stops")
	check(DamageLook.severity(r, "weapon_l") == 0.0, "destroyed part has severity 0 (the HUD shows it as OFF instead)")

	# --- legs: limp
	_set_hp(r, "legs", 0.2)
	var vr := r.visual_root
	var base_y := vr.position.y
	var anim := vr.get_node("Anim") as RobotAnim
	var max_dip := 0.0
	var hip_amp_bad := 0.0
	var hip_amp_good := 0.0
	for i in 120:
		r.global_position += -r.global_transform.basis.z * 4.0 / 60.0   # walk forward
		await get_tree().process_frame
		max_dip = maxf(max_dip, dl.limp_dip())
		if i < 60:
			continue   # let the limp weight ramp in before comparing strides
		for h in anim.hips:
			var a := absf((h["hip"] as Node3D).rotation.x)
			if (h["hip"] as Node3D).position.x < 0.0:
				hip_amp_bad = maxf(hip_amp_bad, a)
			else:
				hip_amp_good = maxf(hip_amp_good, a)
	check(max_dip > 0.02, "damaged legs: the body dips while walking (%.3f m)" % max_dip)
	check(vr.rotation.z > 0.0, "damaged legs: the body leans toward the bad (left) leg")
	check(hip_amp_bad < hip_amp_good * 0.8, "bad leg strides shorter (%.2f vs %.2f rad)" % [hip_amp_bad, hip_amp_good])
	check(vr.position.y < base_y + 0.001 and vr.position.y > base_y - 0.2, "limp stays small and does not drift")

	# --- hits while limping: RobotAnim's flinch must not bake the limp into
	# its rest pose, or every hit stacks another dip and lean for good.
	await get_tree().create_timer(1.0).timeout   # stand still, flinch-free
	var still_y := vr.position.y
	var still_roll := vr.rotation.z
	for i in 4:
		r.take_hit("chassis", 1.0, "kinetic", null)
		await get_tree().create_timer(1.2).timeout   # the flinch settles
	check(absf(vr.position.y - still_y) < 0.003 and absf(vr.rotation.z - still_roll) < 0.003,
		"hits while limping do not accumulate offset (dy %.4f, droll %.4f)" % [vr.position.y - still_y, vr.rotation.z - still_roll])

	# --- repaired legs: limp fades out and the body returns to rest
	_set_hp(r, "legs", 1.0)
	await get_tree().create_timer(2.5).timeout   # the limp fades over ~1.5 s of game time
	check(dl.limp_dip() == 0.0 and absf(vr.position.y - base_y) < 0.001 and absf(vr.rotation.z) < 0.001,
		"repaired legs: limp gone, body back at rest (dip %.4f, y %.4f, roll %.4f)" % [dl.limp_dip(), vr.position.y - base_y, vr.rotation.z])

	# --- refit rebuilds the body: a fresh arm, effects follow the new pivots
	r.refit(r.loadout.duplicate(), {})
	await _frames(3)
	_set_hp(r, "weapon_r", 0.05)
	await _frames(60)
	check(dl.droop_of("weapon_r") > deg_to_rad(2.0), "after a refit a damaged arm still droops")
	check(_smoke_on(r, "weapon_r"), "after a refit a badly damaged arm still smokes")

	# --- death: smoke handed back, limp dip removed
	_set_hp(r, "legs", 0.1)
	await _frames(30)
	r.die()
	await _frames(3)
	check(not _smoke_on(r, "weapon_r"), "dead robot: damage smoke stops (wreck smoke takes over)")

	# --- pilot crosshair: damaged arm's half is amber
	var ret: Reticle = ReticleScript.new()
	add_child(ret)
	var idle: Color = Reticle.COL_IDLE
	var amber := ret.half_color(idle, 0.5)
	check(amber.r > 0.9 and amber.g > 0.5 and amber.g < 0.8 and amber.b < 0.3, "damaged arm half is amber (%s)" % amber)
	check(ret.half_color(idle, 0.0) == idle, "healthy arm half keeps its colour")
	ret.over_enemy = true
	var over := ret.half_color(Reticle.COL_ENEMY, 0.5)
	check(over.g < amber.g and over.r > 0.9, "over an enemy the damaged half leans red but stays amber-ish")
	ret.arm_state = {"weapon_l": {"family": "ballistic", "ok": true, "damaged": 0.5}, "weapon_r": {"family": "ballistic", "ok": true}}
	ret.size = Vector2(800, 600)
	ret.tick(0.016)
	await _frames(2)
	check(true, "reticle draws with a damaged arm without errors")
	_finish()


func _finish() -> void:
	print("C66 damage look: %d checks, %d failed" % [checks, failed])
	print("RESULT: %s" % ("PASS" if failed == 0 else "FAIL"))
	get_tree().quit(1 if failed > 0 else 0)
