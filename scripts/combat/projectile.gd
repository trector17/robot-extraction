extends Node3D
## Physical cannon slug: travels with gravity drop, swept-ray collision
## each physics frame, and on impact deals direct damage to the part it
## struck plus area splash (with falloff and knockback) to nearby robots.
## All damage routes through Robot.take_hit with the firing robot as
## attacker. Spawned by WeaponSystem; parented to the shooter's parent.

const Visuals := preload("res://scripts/combat/shot_visuals.gd")
const Cfg := preload("res://scripts/combat/combat_config.gd")
const SpecialFx := preload("res://scripts/combat/special_fx.gd")

var shooter: Robot
var slot: String = ""
var velocity: Vector3 = Vector3.ZERO
var gravity: float = 4.0
var damage: float = 40.0
var dmg_type: String = "kinetic"
var splash_radius: float = 3.5
var splash_mult: float = 0.55
var splash_falloff: float = 0.7
var knockback: float = 7.0
var splash_knockback: float = 5.0
var direct_stagger: bool = true
var special: String = ""
var life: float = 2.0
## Flak (More Parts): bursts when a hostile robot's chest comes within
## fuse_radius m, and airburst = true explodes at the end of its range
## instead of fizzling.
var fuse_radius: float = 0.0
var airburst: bool = false
var exclude: Array[RID] = []
var exploded: bool = false
## Gameplay mods (Seeker Lock): turn rate toward a target in rad/s (0 = none)
## and the cone (degrees) it looks for one in.
var homing: float = 0.0
var homing_cone: float = 40.0
var homing_target: Robot = null
## Pierce special (Duskbore Cannon): hits it can still punch through. Each
## part it passes costs it `pierce_falloff` of its damage; it explodes on a
## wall or on the last one.
var pierce_left: int = 0
var pierce_falloff: float = 0.6
var pierced: Array = []
var _prof: Dictionary = {}
var _weapon: Dictionary = {}
var _tint: Color
## Emitted on impact (point, robots hit) — handy for FX and tests.
signal impacted(point: Vector3, hit_robots: Array)


func setup(p_shooter: Robot, p_slot: String, from: Vector3, vel: Vector3, prof: Dictionary, p_damage: float, p_type: String, max_range: float, weapon: Dictionary = {}) -> void:
	shooter = p_shooter
	slot = p_slot
	top_level = true
	global_transform = Transform3D(Visuals.aim_basis(vel), from)
	velocity = vel
	damage = p_damage
	dmg_type = p_type
	gravity = float(prof.get("gravity", 4.0))
	splash_radius = float(prof.get("splash_radius", 3.5))
	splash_mult = float(prof.get("splash_mult", 0.55))
	splash_falloff = float(prof.get("splash_falloff", 0.7))
	knockback = float(prof.get("knockback", 7.0))
	splash_knockback = float(prof.get("splash_knockback", 5.0))
	direct_stagger = bool(prof.get("direct_stagger", true))
	special = String(prof.get("special", ""))
	fuse_radius = float(prof.get("fuse_radius", 0.0))
	airburst = bool(prof.get("airburst", false))
	_prof = prof
	_weapon = weapon
	if special == "pierce":
		var pc := Cfg.special("pierce")
		pierce_left = int(prof.get("pierce", pc.get("extra_hits", 2)))
		pierce_falloff = float(pc.get("falloff", 0.6))
	life = max_range / maxf(1.0, vel.length()) * 1.4
	exclude = p_shooter.exclude_rids.duplicate()
	homing = ModFx.wnum(p_shooter, p_slot, "homing")  # gameplay mods: Seeker Lock
	homing_cone = ModFx.wnum(p_shooter, p_slot, "homing_cone", 40.0)
	if homing > 0.0:
		gravity *= 0.25  # a guided round flies flat
	var kind := "shell" if weapon.is_empty() else Visuals.style(weapon)
	_tint = Visuals.color(weapon, kind)
	Visuals.flight(self, kind, _tint, 0.1)


func _physics_process(delta: float) -> void:
	if exploded:
		return
	life -= delta
	velocity.y -= gravity * delta
	if homing > 0.0:
		_steer(delta)
	var from := global_position
	var to := from + velocity * delta
	var q := PhysicsRayQueryParameters3D.create(from, to, Robot.RAY_MASK, exclude)
	q.collide_with_areas = true
	q.collide_with_bodies = true
	var space := get_world_3d().direct_space_state
	var hit := space.intersect_ray(q)
	# C72: slipped past a dashing bot; re-cast the segment without it so a
	# wall or bot just behind the grazer is still hit.
	# Each graze adds that bot to `exclude`, so this ends.
	while not hit.is_empty() and _grazed(hit["collider"]):
		q.exclude = exclude
		hit = space.intersect_ray(q)
	if not hit.is_empty():
		_impact(hit["position"], hit["collider"])
		return
	global_transform = Transform3D(Visuals.aim_basis(velocity), to)
	if fuse_radius > 0.0 and _fuse_tripped():
		_impact(global_position, null)
		return
	if life <= 0.0:
		if airburst:
			_impact(global_position, null)
			return
		queue_free()


## Proximity fuse: a live hostile robot's chest is within fuse_radius.
func _fuse_tripped() -> bool:
	var att: Robot = shooter if is_instance_valid(shooter) else null
	var team := att.team if att else ""
	for n in get_tree().get_nodes_in_group(Robot.GROUP):
		var r := n as Robot
		if r == null or r == att or r.dead or r.team == team or DashGuard.is_grazing(r):
			continue
		if r.chest_point().distance_to(global_position) <= fuse_radius:
			return true
	return false


## Seeker Lock: keeps a target in the cone ahead and turns toward it.
func _steer(delta: float) -> void:
	var att: Robot = shooter if is_instance_valid(shooter) else null
	if homing_target == null or not is_instance_valid(homing_target) or homing_target.dead:
		homing_target = null
		var best_a := homing_cone * 0.5
		for n in get_tree().get_nodes_in_group(Robot.GROUP):
			var r := n as Robot
			if r == null or r == att or r.dead or r.linked_out or (att != null and r.team == att.team):
				continue
			var to := r.chest_point() - global_position
			if to.length() > 80.0:
				continue
			var a := rad_to_deg(velocity.angle_to(to))
			if a < best_a:
				best_a = a
				homing_target = r
	if homing_target == null:
		return
	var want := (homing_target.chest_point() - global_position).normalized()
	var cur := velocity.normalized()
	var ang := cur.angle_to(want)
	if ang < 0.001:
		return
	var axis := cur.cross(want)
	if axis.length() < 0.0001:
		return
	velocity = velocity.rotated(axis.normalized(), minf(ang, homing * delta))


## C72: a slug that meets a bot inside its dash graze window passes through
## (the graze is scored once) and ignores that bot from then on.
func _grazed(col: Object) -> bool:
	if not (col is Area3D and col.has_meta("robot")):
		return false
	var t: Robot = col.get_meta("robot")
	var att: Robot = shooter if is_instance_valid(shooter) else null
	if t == null or t == att or t.dead or not DashGuard.is_grazing(t) or (att != null and t.team == att.team):
		return false
	DashGuard.intercept(t, String(col.get_meta("slot")), damage, dmg_type, att)
	exclude.append_array(t.exclude_rids)
	exclude.append((col as Area3D).get_rid())
	return true


func _impact(point: Vector3, col: Object) -> void:
	var att: Robot = shooter if is_instance_valid(shooter) else null
	var team := att.team if att else ""
	# Pierce: a live hostile part does not stop the shot; it takes the hit and
	# the round flies on (walls and wrecks still stop it).
	if pierce_left > 0 and col is Area3D and col.has_meta("robot"):
		var pt: Robot = col.get_meta("robot")
		if pt != att and not pt.dead and pt.team != team and not pt.untouchable:
			_pierce_through(point, col, pt)
			return
	exploded = true
	global_position = point
	var hit_robots: Array = pierced.duplicate()
	var direct: Robot = null
	if col is Area3D and col.has_meta("robot"):
		var t: Robot = col.get_meta("robot")
		if t != att and t.dead and t.team != team and t.is_shreddable_wreck():
			t.take_hit(String(col.get_meta("slot")), damage, dmg_type, att)  # wreck shredding
		elif t != att and not t.dead and t.team != team:
			direct = t
			_direct_hit(t, String(col.get_meta("slot")), att, point)
			if not hit_robots.has(t):
				hit_robots.append(t)
	# Splash: nearest intact part of every other hostile robot in radius.
	for n in get_tree().get_nodes_in_group(Robot.GROUP):
		var r := n as Robot
		if r == null or r == att or r == direct or pierced.has(r) or r.dead or r.team == team or r.untouchable:  # Tyler 12/18 #6
			continue
		var best_slot := ""
		var best_d := splash_radius
		for s in r.parts:
			if r.parts[s]["destroyed"]:
				continue
			var pv: Node3D = r.pivots.get(s)
			if pv == null:
				continue
			var d := pv.global_position.distance_to(point)
			if d < best_d:
				best_d = d
				best_slot = s
		if best_slot == "":
			continue
		var k := 1.0 - splash_falloff * (best_d / splash_radius)
		r.take_hit(best_slot, damage * splash_mult * k, dmg_type, att)
		var push := r.global_position - point
		push.y = 0.0
		r.apply_knockback(push.normalized() * splash_knockback * k)
		hit_robots.append(r)
	_flash(point)
	impacted.emit(point, hit_robots)
	queue_free()


## One direct hit: damage with the shooter's mods, shove, stagger, special.
func _direct_hit(t: Robot, part_slot: String, att: Robot, point: Vector3) -> void:
	if att:
		att.fx_slot = slot  # gameplay mods: armour piercing / execute / kills
	t.take_hit(part_slot, damage, dmg_type, att)
	if att:
		ModFx.on_weapon_hit(att, slot, t, part_slot, damage, dmg_type)
		att.fx_slot = ""
	t.apply_knockback(velocity.normalized() * knockback)
	if direct_stagger:
		t.stagger()
	apply_special(t, special, att, not direct_stagger, {"prof": _prof, "w": _weapon, "slot": slot, "dmg": damage, "dt": dmg_type, "point": point})


## Pierce: hit the part, spend one pierce, lose some damage, and keep flying
## from just past the hit (the part's hitbox is excluded so it can't re-hit).
func _pierce_through(point: Vector3, col: Object, t: Robot) -> void:
	var att: Robot = shooter if is_instance_valid(shooter) else null
	_direct_hit(t, String(col.get_meta("slot")), att, point)
	if not pierced.has(t):
		pierced.append(t)
	exclude.append((col as Area3D).get_rid())
	pierce_left -= 1
	damage *= pierce_falloff
	global_position = point + velocity.normalized() * 0.05
	SpecialFx.sparks(get_parent(), point, _tint, 6, 4.0)
	SpecialFx.cue(point, "fx_pierce", -6.0, 0.15)


func _flash(point: Vector3) -> void:
	var parent := get_parent()
	if parent == null:
		return
	var l := OmniLight3D.new()
	l.light_color = _tint
	l.light_energy = 6.0 * A11y.flash_scale()
	l.omni_range = splash_radius * 2.0
	parent.add_child(l)
	l.global_position = point + Vector3(0, 0.5, 0)
	l.get_tree().create_timer(0.12).timeout.connect(l.queue_free)
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = splash_radius * 0.5
	sm.height = splash_radius
	mi.mesh = sm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(_tint, 0.6)
	mi.material_override = m
	parent.add_child(mi)
	mi.global_position = point
	var tw := mi.create_tween()
	tw.tween_property(mi, "scale", Vector3.ONE * 1.6, 0.18)
	tw.parallel().tween_property(m, "albedo_color:a", 0.0, 0.18)
	tw.tween_callback(mi.queue_free)


## On-hit effect from the weapon part's `special` (C30). Shared by
## WeaponSystem's direct hits and the projectile's direct hit; splash is the
## projectile's own blast and pierce is carried by the shot itself (hitscan
## trace / Projectile), so neither does anything here.
##
## `ctx` (all optional) describes the hit for the step 2 specials:
## prof (the weapon's profile), w (the part), slot, dmg (damage just dealt),
## dt (damage type), point (where it landed), tick (a beam / grind tick that
## repeats many times a second, so shred and emp rate-limit themselves).
static func apply_special(t: Robot, special: String, att: Robot, allow_stagger: bool = true, ctx: Dictionary = {}) -> void:
	if t == null or special == "":
		return
	# A chain arc leaps to the OTHER bots, so it still fires when this hit killed t.
	if t.dead and special != "chain":
		return
	match special:
		"burn":
			var b := Cfg.special("burn")
			t.ignite(float(b.get("burn_time", 2.5)), float(b.get("burn_dps", 3.0)), float(b.get("burn_heat_per_sec", 6.0)), att)
		"stagger":
			if allow_stagger:
				t.stagger()
		"shred":
			_shred(t, att, ctx)
		"emp":
			_emp(t, att, ctx)
		"chain":
			if att != null and is_instance_valid(att) and not ctx.is_empty():
				att.weapons.chain_arc(String(ctx.get("slot", "")), ctx, t)


## Seconds on the physics clock (stops while paused; a tween or timer wouldn't).
static func _now() -> float:
	return float(Engine.get_physics_frames()) / float(maxi(1, Engine.physics_ticks_per_second))


## Shred: strip armour. A hit adds a stack of `stack_pct` (or the part's
## shred_pct) extra damage taken; ticks add one per tick_interval.
static func _shred(t: Robot, att: Robot, ctx: Dictionary) -> void:
	var c := Cfg.special("shred")
	var prof: Dictionary = ctx.get("prof", {})
	var now := _now()
	if bool(ctx.get("tick", false)):
		var last := float(t.get_meta("shred_last", -99.0))
		if now - last < float(c.get("tick_interval", 0.4)):
			return
	t.set_meta("shred_last", now)
	var before := t.status.shred_stacks
	var stacks := t.status.add_shred(float(prof.get("shred_pct", c.get("stack_pct", 4.0))), int(c.get("max_stacks", 5)), float(c.get("duration", 4.0)))
	if stacks <= 0:
		return
	var at: Vector3 = ctx.get("point", t.chest_point())
	SpecialFx.sparks(t.get_parent(), at, Color(1.0, 0.78, 0.4), 5 + stacks, 4.5, 0.3)
	SpecialFx.cue(t, "fx_shred", -7.0, 0.18)
	if stacks > before and t is PlayerRobot and stacks == int(c.get("max_stacks", 5)):
		t._log("Armour shredded: +%d%% damage taken" % int(round(t.status.shred_bonus * 100.0)))


## EMP: jam the target's weapons and cook its heat.
static func _emp(t: Robot, att: Robot, ctx: Dictionary) -> void:
	var c := Cfg.special("emp")
	if bool(ctx.get("tick", false)):
		var last := float(t.get_meta("emp_last", -99.0))
		if _now() - last < float(c.get("tick_interval", 1.0)):
			return
		t.set_meta("emp_last", _now())
	var jam: float = t.status.emp(float(c.get("jam_time", 1.0)), float(c.get("heat", 10.0)), float(c.get("immune_time", 2.0)))
	if jam <= 0.0:
		return
	SpecialFx.emp_pulse(t, jam)
	SpecialFx.cue(t, "fx_emp", -3.0, 0.2)
	if t is PlayerRobot:
		t._log("EMP: weapons jammed %.1fs" % jam)
