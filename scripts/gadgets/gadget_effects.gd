class_name GadgetEffects
extends RefCounted
## What each gadget does. Numbers come from data/gadgets.json "params".
##   apply_self(id, user)            Patch Nanites, Cryo Flask
##   place(id, user, pos)            Clamp Mine, Sentry Pod
##   detonate(id, parent, pos, by)   thrown gadgets on landing
## Damage always goes through Robot.take_hit with the user as attacker, so
## enemies aggro on the thrower, kills are credited and the HUD shows hits.

const NaniteScript := preload("res://scripts/gadgets/nanite_repair.gd")
const MineScript := preload("res://scripts/gadgets/proximity_mine.gd")
const SentryScript := preload("res://scripts/gadgets/sentry_pod.gd")
const LureScript := preload("res://scripts/gadgets/lure_beacon.gd")


static func is_hostile(a: Robot, b: Robot) -> bool:
	if b == null or not is_instance_valid(b) or b.dead or b == a or b.untouchable:  # Tyler 12/18 #6
		return false
	var team := a.team if a != null and is_instance_valid(a) else "player"
	return b.team != team


static func _robots(tree: SceneTree) -> Array:
	return tree.get_nodes_in_group(Robot.GROUP) if tree else []


# ------------------------------------------------------------------ self
## Instant gadgets on the user's own bot. Returns false if it had no use
## (nothing to repair / no heat), so the gadget isn't wasted.
static func apply_self(id: String, user: Robot) -> bool:
	var used := _apply_self(id, user)
	if used:
		GadgetFx.signature(user.get_parent(), user.global_position, id, 2.5)
	return used


static func _apply_self(id: String, user: Robot) -> bool:
	match GadgetDB.effect(id):
		"patch_nanites":
			if most_damaged_slot(user) == "":
				return false
			var n: Node = NaniteScript.new()
			n.setup(user, GadgetDB.param(id, "heal", 70.0), GadgetDB.param(id, "seconds", 4.0))
			user.add_child(n)
			return true
		"cryo_flask":
			if user.heat <= 0.5 and user.shutdown_timer <= 0.0:
				return false
			user.heat = maxf(0.0, user.heat - GadgetDB.param(id, "heat_dump", 100.0))
			if bool(GadgetDB.params(id).get("ends_shutdown", true)) and user.shutdown_timer > 0.0:
				user.shutdown_timer = 0.0
			coolant_fx(user)
			return true
	return false


## Slot of the non-destroyed part with the lowest health ratio below 100%.
static func most_damaged_slot(r: Robot) -> String:
	var best := ""
	var best_ratio := 0.999
	for slot in r.parts:
		var p: Dictionary = r.parts[slot]
		if bool(p["destroyed"]):
			continue
		var ratio := float(p["hp"]) / maxf(1.0, float(p["max_hp"]))
		if ratio < best_ratio:
			best_ratio = ratio
			best = String(slot)
	return best


static func coolant_fx(user: Robot) -> void:
	var parent := user.get_parent()
	var pos := user.chest_point()
	GadgetFx.flash(parent, pos, Color(0.6, 0.85, 1.0), 6.0, 7.0, 0.6)
	var v := GadgetFx.emitter(parent, pos, Color(0.95, 0.98, 1.0, 0.9), Color(0.6, 0.8, 1.0, 0.0), 40, 1.2, 0.9, false)
	if v:
		v.material_override = GadgetFx.particle_mat(false, true)
		v.initial_velocity_min = 2.0
		v.initial_velocity_max = 5.0
		v.damping_min = 3.0
		v.damping_max = 5.0
		v.gravity = Vector3(0, 1.5, 0)
		v.scale_amount_curve = GadgetFx.curve(0.5, 1.6)
	GadgetFx.aura(user, Color(0.6, 0.85, 1.0), 0.8, 24, false)
	GadgetFx.sound(user.get_tree(), "flame", pos, -4.0, 1.6)


# ----------------------------------------------------------------- place
static func place(id: String, user: Robot, pos: Vector3) -> Node3D:
	var parent := user.get_parent()
	GadgetFx.signature(parent, pos, id, 2.0)
	match GadgetDB.effect(id):
		"clamp_mine":
			var m: Node3D = MineScript.new()
			m.setup(user, id)
			parent.add_child(m)
			m.global_position = pos
			return m
		"sentry_pod":
			var s: Node3D = SentryScript.new()
			s.setup(user, id)
			parent.add_child(s)
			s.global_position = pos
			s.rotation.y = user.rotation.y
			return s
	return null


# -------------------------------------------------------------- thrown
static func detonate(id: String, parent: Node, pos: Vector3, by: Robot) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	GadgetFx.signature(parent, pos, id, GadgetDB.param(id, "radius", 4.0))
	match GadgetDB.effect(id):
		"murk_canister":
			GadgetSmoke.spawn(parent, pos, GadgetDB.param(id, "radius", 6.5), GadgetDB.param(id, "seconds", 13.0),
				GadgetDB.param(id, "close_sense", 3.5), by.team if by else "player")
		"arc_snare":
			arc_blast(parent, pos, by, GadgetDB.param(id, "radius", 6.0), GadgetDB.param(id, "stun", 2.6), GadgetDB.param(id, "damage", 6.0))
		"shrapnel_puck":
			blast(parent, pos, by, id)
		"lure_beacon":
			var l: Node3D = LureScript.new()
			l.setup(by, id)
			parent.add_child(l)
			l.global_position = pos


## Explosive damage to the nearest exposed part of every hostile robot in
## the radius (blocked by walls), with knockback and an alerting bang.
static func blast(parent: Node, pos: Vector3, by: Robot, id: String) -> Array:
	var radius := GadgetDB.param(id, "radius", 5.0)
	var dmg := GadgetDB.param(id, "damage", 70.0)
	var falloff := GadgetDB.param(id, "falloff", 0.6)
	var kb := GadgetDB.param(id, "knockback", 8.0)
	var hit: Array = []
	var tree := parent.get_tree()
	var space := (parent as Node3D).get_world_3d().direct_space_state if parent is Node3D else null
	var center := pos + Vector3(0, 0.5, 0)
	for n in _robots(tree):
		var r := n as Robot
		if not is_hostile(by, r):
			continue
		var best_slot := ""
		var best_d := radius
		for s in r.parts:
			if bool(r.parts[s]["destroyed"]):
				continue
			var pv: Node3D = r.pivots.get(s)
			if pv == null:
				continue
			var d := pv.global_position.distance_to(center)
			if d < best_d:
				best_d = d
				best_slot = String(s)
		if best_slot == "":
			continue
		if space and _wall_between(space, center, r.chest_point()):
			continue
		var k := 1.0 - falloff * (best_d / radius)
		r.take_hit(best_slot, dmg * k, "kinetic", by)
		var push := r.global_position - pos
		push.y = 0.0
		if push.length() > 0.01:
			r.apply_knockback(push.normalized() * kb * k)
		r.stagger()
		hit.append(r)
	GadgetFx.explosion(parent, pos, radius, GadgetDB.color(id) if GadgetDB.loot_only(id) else Color(0, 0, 0, 0))
	GadgetFx.sound(tree, "explosion", pos, 6.0, 1.1)
	noise(tree, pos, GadgetDB.param(id, "noise_radius", 40.0), 8.0, by)
	_add_alert(tree, 4.0)
	return hit


## Stun every hostile robot in the radius: no moving, no firing, weapons
## released. Bypasses stagger diminishing returns on purpose.
static func arc_blast(parent: Node, pos: Vector3, by: Robot, radius: float, stun_s: float, dmg: float) -> Array:
	var tree := parent.get_tree()
	var space := (parent as Node3D).get_world_3d().direct_space_state if parent is Node3D else null
	var center := pos + Vector3(0, 0.6, 0)
	var hit: Array = []
	for n in _robots(tree):
		var r := n as Robot
		if not is_hostile(by, r):
			continue
		if r.global_position.distance_to(pos) > radius + 0.5:
			continue
		if space and _wall_between(space, center, r.chest_point()):
			continue
		stun(r, stun_s)
		if dmg > 0.0:
			r.take_hit("chassis", dmg, "energy", by)
		hit.append(r)
	GadgetFx.arc_burst(parent, pos, radius, hit)
	GadgetFx.sound(tree, "laser", pos, 4.0, 0.55)
	noise(tree, pos, radius * 4.0, 5.0, by)
	return hit


static func stun(r: Robot, seconds: float) -> void:
	if r == null or r.dead:
		return
	r.stagger_timer = maxf(r.stagger_timer, seconds)
	r.release_all_weapons()
	r.velocity = Vector3(0, r.velocity.y, 0)
	r.set_meta("gadget_stunned_until", Time.get_ticks_msec() + int(seconds * 1000.0))
	GadgetFx.stun_crackle(r, r.chest_height, seconds)


static func is_stunned(r: Robot) -> bool:
	return r != null and r.stagger_timer > 0.0 and Time.get_ticks_msec() < int(r.get_meta("gadget_stunned_until", 0))


static func _wall_between(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(a, b, 1)
	var hit := space.intersect_ray(q)
	return not hit.is_empty() and (hit["position"] as Vector3).distance_to(b) > 0.6


# ------------------------------------------------------------- AI hooks
## A loud noise: unaware rogue bots in the radius come to investigate.
static func noise(tree: SceneTree, pos: Vector3, radius: float, seconds: float, _by: Robot = null) -> int:
	var n := 0
	for e in tree.get_nodes_in_group("enemies"):
		var en := e as EnemyRobot
		if en == null or en.dead or not is_instance_valid(en):
			continue
		if en.global_position.distance_to(pos) > radius:
			continue
		if en.has_method("investigate"):
			en.investigate(pos, seconds)
			n += 1
	return n


static func _add_alert(tree: SceneTree, amount: float) -> void:
	for y in tree.get_nodes_in_group("yard"):
		if y.has_method("add_alert"):
			y.call("add_alert", amount, "gadget")


## Rival pilots carry one smoke canister and pop it when they break off
## (called from RivalRobot's flee decision).
static func rival_smoke(r: Robot) -> bool:
	if r == null or r.dead or not r.is_inside_tree() or int(r.get_meta("gadget_smoke", 1)) <= 0:
		return false
	# Only when actually under fire (not when merely avoiding a distant pilot).
	var t_hit: Variant = r.get("last_attacker_time")
	if t_hit == null or Time.get_ticks_msec() / 1000.0 - float(t_hit) > 5.0:
		return false
	r.set_meta("gadget_smoke", 0)
	var id := "murk_canister"
	GadgetSmoke.spawn(r.get_parent(), r.global_position, GadgetDB.param(id, "radius", 6.5) * 0.85,
		GadgetDB.param(id, "seconds", 13.0) * 0.7, GadgetDB.param(id, "close_sense", 3.5), r.team)
	return true
