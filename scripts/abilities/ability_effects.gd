class_name AbilityEffects
extends RefCounted
## Gameplay side of every core ability. Called by CoreAbility:
##   activate(a, id, dir) -> bool   start the effect (false = nothing happened)
##   tick(a, id, delta)             per frame while the effect lasts
##   deactivate(a, id)              effect time ran out (or the dome broke)
## Numbers come from data/abilities.json through AbilityDB.param(id, key, a.power).

const MendFieldScript := preload("res://scripts/abilities/mend_field.gd")
const PICKUP_STOP := 1.4      # pulled pickups stop this close (inside pickup range)


static func _p(a: CoreAbility, id: String, key: String, fallback: float = 0.0) -> float:
	return AbilityDB.param(id, key, a.power, fallback)


static func activate(a: CoreAbility, id: String, dir: Vector3) -> bool:
	var r := a.robot
	if r == null or not r.is_inside_tree():
		return false
	a.last_hits = 0
	match id:
		"bulwark":
			return _bulwark(a)
		"overclock":
			return _overclock(a)
		"phase_step":
			return blink(a, dir)
		"shock_pulse":
			return pulse(a)
		"echo_ping":
			return ping(a)
		"mend_field":
			return mend(a)
		"magnet_lure":
			return _magnet_start(a)
		"heat_purge":
			return purge(a)
	return false


static func tick(a: CoreAbility, id: String, delta: float) -> void:
	match id:
		"magnet_lure":
			magnet_tick(a, delta)
		"bulwark":
			AbilityFx.shield_update(a)


static func deactivate(a: CoreAbility, id: String) -> void:
	var r := a.robot
	match id:
		"bulwark":
			a.shield_hp = 0.0
			if r != null and is_instance_valid(r):
				r.remove_meta(CoreAbility.META_SHIELD)
			AbilityFx.shield_down(a)
		"overclock":
			if r != null and is_instance_valid(r):
				for m in [CoreAbility.META_FIRE, CoreAbility.META_SPEED, CoreAbility.META_HEAT]:
					r.remove_meta(m)
			if a.aura_node != null and is_instance_valid(a.aura_node):
				a.aura_node.queue_free()
			a.aura_node = null
		"magnet_lure":
			if a.magnet_node != null and is_instance_valid(a.magnet_node):
				AbilityFx.stop_emitters(a.magnet_node)
			a.magnet_node = null


# ------------------------------------------------------------ bulwark
static func _bulwark(a: CoreAbility) -> bool:
	a.shield_max = _p(a, "bulwark", "absorb", 140.0)
	a.shield_hp = a.shield_max
	a.shield_arc_deg = _p(a, "bulwark", "arc_deg", 220.0)
	a.robot.set_meta(CoreAbility.META_SHIELD, true)
	AbilityFx.shield_up(a, _p(a, "bulwark", "radius", 2.3))
	AbilityFx.sound(a.robot, "boot", -6.0, 1.6)
	return true


# ----------------------------------------------------------- overclock
static func _overclock(a: CoreAbility) -> bool:
	var r := a.robot
	r.set_meta(CoreAbility.META_FIRE, _p(a, "overclock", "fire_rate", 1.5))
	r.set_meta(CoreAbility.META_SPEED, _p(a, "overclock", "speed", 1.3))
	r.set_meta(CoreAbility.META_HEAT, _p(a, "overclock", "heat_mult", 2.0))
	a.aura_node = AbilityFx.overclock_aura(r, AbilityDB.duration("overclock"))
	AbilityFx.sound(r, "laser", -4.0, 0.6)
	return true


# ---------------------------------------------------------- phase step
## Blinks up to `range` m along `dir` (flat; zero = facing). A body motion
## test with the robot's own collider stops the jump short of walls and
## other robots. Fails if there is less than min_range of room.
static func blink(a: CoreAbility, dir: Vector3) -> bool:
	var r := a.robot
	var d := dir
	d.y = 0.0
	if d.length() < 0.1:
		d = -r.global_transform.basis.z
		d.y = 0.0
	if d.length() < 0.01:
		d = Vector3.FORWARD
	d = d.normalized()
	var reach := _p(a, "phase_step", "range", 11.0)
	var lift := Vector3(0, 0.35, 0)
	var from_xf := r.global_transform
	from_xf.origin += lift
	var params := PhysicsTestMotionParameters3D.new()
	params.from = from_xf
	params.motion = d * reach
	params.margin = 0.05
	var res := PhysicsTestMotionResult3D.new()
	var dist := reach
	if PhysicsServer3D.body_test_motion(r.get_rid(), params, res):
		dist = maxf(0.0, res.get_travel().length() - 0.25)
	if dist < _p(a, "phase_step", "min_range", 1.5):
		a._say("No room to phase step.")
		return false
	var start := r.global_position
	var to := start + d * dist
	# Settle onto the ground at the destination.
	var space := r.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(to + Vector3(0, 1.2, 0), to + Vector3(0, -6.0, 0), 1, r.exclude_rids)
	var g := space.intersect_ray(q)
	if not g.is_empty():
		to.y = (g["position"] as Vector3).y + 0.05
	r.global_position = to
	r.velocity = Vector3(r.velocity.x, 0.0, r.velocity.z) * 0.3
	if r is PlayerRobot:
		(r as PlayerRobot).dash_timer = 0.0
	a.set_meta("last_blink", {"from": start, "to": to, "dist": dist})
	AbilityFx.blink(r, start, to)
	AbilityFx.sound(r, "laser", -2.0, 1.8)
	return true


# --------------------------------------------------------- shock pulse
static func pulse(a: CoreAbility) -> bool:
	var r := a.robot
	var radius := _p(a, "shock_pulse", "radius", 9.0)
	var impulse := _p(a, "shock_pulse", "impulse", 26.0)
	var stag := _p(a, "shock_pulse", "stagger", 0.6)
	var dmg := _p(a, "shock_pulse", "damage", 10.0)
	var c := r.global_position
	var space := r.get_world_3d().direct_space_state
	var hit: Array = []
	for n in r.get_tree().get_nodes_in_group(Robot.GROUP):
		var t := n as Robot
		if t == null or t == r or t.dead or t.team == r.team or t.untouchable or not t.is_inside_tree():
			continue
		var to := t.global_position - c
		to.y = 0.0
		var dist := to.length()
		if dist > radius:
			continue
		var q := PhysicsRayQueryParameters3D.create(r.chest_point(), t.chest_point(), 1, r.exclude_rids)
		if not space.intersect_ray(q).is_empty():
			continue  # walls shield them
		var fall := 1.0 - 0.5 * clampf(dist / radius, 0.0, 1.0)
		var away := to.normalized() if dist > 0.1 else -r.global_transform.basis.z
		t.apply_knockback(away * impulse * fall)
		t.stagger(stag)
		if dmg > 0.0:
			t.take_hit("chassis", dmg * fall * r.damage_mult, "energy", r)
		hit.append(t)
	a.last_hits = hit.size()
	AbilityFx.pulse(r, radius, hit)
	AbilityFx.sound(r, "explosion", -4.0, 1.5)
	return true


# ----------------------------------------------------------- echo ping
static func ping(a: CoreAbility) -> bool:
	var r := a.robot
	var radius := _p(a, "echo_ping", "radius", 80.0)
	var secs := AbilityDB.duration("echo_ping")
	var alert_secs := _p(a, "echo_ping", "alert_seconds", 10.0)
	var until := CoreAbility.now() + secs
	var found: Array = []
	for n in r.get_tree().get_nodes_in_group(Robot.GROUP):
		var t := n as Robot
		if t == null or t == r or t.dead or t.team == r.team or t.untouchable or not t.is_inside_tree():
			continue
		if t.global_position.distance_to(r.global_position) > radius:
			continue
		t.set_meta(CoreAbility.META_PINGED, until)
		found.append(t)
		# They hear it: rivals learn where you are, rogue bots come to look.
		if t.is_in_group("rivals") and t.has_method("reveal"):
			t.call("reveal", alert_secs)
		elif t is EnemyRobot:
			(t as EnemyRobot).investigate(r.global_position, alert_secs)
	a.last_hits = found.size()
	var y := r.get_tree().get_first_node_in_group("yard")
	if y != null and y.has_method("add_alert"):
		y.call("add_alert", _p(a, "echo_ping", "alert", 6.0), "echo ping")
	AbilityFx.ping(r, found, secs)
	AbilityFx.sound(r, "alarm", -6.0, 1.4)
	return true


# ---------------------------------------------------------- mend field
static func mend(a: CoreAbility) -> bool:
	var r := a.robot
	var f: Node3D = MendFieldScript.new()
	f.setup(r, _p(a, "mend_field", "radius", 6.0), _p(a, "mend_field", "heal_per_sec", 16.0), AbilityDB.duration("mend_field"))
	r.get_parent().add_child(f)
	f.global_position = r.global_position
	a.set_meta("mend_field", f)
	AbilityFx.sound(r, "saw", -12.0, 2.0)
	return true


# -------------------------------------------------------- scrap magnet
static func _magnet_start(a: CoreAbility) -> bool:
	a.pulled.clear()
	a.scrap_pulled = 0
	a.magnet_node = AbilityFx.magnet(a.robot, _p(a, "magnet_lure", "radius", 28.0), AbilityDB.duration("magnet_lure"))
	AbilityFx.sound(a.robot, "clank", -4.0, 0.6)
	magnet_tick(a, 0.0)
	return true


## Slides loose part pickups toward the bot and pulls wreck scrap into cargo.
static func magnet_tick(a: CoreAbility, delta: float) -> void:
	var r := a.robot
	if r == null or not is_instance_valid(r) or r.dead or not r.is_inside_tree():
		return
	var radius := _p(a, "magnet_lure", "radius", 28.0)
	var speed := _p(a, "magnet_lure", "pull_speed", 14.0)
	var c := r.global_position
	for n in r.get_tree().get_nodes_in_group("pickups"):
		var p := n as Node3D
		if p == null or not p.is_inside_tree():
			continue
		var to := c - p.global_position
		to.y = 0.0
		var dist := to.length()
		if dist > radius:
			continue
		if not a.pulled.has(p.get_instance_id()):
			a.pulled[p.get_instance_id()] = true
			AbilityFx.tether(r, p)
		if dist > PICKUP_STOP:
			p.global_position += to.normalized() * minf(speed * delta, dist - PICKUP_STOP)
	a.last_hits = a.pulled.size()
	a._magnet_t -= delta
	if a._magnet_t > 0.0:
		return
	a._magnet_t = 0.25
	for n in r.get_tree().get_nodes_in_group("pickups"):
		var p := n as Node3D
		if p != null and a.pulled.has(p.get_instance_id()) and p.global_position.distance_to(c) > PICKUP_STOP + 0.6 and p.global_position.distance_to(c) < radius:
			AbilityFx.tether(r, p)
	var pr := r as PlayerRobot
	if pr == null:
		return
	for w in r.get_tree().get_nodes_in_group("wrecks"):
		var wreck := w as Robot
		if wreck == null or wreck == r or wreck.salvage_scrap <= 0:
			continue
		if wreck.global_position.distance_to(c) > radius:
			continue
		var s := int(round(wreck.take_wreck_scrap() * Perks.mult("wreck_scrap")))  # same perk as auto-collect
		pr.cargo_scrap += s
		a.scrap_pulled += s
		AbilityFx.tether(r, wreck)
		r._log("+ %d Scrap magnetised from %s" % [s, wreck.display_name])


# ---------------------------------------------------------- heat purge
## Vents every bit of heat (also ends an overheat shutdown) and blasts it out
## the front as a burning cone. More stored heat = more damage.
static func purge(a: CoreAbility) -> bool:
	var r := a.robot
	var stored := r.heat
	r.heat = 0.0
	r.shutdown_timer = 0.0
	var fwd := -r.global_transform.basis.z
	if r is PlayerRobot and (r as PlayerRobot).pilot_cam != null:
		fwd = -(r as PlayerRobot).pilot_cam.aim_transform.basis.z
	fwd.y = clampf(fwd.y, -0.06, 0.15)  # keep the jet roughly level (drone view aims down)
	fwd = fwd.normalized()
	var reach := _p(a, "heat_purge", "range", 9.0)
	var cone := _p(a, "heat_purge", "cone_deg", 55.0)
	var dmg := _p(a, "heat_purge", "damage", 30.0) * (1.0 + _p(a, "heat_purge", "heat_bonus", 0.4) * stored / 100.0)
	var from := r.chest_point() + fwd * 0.6
	var targets: Array = r.weapons.cone_targets(from, fwd, reach, cone)
	for t in targets:
		var tr: Robot = t["robot"]
		tr.take_hit(String(t["slot"]), dmg * r.damage_mult, "energy", r)
		if not tr.dead:
			tr.ignite(_p(a, "heat_purge", "burn_seconds", 3.0), _p(a, "heat_purge", "burn_dps", 6.0), _p(a, "heat_purge", "burn_heat", 10.0), r)
	a.last_hits = targets.size()
	a.set_meta("last_purge", {"stored": stored, "damage": dmg})
	AbilityFx.purge(r, from, fwd, reach, cone)
	AbilityFx.sound(r, "flame", 0.0, 0.8)
	return true
