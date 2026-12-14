extends Node
## C54 robot body language: aim (torso/head/arms track the target), hit
## flinch scaled by damage, a bigger stagger, and the death topple for every
## locomotion type (the wreck's origin moves to where the body lies).
##
## Headless test:  godot --headless --path . res://tests/c54_anim_test.tscn
## Screenshots:    VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##   godot --path . --rendering-driver opengl3 res://tests/c54_anim_test.tscn -- --shots=/tmp/c54

const BIPED := {"chassis": "brawler_hull", "head": "marksman_eye", "legs": "strider_legs", "weapon_l": "scrap_rifle", "weapon_r": "ion_laser", "core": "reactor_core"}
const LEGS_BY_TYPE := {"wheels": "cartwheel_bogies", "legs": "strider_legs", "treads": "mudcrawler_treads", "hover": "skimmer_skirt", "spider": "tick_rig", "quad": "ox_quad", "jets": "kick_jets"}

var failures := 0
var checks := 0
var shots_dir := ""
var arena: Arena
var cam: Camera3D


class Arena extends Node3D:
	func log_msg(_t: String) -> void:
		pass

	func spawn_part_pickup(_id: String, _pos: Vector3, _inst: Dictionary = {}) -> void:
		pass


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _grab(n: String) -> void:
	if shots_dir == "":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/c54-%s.png" % [shots_dir, n])
	print("SHOT c54-", n)


func _bot(loadout: Dictionary, pos: Vector3, yaw: float = 0.0) -> EnemyRobot:
	var r := EnemyRobot.new()
	r.display_name = "Test Bot"
	r.setup(loadout, "enemy")
	arena.add_child(r)
	r.global_position = pos
	r.rotation.y = yaw
	r.brain = null                       # the test drives target/state itself
	r.set_physics_process(false)
	return r


func _anim(r: Robot) -> RobotAnim:
	return r.visual_root.get_node("Anim") as RobotAnim


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots_dir = a.trim_prefix("--shots=")
			DirAccess.make_dir_recursive_absolute(shots_dir)
	arena = Arena.new()
	arena.add_to_group("yard")
	add_child(arena)
	_stage()
	await _test_aim()
	await _test_flinch()
	await _test_post_setup_scale()
	await _test_topple_all()
	print("c54_anim_test: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _stage() -> void:
	var floor_body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(80, 1, 80)
	cs.shape = bs
	cs.position.y = -0.5
	floor_body.add_child(cs)
	RobotBuilder.add_box(floor_body, Vector3(80, 0.2, 80), Vector3(0, -0.1, 0), Color(0.33, 0.31, 0.28))
	arena.add_child(floor_body)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.9, 0.6, 0)
	sun.shadow_enabled = true
	arena.add_child(sun)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.55, 0.6, 0.66)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.6, 0.6, 0.65)
	arena.add_child(env)
	cam = Camera3D.new()
	arena.add_child(cam)
	cam.current = true


func _look(from: Vector3, at: Vector3) -> void:
	cam.global_position = from
	cam.look_at(at)


# --------------------------------------------------------------------- aim
func _test_aim() -> void:
	print("aim")
	var a := _bot(BIPED, Vector3(0, 0, 0))
	var t := _bot(BIPED, Vector3(-6, 3.5, -6))   # up and to the front-left
	t.visible = false
	t.global_position = Vector3(-6, 3.5, -6)
	await _secs(0.3)
	var ch: Node3D = a.pivots["chassis"]
	var hp: Node3D = a.pivots["head"]
	var arm: Node3D = a.pivots["weapon_l"]
	check(absf(ch.rotation.y) < 0.01, "no target: torso at rest")
	a.target = t
	a.state = "engage"
	await _secs(1.0)
	# Target is to the left (-X) in front (-Z): yaw = atan2(-dx, -dz) > 0.
	check(ch.rotation.y > 0.1 and ch.rotation.y <= RobotAnim.TORSO_MAX_YAW + 0.001, "torso turns toward the target, clamped (%.2f)" % ch.rotation.y)
	check(hp.rotation.y > ch.rotation.y, "head turns further than the torso (%.2f)" % hp.rotation.y)
	check(hp.rotation.x > 0.05, "head pitches up at a raised target (%.2f)" % hp.rotation.x)
	check(arm.rotation.x > 0.05 and arm.rotation.y > 0.05, "AI arm pitches and yaws toward the target (%.2f, %.2f)" % [arm.rotation.x, arm.rotation.y])
	var core: Node3D = a.pivots["core"]
	check(absf(core.rotation.y - ch.rotation.y) < 0.001, "back-mounted core turns with the torso")
	if shots_dir != "":
		t.visible = true
		_look(Vector3(5.5, 2.6, -1.0), Vector3(-1.0, 1.6, -1.5))
		await _secs(0.4)
		await _grab("aim-pose")
		t.visible = false
	a.state = "patrol"
	await _secs(1.2)
	check(absf(ch.rotation.y) < 0.05, "losing the target relaxes the torso (%.3f)" % ch.rotation.y)
	a.queue_free()
	t.queue_free()
	await _secs(0.1)


# ------------------------------------------------------------------ flinch
func _test_flinch() -> void:
	print("flinch")
	var a := _bot(BIPED, Vector3(0, 0, 0))
	var att := _bot(BIPED, Vector3(0, 0, -8), PI)   # in front of `a`
	att.visible = false
	await _secs(0.2)
	var anim := _anim(a)
	a.health_mult = 50.0
	for s in a.parts:
		a.parts[s]["hp"] = 5000.0
		a.parts[s]["max_hp"] = 5000.0
	a.take_hit("chassis", 4.0, "kinetic", att)
	var peak_small := 0.0
	for i in 20:
		await get_tree().process_frame
		peak_small = maxf(peak_small, a.visual_root.rotation.x)
	check(peak_small > 0.005, "a hit from the front rocks the body back (%.3f)" % peak_small)
	await _secs(1.2)
	check(absf(a.visual_root.rotation.x) < 0.01 and a.visual_root.position.y > -0.001, "body settles back to rest")
	a.take_hit("chassis", 40.0, "kinetic", att)
	var peak_big := 0.0
	for i in 20:
		await get_tree().process_frame
		peak_big = maxf(peak_big, a.visual_root.rotation.x)
	check(peak_big > peak_small * 1.5, "a heavier hit flinches harder (%.3f vs %.3f)" % [peak_big, peak_small])
	await _secs(1.2)
	a.take_hit("weapon_r", 30.0, "kinetic", att)
	await get_tree().process_frame
	await get_tree().process_frame
	check(absf((a.pivots["weapon_r"] as Node3D).rotation.x) > 0.05, "the hit arm's pivot jolts")
	await _secs(1.2)
	a.take_hit("chassis", 4.0, "kinetic", att)
	a.stagger(0.6)
	var peak_st := 0.0
	var drop := 0.0
	for i in 24:
		await get_tree().process_frame
		peak_st = maxf(peak_st, a.visual_root.rotation.x)
		drop = maxf(drop, -a.visual_root.position.y)
	check(peak_st > peak_big, "a stagger rocks the body more than any hit (%.3f)" % peak_st)
	check(drop > 0.05 or anim._drop > 0.0 or peak_st > 0.2, "the knees give on a stagger (drop %.3f)" % drop)
	if shots_dir != "":
		# Slow time so the software renderer catches the rock-back near its peak.
		await _secs(1.5)
		att.visible = true
		_look(Vector3(6.5, 1.8, -1.0), Vector3(0, 1.3, -1.5))
		await _secs(0.3)
		a.take_hit("chassis", 4.0, "kinetic", att)
		a.status._dr_count = 0
		a.stagger_timer = 0.0   # physics is off here, so the old stagger never ran down
		await get_tree().process_frame
		await get_tree().process_frame
		a.stagger(0.6)
		Engine.time_scale = 0.05
		for i in 60:
			await get_tree().process_frame
			if a.visual_root.rotation.x > 0.2:
				break
		print("stagger shot tilt %.3f" % a.visual_root.rotation.x)
		await _grab("stagger-mid")
		Engine.time_scale = 1.0
	a.queue_free()
	att.queue_free()
	await _secs(0.1)


# ----------------------------------------------- scale set after setup
## CompanionRobot.configure shrinks its visual root after setup and the convoy
## hauler scales its visuals after setup: a flinch or topple must keep it.
func _test_post_setup_scale() -> void:
	print("post-setup scale")
	var comp := CompanionRobot.new()
	comp.configure(CompanionData.default_companion())
	arena.add_child(comp)
	comp.global_position = Vector3(-4, 0, 4)
	comp.set_physics_process(false)
	var want_c := comp.visual_root.scale.x
	var hauler: Robot = (preload("res://scripts/events/hauler_bot.gd") as GDScript).new()
	hauler.setup(BIPED, "enemy", false)
	for c in hauler.get_children():
		if c is Node3D and not (c is Label3D):
			(c as Node3D).scale = Vector3.ONE * 1.7
	arena.add_child(hauler)
	hauler.global_position = Vector3(4, 0, 4)
	hauler.set_physics_process(false)
	var att := _bot(BIPED, Vector3(0, 0, -8), PI)
	att.visible = false
	await _secs(0.2)
	check(absf(want_c - 0.6) < 0.01, "companion visual root shrunk to 0.6 (%.2f)" % want_c)
	for pair in [[comp, want_c, "companion"], [hauler, 1.7, "hauler"]]:
		var r: Robot = pair[0]
		var want: float = pair[1]
		var what: String = pair[2]
		for s in r.parts:
			r.parts[s]["hp"] = 5000.0
			r.parts[s]["max_hp"] = 5000.0
		r.take_hit("chassis", 30.0, "kinetic", att)
		var worst := 0.0
		for i in 20:
			await get_tree().process_frame
			worst = maxf(worst, absf(r.visual_root.transform.basis.get_scale().x - want))
		check(worst < 0.01, "%s keeps its %.1f scale during a flinch (off by %.3f)" % [what, want, worst])
		await _secs(1.2)
		check(absf(r.visual_root.scale.x - want) < 0.01, "%s keeps its scale after the flinch settles (%.2f)" % [what, r.visual_root.scale.x])
		r.take_hit("chassis", 99999.0, "kinetic", att)
		await _secs(1.4)
		check(r.dead and _anim(r)._topple_done, "%s toppled" % what)
		var sc := r.visual_root.transform.basis.get_scale()
		check(absf(sc.x - want) < 0.01 and absf(sc.y - want) < 0.01, "%s keeps its %.1f scale after the topple (%.2f)" % [what, want, sc.y])
	comp.queue_free()
	hauler.queue_free()
	att.queue_free()
	await _secs(0.1)


# ------------------------------------------------------------------ topple
func _test_topple_all() -> void:
	print("topple")
	var bots: Array = []
	var starts: Array = []
	var x := -21.0
	for kind in LEGS_BY_TYPE:
		var lo := BIPED.duplicate()
		lo["legs"] = LEGS_BY_TYPE[kind]
		var r := _bot(lo, Vector3(x, 0, 0))
		r.set_meta("kind", kind)
		bots.append(r)
		starts.append(r.global_position)
		x += 7.0
	var att := _bot(BIPED, Vector3(0, 0, -12), PI)
	att.visible = false
	await _secs(0.2)
	for r in bots:
		(r as Robot).take_hit("chassis", 99999.0, "kinetic", att)
	await _secs(0.2)
	for r in bots:
		check((r as Robot).dead, "%s bot died" % String(r.get_meta("kind")))
	await _secs(1.2)
	for i in bots.size():
		var r: EnemyRobot = bots[i]
		var kind := String(r.get_meta("kind"))
		var anim := _anim(r)
		var up := r.visual_root.global_transform.basis.y.normalized()
		var tilt := rad_to_deg(acos(clampf(up.dot(Vector3.UP), -1.0, 1.0)))
		check(anim._topple_done, "%s: topple finished" % kind)
		# Robot.die()'s random death tilt must not be baked into the rest pose:
		# it could cancel a slump and leave the wreck upright.
		check(absf(tilt - rad_to_deg(anim._topple_angle)) < 1.0, "%s: lies at its topple angle alone (%.1f vs %.1f deg)" % [kind, tilt, rad_to_deg(anim._topple_angle)])
		check(tilt > (3.0 if kind in ["wheels", "treads", "spider"] else 60.0), "%s: body tipped over (%.0f deg)" % [kind, tilt])
		# Hit from the front (-Z): falls backward (+Z).
		var moved: Vector3 = r.global_position - (starts[i] as Vector3)
		check(moved.z > 0.5 or tilt < 30.0, "%s: wreck origin moved to where it lies (%.2f m back)" % [kind, moved.z])
		var chest := r.visual_root.global_transform * Vector3(0, r.chest_height, 0)
		check(Vector2(chest.x - r.global_position.x, chest.z - r.global_position.z).length() < 1.0,
			"%s: wreck origin sits under the lying body (%.2f m)" % [kind, Vector2(chest.x - r.global_position.x, chest.z - r.global_position.z).length()])
		var lowest := _lowest_mesh_y(r.visual_root)
		check(lowest > -0.6, "%s: wreck not sunk into the ground (lowest %.2f)" % [kind, lowest])
		check(r.is_in_group("wrecks") and not r.salvage.is_empty(), "%s: wreck still strippable" % kind)
		check(not anim.is_processing(), "%s: anim stops processing once landed" % kind)
	if shots_dir != "":
		att.visible = true
		_look(Vector3(0, 9.0, 17.0), Vector3(0, 0.3, 1.5))
		await _secs(0.3)
		await _grab("toppled-wrecks")
	# With physics back on, the tipped body collider rests on the floor: the
	# wreck neither floats up (dug-in collider) nor drops through.
	for r in bots:
		(r as Node).set_physics_process(true)
	await _secs(1.0)
	for r in bots:
		var y := (r as Node3D).global_position.y
		check(absf(y) < 0.2, "%s: wreck rests on the floor under physics (y %.2f)" % [String(r.get_meta("kind")), y])
	# Strip check: a wreck's salvage pops cleanly after the topple.
	var first: EnemyRobot = bots[0]
	var n := first.salvage.size()
	check(first.strip_next() != "" and first.salvage.size() == n - 1, "toppled wreck strips a part")


func _lowest_mesh_y(n: Node) -> float:
	var lo := 999.0
	if n is MeshInstance3D and (n as MeshInstance3D).is_visible_in_tree():
		var mi := n as MeshInstance3D
		var aabb := mi.get_aabb()
		var c := mi.global_transform * aabb.get_center()
		lo = c.y
	for ch in n.get_children():
		lo = minf(lo, _lowest_mesh_y(ch))
	return lo
