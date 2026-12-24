class_name EnemyDrone
extends Robot
## Enemy companion drone (Tyler 12/18: "allow other enemies to also have
## companion bots with gadgets"). A small helper bot built from the
## player's companion frames (CompanionData), on the enemy team, that:
##   - trails its leader (an EnemyRobot) and shoots the leader's target
##   - carries ONE support gadget and uses it on a cooldown:
##       shield_bubble  Bulwark dome thrown over the leader (CoreAbility)
##       repair_pulse   Mend Field ring at the leader (heals team enemy)
##       smoke          Murk cloud between the leader and its target (GadgetSmoke)
##       stun_mine      clamp mine that bursts as an Arc Snare stun
##       sentry         Sentry Pod turret next to the leader
##   - is killable; its wreck holds a little Scrap and no parts (companion
##     parts are junk-flagged)
## Not in the "enemies" group (much code treats those as EnemyRobot), but
## in "robots", ENEMY_GROUP and the pad aim-friction group.
## Who gets one: EnemyDrone.maybe_deploy (EnemyDirector._make_enemy), tuned
## in data/mechanics/enemy_scaling.json "companions".

const ENEMY_GROUP := "enemy_drones"
const META_DRONES := "enemy_drones"
const GADGETS: Array[String] = ["shield_bubble", "repair_pulse", "smoke", "stun_mine", "sentry"]
const GADGET_NAMES := {"shield_bubble": "Shield", "repair_pulse": "Mender", "smoke": "Smoke",
	"stun_mine": "Mine", "sentry": "Sentry"}
const THINK := 0.25
const VISUAL_SCALE := 0.6
const MendFieldScript := preload("res://scripts/abilities/mend_field.gd")

var leader: Robot
var gadget: String = "shield_bubble"
var cfg: Dictionary = {}
var gcfg: Dictionary = {}
var gadget_cd: float = 3.0
var gadget_uses: int = 0
var target: Robot
var aim_error_deg: float = 5.0
var strafe: float = 1.0
var orbit: float = 0.0
var _think_t: float = 0.0
var tag: Label3D


## Rolls whether `e` gets drones (class / zone / type) and spawns them next
## to it. `e` must already be in the tree. Returns the drones made.
static func maybe_deploy(e: Robot, type_id: String, zone: String, rng: RandomNumberGenerator) -> Array:
	var c := EnemyScaling.section("companions")
	if c.is_empty() or e == null or not e.is_inside_tree():
		return []
	var n := 0
	match EnemyScaling.class_of(e):
		"boss":
			n = int(c.get("boss_count", 2))
		"elite":
			n = 1 if rng.randf() < float(c.get("elite_chance", 0.5)) else 0
		"grunt":
			if zone == "red" and (c.get("red_grunt_types", []) as Array).has(type_id) and rng.randf() < float(c.get("red_grunt_chance", 0.2)):
				n = 1
	var out: Array = []
	var taken: Array = []
	for i in n:
		var g := pick_gadget(rng, taken)
		taken.append(g)
		out.append(deploy(e, g, rng))
	return out


static func pick_gadget(rng: RandomNumberGenerator, exclude: Array = []) -> String:
	var gs: Dictionary = EnemyScaling.section("companions").get("gadgets", {})
	var pool := {}
	for k in gs:
		if not exclude.has(k):
			pool[k] = float((gs[k] as Dictionary).get("w", 1.0))
	if pool.is_empty():
		pool = {"shield_bubble": 1.0}
	return EnemyScaling._weighted(pool, rng)


## Builds and adds one drone for `leader` (which must be in the tree).
static func deploy(p_leader: Robot, p_gadget: String, rng: RandomNumberGenerator = null) -> EnemyDrone:
	var c := EnemyScaling.section("companions")
	var d := EnemyDrone.new()
	d.leader = p_leader
	d.gadget = p_gadget
	d.cfg = c
	d.gcfg = (c.get("gadgets", {}) as Dictionary).get(p_gadget, {})
	d.display_name = "%s %s Drone" % [p_leader.display_name, String(GADGET_NAMES.get(p_gadget, "Support"))]
	d.health_mult = float(c.get("health_mult", 1.0)) * maxf(1.0, p_leader.health_mult)
	d.damage_mult = float(c.get("damage_mult", 0.5)) * maxf(0.5, p_leader.damage_mult)
	d.aim_error_deg = float(c.get("aim_error", 5.0))
	var boss := EnemyScaling.class_of(p_leader) == "boss"
	var frame := String(c.get("boss_frame" if boss else "frame", "skitter_scout"))
	d.setup(CompanionData.loadout_for(frame, String(c.get("weapon", "tack_driver"))), p_leader.team, false, {})
	d._shrink(VISUAL_SCALE)
	d.set_meta("zone", p_leader.get_meta("zone", ""))
	var r := rng if rng else RandomNumberGenerator.new()
	d.orbit = r.randf_range(0.0, TAU)
	d.strafe = 1.0 if r.randf() < 0.5 else -1.0
	d.gadget_cd = r.randf_range(2.0, 5.0)
	# Placed before entering the tree, so the body never spawns on top of
	# anything (a depenetration push can launch a robot across the map).
	var par := p_leader.get_parent() as Node3D
	var at := p_leader.global_position + Vector3(cos(d.orbit), 0.0, sin(d.orbit)) * 2.5 + Vector3(0, 0.3, 0)
	d.position = par.to_local(at) if par else at
	p_leader.get_parent().add_child(d)
	d._bind()
	var list: Array = p_leader.get_meta(META_DRONES, [])
	list.append(d)
	p_leader.set_meta(META_DRONES, list)
	return d


## Drones serving `r` (alive or not).
static func drones_of(r: Object) -> Array:
	if r == null or not (r as Object).has_meta(META_DRONES):
		return []
	return (r.get_meta(META_DRONES) as Array).filter(func(x: Variant) -> bool: return is_instance_valid(x))


func _shrink(s: float) -> void:
	visual_root.scale = Vector3.ONE * s
	chest_height *= s
	for child in get_children():
		if child is CollisionShape3D:
			CompanionRobot._scale_shape(child as CollisionShape3D, s)
	for area in hitboxes:
		for child in area.get_children():
			if child is CollisionShape3D:
				CompanionRobot._scale_shape(child as CollisionShape3D, s)


func _should_bake() -> bool:
	return true   # a raid has up to 20 of them: merge their static meshes


func _bind() -> void:
	for rid in exclude_rids:
		if not leader.exclude_rids.has(rid):
			leader.exclude_rids.append(rid)
	for rid in leader.exclude_rids:
		if not exclude_rids.has(rid):
			exclude_rids.append(rid)
	add_collision_exception_with(leader)
	leader.add_collision_exception_with(self)


func _ready() -> void:
	add_to_group(ENEMY_GROUP)
	add_to_group("robots")
	add_to_group("aim_targets")  # PadInput.AIM_GROUP: gamepad aim friction
	tag = Label3D.new()
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.pixel_size = 0.0035
	tag.font_size = 30
	tag.outline_size = 6
	tag.modulate = Color(1.0, 0.5, 0.4)
	tag.position = Vector3(0, chest_height + 0.6, 0)
	tag.visibility_range_end = 40.0
	tag.text = display_name
	add_child(tag)
	RaidLabel.attach(tag)  # raid text never swells up close
	var strip := RobotBuilder.add_box(visual_root, Vector3(0.9, 0.08, 0.08), Vector3(0, chest_height / VISUAL_SCALE + 0.5, 0.35), GadgetDB.color(_gadget_db_id()) if _gadget_db_id() != "" else Color(1, 0.3, 0.2), true)
	strip.name = "Accent"


func _gadget_db_id() -> String:
	match gadget:
		"repair_pulse": return "patch_nanites"
		"smoke": return "murk_canister"
		"stun_mine": return "arc_snare"
		"sentry": return "sentry_pod"
	return ""


func _leader_ok() -> bool:
	return leader != null and is_instance_valid(leader) and not leader.dead and leader.is_inside_tree()


func _aware() -> bool:
	return AbilityAI._aware(leader)


static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


# ------------------------------------------------------------------ frame
## Tyler 12/22: no floating tags over enemies until an Echo Ping (drones are
## in the ping's group too). Drones only exist in deployments.
func _process(_delta: float) -> void:
	if tag:
		tag.visible = CoreAbility.is_pinged(self) or (is_instance_valid(leader) and CoreAbility.is_pinged(leader))


func _physics_process(delta: float) -> void:
	# AI LOD: a drone sleeps with its leader. Checked before robot_tick, which
	# costs ~18 us per drone per tick and a map has ~20 drones.
	if not dead and _leader_ok() and bool(leader.get_meta("asleep", false)):
		velocity = Vector3.ZERO
		sync_extras(false)
		return
	robot_tick(delta)
	if dead:
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return
	sync_extras(true)
	gadget_cd = maxf(0.0, gadget_cd - delta)
	_think_t -= delta
	if _think_t <= 0.0:
		_think_t = THINK
		think()
	var move := Vector3.ZERO
	var face := Vector3.ZERO
	if _leader_ok():
		# Orbit a spot beside the leader, on the side away from its target.
		orbit += delta * 0.35 * strafe
		var spot := leader.global_position + Vector3(cos(orbit), 0.0, sin(orbit)) * float(cfg.get("follow_dist", 3.5))
		if target != null and is_instance_valid(target):
			var away := _flat(leader.global_position - target.global_position).normalized()
			spot += away * 1.5
		var to := _flat(spot - global_position)
		if to.length() > 0.8:
			move = to.normalized() * clampf(to.length() / 3.0, 0.3, 1.0)
		if _flat(leader.global_position - global_position).length() > 40.0:
			global_position = leader.global_position + Vector3(0, 0.3, 0) + _flat(leader.global_transform.basis.z).normalized() * 2.0
	if target != null and is_instance_valid(target) and not target.dead:
		face = _flat(target.global_position - global_position).normalized()
	elif move.length() > 0.1:
		face = move.normalized()
	if not can_act():
		move = Vector3.ZERO
	var spd := move_speed() * (1.3 if move.length() > 0.9 else 1.0)
	var w8 := clampf(7.0 * delta, 0.0, 1.0)
	velocity.x = lerpf(velocity.x, move.x * spd, w8)
	velocity.z = lerpf(velocity.z, move.z * spd, w8)
	move_and_slide()
	if face.length() > 0.1 and can_act():
		rotation.y = lerp_angle(rotation.y, atan2(-face.x, -face.z), clampf(8.0 * delta, 0.0, 1.0))
	if target != null and _aware():
		_try_fire()


## Picks the target (the leader's while it is aware) and uses the gadget.
func think() -> void:
	if not _leader_ok():
		target = null
		return
	var t: Variant = leader.get("target")
	target = t as Robot if t is Robot and is_instance_valid(t) and not (t as Robot).dead and _aware() else null
	if target != null and gadget_cd <= 0.0 and can_act():
		if use_gadget():
			gadget_uses += 1
			gadget_cd = float(gcfg.get("cooldown", 20.0))


func _try_fire() -> void:
	if not can_act() or not has_weapon("weapon_l") or target == null or not is_instance_valid(target) or target.dead:
		return
	var w := weapon_data("weapon_l")
	var dist := target.global_position.distance_to(global_position)
	if dist > minf(float(w.get("range", 30)), float(cfg.get("engage_range", 34.0))):
		return
	if heat + float(w.get("heat", 0)) > 85.0:
		return
	if target.get_meta("spawn_protected", false) or GadgetSmoke.blocks(chest_point(), target.chest_point()):
		return
	var q := PhysicsRayQueryParameters3D.create(chest_point(), target.chest_point(), 1, exclude_rids)
	if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
		return
	fire_weapon("weapon_l", target.chest_point(), aim_error_deg)


# ---------------------------------------------------------------- gadgets
## Uses the gadget when its condition fits. Returns true if it went off.
func use_gadget() -> bool:
	var parent := get_parent()
	if parent == null or not _leader_ok():
		return false
	var lhp := AbilityAI.hp_ratio(leader)
	match gadget:
		"shield_bubble":
			if lhp >= float(gcfg.get("leader_hp_below", 0.85)):
				return false
			var a := CoreAbility.of(leader)
			if a == null:
				a = CoreAbility.attach(leader, "", AbilityDB.ai_power("elite"))
				a.cooldown_mult = AbilityDB.ai_cooldown_mult()
			if a.active.has("bulwark"):
				return false
			var to := _flat(target.global_position - leader.global_position).normalized() if target else Vector3.ZERO
			if not AbilityEffects.activate(a, "bulwark", to):
				return false
			a.active["bulwark"] = AbilityDB.duration("bulwark")
			_beam(leader.chest_point(), Color(0.35, 0.8, 1.0))
			_log("%s throws a shield over %s." % [display_name, leader.display_name])
			return true
		"repair_pulse":
			if lhp >= float(gcfg.get("leader_hp_below", 0.7)):
				return false
			var f: Node3D = MendFieldScript.new()
			f.setup(self, float(gcfg.get("radius", 5.0)), float(gcfg.get("heal_per_sec", 14.0)), float(gcfg.get("seconds", 5.0)))
			parent.add_child(f)
			f.global_position = Vector3(leader.global_position.x, leader.global_position.y + 0.05, leader.global_position.z)
			_beam(leader.chest_point(), Color(0.4, 1.0, 0.5))
			return true
		"smoke":
			if lhp >= float(gcfg.get("leader_hp_below", 0.5)) or target == null:
				return false
			var mid := leader.global_position.lerp(target.global_position, 0.3)
			GadgetSmoke.spawn(parent, mid, GadgetDB.param("murk_canister", "radius", 6.5) * 0.8,
				GadgetDB.param("murk_canister", "seconds", 13.0) * 0.6, GadgetDB.param("murk_canister", "close_sense", 3.5), team)
			GadgetFx.signature(parent, mid, "murk_canister", 3.0)
			return true
		"stun_mine":
			if target == null or global_position.distance_to(target.global_position) > float(gcfg.get("range", 16.0)):
				return false
			# Drop it between the leader and the target, where the target walks in.
			var pos := target.global_position.lerp(leader.global_position, 0.45)
			pos.y = leader.global_position.y
			var m := GadgetEffects.place("clamp_mine", self, pos)
			if m == null:
				return false
			m.set_meta("stun_mine", true)
			return true
		"sentry":
			if target == null or global_position.distance_to(target.global_position) > float(gcfg.get("range", 26.0)):
				return false
			var side := _flat(leader.global_transform.basis.x).normalized() * 2.2 * strafe
			var s := GadgetEffects.place("sentry_pod", self, leader.global_position + side)
			if s == null:
				return false
			if "seconds" in s:
				s.set("seconds", float(gcfg.get("seconds", 14.0)))
			return true
	return false


func _beam(to: Vector3, col: Color) -> void:
	var parent := get_parent()
	if parent and is_inside_tree():
		GadgetFx.bolt(parent, chest_point(), to, col, 0.12, 0.25, 0.06)


# ------------------------------------------------------------------- death
## A drone wreck: no parts (junk-flagged companion parts), a little Scrap.
func die() -> void:
	if dead:
		return
	super.die()
	salvage.clear()
	var sr: Array = cfg.get("scrap", [6, 14])
	salvage_scrap = Loot.rush_scrap(randi_range(int(sr[0]), int(sr[1])))
	if tag:
		tag.text = "WRECK: %s\n%d scrap" % [display_name, salvage_scrap]
		tag.modulate = Color(1.0, 0.85, 0.4)
